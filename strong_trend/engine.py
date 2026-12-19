from __future__ import annotations

import re
from collections.abc import Callable
from typing import Any

import numpy as np
import pandas as pd

# 过滤地域板块(3)、通达信统计风格板块(5)及非产业伪概念
IGNORE_BOARD_PATTERNS = re.compile(
    r"(融资融券|转融券|深股通|沪股通|通达信|标普|标准普尔|富时|MSCI|昨日|百元股|低价股|"
    r"高价股|次新|新股|预盈|预增|预亏|摘帽|ST|基金重仓|机构重仓|社保重仓|QFII|证金|汇金|"
    r"北向|茅指数|宁组合|核心资产|破净|高股息|高分红|送转|回购|增持|股权激励|参股|"
    r"板块$|地区$|省$|市$|B股|AB股|AH股|HS300|上证|深证|创业板|科创|中证|国证|同花顺|"
    r"活跃股|热股|高市盈|低市盈|高市净|低安全|昨成交|昨高换|股权分散|非周期|最近情绪)"
)

BUY_COST = 0.0010  # 买入滑点+佣金 0.10%
SELL_COST = 0.0020  # 收盘信号次日开盘卖出印花税+佣金+滑点 0.20%
STOP_SLIP_COST = 0.0025  # 盘中移动保利条件单触发滑点+税费 0.25%


def is_valid_theme_board(name: str, board_type: int | None = None) -> bool:
    if not name:
        return False
    if board_type in (3, 5):
        return False
    return not IGNORE_BOARD_PATTERNS.search(name)


# ============ 通达信基础无未来算子 ============
def REF(s: pd.Series, n: int) -> pd.Series:
    return s.shift(n)


def MA(s: pd.Series, n: int) -> pd.Series:
    return s.rolling(n, min_periods=n).mean()


def STD(s: pd.Series, n: int) -> pd.Series:
    return s.rolling(n, min_periods=n).std(ddof=0)


def sanitize_float_shares(df: pd.DataFrame) -> np.ndarray:
    """清理通达信 K 线中的 float_shares（单位：万股），处理负号标记与 0 缺失"""
    return df["float_shares"].abs().replace(0, np.nan).ffill().to_numpy(float)


def compute_daily_float_mv_yi(df: pd.DataFrame) -> pd.Series:
    """使用当日未复权收盘价。流通股本只能向前延用，禁止用未来值补历史。"""
    return df["raw_close"] * sanitize_float_shares(df) / 10000


def compute_mcst_qfq(df: pd.DataFrame) -> pd.Series:
    """
    通达信 MCST = DMA(AMOUNT/VOL, VOL/CAPITAL) 的前复权安全实现：
      - 当 amount/vol 落在前复权 [low*0.97, high*1.03] 内取真实成交均价；
      - 历史除权前偏离 QFQ 区间时自动回退到 (O+H+L+2*C)/5 均价保护。
    """
    c = df["close"].to_numpy(dtype=float)
    o = df["open"].to_numpy(dtype=float)
    h = df["high"].to_numpy(dtype=float)
    l = df["low"].to_numpy(dtype=float)
    v = df["vol"].to_numpy(dtype=float)
    amt = df["amount"].to_numpy(dtype=float)
    fs = sanitize_float_shares(df)

    raw_vwap = np.where(v > 0, amt / np.maximum(v, 1.0), c)
    typ_price = (o + h + l + 2.0 * c) / 5.0
    valid_vwap = (raw_vwap >= l * 0.97) & (raw_vwap <= h * 1.03)
    avg_p = np.where(valid_vwap, raw_vwap, typ_price)

    cap_shares = fs * 10000.0
    turn = np.where(cap_shares > 0, v / np.maximum(cap_shares, 1.0), 0.03)
    alpha = np.clip(turn, 0.0005, 0.95)

    mcst = np.empty_like(c)
    mcst[0] = avg_p[0]
    for i in range(1, len(c)):
        mcst[i] = alpha[i] * avg_p[i] + (1.0 - alpha[i]) * mcst[i - 1]
    return pd.Series(mcst, index=df.index)


def count_independent_ma5_touches(df_sub: pd.DataFrame) -> int:
    """统计进入布林二轨强势区以来，独立回踩 MA5 并收回的次数（间隔 >=2 日计新一次）"""
    if len(df_sub) <= 3:
        return 0
    touches = 0
    last_touch_idx = -10
    for idx in range(2, len(df_sub)):
        row = df_sub.iloc[idx]
        prev = df_sub.iloc[idx - 1]
        ma5 = row["ma5"]
        if np.isnan(ma5) or ma5 <= 0:
            continue
        touched = (
            (prev["close"] >= prev["ma5"] * 0.995)
            and (row["low"] <= ma5 * 1.008)
            and (row["close"] >= ma5 * 0.992)
        )
        if touched and (idx - last_touch_idx >= 2):
            touches += 1
            last_touch_idx = idx
    return touches


