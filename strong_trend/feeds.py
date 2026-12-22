"""按行情日期分隔本地缓存。仅复用本程序在本机写入的行情。"""

import json
import os
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

import pandas as pd
from easy_tdx import Adjust, Category, Market, Period, SortType, UnifiedTdxClient

ROOT = Path(__file__).resolve().parent
CACHE = Path(os.environ.get("PIGO_TREND_CACHE", ROOT / ".cache"))
OUTPUT = ROOT / "output"
HISTORY = 800
LOCAL = threading.local()


def quotes(client):
    result = {}
    for start in range(0, 24000, 80):
        page = client.get_stock_quotes_list(
            Category.A, start=start, count=80, sort_type=SortType.TOTAL_AMOUNT
        )
        if page.empty:
            break
        before = len(result)
        for row in page.itertuples():
            if (row.market == Market.SH and row.code.startswith(("60", "68"))) or (
                row.market == Market.SZ and row.code.startswith(("00", "30"))
            ):
                result[row.code] = [int(row.market), row.name]
        if len(page) < 80:
            break
        if before == len(result) and page.market.isin([0, 1]).any():
            raise RuntimeError("行情分页未推进")
    else:
        raise RuntimeError("行情分页未结束")
    if len(result) < 4000:
        raise RuntimeError(f"行情列表不完整 {len(result)}")
    return result


def parallel(items, fn, workers=6):
    clients = []

    def fetch(item):
        for attempt in range(3):
            try:
                if not hasattr(LOCAL, "client"):
                    LOCAL.client = UnifiedTdxClient()
                    clients.append(LOCAL.client)
                return fn(LOCAL.client, item)
            except Exception as exc:
                if attempt == 2:
                    raise RuntimeError(f"行情请求失败 {item}") from exc
                LOCAL.client.close()
                del LOCAL.client
                time.sleep(0.3 * (attempt + 1))

    try:
        with ThreadPoolExecutor(max_workers=workers) as pool:
            return list(pool.map(fetch, items))
    finally:
        for client in clients:
            client.close()


def daily(client, market, code, adjust=Adjust.NONE):
    df = client.get_stock_kline(
        market, code, Period.DAILY, count=HISTORY, adjust=adjust
    )
    if df.empty and adjust == Adjust.QFQ:
        return df
    if (
        df.empty
        or not df.datetime.is_monotonic_increasing
        or df.datetime.duplicated().any()
    ):
        raise ValueError(f"{code} 日线缺失或日期异常")
    return df


def snapshot(expected_day=None):
    with UnifiedTdxClient() as client:
        sh = daily(client, Market.SH, "999999")
        end = sh.datetime.iloc[-1].strftime("%Y-%m-%d")
        if expected_day and end != expected_day:
            return None, sh, {}
        now = datetime.now(ZoneInfo("Asia/Shanghai"))
        if now.strftime("%Y-%m-%d") == end and now.strftime("%H:%M") < "15:30":
            raise RuntimeError("当日行情未收齐，请在收盘 15:30 后生成快照")
        path = CACHE / end
        path.mkdir(parents=True, exist_ok=True)
        sh.to_pickle(path / "index.pkl")
        listing = path / "stocks.json"
        if not listing.exists():
            listing.write_text(json.dumps(quotes(client), ensure_ascii=False))
        stocks = json.loads(listing.read_text())
    return path, sh, stocks


def load_stock(client, item):
    path, code, market = item
    target = path / f"{code}.pkl"
    if target.exists():
        return
    df = daily(client, market, code, Adjust.QFQ)
    if df.empty:
        return code
    if (df.amount.rolling(5).mean() >= 5e8).any() and len(df) >= 75:
        raw = daily(client, market, code).set_index("datetime")
        df["raw_close"] = df.datetime.map(raw.close)
        if df.raw_close.isna().any():
            raise ValueError("未复权和复权日期不符")
    tmp = target.with_suffix(".tmp")
    pd.to_pickle(df, tmp)
    tmp.replace(target)


def prepare(path, stocks):
    todo = [
        (path, k, v[0]) for k, v in stocks.items() if not (path / f"{k}.pkl").exists()
    ]
    print(path.name, "沪深", len(stocks), "待下载", len(todo), flush=True)
    missing = []
    for i in range(0, len(todo), 500):
        missing.extend(k for k in parallel(todo[i : i + 500], load_stock) if k)
        print("日线完成", min(i + 500, len(todo)), flush=True)

    return missing


