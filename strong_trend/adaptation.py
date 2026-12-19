"""仅用既往信号分布刻画交易容量和动量。当天全部候选共享相同历史基准。"""

from collections import defaultdict, deque
from statistics import median


def cohorts(signals, dates):
    daily = defaultdict(list)
    for s in signals:
        daily[s["date"]].append(s)
    window = deque(maxlen=60)
    for d in dates:
        past = [s for batch in window for s in batch]
        if past:
            amount = median(s["amt5_yi"] for s in past)
            gain = median(s["g60"] for s in past)

            for s in daily[d]:
                yield {**s, "typical_amount": amount, "typical_gain": gain}
        window.append(daily[d])


def passes(s, variant):
    capacity = s["amt5_yi"] >= s["typical_amount"]
    trend = s["g60"] >= s["typical_gain"]
    established = s["days_u1"] > 1
    # 均线与前高之间的相对位置，不使用固定的 3% 距离。
    high = s["close"] / (1 + s["dist120"] / 100)
    near = high - s["close"] <= s["close"] - s["ma5"]
    return {
        "trend": established and trend and near,
        "core": established and trend and near and capacity,
        "high": established and s["dist120"] == 0 and capacity,
        "liquid": established and trend and capacity,
        "confirmation": established and capacity and near,
    }[variant]


def research_screen(s):
    """V9 研究组。保留容量、主升确认与前高条件，删除量比上限和涨幅下限。"""
    reasons = []
    if s["float_mv_yi"] < 200 or s["amt5_yi"] < 10:
        reasons.append("流通市值不足200亿或5日均额不足10亿")
    if s["days_u1"] < 2:
        reasons.append("仅首日进入强势区")
    if s["dist120"] < -3:
        reasons.append("距120日收盘高点超过3%")
    s.update(weight=0.25 if not reasons else 0.0, regime="V9研究", reasons=reasons)
    return "S1_observe" if reasons else "S1_actionable"