# ============ 核心：逐日因果状态与五维评分计算 ============
def prepare_states(
    df: pd.DataFrame,
    board_at: Callable,
    sh_df: pd.DataFrame,
    code: str,
    min_float_mv_yi: float = 100.0,
    min_amt5_yi: float = 5.0,
):
    """一次计算滚动因子，按需生成信号日和持仓日的完整状态。"""
    df = df.reset_index(drop=True).copy()
    is_20cm = code.startswith(("30", "68"))

    # 10cm / 20cm 制度自适应标尺
    long_red_ret = 6.8 if is_20cm else 4.8
    overheat_bias5 = 15.5 if is_20cm else 11.2
    max_entry_g60 = 76.0 if is_20cm else 62.0
    exh_gain_thresh = 85.0 if is_20cm else 70.0
    attack_min_ret = 4.0 if is_20cm else 2.8
    limit_up_ret = 19.2 if is_20cm else 9.6
    limit_dn_lock = 0.807 if is_20cm else 0.904
    limit_dn_ret = -19.2 if is_20cm else -9.6

    cl, op, hi, lo, vo, am = (
        df["close"],
        df["open"],
        df["high"],
        df["low"],
        df["vol"],
        df["amount"],
    )
    df["dstr"] = df["datetime"].dt.strftime("%Y-%m-%d")
    df["ret"] = cl.pct_change() * 100.0
    df["ma5"] = MA(cl, 5)
    df["ma10"] = MA(cl, 10)
    df["ma20"] = MA(cl, 20)
    df["ma47"] = MA(cl, 47)
    df["ma120"] = MA(cl, 120)
    df["amt5_yi"] = MA(am, 5) / 1e8
    df["float_mv_yi"] = compute_daily_float_mv_yi(df)

    # 因果 20日 ATR% (shift(1) 不含当日，专供 800亿+ 容量大中军自适应标尺)
    prev_cl = cl.shift(1)
    tr = pd.concat([(hi - lo), (hi - prev_cl).abs(), (lo - prev_cl).abs()], axis=1).max(
        axis=1
    )
    df["atr20_pct"] = (MA(tr / prev_cl.replace(0, np.nan), 20) * 100.0).shift(1)

    q_base = ((MA(vo, 5) + MA(vo, 10) + MA(vo, 20)) / 3.0).shift(1)
    df["q_ratio"] = vo / q_base.replace(0, np.nan)
    df["mcst"] = compute_mcst_qfq(df)

    gg = (cl - REF(cl, 29)) / REF(cl, 29)
    l1, l2 = MA(gg, 29), MA(gg, 47)
    df["lucas_bull"] = gg > np.maximum(l1, l2)

    mid29, sd29 = MA(cl, 29), STD(cl, 29)
    df["u1"] = mid29 + sd29
    df["ut"] = mid29 + 3.0 * sd29
    df["bw"] = (6.0 * sd29 / mid29) * 100.0

    sh_c = sh_df.set_index(sh_df["datetime"].dt.strftime("%Y-%m-%d"))["close"]
    sh_ma20 = MA(sh_c, 20)
    sh_ma47 = MA(sh_c, 47)
    sh_ret1 = sh_c.pct_change() * 100.0
    sh_ret10 = sh_c.pct_change(10) * 100.0

    capacity = (df.float_mv_yi >= min_float_mv_yi) & (df.amt5_yi >= min_amt5_yi)
    trend = (
        (cl > df.ma20)
        & (cl > df.ma47)
        & (df.ma5 > df.ma20)
        & (df.ma20 > df.ma20.shift(2))
    )
    # 只跳过不可能通过入场条件的行。持仓退出始终能读取任意有效交易日。
    ready = capacity & trend & df.lucas_bull & (cl >= df.u1) & (cl > df.mcst)
    ready &= (df.ret >= (1.6 if is_20cm else 1.1)) & (vo > 0)
    ready &= (cl < df.u1).rolling(6).sum() > 0

    def state(i):
        if i < 74 or i >= len(df):
            return {}
        dstr = df.loc[i, "dstr"]
        sub = df.iloc[: i + 1]
        c_i, o_i, h_i, l_i = (
            float(cl.iloc[i]),
            float(op.iloc[i]),
            float(hi.iloc[i]),
            float(lo.iloc[i]),
        )
        prev_c = float(cl.iloc[i - 1])
        ma5_i, ma10_i, ma20_i, ma47_i = (
            float(df.loc[i, "ma5"]),
            float(df.loc[i, "ma10"]),
            float(df.loc[i, "ma20"]),
            float(df.loc[i, "ma47"]),
        )
        if any(np.isnan(x) for x in (ma5_i, ma10_i, ma20_i, ma47_i)):
            return {}

        ma120_i = (
            float(df.loc[i, "ma120"]) if not np.isnan(df.loc[i, "ma120"]) else ma47_i
        )
        ma120_prev = (
            float(df.loc[max(0, i - 5), "ma120"])
            if not np.isnan(df.loc[max(0, i - 5), "ma120"])
            else ma120_i
        )
        mcst_i = float(df.loc[i, "mcst"])
        u1_i, ut_i = float(df.loc[i, "u1"]), float(df.loc[i, "ut"])
        ret_i = float(df.loc[i, "ret"])
        qr_i = (
            float(df.loc[i, "q_ratio"]) if not np.isnan(df.loc[i, "q_ratio"]) else 1.0
        )
        amt5_yi = float(df.loc[i, "amt5_yi"])
        float_mv_yi = float(df.loc[i, "float_mv_yi"])
        atr20_i = (
            float(df.loc[i, "atr20_pct"])
            if not np.isnan(df.loc[i, "atr20_pct"])
            else (4.5 if is_20cm else 3.2)
        )
        bias5 = (c_i / ma5_i - 1.0) * 100.0

        bw_win = df["bw"].iloc[max(29, i - 120) : i + 1].dropna()
        bpos = (
            float((bw_win <= float(df.loc[i, "bw"])).mean() * 100.0)
            if len(bw_win) > 5
            else 50.0
        )

        # 1. 右侧硬门槛（含 100亿+ 流通市值硬门槛）
        g_mv = float_mv_yi >= min_float_mv_yi
        g_amt = amt5_yi >= min_amt5_yi
        g_ma = (
            (c_i > ma20_i)
            and (c_i > ma47_i)
            and (ma5_i > ma20_i > float(df.loc[i - 2, "ma20"]))
        )
        r15 = sub.iloc[-15:]
        g_mcst = (c_i > mcst_i) and bool(
            ((r15["close"] > r15["mcst"]) & (r15["q_ratio"] >= 1.2)).any()
        )
        g_lucas = bool(df.loc[i, "lucas_bull"])
        g_u1 = c_i >= u1_i
        no_recent_limit_dn = not bool((sub["ret"].iloc[-3:] <= limit_dn_ret).any())

        # 2. 近 10 日标志性长红防线
        r10 = sub.iloc[-10:]
        rng10 = (r10["high"] - r10["low"]).replace(0, np.nan)
        br10 = ((r10["close"] - r10["open"]) / rng10).fillna(1.0)
        is_lu10 = r10["ret"] >= limit_up_ret
        lrs = r10[
            (r10["ret"] >= long_red_ret)
            & ((br10 >= 0.55) | is_lu10)
            & ((r10["q_ratio"] >= 1.2) | is_lu10)
        ]
        m_red, l_red = None, None
        if len(lrs) > 0:
            lr = lrs.iloc[-1]
            m_red = float((lr["open"] + lr["close"]) / 2.0)
            l_red = float(lr["low"])
        g_lred = (l_red is None) or (c_i >= l_red)

        # 3. 大盘与板块环境
        s_r1 = (
            float(sh_ret1.loc[dstr])
            if dstr in sh_ret1.index and not np.isnan(sh_ret1.loc[dstr])
            else 0.0
        )
        s_r10 = (
            float(sh_ret10.loc[dstr])
            if dstr in sh_ret10.index and not np.isnan(sh_ret10.loc[dstr])
            else 0.0
        )
        sh_above_ma20 = True
        sh_in_downtrend = False
        if (
            dstr in sh_c.index
            and not np.isnan(sh_ma20.loc[dstr])
            and not np.isnan(sh_ma47.loc[dstr])
        ):
            sh_above_ma20 = float(sh_c.loc[dstr]) >= float(sh_ma20.loc[dstr])
            sh_in_downtrend = (not sh_above_ma20) and (
                float(sh_c.loc[dstr]) < float(sh_ma47.loc[dstr])
            )

        board = board_at(dstr)
        valid = (
            board is not None and dstr in sh_ma47.index and pd.notna(sh_ma47.loc[dstr])
        )
        bname, b_chg10, b_ret1, b_above_ma20 = board or ("", 0.0, 0.0, False)
        rel_b10 = b_chg10 - s_r10 if valid else 0.0
        board_breakdown = (b_ret1 <= -2.6) and (not b_above_ma20)
        board_ignite_today = (
            (b_ret1 >= 1.8)
            and ((b_ret1 - s_r1) >= 1.2)
            and b_above_ma20
            and (ret_i >= (6.0 if is_20cm else 4.2))
        )

        market_panic = (s_r1 <= -2.2) or (
            sh_in_downtrend and not (ret_i >= (7.0 if is_20cm else 5.0) and qr_i >= 1.5)
        )

        # 4. 大周期老妖股腰部套牢区过滤 (250日窗口)
        w250 = sub.iloc[max(0, i - 249) :]
        hh250, ll250 = float(w250["high"].max()), float(w250["low"].min())
        hh60_prev = float(sub["high"].iloc[max(0, i - 60) : i].max())
        is_old_monster_box = (
            (hh250 / max(ll250, 0.01) >= 3.8)
            and (0.45 * hh250 <= c_i <= 0.80 * hh250)
            and (ma120_i < ma120_prev * 0.998)
            and (c_i < hh60_prev * 0.99)
        )

        # 5. 五维打分 (0~100)
        s_board = (
            15.0
            if rel_b10 >= 6.0
            else (
                12.0
                if rel_b10 >= 3.0
                else (7.0 if rel_b10 >= 1.0 else (10.0 if board_ignite_today else 0.0))
            )
        )
        if not b_above_ma20 and b_chg10 < 0:
            s_board = max(0.0, s_board - 5.0)
        chg10_s = (c_i / float(cl.iloc[i - 10]) - 1.0) * 100.0
        ex10 = chg10_s - b_chg10
        s_rank = (
            (8.0 if ex10 >= 12 else (6.0 if ex10 >= 6 else (3.5 if ex10 >= 2 else 0.0)))
            + (3.0 if amt5_yi >= 25 else 1.5)
            + (3.0 if ret_i > 0 else 1.0)
        )
        d1 = min(30.0, s_board + min(15.0, s_rank))

        days_ma5 = int((r10["close"] >= r10["ma5"] * 0.997).sum())
        yang10 = int((r10["close"] >= r10["open"]).sum())
        thrust10 = int(
            (
                (r10["ret"] >= (5.5 if is_20cm else 4.0))
                & ((r10["q_ratio"] >= 1.25) | is_lu10)
            ).sum()
        )
        d2 = min(
            20.0,
            (4.0 if ma5_i > ma10_i > ma20_i else 0.0)
            + min(8.0, max(0, days_ma5 - 4) * 2.0)
            + min(5.0, thrust10 * 2.5)
            + (3.0 if yang10 >= 7 else (1.5 if yang10 >= 6 else 0.0)),
        )

        yv = r10[r10["close"] >= r10["open"]]["vol"].mean()
        nv = r10[r10["close"] < r10["open"]]["vol"].mean()
        vyy = float(yv / nv) if (not np.isnan(nv) and nv > 0) else 2.0
        s_eff = 10.0 if vyy >= 1.35 else (7.0 if vyy >= 1.1 else 3.0)
        chg4 = (c_i / float(cl.iloc[i - 4]) - 1.0) * 100.0
        q4m = float(sub.iloc[-4:]["q_ratio"].mean())
        sh_thresh = 0.030 if is_20cm else 0.023
        up_sh5 = int(
            (
                (
                    sub.iloc[-5:]["high"]
                    - np.maximum(sub.iloc[-5:]["open"], sub.iloc[-5:]["close"])
                )
                / sub.iloc[-5:]["close"]
                >= sh_thresh
            ).sum()
        )
        stag = (
            (q4m >= 1.35 and 0 <= chg4 < 2.5)
            or (up_sh5 >= 3)
            or (qr_i >= 1.80 and ret_i < 1.5)
        )
        d3 = max(0.0, s_eff + (-5.0 if stag else (5.0 if up_sh5 == 2 else 10.0)))

        below_u1 = sub["close"] < sub["u1"]
        wdf = (
            sub.iloc[int(np.where(below_u1.to_numpy())[0][-1]) + 1 :].reset_index(
                drop=True
            )
            if below_u1.any()
            else sub
        )
        days_u1 = len(wdf)
        t_ma5 = count_independent_ma5_touches(wdf)
        broke5 = (
            bool((wdf.iloc[3:-1]["close"] < wdf.iloc[3:-1]["ma5"] * 0.988).any())
            if len(wdf) > 4
            else False
        )
        d4 = max(
            0.0,
            (15.0 if t_ma5 <= 2 else (4.0 if t_ma5 == 3 else 0.0))
            - (6.0 if broke5 else 0.0),
        )

        low60 = float(cl.iloc[max(0, i - 59) : i + 1].min())
        raw_g60 = (c_i / low60 - 1.0) * 100.0
        g60 = raw_g60
        wave2_reset = False
        if 1 <= days_u1 <= 5 and raw_g60 >= 50.0:
            pre_end = i - days_u1 + 1
            pre_start = max(0, pre_end - 16)
            box = df.iloc[pre_start:pre_end]
            if len(box) >= 13:
                box_hi, box_lo = float(box["high"].max()), float(box["low"].min())
                box_amp = box_hi / max(box_lo, 0.01) - 1.0
                max_box_amp = 0.23 if is_20cm else 0.17
                if (
                    (box_amp <= max_box_amp)
                    and (float(box["close"].min()) >= float(box["ma47"].min()) * 0.95)
                    and (c_i >= float(box["close"].max()) * 0.998)
                ):
                    g60 = (c_i / box_lo - 1.0) * 100.0
                    wave2_reset = True

        exh = (g60 >= exh_gain_thresh) or (days_u1 >= 18)
        d5 = 0.0 if exh else (15.0 if (g60 < 45.0 and days_u1 <= 12) else 10.0)
        score = round(d1 + d2 + d3 + d4 + d5, 1)

        # 6. V6 双腿买点 K 线微观验证 (含 800亿+ 顶级大中军 ATR 自适应 + 主升初期回踩 MA5 企稳低吸腿)
        is_mega_core = (float_mv_yi >= 800.0) and (score >= 88.0)
        if is_mega_core:
            eff_attack_ret = max(
                2.5 if is_20cm else 2.0, min(attack_min_ret, 0.80 * atr20_i)
            )
            max_consec_up = 5
            min_attack_qr = 1.05
            max_attack_upsh = 0.032 if is_20cm else 0.023
        else:
            eff_attack_ret = attack_min_ret
            max_consec_up = 4
            min_attack_qr = 1.15
            max_attack_upsh = 0.028 if is_20cm else 0.020

        is_lu = (ret_i >= limit_up_ret) and (c_i >= h_i * 0.998)
        day_rng = max(h_i - l_i, 1e-6)
        body_rat = 1.0 if is_lu else ((c_i - o_i) / day_rng)
        up_sh = 0.0 if is_lu else ((h_i - max(o_i, c_i)) / c_i)
        hh20_prev_c = float(cl.iloc[max(0, i - 20) : i].max())

        consec_up = 0
        for bk in range(i, max(0, i - 8), -1):
            if float(df.loc[bk, "ret"]) > 0:
                consec_up += 1
            else:
                break

        attack_ok = (
            (c_i >= hh20_prev_c * 0.998)
            and (consec_up <= max_consec_up)
            and (qr_i >= 0.40)
            and (
                (is_lu and qr_i <= 4.8)
                or (
                    c_i > o_i
                    and ret_i >= eff_attack_ret
                    and body_rat >= (0.50 if is_mega_core else 0.52)
                    and up_sh <= max_attack_upsh
                    and min_attack_qr <= qr_i <= 4.8
                )
            )
        )
        recent_brk = (
            float(cl.iloc[max(0, i - 6) : i].max())
            >= float(cl.iloc[max(0, i - 25) : max(1, i - 5)].max()) * 0.998
        )
        rebound_ok = (
            recent_brk
            and (float(df.loc[i - 1, "ret"]) < 0)
            and (0.0 <= bias5 <= 5.5)
            and (t_ma5 <= 2)
            and (c_i > o_i)
            and (ret_i >= (3.2 if is_20cm else 2.2))
            and (body_rat >= 0.55)
            and (up_sh <= (0.022 if is_20cm else 0.016))
            and (0.95 <= qr_i <= 2.8)
        )

        pulled_back = (float(df.loc[i - 1, "ret"]) <= 0.5) or (
            float(df.loc[i - 2, "ret"]) < 0
        )
        touched_near_ma5 = (l_i <= ma5_i * 1.016) or (
            float(lo.iloc[i - 1]) <= float(df.loc[i - 1, "ma5"]) * 1.012
        )
        dip_ma5_ok = (
            recent_brk
            and (2 <= days_u1 <= 5)
            and (t_ma5 <= 2)
            and pulled_back
            and touched_near_ma5
            and (0.2 <= bias5 <= 3.8)
            and (c_i > o_i)
            and (ret_i >= (1.6 if is_20cm else 1.1))
            and (body_rat >= 0.48)
            and (up_sh <= (0.020 if is_20cm else 0.015))
            and (0.65 <= qr_i <= 2.2)
            and (score >= 87.0)
        )
        ktype = (
            "突破强阳"
            if attack_ok
            else (
                "分歧转强阳"
                if rebound_ok
                else ("回踩5线低吸" if dip_ma5_ok else "不合格")
            )
        )

        # 7. 三维『安全狙击分』(0~100): 起势4日新鲜度(40) + 120日筹码天空度/无套牢压顶(35) + 龙头厚度与低乖离安全垫(25)
        hh120_c = float(cl.iloc[max(0, i - 120) : i + 1].max())
        dist120 = (c_i / max(hh120_c, 0.01) - 1.0) * 100.0
        f_fresh = 40.0 if days_u1 <= 2 else (32.0 if days_u1 <= 4 else 10.0)
        f_sky = 35.0 if dist120 >= -3.0 else (20.0 if dist120 >= -8.0 else 5.0)
        f_lead = (15.0 if score >= 86.0 else 7.0) + (
            10.0 if (ktype in ("回踩5线低吸", "分歧转强阳") or bias5 <= 7.5) else 3.0
        )
        safety_idx = round(f_fresh + f_sky + f_lead, 1)
        sniper_rank = round(0.5 * score + 0.5 * safety_idx, 2)

        purple_top = (
            (h_i > ut_i) and (up_sh >= (0.025 if is_20cm else 0.018)) and (not is_lu)
        )
        climax_pinbar = (
            (qr_i >= 2.2) and (up_sh >= (0.045 if is_20cm else 0.035)) and (not is_lu)
        )

        one_word_down = (h_i <= prev_c * limit_dn_lock) and (abs(h_i - l_i) < 1e-4)

        return {
            "i": i,
            "date": dstr,
            "is_20cm": is_20cm,
            "float_mv_yi": round(float_mv_yi, 1),
            "amt5_yi": round(amt5_yi, 1),
            "open": o_i,
            "high": h_i,
            "low": l_i,
            "close": c_i,
            "ret": ret_i,
            "chg10": chg10_s,
            "q_ratio": qr_i,
            "ma5": ma5_i,
            "ma10": ma10_i,
            "ma20": ma20_i,
            "ma47": ma47_i,
            "mcst": mcst_i,
            "u1": u1_i,
            "ut": ut_i,
            "bpos": bpos,
            "bias5": bias5,
            "overheat_bias5": overheat_bias5,
            "max_entry_g60": max_entry_g60,
            "m_red": m_red,
            "l_red": l_red,
            "g_mv": g_mv,
            "g_amt": g_amt,
            "g_ma": g_ma,
            "g_mcst": g_mcst,
            "g_lucas": g_lucas,
            "g_u1": g_u1,
            "gate_all": g_mv
            and g_amt
            and g_ma
            and g_mcst
            and g_lucas
            and g_u1
            and no_recent_limit_dn
            and g_lred,
            "d1": d1,
            "d2": d2,
            "d3": d3,
            "d4": d4,
            "d5": d5,
            "score": score,
            "rel_b10": rel_b10,
            "board": bname,
            "board_chg10": b_chg10,
            "board_valid": bool(valid),
            "board_rel_ok": bool(valid and rel_b10 >= 1.5),
            "board_breakdown": board_breakdown,
            "stag": stag,
            "exh": exh,
            "g60": g60,
            "raw_g60": raw_g60,
            "wave2_reset": wave2_reset,
            "days_u1": days_u1,
            "t_ma5": t_ma5,
            "kline_ok": attack_ok or rebound_ok or dip_ma5_ok,
            "ktype": ktype,
            "is_dip_entry": (ktype == "回踩5线低吸"),
            "dist120": round(dist120, 2),
            "safety_idx": safety_idx,
            "sniper_rank": sniper_rank,
            "is_old_monster_box": is_old_monster_box,
            "market_panic": market_panic,
            "sh_above_ma20": sh_above_ma20,
            "purple_top": purple_top,
            "climax_pinbar": climax_pinbar,
            "limit_dn_ret": limit_dn_ret,
            "cannot_sell_limit": one_word_down,
        }

    return ready, state


