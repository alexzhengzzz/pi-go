"""固定候选重放，测试相同仓位、成本翻倍和剔除大赢家。"""

import argparse
import json
from pathlib import Path
from unittest.mock import patch

import pandas as pd
from easy_tdx import UnifiedTdxClient

import backtest
from feeds import CACHE
from scanner import save
from selection import Universe
from verify import verify


def stress(path):
    verify(path)
    report = json.loads(path.read_text())
    meta = report["meta"]
    slots = meta["slots"]
    legacy = meta.get("policy", "v10") == "v8"
    ref = report["portfolios"][f"{slots}_rank"]
    root = CACHE / meta["end"]
    dates = list(ref["equity"])
    u = Universe(
        root, pd.read_pickle(root / "index.pkl"), dates, min_mv=meta["min_float_mv_yi"]
    )
    rows = json.loads(
        path.with_name(path.name.replace("backtest_", "signals_")).read_text()
    )
    with UnifiedTdxClient() as client:
        replay = backtest.Replay(u, client, [])

        def run(exclude=(), weight=None):
            replay.by_day.clear()
            for row in rows:
                if row["code"] in exclude:
                    continue
                state = replay.state(row["code"], row["date"])
                sig = {**state, **row}
                if "industries" not in sig:
                    u.enrich_industry(sig)
                if weight is not None:
                    sig["weight"] = weight
                replay.by_day[row["date"]].append(sig)
            result = replay.run(
                dates, slots, "rank", meta["mode"] == "cloud", legacy=legacy
            )
            return {
                k: v
                for k, v in result.items()
                if k not in ("trades", "equity", "daily_exposure")
            }

        base = run()
        if any(base[k] != ref[k] for k in ["ret", "n", "wr", "mdd"]):
            raise ValueError("重放结果不一致，请检查缓存版本")
        ranked = sorted(
            ref["trades"],
            key=lambda t: t["initial_weight"] * t["net_pct"],
            reverse=True,
        )
        names = list(dict.fromkeys(t["code"] for t in ranked if t["net_pct"] > 0))[:3]
        out = {
            "base": base,
            "excluded": names,
            "drop_one": run(names[:1]),
            "drop_three": run(names),
            "fixed_20pct": run(weight=0.2),
        }
        extra = 0.0015 if meta["mode"] == "cloud" else 0.0
        with patch.multiple(
            backtest,
            BUY_COST=2 * backtest.BUY_COST + extra,
            SELL_COST=2 * backtest.SELL_COST + (0.001 if extra else 0),
            STOP_SLIP_COST=2 * backtest.STOP_SLIP_COST,
        ):
            out["double_cost"] = run()
        save(path.name.replace("backtest_", "stress_"), out)
        print(out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("report", type=Path)
    stress(parser.parse_args().report)
