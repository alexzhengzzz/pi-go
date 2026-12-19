"""青浦的阶段、前排反馈和风险预算。数值为本项目的研究假设。"""

import numpy as np
import pandas as pd

from feeds import stock_frame


def leadership(close, amount):
    """用昨日的活跃领涨组观察今日反馈，分组不使用今日涨跌。"""
    history = close.rolling(20).mean()
    active = amount.rolling(5).mean().ge(5e8) & history.notna()
    momentum = close.pct_change(10, fill_method=None).where(active)
    leaders = momentum.rank(axis=1, pct=True).gt(0.9).shift(1, fill_value=False)
    daily = close.pct_change(fill_method=None) * 100
    breadth = close.ge(history).where(active).mean(axis=1)
    ret = daily.where(leaders).median(axis=1)
    return pd.DataFrame(
        {
            "breadth": breadth,
            "leader_day": ret,
            "feedback": ret.rolling(3).mean(),
            "leaders": daily.where(leaders).count(axis=1),
        }
    )


def environment(u):
    prices, turnover = {}, {}
    calendar = pd.Index(u.calendar)
    for code in u.codes:
        df = stock_frame(u.path, code)
        if "raw_close" not in df:
            continue
        idx = df.datetime.dt.strftime("%Y-%m-%d")
        prices[code] = pd.Series(df.close.values, index=idx)
        turnover[code] = pd.Series(df.amount.values, index=idx)
    c = pd.DataFrame(prices, index=calendar)
    a = pd.DataFrame(turnover, index=calendar)
    # 仅以成交额定义活跃样本，避免在不同回测起点套用不同的风险警示名称。
    return leadership(c, a).to_dict("index")


def v8_rejection_reasons(s):
    """V8 历史对照门槛。"""
    reasons = []
    if s["float_mv_yi"] < 200 or s["amt5_yi"] < 10:
        reasons.append("流通市值不足200亿或5日均额不足10亿")
    if s["days_u1"] < 2:
        reasons.append("仅首日进入强势区")
    if s["dist120"] < -3:
        reasons.append("距120日收盘高点超过3%")
    if s["g60"] < 30:
        reasons.append("本轮涨幅不足30%")
    if s["q_ratio"] > 2.5:
        reasons.append("量比超过2.5")
    return reasons


def v8_exposure(s, env):
    """V8 历史对照单笔风险预算。"""
    if (
        env["leaders"] < 10
        or not np.isfinite([env["feedback"], env["breadth"], env["leader_day"]]).all()
    ):
        return {"regime": "数据不足", "risk_budget": 0.0, "weight": 0.0}
    weak = env["feedback"] <= -1.5 or env["breadth"] < 0.4 or env["leader_day"] <= -2
    risk = 0.0075 if weak else 0.015
    loss = 0.085 if s["is_20cm"] else 0.065
    return {
        "regime": "降仓" if weak else "常规",
        "risk_budget": risk,
        "weight": risk / (loss + 0.003),
        "loss_trigger": loss,
    }


def rejection_reasons(s):
    """V10 默认精选门槛：200亿/10亿容量、主升确认、近前高、主营行业不拖累（防伪概念蹭涨）及双创高分约束。"""
    reasons = []
    if s["float_mv_yi"] < 200 or s["amt5_yi"] < 10:
        reasons.append("流通市值不足200亿或5日均额不足10亿")
    if s["days_u1"] < 2:
        reasons.append("仅首日进入强势区")
    if s["dist120"] < -3:
        reasons.append("距120日收盘高点超过3%")
    if s.get("ind_rel10", 0.0) < 0.0:
        reasons.append("所属主营行业弱于大盘")
    if s["is_20cm"] and s.get("score", 85.0) < 83.0:
        reasons.append("双创标的趋势评分不足83")
    return reasons


def exposure(s, env):
    """V10 三态环境仓位门控：水下冰点暂停追高，顺风主升 30%，震荡分歧 18%。"""
    if (
        env["leaders"] < 10
        or not np.isfinite([env["feedback"], env["breadth"], env["leader_day"]]).all()
    ):
        return {"regime": "数据不足", "risk_budget": 0.0, "weight": 0.0}
    sh_ok = bool(s.get("sh_above_ma20", True))
    loss = 0.085 if s["is_20cm"] else 0.068
    if (not sh_ok) and env["breadth"] < 0.32:
        return {
            "regime": "冰点禁追",
            "risk_budget": 0.0,
            "weight": 0.0,
            "loss_trigger": loss,
        }
    bull = sh_ok and env["breadth"] >= 0.45
    weight = 0.30 if bull else 0.18
    return {
        "regime": "顺风进攻" if bull else "震荡防守",
        "risk_budget": round(weight * loss, 4),
        "weight": weight,
        "loss_trigger": loss,
    }


def screen(s, env, policy="v10"):
    if policy == "v8":
        s.update(v8_exposure(s, env))
        reasons = v8_rejection_reasons(s)
    else:
        s.update(exposure(s, env))
        reasons = rejection_reasons(s)
    if s["weight"] <= 0:
        reasons.append(
            "市场水下冰点暂停追高"
            if s.get("regime") == "冰点禁追"
            else "前排行情不足"
        )
    s["reasons"] = reasons
    return "S1_observe" if reasons else "S1_actionable"


def apply_policy(buckets, env, policy="v10"):
    candidates = buckets["S1_actionable"]
    buckets["S1_actionable"] = []
    for s in candidates:
        buckets[screen(s, env[s["date"]], policy=policy)].append(s)
    return candidates
