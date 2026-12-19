"""按上证交易日回放，盘后定单，次日执行。"""

import argparse
import hashlib
from collections import Counter, defaultdict
from functools import cache, lru_cache

import numpy as np
import pandas as pd
from easy_tdx import UnifiedTdxClient

from engine import (
    BUY_COST,
    SELL_COST,
    STOP_SLIP_COST,
    check_cloud_open_fill,
    check_open_gap_ok,
    compute_protective_stop,
    compute_trailing_stop_price,
    evaluate_eod_exit,
)
from feeds import ROOT, minute_window, stock_frame
from regime import apply_policy, environment
from scanner import metadata, save
from selection import context, rank_key, select


class Replay:
    def __init__(self, u, client, signals):
        self.u, self.client = u, client
        self.series = lru_cache(maxsize=200)(self.series)
        self.state = cache(self.state)
        self.first = cache(self.first)
        self.by_day = defaultdict(list)
        for s in signals:
            self.by_day[s["date"]].append(s)

    def series(self, code):
        df = stock_frame(self.u.path, code)
        dates = dict(zip(df.datetime.dt.strftime("%Y-%m-%d"), range(len(df))))
        return df, dates, self.u.states(code, df)[1]

    def state(self, code, d):
        df, index, read = self.series(code)
        i = index.get(d)
        if i is None or df.vol.iloc[i] <= 0:
            return None
        return read(i)

    def industries(self, sig, d):
        if "industries" in sig:
            return frozenset(sig["industries"])
        if self.u is not None:
            return frozenset(self.u.industries(sig["code"], d)[0])
        return frozenset()

    def first(self, code, d):
        df, index, _ = self.series(code)
        i = index[d]
        bars = minute_window(
            self.client,
            (self.u.path, int(code.startswith("6")), code, d, len(df) - 1 - i, 1),
        )
        if bars is None or bars.date.nunique() != 1:
            return None
        b = bars.iloc[0]
        if b.vol <= 0 or abs(b.open - df.open.iloc[i]) > max(
            0.03, df.open.iloc[i] * 0.005
        ):
            return None
        return b.open, b.high, b.low, b.close, b.vol

    def run(
        self,
        dates,
        slots=2,
        order="rank",
        cloud=True,
        *,
        sizing=True,
        scale=False,
        harvest=False,
        failure=False,
        legacy=False,
    ):
        if scale and harvest:
            raise ValueError("加仓和分批卖出是独立对照")
        use_v10 = not (legacy or scale or harvest or failure)
        pos, cd = {}, {}
        cash = 1.0
        curve = [1.0]
        holdings = []
        trades = []
        pending = []
        counts = Counter()
        weight = min(0.5, 1 / slots)

        parsed = pd.to_datetime(dates, format="%Y-%m-%d", errors="coerce")
        if parsed.notna().all() and len(dates) > 1:
            next_gap = {
                dates[idx]: int((parsed[idx + 1] - parsed[idx]).days)
                for idx in range(len(dates) - 1)
            }
            next_gap[dates[-1]] = 1
        else:
            next_gap = {}

        def close_position(code, price, reason):
            nonlocal cash
            p = pos.pop(code)
            proceeds = p["alloc"] * price / p["cost"]
            cash += proceeds
            capital = p["alloc"] + p.get("released", 0)
            ret = (proceeds + p.get("realized", 0)) / capital - 1
            # V10 仅对止损失败单强制冷却 6 日；止盈离场次日后允许新信号重新介入
            cd[code] = (i + 1) if (use_v10 and ret > 0) else (i + 6)
            trades.append(
                {
                    "code": code,
                    "name": p["signal"]["name"],
                    "signal": p["signal"]["date"],
                    "entry": p["entry"],
                    "exit": d,
                    "net_pct": round(ret * 100, 3),
                    "reason": reason,
                    "cost": p["cost"],
                    "net_price": price,
                    "board": p["signal"]["board"],
                    "initial_weight": p["initial_weight"],
                    "add_date": p.get("add_date"),
                    "add_cost": p.get("add_cost"),
                    "capital_pnl": capital * ret,
                    "partial_date": p.get("partial_date"),
                    "partial_price": p.get("partial_price"),
                    "regime": p["signal"]["regime"],
                }
            )

        for i, d in enumerate(dates):
            # 前晚卖单优先。停牌或开盘处于跌停区时顺延，不用全天价格推算早盘成交。
            for code, p in list(pos.items()):
                s = self.state(code, d)
                if not s or not p["sell"]:
                    continue
                bar = self.first(code, d) if cloud else (s["open"],)
                if not bar:
                    counts["missing_sell"] += 1
                    continue
                if bar[0] <= p["last"]["close"] * (0.807 if s["is_20cm"] else 0.904):
                    counts["locked_sell"] += 1
                    continue
                close_position(
                    code, bar[0] * (1 - SELL_COST - (0.001 if cloud else 0)), p["sell"]
                )

            # 加仓只能使用昨日确认，按现有现金及昨日权益限制。卖单和移动止盈优先，避免日内顺序假设。
            for code, p in pos.items():
                if (
                    not scale
                    or not p.pop("confirm", False)
                    or p["sell"]
                    or p["trail"] is not None
                ):
                    continue
                st = self.state(code, d)
                if not st:
                    continue
                bar = self.first(code, d) if cloud else (st["open"],)
                if not bar:
                    counts["missing_add"] += 1
                    continue
                opening = bar[0]
                if not (
                    opening > p["cost"]
                    and check_open_gap_ok(
                        {"open": opening, "is_20cm": st["is_20cm"]}, p["last"]["close"]
                    )
                ):
                    continue
                units = p["alloc"] / p["cost"]
                amount = min(cash, max(0, curve[-1] * weight - units * opening))
                if amount <= 0.05 * curve[-1]:
                    continue
                price = opening * (1 + BUY_COST + (0.0015 if cloud else 0))
                p["alloc"] += amount
                cash -= amount
                p["cost"] = p["alloc"] / (units + amount / price)
                p["add_date"] = d
                p["add_cost"] = price
                p["mret"] = max(0, (p["best_close"] / p["cost"] - 1) * 100)
                counts["add"] += 1

            for sig in pending:
                code = sig["code"]
                s = self.state(code, d)
                if (
                    not s
                    or len(pos) >= slots
                    or any(p["signal"]["board"] == sig["board"] for p in pos.values())
                ):
                    counts["unavailable"] += 1
                    continue
                if use_v10:
                    cand_ind = self.industries(sig, d)
                    if cand_ind and any(
                        bool(cand_ind & p["industries"]) for p in pos.values()
                    ):
                        counts["industry_skipped"] += 1
                        continue
                if cloud:
                    first = self.first(code, d)
                    if first is None:
                        counts["missing_buy"] += 1
                        continue
                    fill = check_cloud_open_fill(
                        first, sig["close"], sig["is_20cm"], legacy=not use_v10
                    )
                else:
                    fill = s["open"] if check_open_gap_ok(s, sig["close"]) else None
                if fill is None:
                    counts["gap_skipped"] += 1
                    continue
                target = min(weight, sig["weight"]) if sizing else weight
                alloc = min(cash, curve[-1] * target)
                if alloc <= 0.05 * curve[-1]:
                    continue
                cash -= alloc
                pos[code] = {
                    "alloc": alloc,
                    "initial_weight": alloc / curve[-1],
                    "cost": fill * (1 + BUY_COST + (0.0015 if cloud else 0)),
                    "signal": sig,
                    "industries": self.industries(sig, d) if use_v10 else frozenset(),
                    "entry": d,
                    "idx": i,
                    "last": sig,
                    "peak": fill,
                    "mret": 0.0,
                    "trail": None,
                    "trail_reason": "移动止盈",
                    "sell": None,
                    "exh": False,
                }

            for code, p in list(pos.items()):
                s = self.state(code, d)
                if not s:
                    counts["suspended_days"] += 1
                    continue
                if (
                    i > p["idx"]
                    and not p["sell"]
                    and p["trail"] is not None
                    and not s.get("cannot_sell_limit", False)
                    and s["low"] <= p["trail"]
                ):
                    reason = p["trail_reason"]
                    if s["open"] <= p["last"]["close"] * (
                        0.807 if s["is_20cm"] else 0.904
                    ):
                        p["sell"] = f"{reason}但开盘跌停"
                    else:
                        close_position(
                            code,
                            min(s["open"], p["trail"]) * (1 - STOP_SLIP_COST),
                            reason,
                        )
                        continue
                if failure and i > p["idx"] and not p["sell"] and p["trail"] is None:
                    # 弱反馈后平开或低开，跌破前日低点。两单都可能触发时优先计算止损。
                    prev = p["last"]
                    if (
                        prev["ret"] < 0
                        and s["open"] <= prev["close"]
                        and s["low"] < prev["low"]
                    ):
                        if s["open"] <= prev["close"] * (
                            0.807 if s["is_20cm"] else 0.904
                        ):
                            p["sell"] = "连跌但开盘受限"
                        else:
                            close_position(
                                code,
                                min(s["open"], prev["low"]) * (1 - STOP_SLIP_COST),
                                "弱开后跌破前低",
                            )
                            continue
                if (
                    harvest
                    and i > p["idx"]
                    and "partial_date" not in p
                    and not p["sell"]
                    and p["trail"] is None
                ):
                    target = p["cost"] * (1.085 if s["is_20cm"] else 1.065)
                    if s["high"] > target and s["open"] > p["last"]["close"] * (
                        0.807 if s["is_20cm"] else 0.904
                    ):
                        p["partial_price"] = max(s["open"], target) * (
                            1 - SELL_COST - (0.001 if cloud else 0)
                        )
                        p["partial_date"] = d
                        p["released"] = p["alloc"] / 2
                        p["alloc"] -= p["released"]
                        p["realized"] = p["released"] * p["partial_price"] / p["cost"]
                        cash += p["realized"]
                        counts["partial"] += 1
                p["peak"] = max(p["peak"], s["high"])
                p["exh"] |= s["exh"]
                eod_exit = evaluate_eod_exit(
                    s,
                    p["last"],
                    i,
                    p["idx"],
                    p["cost"],
                    p["signal"]["l_red"],
                    p["exh"],
                    p["peak"],
                    p["mret"],
                    p["signal"]["is_dip_entry"],
                )
                if (
                    use_v10
                    and eod_exit is None
                    and next_gap.get(d, 1) >= 5
                    and (s["close"] / p["cost"] - 1.0) * 100.0 < 1.5
                ):
                    eod_exit = "长假前弱势避险"
                p["sell"] = p["sell"] or eod_exit
                p["best_close"] = max(p.get("best_close", 0), s["close"])
                if (
                    scale
                    and "add_date" not in p
                    and s["close"] > max(p["signal"]["high"], p["cost"])
                    and s["close"] > s["ma5"]
                ):
                    p["confirm"] = True
                p["last"] = s
                p["mret"] = max(p["mret"], (s["close"] / p["cost"] - 1) * 100)
                if use_v10:
                    p["trail"], p["trail_reason"] = compute_protective_stop(
                        p["cost"], p["mret"], p["peak"], s["is_20cm"]
                    )
                else:
                    p["trail"] = compute_trailing_stop_price(
                        p["cost"], p["mret"], p["peak"], s["is_20cm"]
                    )
                    p["trail_reason"] = "移动止盈"

            curve.append(
                cash
                + sum(
                    p["alloc"] * p["last"]["close"] * (1 - SELL_COST) / p["cost"]
                    for p in pos.values()
                )
            )
            holdings.append(1 - cash / curve[-1])
            busy = {p["signal"]["board"] for p in pos.values() if not p["sell"]}
            busy_ind = set()
            if use_v10:
                for hp in pos.values():
                    if not hp["sell"]:
                        busy_ind |= hp["industries"]
            pending = []
            key = (lambda s: (-s["score"], s["code"])) if order == "score" else rank_key
            for s in sorted(self.by_day[d], key=key, reverse=order == "reverse"):
                if len(busy) >= slots:
                    break
                if s["code"] in pos or i <= cd.get(s["code"], -1) or s["board"] in busy:
                    continue
                cand_ind = self.industries(s, d) if use_v10 else frozenset()
                if use_v10 and (cand_ind & busy_ind):
                    continue
                pending.append(s)
                busy.add(s["board"])
                if use_v10:
                    busy_ind |= cand_ind

        arr = np.array(curve)
        wins = sum(t["net_pct"] > 0 for t in trades)
        return {
            "ret": round((arr[-1] - 1) * 100, 2),
            "mdd": round((arr / np.maximum.accumulate(arr) - 1).min() * 100, 2),
            "mean_exposure_pct": round(100 * np.mean(holdings), 2),
            "invested_days": sum(v > 0 for v in holdings),
            "n": len(trades),
            "wins": wins,
            "wr": round(wins / len(trades) * 100, 2) if trades else None,
            "open_positions": list(pos),
            "execution": dict(counts),
            "trades": trades,
            "equity": dict(zip(dates, arr[1:].round(6))),
            "daily_exposure": dict(zip(dates, np.round(holdings, 6))),
        }