def is_entry_qualified(st: dict[str, Any]) -> bool:
    """
    判断 T 日收盘是否获得 V6 S1★ 狙击开仓资格:
      - 严格卡死『主升起势前 4 日黄金窗口』(days_u1 <= 4; 回踩5线低吸腿允许 <= 5)，砍掉第 5~10 日低胜率滞后追高!
    """
    if not st:
        return False
    m_ok = (st["m_red"] is None) or (st["close"] >= st["m_red"])
    max_u1_allowed = 5 if st.get("is_dip_entry", False) else 4
    return bool(
        st["gate_all"]
        and st["kline_ok"]
        and (not st["is_old_monster_box"])
        and (not st["market_panic"])
        and st["board_rel_ok"]
        and st["score"] >= 78.0
        and (not st["exh"])
        and (st["g60"] < st["max_entry_g60"])
        and (st["days_u1"] <= max_u1_allowed)
        and st["t_ma5"] <= 2
        and (not st["stag"])
        and (0.2 <= st["bias5"] <= st["overheat_bias5"])
        and m_ok
    )


def get_next_open_buy_window(close_t: float, is_20cm: bool) -> tuple[float, float]:
    """返回 T+1 免盯竞价·早盘云条件单买入区间 [-0.5%, +4.2%/+5.5%]（低开须向上突破下限才触发）"""
    max_gap = 1.055 if is_20cm else 1.042
    return round(close_t * 0.995, 2), round(close_t * max_gap, 2)


