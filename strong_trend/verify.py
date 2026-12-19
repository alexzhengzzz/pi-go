"""离线核对信号、交易日期、策略版本和滚动回撤。"""

import argparse
import hashlib
import json
from pathlib import Path

import pandas as pd

from feeds import OUTPUT, ROOT


def verify(report):
    data = json.loads(report.read_text())
    meta = data["meta"]
    digest = hashlib.sha256(
        b"".join(
            (ROOT / name).read_bytes()
            for name in (
                "engine.py",
                "selection.py",
                "feeds.py",
                "backtest.py",
                "regime.py",
            )
        )
    ).hexdigest()
    if digest != meta["strategy_sha256"]:
        raise ValueError("当前规则版本与回测报告不符")
    signals = json.loads(
        report.with_name(report.name.replace("backtest_", "signals_")).read_text()
    )
    keys = {(s["date"], s["code"]) for s in signals}
    if len(keys) != meta["signals"] or len(keys) != len(signals):
        raise ValueError("信号数不符或重复")
    policy = meta.get("policy", "v8")
    scan = OUTPUT / f"scan_{policy}_{meta['end']}_{meta['min_float_mv_yi']:g}b.json"
    if scan.exists():
        pairs = [
            (s["code"], s["sniper_rank"])
            for s in json.loads(scan.read_text())["S1_actionable"]
        ]
        if pairs != [
            (s["code"], s["sniper_rank"]) for s in signals if s["date"] == meta["end"]
        ]:
            raise ValueError("扫描与回测最后一日排序不符")
    for group, result in data["portfolios"].items():
        curve = pd.Series(result["equity"])
        if not curve.index.is_monotonic_increasing or (curve <= 0).any():
            raise ValueError(group + " 净值异常")
        after = dict(zip(curve.index[:-1], curve.index[1:]))
        for trade in result["trades"]:
            day = trade["signal"]
            if (
                (day, trade["code"]) not in keys
                or trade["entry"] != after.get(day)
                or trade["exit"] not in curve.index
                or trade["exit"] <= trade["entry"]
            ):
                raise ValueError(str(trade))
        dd = curve / curve.cummax() - 1
        if (
            abs(dd.min() * 100 - result["mdd"]) > 0.006
            or abs((curve.iloc[-1] - 1) * 100 - result["ret"]) > 0.006
        ):
            raise ValueError(group + " 收益或回撤不符")
        rolling = curve.pct_change(120).dropna() * 100
        if len(rolling):
            print(
                group,
                "120日滚动收益 最低/中位/最高",
                rolling.quantile([0, 0.5, 1]).round(2).tolist(),
                "回撤峰谷",
                curve.loc[: dd.idxmin()].idxmax(),
                dd.idxmin(),
            )
    print(
        report.name,
        "核对完成",
        len(keys),
        "条信号",
        "含历史名单近似" if meta["historical_proxy"] else "",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("report", type=Path)
    verify(parser.parse_args().report)
