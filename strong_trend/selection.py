"""扫描和回测共享同一日期、板块、日线及分时筛选。"""

import json
from bisect import bisect_right
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor

import numpy as np
import pandas as pd

from engine import (
    intraday_quality,
    is_entry_qualified,
    is_valid_theme_board,
    prepare_states,
)
from feeds import (
    CACHE,
    collect_boards,
    minute_window,
    parallel,
    prepare,
    snapshot,
    stock_frame,
)


def valid_name(name):
    return "ST" not in name.upper() and "退" not in name


class Universe:
    def __init__(self, path, sh, dates, strict=False, min_mv=100):
        self.path, self.sh, self.dates, self.min_mv = path, sh, dates, min_mv
        files = sorted(
            f for f in CACHE.glob("*/universe.json") if f.parent.name <= path.name
        )
        versions = [f.parent.name for f in files]
        self.version = {}
        self.proxy_days = 0
        self.carried_days = 0
        for day in dates:
            i = bisect_right(versions, day) - 1
            if strict and (i < 0 or versions[i] != day):
                raise ValueError(f"{day} 没有当日股票及板块快照")
            if i < 0:
                self.proxy_days += 1
                i = 0
            elif versions[i] != day:
                self.carried_days += 1
            self.version[day] = versions[i]
        self.books = {
            v: json.loads((CACHE / v / "universe.json").read_text())
            for v in set(self.version.values())
        }
        self.codes = sorted(set().union(*self.books.values()))
        self.calendar = sh.datetime.dt.strftime("%Y-%m-%d").tolist()
        self.sh_r10 = (
            (sh.set_index(sh.datetime.dt.strftime("%Y-%m-%d"))["close"].pct_change(10) * 100.0)
            .dropna()
            .to_dict()
            if "close" in sh
            else {}
        )
        self.board_data = {}
        self.missing_boards = []
        # 每个板块按统一交易日历计算，不能拼接不同板块的收盘价。
        boards = {
            k for book in self.books.values() for _, _, bb in book.values() for k in bb
        }
        for k in boards:
            f = path / "boards" / (k + ".pkl")
            if not f.exists():
                self.missing_boards.append(k)
                continue
            x = pd.read_pickle(f).reindex(sh.datetime)
            values = pd.DataFrame(
                {
                    "r10": x.pct_change(10, fill_method=None) * 100,
                    "r1": x.pct_change(fill_method=None) * 100,
                    "above": x >= x.rolling(20).mean() * 0.995,
                }
            )
            values = values[x.rolling(20).count() == 20].dropna()
            self.board_data[k] = dict(
                zip(
                    values.index.strftime("%Y-%m-%d"),
                    values.itertuples(index=False, name=None),
                )
            )

    def info(self, code, day):
        ver = self.version.get(day)
        return self.books[ver].get(code) if ver else None

    def board(self, code, day):
        info = self.info(code, day)
        if not info:
            return None
        best = None
        for k, (name, t) in sorted(info[2].items()):
            data = self.board_data.get(k, {}).get(day)
            if (
                data
                and is_valid_theme_board(name, t)
                and (not best or data[0] > best[1])
            ):
                best = (name, *data)
        return best

    def industries(self, code, day):
        """返回个股当日通达信主营细分行业(type=12)列表及最强主营行业 10 日相对超额涨幅。"""
        info = self.info(code, day)
        if not info:
            return [], -99.0
        names = []
        best_rel = -99.0
        sh10 = self.sh_r10.get(day)
        for k, (name, t) in sorted(info[2].items()):
            if t != 12:
                continue
            names.append(name)
            data = self.board_data.get(k, {}).get(day)
            if data and sh10 is not None:
                best_rel = max(best_rel, float(data[0] - sh10))
        return names, round(best_rel, 2)

    def enrich_industry(self, st):
        names, rel10 = self.industries(st["code"], st["date"])
        st["industries"] = names
        st["ind_rel10"] = rel10
        return st

    def states(self, code, df):
        return prepare_states(
            df, lambda day: self.board(code, day), self.sh, code, self.min_mv
        )


def context(bars, min_mv, strict=False):
    path, sh, stocks = snapshot()
    if not 1 <= bars <= len(sh) - 250:
        raise ValueError("请至少保留 250 根指数预热日线")
    if not (path / "universe.json").exists():
        collect_boards(path, stocks)
    dates = sh.datetime.dt.strftime("%Y-%m-%d").tolist()[-bars:]
    u = Universe(path, sh, dates, strict, min_mv)
    u.missing = prepare(
        path,
        {
            code: next(b[code][:2] for b in u.books.values() if code in b)
            for code in u.codes
        },
    )
    u.codes = sorted(set(u.codes) - set(u.missing))
    if strict and (u.missing_boards or u.missing):
        raise ValueError("严格模式缺少板块或个股日线")
    return u


