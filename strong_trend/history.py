"""为前段验证补齐旧日线，名单快照与行情窗口隔离，不能伪造早期成分。"""

import json

import pandas as pd
from easy_tdx import Adjust, Period, UnifiedTdxClient

from feeds import CACHE, parallel, stock_frame


def older(client, item):
    root, code, market, board = item
    target = root / "prior" / root.name / ("boards" if board else ".") / (code + ".pkl")
    if target.exists():
        return
    if board:
        current = (
            pd.read_pickle(root / "boards" / (code + ".pkl"))
            .rename("close")
            .reset_index()
        )
    else:
        current = stock_frame(root, code)

    def get(adj, start, count):
        return client.get_stock_kline(
            market, code, Period.DAILY, start=start, count=count, adjust=adj
        )

    older_bars = get(Adjust.NONE if board else Adjust.QFQ, len(current), 500)
    if older_bars.empty:
        df = current
    else:
        df = pd.concat([older_bars, current], ignore_index=True)
        if not df.datetime.is_monotonic_increasing or df.datetime.duplicated().any():
            raise ValueError(f"{code} 早期数据日期重叠或无序")
    if board:
        df = df.set_index("datetime").close
    elif (
        len(df) >= 75
        and df.amount.rolling(5).mean().ge(5e8).any()
        and ("raw_close" not in df or df.raw_close.isna().any())
    ):
        raw = get(Adjust.NONE, 0, len(df))
        df["raw_close"] = df.datetime.map(raw.set_index("datetime").close)
        if df.raw_close.isna().any():
            raise ValueError(f"{code} 早期复权日期不一致")
    tmp = target.with_suffix(".tmp")
    df.to_pickle(tmp)
    tmp.replace(target)


def extend(root):
    with UnifiedTdxClient() as client:
        sh = client.get_stock_kline(
            1, "999999", Period.DAILY, count=1300, adjust=Adjust.NONE
        )
        if sh.datetime.iloc[-1].strftime("%Y-%m-%d") != root.name:
            raise ValueError("请在相同行情快照上补齐历史")
    for part in ("boards", "."):
        (root / "prior" / root.name / part).mkdir(parents=True, exist_ok=True)
    sh.to_pickle(root / "prior" / root.name / "index.pkl")
    book = json.loads((root / "universe.json").read_text())
    jobs = [(root, f.stem, 1, True) for f in (root / "boards").glob("*.pkl")]
    jobs.extend(
        (root, k, v[0], False) for k, v in book.items() if (root / f"{k}.pkl").exists()
    )
    for start in range(0, len(jobs), 500):
        parallel(jobs[start : start + 500], older)
        print("历史日线", min(len(jobs), start + 500), "/", len(jobs), flush=True)


if __name__ == "__main__":
    extend(max(f.parent for f in CACHE.glob("*/universe.json")))
