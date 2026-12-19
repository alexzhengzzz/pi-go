"""按行情快照重建基础候选。早期和近期按相同日线标准处理。"""

from concurrent.futures import ProcessPoolExecutor

import pandas as pd

import selection
from selection import Universe


def universe(root, earlier=False):
    path = root / "prior" / root.name if earlier else root
    sh = pd.read_pickle(path / "index.pkl")
    if earlier:
        sh = sh.iloc[:-485].reset_index(drop=True)
    dates = sh.datetime.dt.strftime("%Y-%m-%d").tolist()[-485:]
    if len(dates) != 485 or len(sh) < 735:
        raise ValueError("完整评估期和预热期不足")
    u = Universe(path, sh, dates)
    u.missing = [code for code in u.codes if not (path / (code + ".pkl")).exists()]
    u.codes = sorted(set(u.codes) - set(u.missing))
    u.data = path
    return u


def initialize(root, earlier):
    selection.universe = universe(root, earlier)


def records(code):
    return selection.candidate_days(code)


def daily_candidates(root, earlier):
    u = universe(root, earlier)
    with ProcessPoolExecutor(
        max_workers=5, initializer=initialize, initargs=(root, earlier)
    ) as pool:
        candidates = [
            s for items in pool.map(records, u.codes, chunksize=20) for s in items
        ]
    print("日线窗口", u.dates[0], u.dates[-1], "基础候选", len(candidates), flush=True)
    return candidates


def prepare_research(root):
    from feeds import parallel
    from selection import qualify

    for earlier in (False, True):
        candidates = daily_candidates(root, earlier)
        data = {"daily": [s.copy() for s, *_ in candidates]}
        if not earlier:
            results = parallel([(root, item) for item in candidates], qualify)
            data["cloud"] = [s for group, s in results if group == "S1_actionable"]
            data["missing_15m"] = sum(group == "missing_15m" for group, _ in results)
        pd.to_pickle(data, root / ("prior/q-data.pkl" if earlier else "q-data.pkl"))


if __name__ == "__main__":
    from feeds import CACHE

    prepare_research(max(f.parent for f in CACHE.glob("*/universe.json")))