def membership(client, item):
    path, code, market = item
    target = path / "members" / (code + ".json")
    if not target.exists():
        rows = client.get_belong_board(market, code)
        boards = {
            r.board_code: [r.board_name, int(r.board_type)]
            for r in rows.itertuples()
            if r.board_type in (2, 4, 12)
        }
        tmp = target.with_suffix(".tmp")
        tmp.write_text(json.dumps(boards, ensure_ascii=False))
        tmp.replace(target)
    return json.loads(target.read_text())


def load_board(client, item):
    path, code = item
    target = path / "boards" / (code + ".pkl")
    if not target.exists():
        data = daily(client, Market.SH, code)
        tmp = target.with_suffix(".tmp")
        data.set_index("datetime").close.to_pickle(tmp)
        tmp.replace(target)


def collect_boards(path, stocks):
    (path / "members").mkdir(exist_ok=True)
    (path / "boards").mkdir(exist_ok=True)
    rows = parallel([(path, k, v[0]) for k, v in stocks.items()], membership)
    boards = {k: v for row in rows for k, v in row.items()}
    print("板块", len(boards), flush=True)
    parallel([(path, k) for k in boards], load_board)
    universe = {k: [*stocks[k], row] for k, row in zip(stocks, rows)}
    (path / "universe.json").write_text(json.dumps(universe, ensure_ascii=False))
    return universe


if __name__ == "__main__":
    path, sh, stocks = snapshot()
    collect_boards(path, stocks)
    prepare(path, stocks)


def stock_frame(path, code):
    return pd.read_pickle(path / f"{code}.pkl")


TIMES = [
    t.strftime("%H:%M")
    for h in ("09:45", "13:15")
    for t in pd.date_range("2000-01-01 " + h, periods=8, freq="15min")
]


def _complete_bars(frame, times):
    return (not frame.empty and frame.datetime.tolist() == times
            and not frame[["open", "high", "low", "close", "vol"]].isna().any().any())


def _recover_five_days(client, market, code, times):
    """完整的前复权 5 分钟线才能合成 15 分钟线，不填补缺口。"""
    raw = client.get_stock_kline(
        market, code, Period.MIN_5, count=3 * len(times), adjust=Adjust.QFQ
    )
    expected = [t - timedelta(minutes=delta) for t in times for delta in (10, 5, 0)]
    if not _complete_bars(raw, expected):
        return None
    return raw.groupby(pd.RangeIndex(len(raw)) // 3).agg(
        dict(datetime="last", open="first", high="max", low="min", close="last", vol="sum")
    )


def minute_window(client, item, expected=None):
    """按个股实际交易日定位。服务端返回右端点，逐根验证，绝不回退到日线。"""
    path, market, code, end, offset, days = item
    folder = path / "minutes"
    folder.mkdir(exist_ok=True)
    target = folder / f"{code}-{end}-{days}.pkl"
    if target.exists():
        cached = pd.read_pickle(target)
        if expected is None or cached.date.unique().tolist() == expected:
            return cached
    df = client.get_stock_kline(
        market,
        code,
        Period.MIN_15,
        start=offset * 16,
        count=days * 16,
        adjust=Adjust.QFQ,
    )
    if expected is not None and offset == 0 and days == 5:
        times = [pd.Timestamp(f"{day} {hm}") for day in expected for hm in TIMES]
        if not _complete_bars(df, times):
            actual = df.datetime.tolist() if not df.empty else []
            mismatch = next(((a, b) for a, b in zip(times, actual) if a != b), None)
            df = _recover_five_days(client, market, code, times)
            if os.environ.get("PIGO_TREND_CACHE"):
                print(f"trend-data {code} {end} 15m={len(actual)} mismatch={mismatch} recovered={df is not None}")
    if df is None or df.empty:
        return None
    df["date"] = df.datetime.dt.strftime("%Y-%m-%d")
    df["hm"] = df.datetime.dt.strftime("%H:%M")
    if (
        df.hm.tolist() != TIMES * days
        or df.date.iloc[-1] != end
        or not df.datetime.is_monotonic_increasing
        or (expected is not None and df.date.unique().tolist() != expected)
    ):
        return None
    df.to_pickle(target)
    return df