def bucket(st, prev, quality):
    if not quality:
        return "missing_15m"
    pattern = quality["intraday_pattern"]
    if not st["gate_all"]:
        if (
            all(st[k] for k in ("g_mv", "g_amt", "g_ma", "g_mcst", "g_lucas"))
            and prev.get("g_u1")
            and not st["g_u1"]
            and not prev["stag"]
            and st["ret"] <= (-3.5 if st["is_20cm"] else -2.5)
            and st["close"] >= st["ma10"] * 0.995
            and st["score"] >= 70
            and not st["exh"]
            and pattern != "连跌破位分时!"
        ):
            return "S2_watch"
        return "excluded"
    if (
        st["exh"]
        or st["stag"]
        or st["t_ma5"] >= 3
        or st["is_old_monster_box"]
        or quality["late_sneak_days"] >= 2
        or pattern == "连跌破位分时!"
    ):
        return "S3_warning"
    if (
        st["ret"] <= (-3.5 if st["is_20cm"] else -2.5)
        and prev
        and prev["close"] > prev["ma5"]
        and not prev["stag"]
        and st["close"] >= st["ma10"] * 0.995
    ):
        return "S2_watch"
    if is_entry_qualified(st) and pattern != "冲高回落杀尾":
        return "S1_actionable"
    return "S1_hold_only" if st["score"] >= 74 else "excluded"


def rank_key(s):
    return -s["sniper_rank"], -s["safety_idx"], s["code"]


def init_worker(path, sh, dates, strict, min_mv):
    global universe
    universe = Universe(path, sh, dates, strict, min_mv)


def candidate_days(code):
    u = universe
    df = stock_frame(u.path, code)
    if "raw_close" not in df:
        return []
    active = df.datetime >= u.dates[0]
    cap = df.raw_close * df.float_shares.abs().replace(0, np.nan).ffill() / 10000
    possible = active & (cap >= u.min_mv) & (df.amount.rolling(5).mean() >= 5e8)
    if not possible.any():
        return []
    ready, state = u.states(code, df)
    if len(u.dates) == 1:
        possible &= df.close >= df.close.rolling(20).mean()
    else:
        possible &= ready
    result = []
    for i in np.flatnonzero(possible):
        i = int(i)
        day = df.datetime.iloc[i].strftime("%Y-%m-%d")
        info = u.info(code, day)
        if not info or not valid_name(info[1]) or i < 75 or df.vol.iloc[i] <= 0:
            continue
        if len(u.dates) > 1:
            b = u.board(code, day)
            if not b:
                continue
        st = state(i)
        if len(u.dates) > 1 and not is_entry_qualified(st):
            continue
        prev = state(i - 1) if len(u.dates) == 1 else {}
        if not st["gate_all"] and not prev.get("g_u1"):
            continue
        st.update(code=code, name=info[1], market=info[0])
        u.enrich_industry(st)
        result.append(
            (
                st,
                prev,
                len(df) - 1 - i,
                df.datetime.iloc[i - 4 : i + 1].dt.strftime("%Y-%m-%d").tolist(),
            )
        )
    return result


def qualify(client, item):
    path, (s, prev, offset, expected) = item
    m = minute_window(client, (path, s["market"], s["code"], s["date"], offset, 5))
    q = (
        intraday_quality(m)
        if m is not None and m.date.unique().tolist() == expected
        else None
    )
    s["intraday_15m"] = q["intraday_pattern"] if q else "缺失"
    return bucket(s, prev, q), s


def select(u, workers=5):
    args = (u.path, u.sh, u.dates, False, u.min_mv)
    records = []
    with ProcessPoolExecutor(
        max_workers=workers, initializer=init_worker, initargs=args
    ) as pool:
        for result in pool.map(candidate_days, u.codes, chunksize=20):
            records.extend(result)
    print("分时复核", len(records), flush=True)
    buckets = defaultdict(list)
    for group, s in parallel([(u.path, r) for r in records], qualify):
        buckets[group].append(s)
    for group in buckets:
        buckets[group].sort(key=rank_key)
    print("分组", {k: len(v) for k, v in buckets.items()}, flush=True)
    return buckets
