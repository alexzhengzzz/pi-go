"""收盘扫描与个股诊断。"""

import argparse
import json

import numpy as np
from easy_tdx import UnifiedTdxClient

from adaptation import research_screen
from feeds import OUTPUT, stock_frame
from regime import apply_policy, environment, screen
from selection import context, qualify, select, valid_name


def save(filename, data):
    OUTPUT.mkdir(exist_ok=True)
    target = OUTPUT / filename
    tmp = target.with_suffix(".tmp")
    tmp.write_text(
        json.dumps(
            data,
            ensure_ascii=False,
            indent=2,
            allow_nan=False,
            default=lambda x: x.item() if isinstance(x, np.generic) else str(x),
        )
    )
    tmp.replace(target)


def metadata(u):
    return {
        "start": u.dates[0],
        "end": u.dates[-1],
        "symbols": len(u.codes),
        "missing_daily": u.missing,
        "missing_boards": u.missing_boards,
        "proxy_days": u.proxy_days,
        "carried_days": u.carried_days,
        "versions": sorted(u.books),
        "min_float_mv_yi": u.min_mv,
    }


def display(s):
    return {
        **s,
        "symbol": ("SH" if s["market"] else "SZ") + s["code"],
        "ret_pct": round(s["ret"], 2),
        "touch_ma5": s["t_ma5"],
        "dist120_pct": s["dist120"],
        "label": s["ktype"],
    }


def diagnose(u, symbols, env, policy):
    with UnifiedTdxClient() as client:
        for token in symbols.split(","):
            code = token.strip().upper().removeprefix("SZ").removeprefix("SH")
            if code not in u.codes:
                print(token, "不在可用股票池")
                continue
            df = stock_frame(u.path, code)
            info = u.info(code, u.dates[-1])
            if (
                len(df) < 76
                or not valid_name(info[1])
                or "raw_close" not in df
                or df.datetime.iloc[-1].strftime("%Y-%m-%d") != u.dates[-1]
                or df.vol.iloc[-1] <= 0
            ):
                print(code, "无有效当日行情、历史不足、成交额不足或风险警示")
                continue
            _, state = u.states(code, df)
            s = state(len(df) - 1)
            s.update(code=code, name=info[1], market=info[0])
            u.enrich_industry(s)
            days = df.datetime.iloc[-5:].dt.strftime("%Y-%m-%d").tolist()
            g, s = qualify(client, (u.path, (s, state(len(df) - 2), 0, days)))
            if g == "S1_actionable":
                g = (
                    research_screen(s)
                    if policy == "v9"
                    else screen(s, env[s["date"]], policy=policy)
                )
            print(
                g,
                json.dumps(display(s), ensure_ascii=False, default=lambda x: x.item()),
            )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--symbols", default="")
    parser.add_argument("--min-mv", type=float, default=100)
    parser.add_argument("--policy", choices=("v10", "v8", "v9"), default="v10")
    args = parser.parse_args()
    u = context(1, args.min_mv)
    env = environment(u)
    if args.symbols:
        return diagnose(u, args.symbols, env, args.policy)
    b = select(u)
    if args.policy == "v9":
        raw = b["S1_actionable"]
        b["S1_actionable"] = []
        for s in raw:
            b[research_screen(s)].append(s)
    else:
        raw = apply_policy(b, env, policy=args.policy)
    print("基础候选", len(raw), "通过精选", len(b["S1_actionable"]))
    for s in b["S1_observe"]:
        print("观察", s["name"], s["reasons"])
    report = metadata(u)
    report["policy"] = args.policy
    report["market_gate"] = {
        **{k: v if np.isfinite(v) else None for k, v in env[u.dates[-1]].items()},
        "latest_date": u.dates[-1],
        "sh_chg10": round(u.sh.close.pct_change(10).iloc[-1] * 100, 2),
    }
    for group in (
        "S1_actionable",
        "S1_observe",
        "S1_hold_only",
        "S2_watch",
        "S3_warning",
        "missing_15m",
    ):
        report[group] = [display(s) for s in b[group]]
    for s in b["S1_actionable"]:
        print(
            s["code"],
            s["name"],
            s["ktype"],
            s["board"],
            round(s["rel_b10"], 2),
            s["score"],
            s["sniper_rank"],
        )
    save(f"scan_{args.policy}_{u.path.name}_{args.min_mv:g}b.json", report)
    if args.policy == "v10":
        save(f"latest_scan_{args.min_mv:g}b.json", report)


if __name__ == "__main__":
    main()