def study(replay):
    """信号收盘至未来第 N 个市场交易日收盘，未计交易成本，停牌或样本末尾缺值不补。"""
    u = replay.u
    sh = u.sh.set_index(u.sh.datetime.dt.strftime("%Y-%m-%d")).close
    days = u.dates

    @lru_cache(maxsize=800)
    def price(code):
        df = stock_frame(u.path, code)
        return df, dict(zip(df.datetime.dt.strftime("%Y-%m-%d"), range(len(df))))

    rows = []
    for i, day in enumerate(days):
        signals = sorted(replay.by_day[day], key=rank_key)
        for rank, s in enumerate(signals, 1):
            row = {
                k: s[k]
                for k in (
                    "date",
                    "code",
                    "name",
                    "board",
                    "ktype",
                    "score",
                    "weight",
                    "regime",
                    "risk_budget",
                    "sniper_rank",
                    "safety_idx",
                    "rel_b10",
                    "close",
                )
            }
            row["ind_rel10"] = s.get("ind_rel10")
            row["industries"] = s.get("industries", [])
            row.update(rank=rank, candidates=len(signals))
            df, index = price(s["code"])
            for n in (1, 3, 5, 10, 20):
                if i + n >= len(days):
                    continue
                end = days[i + n]
                if end not in index:
                    continue
                ret = (df.close.iloc[index[end]] / s["close"] - 1) * 100
                row[f"r{n}"] = ret
                row[f"x{n}"] = ret - (sh[end] / sh[day] - 1) * 100
            rows.append(row)

    def stats(v):
        v = v.dropna()
        if v.empty:
            return {"n": 0}
        return {
            "n": len(v),
            "mean": round(v.mean(), 3),
            "median": round(v.median(), 3),
            "positive": round((v > 0).mean() * 100, 2),
        }

    frame = pd.DataFrame(rows)
    out = {}
    if rows:
        for n in (1, 3, 5, 10, 20):
            k = f"r{n}"
            if k not in frame:
                continue
            # 只用同期有竞争者且观察值完整的日期。其他候选按日等权。
            subset = frame[frame.candidates >= 2]
            paired = subset[
                subset.groupby("date")[k].transform("count") == subset.candidates
            ]
            first = paired[paired["rank"] == 1].set_index("date")[k]
            others = paired[paired["rank"] > 1].groupby("date")[k].mean()
            out[n] = {
                "all": stats(frame[k]),
                "excess_sh": stats(frame[f"x{n}"]),
                "top": stats(first),
                "others": stats(others),
                "difference": stats(first - others),
            }
    return rows, out