def get_legacy_cloud_window(close_t: float, is_20cm: bool) -> tuple[float, float]:
    """旧版 V8/V9 宽买区 [-2.0%, +4.5%/+6.0%]，仅保留供历史对照复现。"""
    max_gap = 1.060 if is_20cm else 1.045
    return round(close_t * 0.980, 2), round(close_t * max_gap, 2)


def get_strict_auction_window(close_t: float, is_20cm: bool) -> tuple[float, float]:
    """返回 T+1 09:25 集合竞价标准买入价格区间 [下限(-1.5%), 上限(+3.5%/+4.8%)]"""
    max_gap = 1.048 if is_20cm else 1.035
    return round(close_t * 0.985, 2), round(close_t * max_gap, 2)


def check_cloud_open_fill(first_bar, prev_close, is_20cm, *, legacy: bool = False):
    """
    只使用当日首根完整 15 分钟线 (09:30~09:45)：
    - 严禁高开超上限后向下砸穿接飞刀 (o > hi 放弃)；
    - 开盘落在 [lo, hi] 内按开盘价触发；
    - 微幅低开 [-2.5%, -0.5%) 时不盲接开盘核按钮，仅在首根 15m 主动拉升向上突破 lo (h >= lo) 时按 lo 触发。
    """
    if first_bar is None:
        return None
    o, h, l, _c, vol = first_bar
    if legacy:
        lo, hi = get_legacy_cloud_window(prev_close, is_20cm)
        if vol <= 0 or o < lo or o > hi * 1.02 or l > hi:
            return None
        return min(o, hi)
    lo, hi = get_next_open_buy_window(prev_close, is_20cm)
    if vol <= 0 or o > hi or o < round(prev_close * 0.975, 2):
        return None
    if o >= lo:
        return o
    if h >= lo:
        return lo
    return None


