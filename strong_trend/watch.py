"""Pi Go 收盘盯盘。独立缓存，不把一份自选子集写进研究用的全市场快照。"""

import argparse
import json
import os
from contextlib import redirect_stdout
import sys

from easy_tdx import UnifiedTdxClient

from engine import get_next_open_buy_window
from feeds import collect_boards, prepare, snapshot, stock_frame
from regime import apply_policy, environment, screen
from selection import Universe, qualify, select, valid_name


def symbol(s):
    return ('sh' if s['market'] else 'sz') + s['code']


def explain(group, s):
    if group == 'S1_actionable':
        lo, hi = get_next_open_buy_window(s['close'], s['is_20cm'])
        return (f"{s['ktype']}，通过 V10 精选。下一交易日 09:30 至 09:45 观察 "
                f"{lo:.2f} 至 {hi:.2f} 元，高开超上限放弃，低开须按规则确认。")
    if group == 'S1_observe':
        return '；'.join(s['reasons'])
    if group == 'S1_hold_only':
        return '趋势仍在，未满足新开仓条件。'
    if group == 'S2_watch':
        return f"单日涨跌 {s['ret']:+.2f}%，仍在 10 日线附近或上方，等待转强确认。"
    if group == 'S3_warning':
        flags = [text for key, text in [('exh', '涨幅或强势天数达到预警线'), ('stag', '高位滞涨'),
                                       ('is_old_monster_box', '高位箱体')] if s[key]]
        if s['t_ma5'] >= 3:
            flags.append('多次回踩 5 日线')
        if s['intraday_15m'] == '连跌破位分时!':
            flags.append('分时连续下跌破位')
        return ('、'.join(flags) or '近期多次尾盘异常拉升') + '，仅作风险提示。'
    return '收盘低于 10 日均线。' if s['close'] < s['ma10'] else '未满足强趋势分组条件。'


def diagnose(u, client, sid):
    code = sid[2:]
    info = u.info(code, u.dates[-1])
    if not info:
        return 'unavailable', '当日股票列表未找到该代码。'
    if not valid_name(info[1]):
        return 'unavailable', '风险警示或退市股票不参与筛选。'
    if code not in u.codes:
        return 'unavailable', '未取得前复权日线。'
    df = stock_frame(u.path, code)
    if len(df) < 76:
        return 'unavailable', f'仅有 {len(df)} 根日线，至少需要 76 根。'
    last = df.datetime.iloc[-1].strftime('%Y-%m-%d')
    if last != u.dates[-1]:
        return 'unavailable', f'最新日线为 {last}，未取得 {u.dates[-1]} 的收盘行情。'
    if df.vol.iloc[-1] <= 0:
        return 'unavailable', '当日无成交量，可能停牌。'
    if 'raw_close' not in df:
        return 'excluded', '未达到策略成交额门槛。'
    _, state = u.states(code, df)
    s = state(len(df) - 1)
    s.update(code=code, name=info[1], market=info[0])
    u.enrich_industry(s)
    days = df.datetime.iloc[-5:].dt.strftime('%Y-%m-%d').tolist()
    return qualify(client, (u.path, (s, state(len(df) - 2), 0, days)))


MARKET_GROUPS = ('S1_actionable', 'S1_observe', 'S2_watch', 'S3_warning')


def detail(path, group, s):
    """只传收盘已知数据。观察与预警不算作开仓候选。"""
    frame = stock_frame(path, s['code']).tail(24)
    threshold = 83 if s['is_20cm'] else 78
    checks = [
        (s['score'] >= threshold, f"趋势评分 {s['score']:g} 分，精选门槛 {threshold} 分"),
        (s['dist120'] >= -3, f"距 120 日最高收盘价 {abs(s['dist120']):.2f}%，要求不超过 3%"),
        (s['days_u1'] >= 2, f"进入强势区 {s['days_u1']} 天，要求至少 2 天"),
        (s['float_mv_yi'] >= 200 and s['amt5_yi'] >= 10,
         f"流通市值 {s['float_mv_yi']:g} 亿，5 日均成交 {s['amt5_yi']:g} 亿（门槛 200 亿、10 亿）"),
    ]
    rel = s.get('ind_rel10', -99)
    if rel != -99:
        checks.append((rel >= 0, f"主营行业近 10 日相对上证 {rel:+.2f} 个百分点，要求不落后"))
    return dict(id=symbol(s), name=s['name'], group=group, score=round(float(s['score']), 1),
                reason=explain(group, s), close=round(float(s['close']), 2), ma10=round(float(s['ma10']), 2),
                change=round(float(s['ret']), 2),
                checks=[dict(passed=bool(passed), text=text) for passed, text in checks],
                bars=[[round(float(v), 2) for v in values] for values in
                      frame[['open', 'high', 'low', 'close']].itertuples(index=False, name=None)],
                start=frame.datetime.iloc[0].strftime('%Y-%m-%d'))