def audit(u, buckets, slots, cloud, policy="v10"):
    env = environment(u)
    raw = apply_policy(buckets, env, policy=policy)
    signals = buckets["S1_actionable"]
    legacy = policy == "v8"
    meta = metadata(u)
    # 固定规则与参数，所有对照组及各时间段使用同一个信号集。
    meta.update(
        policy=policy,
        raw_signals=len(raw),
        rejections=dict(Counter(reason for s in raw for reason in s["reasons"])),
        strategy_sha256=hashlib.sha256(
            b"".join(
                (ROOT / f).read_bytes()
                for f in (
                    "engine.py",
                    "selection.py",
                    "feeds.py",
                    "backtest.py",
                    "regime.py",
                )
            )
        ).hexdigest(),
        signals=len(signals),
        missing_15m=len(buckets["missing_15m"]),
        slots=slots,
        mode="cloud" if cloud else "auction",
        historical_proxy=bool(u.proxy_days or u.carried_days),
    )
    report = {"meta": meta, "portfolios": {}, "windows": []}
    with UnifiedTdxClient() as client:
        replay = Replay(u, client, signals)
        meta["days_with_signals"] = len(replay.by_day)
        meta["competitive_days"] = sum(len(v) >= 2 for v in replay.by_day.values())
        for count in sorted({slots, 1}):
            for order in ("rank", "score", "reverse"):
                result = replay.run(u.dates, count, order, cloud, legacy=legacy)
                report["portfolios"][f"{count}_{order}"] = result
                print(
                    count,
                    order,
                    {
                        k: v
                        for k, v in result.items()
                        if k not in ("trades", "equity", "daily_exposure")
                    },
                    flush=True,
                )
        for subset in np.array_split(u.dates, min(4, len(u.dates))):
            days = subset.tolist()
            result = replay.run(days, slots, "rank", cloud, legacy=legacy)
            report["windows"].append(
                dict(
                    start=days[0],
                    end=days[-1],
                    **{
                        k: v
                        for k, v in result.items()
                        if k not in ("trades", "equity", "daily_exposure")
                    },
                )
            )
        rows, report["forward"] = study(replay)
        # 用同一批日线、同一撮合模型进行拆解对照，隔离选股筛选、仓位预算与执行/保护梯度的独立贡献。
        report["controls"] = {}
        for label, pool, sizing, use_legacy in (
            ("selection_with_legacy_exec", signals, True, True),
            ("filter_only_50pct", signals, False, legacy),
            ("raw_with_v10_exec", raw, True, False),
            ("baseline_raw_legacy", raw, False, True),
        ):
            replay.by_day.clear()
            for sig in pool:
                replay.by_day[sig["date"]].append(sig)
            whole = replay.run(
                u.dates, slots, "rank", cloud, sizing=sizing, legacy=use_legacy
            )
            recent = replay.run(
                u.dates[-len(days) :],
                slots,
                "rank",
                cloud,
                sizing=sizing,
                legacy=use_legacy,
            )
            report["controls"][label] = [
                {
                    k: v
                    for k, v in item.items()
                    if k not in ("trades", "equity", "daily_exposure")
                }
                for item in (whole, recent)
            ]
            print(label, report["controls"][label], flush=True)
    suffix = (
        f"{policy}_{u.dates[0]}_{u.dates[-1]}_{u.min_mv:g}b_{meta['mode']}_{slots}"
    )
    save(f"signals_{suffix}.json", rows)
    save(f"backtest_{suffix}.json", report)
    print(
        "信号统计", meta, "\n分段", report["windows"], "\n5日", report["forward"].get(5)
    )


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--bars", type=int, default=485, help="评估期交易日数，不含预热")
    p.add_argument("--min-mv", type=float, default=100)
    p.add_argument("--slots", type=int, default=2)
    p.add_argument("--mode", choices=("cloud", "auction"), default="cloud")
    p.add_argument("--policy", choices=("v10", "v8"), default="v10")
    p.add_argument(
        "--strict", action="store_true", help="要求每天都有当日股票及板块名单快照"
    )
    args = p.parse_args()
    if args.slots < 1 or args.slots > 10:
        p.error("slots 应在 1 到 10 之间")
    u = context(args.bars, args.min_mv, args.strict)
    if u.proxy_days:
        print(
            f"注意：{u.proxy_days} 日无当时的股票和板块名单，使用快照近似，存在幸存者及归属偏差",
            flush=True,
        )
    audit(u, select(u), args.slots, args.mode == "cloud", policy=args.policy)


if __name__ == "__main__":
    main()