def compute_protective_stop(
    entry_p: float,
    max_close_ret: float,
    peak_h: float,
    is_20cm: bool,
) -> tuple[float, str]:
    """
    仅依据 <= T 日收盘已知最高价 peak_h 与最大收盘浮盈 max_close_ret，
    计算 T+1 日盘中风控底线与四阶保本/移动锁利触发价（零日内路径假设）：
      0. 盘中风险底线：-6.8%（主板）/ -8.5%（双创），防止盘中或跨日单边崩跌失控；
      1. 保本安全垫：曾达 +4.5%/+5.8%（或收盘 +3.5%/+4.5%）后上移至成本 +0.6%，杜绝浮盈单坐电梯变亏损，同时预留充足洗盘空间；
      2. 利润垫保利：曾达 +9.5%/+12.5%（或收盘 +8.5%/+11.5%）后上移至成本 +2.4%；
      3. 波段锁利：曾达 +15.0%/+19.0%（或收盘 +14.0%）后上移至成本 +4.2%；
      4. 主升移动止盈：曾达 +21.0%/+27.0%（或收盘 +20.0%/+26.0%）后按峰值回撤 8.2%/10.5% 跟踪。
    """
    peak_ret = (peak_h / entry_p - 1.0) * 100.0
    hard_pct = 0.085 if is_20cm else 0.068
    best_px = round(entry_p * (1.0 - hard_pct), 2)
    reason = "盘中风险底线止损"

    p1 = 5.8 if is_20cm else 4.5
    if peak_ret >= p1 or max_close_ret >= p1 * 0.78:
        px = round(entry_p * 1.006, 2)
        if px > best_px:
            best_px, reason = px, "保本安全垫止盈"

    if peak_ret >= (12.5 if is_20cm else 9.5) or max_close_ret >= (
        11.5 if is_20cm else 8.5
    ):
        px = round(entry_p * 1.024, 2)
        if px > best_px:
            best_px, reason = px, "利润垫保利止盈"

    if peak_ret >= (19.0 if is_20cm else 15.0) or max_close_ret >= 14.0:
        px = round(entry_p * 1.042, 2)
        if px > best_px:
            best_px, reason = px, "波段锁利止盈"

    if peak_ret >= (27.0 if is_20cm else 21.0) or max_close_ret >= (
        26.0 if is_20cm else 20.0
    ):
        trail_dd = 0.105 if is_20cm else 0.082
        px = round(max(entry_p * 1.045, peak_h * (1.0 - trail_dd)), 2)
        if px > best_px:
            best_px, reason = px, "移动止盈"

    return best_px, reason