def report(u, ids, discovery, stocks):
    day = u.dates[-1]
    with UnifiedTdxClient() as client:
        results = {sid: diagnose(u, client, sid) for sid in ids}
    # V10 的开仓筛选依赖全市场宽度。绝不能用几只自选代替市场。
    if discovery or any(g == 'S1_actionable' for g, _ in results.values()):
        if not discovery:
            missing = prepare(u.path, stocks)
            u.codes = sorted(set(stocks) - set(missing))
        env = environment(u)
    if discovery:
        buckets = select(u)
        # 没有候选是有效结果，所有待复核股票均缺分时则不能确认收盘。
        missing = len(buckets.get('missing_15m', []))
        if not env[day]['leaders'] and not any(buckets.values()):
            raise RuntimeError('全市场当日行情未就绪')
        if missing and missing == sum(map(len, buckets.values())):
            raise RuntimeError(f'全市场 {missing} 只待复核股票均缺少完整的 15 分钟线')
        # 全市场复核可能已重新取得第一次自选分析缺失的分时。
        retry = {sid for sid, (g, _) in results.items() if g == 'missing_15m'}
        for group, members in buckets.items():
            if retry and group != 'missing_15m':
                for s in members:
                    if symbol(s) in retry:
                        results[symbol(s)] = group, s
    elif results and all(g == 'missing_15m' for g, _ in results.values()):
        raise RuntimeError('自选股均缺少完整的 15 分钟线')
    rows = []
    for sid, (g, s) in results.items():
        row = {'id': sid, 'name': stocks.get(sid[2:], [0, sid[2:]])[1]}
        if g == 'missing_15m':
            row.update(group='unavailable', reason='最近 5 个交易日的 15 分钟线不完整或时间不匹配，需每天 16 根。')
        elif isinstance(s, str):
            row.update(group=g, reason=s)
        else:
            if g == 'S1_actionable':
                g = screen(s, env[day])
            row = detail(u.path, g, s)
        rows.append(row)
    result = dict(date=day, rows=rows, candidates=[])
    if discovery:
        apply_policy(buckets, env)
        entries = [detail(u.path, group, s) for group in MARKET_GROUPS for s in buckets[group]]
        result['market'] = dict(scanned=len(u.codes), entries=entries)
        result['candidates'] = [dict(id=symbol(s), name=s['name'], reason=explain('S1_actionable', s))
                                for s in buckets['S1_actionable'] if symbol(s) not in ids]
    return result


def run(day, ids, discovery):
    if not os.environ.get('PIGO_TREND_CACHE'):
        raise RuntimeError('需要独立的盯盘缓存目录')
    path, sh, stocks = snapshot(expected_day=day)
    if path is None:
        return dict(date=sh.datetime.iloc[-1].strftime('%Y-%m-%d'), skipped=True)
    targets = stocks if discovery else {sid[2:]: stocks[sid[2:]] for sid in ids if sid[2:] in stocks}
    collect_boards(path, targets)
    missing = prepare(path, targets)
    u = Universe(path, sh, [path.name])
    u.codes = sorted(set(targets) - set(missing))
    return report(u, ids, discovery, stocks)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--day')
    parser.add_argument('--discovery', action='store_true')
    parser.add_argument('symbols', nargs='*')
    args = parser.parse_args()
    with redirect_stdout(sys.stderr):
        result = run(args.day, args.symbols, args.discovery)
    print(json.dumps(result, ensure_ascii=False, allow_nan=False))
