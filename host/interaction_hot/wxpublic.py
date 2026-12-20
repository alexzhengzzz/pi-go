"""Public WeChat article discovery via the documented AIHOT v1 client feed.

An original URL and publication time identify a lead, not a verified new feature.
The optional original-page check never proceeds through login or challenge pages.
"""

from datetime import datetime, timezone, timedelta
import re
from urllib.parse import urlsplit, urlencode, urljoin
import requests
from bs4 import BeautifulSoup

NAME = "微信公众号 · AIHOT 公开索引"
SOURCES = {
    NAME: "https://aihot.news/api/v1/items?"
    + urlencode(dict(mode="all", by="published", limit=100, q="公众号", window="7d"))
}


def article(url):
    link = urlsplit(url)
    return (
        link.scheme == "https"
        and link.netloc == "mp.weixin.qq.com"
        and (link.path.startswith("/s/") or link.path == "/s")
    )


def fetch(name):
    records = {}
    cursor = None
    for _ in range(3):
        result = requests.get(
            SOURCES[name],
            params={"cursor": cursor} if cursor else {},
            headers={"User-Agent": "aihot-api/2.0.0", "Accept-Encoding": "gzip"},
            timeout=(5, 12),
        )
        result.raise_for_status()
        payload = result.json()
        for item in payload["items"]:
            link = item.get("links") or {}
            url = link.get("original") or ""
            title = item.get("originalTitle") or item.get("title")
            time = item.get("publishedAt")
            if not article(url) or not title or not time:
                continue
            dt = datetime.fromisoformat(time.replace("Z", "+00:00"))
            if not dt.tzinfo:
                continue
            records[url] = dict(
                source=item["source"]["name"] + " · via AIHOT",
                title=title,
                url=url,
                date=dt.isoformat(),
                text=(item.get("summary") or "")[:360],
                video="",
                index_url=link.get("aihot", ""),
                discovery="公众号公开索引，未验原文",
            )
        cursor = payload["page"].get("nextCursor")
        if not cursor:
            break
    return list(records.values())


def inspect_original(url):
    """Check public page on demand. A 200 or a poster alone isn't a playable demo."""
    if not article(url):
        raise ValueError("只接受微信文章原始地址")
    response = requests.get(url, timeout=(5, 10), allow_redirects=False)
    if response.is_redirect:
        return {"state": "redirect", "videos": []}
    response.raise_for_status()
    doc = BeautifulSoup(response.content, "html.parser")
    body = doc.select_one("#js_content")
    if body is None:
        return {"state": "unavailable", "videos": []}
    videos = []
    for tag in body.select(
        "video[src],video source[src],iframe[src],iframe[data-src],mpvideo[src]"
    ):
        link = urljoin(url, tag.get("src") or tag.get("data-src"))
        if not link.startswith("https://"):
            continue
        if tag.name != "iframe" or re.search(r"video|player|v\.qq\.com/", link, re.I):
            videos.append(link)
    return {"state": "readable", "videos": list(dict.fromkeys(videos))}


if __name__ == "__main__":
    rows = fetch(NAME)
    print(len(rows), "dated articles", len({r["source"] for r in rows}), "names")
    cn = timezone(timedelta(hours=8))
    end = datetime.now(cn).replace(hour=8, minute=0, second=0, microsecond=0)
    if end > datetime.now(cn):
        end -= timedelta(days=1)
    for row in rows:
        if end - timedelta(days=1) <= datetime.fromisoformat(row["date"]) < end:
            print(row["source"], row["title"], row["url"], inspect_original(row["url"]))