def compute_trailing_stop_price(
    entry_p: float, max_close_ret: float, peak_h: float, is_20cm: bool
) -> float | None:
    """旧版仅依据收盘浮盈激活的移动保利触发价（供 V8/V9 历史对照使用）。"""
    arm_thresh = 11.5 if is_20cm else 8.5
    if max_close_ret < arm_thresh:
        return None
    floor_lock = entry_p * (1.030 if max_close_ret >= 14.0 else 1.020)
    if max_close_ret >= (26.0 if is_20cm else 20.0):
        trail_dd = 0.105 if is_20cm else 0.082
        return round(max(floor_lock, peak_h * (1.0 - trail_dd)), 2)
    return round(floor_lock, 2)


def check_open_gap_ok(st_open: dict[str, Any], prev_close: float) -> bool:
    """T+1 09:25 集合竞价开盘窗口检验"""
    g = (st_open["open"] / prev_close - 1.0) * 100.0
    return -1.5 <= g <= (4.8 if st_open["is_20cm"] else 3.5)


def evaluate_eod_exit(
    st: dict[str, Any],
    pst: dict[str, Any],
    i: int,
    entry_idx: int,
    entry_p: float,
    entry_lr: float | None,
    true_exhausted: bool,
    peak_h: float,
    max_close_ret: float,
    is_dip_entry: bool = False,
) -> str | None:
    """T 日收盘持仓退出判定（触发后当晚挂隔夜单/早盘时间单于 T+1 早盘卖出）"""
    is_20 = st["is_20cm"]
    hard_stop = -8.5 if is_20 else -6.5
    c_now = st["close"]
    fret = (c_now / entry_p - 1.0) * 100.0
    mfav = (peak_h / entry_p - 1.0) * 100.0
    eff_lr = st["l_red"] if st["l_red"] is not None else entry_lr

    if st["ret"] <= st["limit_dn_ret"] or (
        is_20 and st["ret"] <= -11.0 and c_now < st["ma10"]
    ):
        return "跌停/重挫底线证伪"
    if eff_lr is not None and c_now < eff_lr:
        return f"跌破长红底线({eff_lr:.2f})"
    if fret <= hard_stop:
        return f"风险预算硬止损({fret:.1f}%)"

    cushion_arm = 11.5 if is_20 else 8.5
    if (
        i > entry_idx
        and max_close_ret >= cushion_arm
        and c_now < st["ma5"]
        and st["ret"] < 0
    ):
        return f"利润垫锁利(曾收+{max_close_ret:.1f}%)·破5线止盈"

    if (
        i > entry_idx
        and (pst["ret"] <= (-3.2 if is_20 else -2.2) or pst["close"] < pst["ma5"])
        and c_now < pst["close"]
        and st["low"] < pst["low"]
        and c_now < st["ma5"]
    ) and ((not is_dip_entry) or (c_now < st["ma10"] * 1.005) or (fret <= -3.5)):
        return "首阴次日连跌确认"

    if (
        i > entry_idx
        and st.get("board_breakdown", False)
        and c_now < st["ma5"]
        and st["ret"] < -1.0
    ):
        return "板块破位退潮·破MA5避险"

    if true_exhausted or (mfav >= 32.0 and st["bpos"] >= 85.0):
        if st["purple_top"] or st["climax_pinbar"]:
            return "充分演绎/高潮·顶轨紫线止盈"
        if c_now < st["ma5"] and (fret > 1.0 or st["g60"] >= (85.0 if is_20 else 70.0)):
            return "充分演绎·失守MA5锁利"
        if st["m_red"] is not None and c_now < st["m_red"] and st["ret"] < 0:
            return "充分演绎·破长红中点"
        if st["stag"] and st["ret"] <= -2.0:
            return "充分演绎·滞涨转阴"

    if c_now < st["ma10"]:
        return "主升期·跌破MA10"
    if c_now < st["u1"] and st["ret"] < -1.8 and c_now < st["ma5"]:
        return "主升期·跌穿二轨转弱"
    if (
        st["m_red"] is not None
        and c_now < st["m_red"]
        and st["ret"] <= (-4.5 if is_20 else -3.2)
        and st["q_ratio"] >= 1.1
    ):
        return "主升期·放量破长红中点"

    return None


