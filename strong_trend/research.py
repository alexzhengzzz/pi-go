"""V10 青浦强趋势跨周期对照研究：检验近期早盘、近期日线及 2022-2024 早期逆向样本。"""

import argparse
import hashlib
import itertools

import numpy as np
import pandas as pd
from easy_tdx import UnifiedTdxClient

from adaptation import cohorts, passes, research_screen
from backtest import Replay
from feeds import CACHE, ROOT
from history import extend
from q_signals import prepare_research, universe
from regime import (
    environment,
    exposure,
    rejection_reasons,
    screen,
    v8_exposure,
    v8_rejection_reasons,
)
from scanner import metadata, save
from selection import context


def validate(result, dates):
    nav = np.array([1, *result["equity"].values()])
    after = dict(itertools.pairwise(dates))
    if abs(100 * (nav / np.maximum.accumulate(nav) - 1).min() - result["mdd"]) > 0.0055:
        raise ValueError("回撤复核失败")
    if (
        not result["open_positions"]
        and abs(1 + sum(t["capital_pnl"] for t in result["trades"]) - nav[-1]) > 1e-6
    ):
        raise ValueError("净现金流不平")
    for t in result["trades"]:
        if t["entry"] != after[t["signal"]] or t["exit"] <= t["entry"]:
            raise ValueError("成交时序错误")
        if t["partial_date"] and not t["entry"] < t["partial_date"] < t["exit"]:
            raise ValueError("分批离场时序错误")


def summarize(result):
    return {
        k: v
        for k, v in result.items()
        if k not in ("equity", "daily_exposure", "trades")
    }


def evaluate(u, signals, cloud, client):
    replay = Replay(u, client, [])
    env = environment(u)
    raw = [u.enrich_industry(s.copy()) for s in signals]
    v8_pool = [s.copy() for s in raw if not v8_rejection_reasons(s)]
    v9_pool = [s.copy() for s in raw if research_screen(s.copy()) == "S1_actionable"]
    v10_pool = [
        s
        for s in (s.copy() for s in raw)
        if screen(s, env[s["date"]], policy="v10") == "S1_actionable"
    ]

    report = {
        "meta": metadata(u),
        "cloud": cloud,
        "raw": len(raw),
        "selected_v10": len(v10_pool),
        "selected_v9": len(v9_pool),
        "selected_v8": len(v8_pool),
        "signals": v10_pool,
        "cases": {},
    }

    def run(label, pool, days=None, weight=0.25, full=False, legacy=True, **opts):
        replay.by_day.clear()
        for s in pool:
            replay.by_day[s["date"]].append(
                {
                    **s,
                    "weight": weight if weight is not None else s["weight"],
                    "regime": s["regime"] if weight is None else label,
                }
            )
        dates = days or u.dates
        result = replay.run(dates, cloud=cloud, legacy=legacy, **opts)
        validate(result, dates)
        report["cases"][label] = result if full else summarize(result)
        print(
            label,
            *(result[k] for k in ("ret", "mdd", "wr", "n", "mean_exposure_pct")),
            flush=True,
        )
        return result

    main = run("v10", v10_pool, weight=None, full=True, legacy=False)
    run("v10_last_121", v10_pool, u.dates[-121:], weight=None, legacy=False)
    run("v10_selection_only", v10_pool, weight=None, legacy=True)
    run("v8_fixed", v8_pool, legacy=True)
    run("v8_fixed_half_exit", v8_pool, harvest=True, legacy=True)
    run("v9_full_exit", v9_pool, legacy=True)
    run("v9", v9_pool, harvest=True, legacy=True)
    run("v9_last_121", v9_pool, u.dates[-121:], harvest=True, legacy=True)

    report["checks"] = {
        "win_rate": main["n"] > 0 and main["wins"] / main["n"] >= 0.6,
        "drawdown": main["mdd"] >= -10,
        "exposure": main["mean_exposure_pct"] >= 20,
        "trades": main["n"] >= 51,
    }
    report["all_targets_met"] = all(report["checks"].values())

    if cloud:
        run(
            "v8",
            [
                s
                for s in (dict(x, **v8_exposure(x, env[x["date"]])) for x in v8_pool)
                if s["weight"] > 0
            ],
            weight=None,
            legacy=True,
        )
        run("after_confirmation_add", v9_pool, scale=True, legacy=True)
        run("weak_open_exit", v9_pool, harvest=True, failure=True, legacy=True)
        for key in ("trend", "core", "liquid", "high", "confirmation"):
            run(
                "relative_" + key,
                [s for s in cohorts(raw, u.dates) if passes(s, key)],
                weight=1 / 3,
                legacy=True,
            )
    return report


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--snapshot", help="复用指定日期已下载的完整行情缓存 YYYY-MM-DD"
    )
    parser.add_argument(
        "--rebuild", action="store_true", help="强制从日线与分时缓存重新构建基础候选"
    )
    args = parser.parse_args()
    if args.snapshot:
        root = CACHE / pd.Timestamp(args.snapshot).strftime("%Y-%m-%d")
    else:
        root = context(485, 100).path
        extend(root)
    if (
        args.rebuild
        or not (root / "q-data.pkl").exists()
        or not (root / "prior/q-data.pkl").exists()
    ):
        prepare_research(root)
    run_cached(root)


def run_cached(root):
    result = {
        "hashes": {
            f.name: hashlib.sha256(f.read_bytes()).hexdigest()
            for f in sorted(ROOT.glob("*.py"))
        }
    }
    with UnifiedTdxClient() as c:
        for early in [False, True]:
            u = universe(root, early)
            data = pd.read_pickle(
                root / ("prior/q-data.pkl" if early else "q-data.pkl")
            )
            if not early:
                result["recent_cloud"] = evaluate(u, data["cloud"], True, c)
                result["recent_cloud"]["missing_15m"] = data["missing_15m"]
            result["early_open" if early else "recent_open"] = evaluate(
                u, data["daily"], False, c
            )
    save(f"research_v10_{root.name}.json", result)


if __name__ == "__main__":
    main()
