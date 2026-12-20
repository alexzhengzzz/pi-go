"""Public AIHOT X leads plus public FixTweet media metadata. No account/session."""

import hashlib
import json
import os
import re
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlencode, urlsplit

import requests

CACHE = Path.home() / ".local/share/interaction-hot/x-cache"
USER_AGENT = "aihot-api/2.0.0 InteractionHot/1.0"
SOURCES = {
    "X · AIHOT · " + k: "https://aihot.news/api/v1/items?"
    + urlencode(dict(mode="all", by="published", window="7d", limit=100, q=k))
    for k in ("手机", "iPhone", "Android", "小组件", "交互", "实时语音")
}
SOURCES["X · AIHOT · 产品近况"] = "https://aihot.news/api/v1/items?" + urlencode(
    dict(mode="all", by="published", window="24h", limit=100, category="ai-products")
)
POST = re.compile(
    r"https://(?:www\.)?(?:x|twitter)\.com/(\w{1,15})/status/(\d+)(?:[/?#].*)?$"
)


def read(url, ttl=120):
    CACHE.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = CACHE / hashlib.sha256(url.encode()).hexdigest()
    now = time.time()
    data = json.loads(path.read_text()) if path.exists() else {}
    if data.get("until", 0) > now:
        if "json" not in data:
            raise ValueError("rate-limited")
        return data["json"]
    headers = {"User-Agent": USER_AGENT}
    if data.get("etag"):
        headers["If-None-Match"] = data["etag"]
    r = requests.get(url, headers=headers, timeout=(4, 8), allow_redirects=False)
    if r.status_code == 200:
        data = {"json": r.json(), "etag": r.headers.get("ETag")}
    elif r.status_code in (429, 503):
        wait = r.headers.get("Retry-After", "")
        ttl = max(ttl, int(wait) if wait.isdigit() else 3600)
        data = {}
    elif r.status_code != 304:
        raise ValueError(f"HTTP {r.status_code}")
    data["until"] = now + ttl
    tmp = path.with_suffix(f".{os.getpid()}.{time.time_ns()}.tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False))
    tmp.replace(path)
    if "json" not in data:
        raise ValueError("rate-limited")
    return data["json"]


def video_for(url):
    """Only return same-post native MP4, never a quoted tweet or external player."""
    match = POST.fullmatch(url)
    if not match:
        return ""
    handle, tid = match.groups()
    payload = read(f"https://api.fxtwitter.com/{handle}/status/{tid}", 21600)
    tweet = payload.get("tweet") or {}
    if str(tweet.get("id")) != tid or tweet.get("possibly_sensitive"):
        return ""
    for m in (tweet.get("media") or {}).get("all", []):
        u = next(
            (
                v.get("url")
                for v in m.get("formats", [])
                if re.search(r"/(?:1280x720|720x1280)/", v.get("url", ""))
            ),
            m.get("url") or "",
        )
        parts = urlsplit(u)
        if (
            m.get("type") == "video"
            and parts.scheme == "https"
            and parts.netloc == "video.twimg.com"
            and parts.path.endswith(".mp4")
        ):
            return u
    return ""


def fetch(name):
    result = []
    for row in read(SOURCES[name])["items"]:
        url = (row.get("links") or {}).get("original") or ""
        stamp = row.get("publishedAt")
        if not POST.fullmatch(url) or not stamp:
            continue
        t = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
        if t.tzinfo is None:
            continue
        handle, tid = POST.fullmatch(url).groups()
        result.append(
            dict(
                source="X @" + handle + " · AIHOT",
                title=row["title"],
                date=t.isoformat(),
                url=f"https://x.com/{handle}/status/{tid}",
                text=(row.get("summary") or "")[:540],
                video="",
                via=row["links"]["aihot"],
            )
        )
    now = datetime.now(timezone.utc)
    for i, a in enumerate(result):
        # Bounded enrichment. Editors may call video_for manually on other shortlisted posts.
        if i >= 5 or (i > 0 and (now - datetime.fromisoformat(a["date"])).days >= 2):
            break
        try:
            a["video"] = video_for(a["url"])
        except (ValueError, requests.RequestException, OSError):
            pass
    return result


if __name__ == "__main__":
    from concurrent.futures import ThreadPoolExecutor

    with ThreadPoolExecutor(3) as pool:
        for name, rows in zip(SOURCES, pool.map(fetch, SOURCES)):
            print(name, len(rows))
            for r in rows:
                if r["video"]:
                    print(r["date"], r["title"][:50], r["url"], r["video"])