def intraday_quality(m15):
    """仅接受截至信号日连续五个交易日的完整 15 分钟线。"""
    if m15 is None or len(m15) != 80:
        return None
    dates = m15["date"].unique()
    if len(dates) != 5:
        return None
    res = {}
    sneak_days = 0
    last_pattern = "正常分时"
    last_vwap_ratio = 0.5
    prev_day_close = None
    for d_idx, d in enumerate(dates):
        day_df = m15[m15["date"] == d].reset_index(drop=True)
        if len(day_df) != 16:
            return None
        p_close = (
            prev_day_close
            if prev_day_close is not None
            else float(day_df.iloc[0]["open"])
        )
        day_close = float(day_df.iloc[-1]["close"])
        day_ret = (day_close / p_close - 1.0) * 100.0 if p_close > 0 else 0.0
        tp = (day_df["open"] + day_df["high"] + day_df["low"] + day_df["close"]) / 4.0
        cum_v = day_df["vol"].cumsum().replace(0, np.nan)
        vwap = (tp * day_df["vol"]).cumsum() / cum_v
        above_vwap_morning = (day_df.iloc[:8]["close"] >= vwap.iloc[:8] * 0.998).mean()
        above_vwap_all = (day_df["close"] >= vwap * 0.998).mean()
        pre_1430 = day_df[day_df["hm"] <= "14:30"]
        if len(pre_1430) > 0:
            p_1430 = float(pre_1430.iloc[-1]["close"])
            late_ret = (day_close / p_1430 - 1.0) * 100.0
            if (
                day_ret >= 2.0
                and late_ret / max(day_ret, 0.01) >= 0.70
                and above_vwap_morning < 0.4
            ):
                sneak_days += 1
        if d_idx == len(dates) - 1:
            last_vwap_ratio = float(above_vwap_all)
            open_p = float(day_df.iloc[0]["open"])
            morning_low = float(day_df.iloc[:8]["low"].min())
            aft_low = float(day_df.iloc[8:]["low"].min())
            day_rng = max(
                float(day_df["high"].max()) - float(day_df["low"].min()), 1e-6
            )
            close_pos = (day_close - float(day_df["low"].min())) / day_rng
            if (
                open_p <= p_close * 1.005
                and aft_low < morning_low * 0.997
                and close_pos < 0.35
                and day_ret < -1.5
            ):
                last_pattern = "连跌破位分时!"
            elif (
                open_p <= p_close * 0.995
                and day_close > open_p * 1.015
                and close_pos >= 0.65
                and above_vwap_all >= 0.6
            ):
                last_pattern = "低开高走强承接✓"
            elif above_vwap_all >= 0.75 and day_ret > 0:
                last_pattern = "全天流畅均线上✓"
            elif close_pos <= 0.25 and day_ret < 0:
                last_pattern = "冲高回落杀尾"
        prev_day_close = day_close
    res["late_sneak_days"] = sneak_days
    res["intraday_pattern"] = last_pattern
    res["vwap_strong_ratio"] = round(last_vwap_ratio, 2)
    return res
