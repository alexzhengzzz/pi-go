"""Independent expert feeds and on-device demos. Public metadata only."""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from email.utils import parsedate_to_datetime
from html import unescape
import re
import sys
from urllib.request import urlopen
import xml.etree.ElementTree as ET

CHANNELS = {
    "Shane Craig": "UCCKQStaJH5LuMGHHeM9Y-OA",
    "In Depth Tech Reviews": "UCBKhdILeDie8iLkap216g7g",
    "JuanBagnell": "UCvhnYODy6WQ0mw_zi3V1h0g",
    "Matthew Cassinelli": "UCdtDUhV2qYOp6D7XuviDOKg",
    "Proper Honest Tech": "UCi7eZm4CkFiLEZ4tF4Er4lA",
    "Brandon Butch": "UCpZy-Hfqcxf-R7nQzlv9Bvw",
    "ThisIsE": "UCKJgBJcJkc0Q4kZeGIyNTYA",
}
SOURCES = {
    "LukeW": "https://www.lukew.com/rss.xml",
    "Android Faithful": "https://www.androidfaithful.com/rss/",
    "iPadBlog.de": "https://www.ipadblog.de/feed/",
    "The Verge Android": "https://www.theverge.com/rss/android/index.xml",
    **{
        name: "https://www.youtube.com/feeds/videos.xml?channel_id=" + key
        for name, key in CHANNELS.items()
    },
}


def clean(s):
    return " ".join(unescape(re.sub(r"<[^>]*>", " ", s or "")).split())


def read_feed(name):
    with urlopen(SOURCES[name], timeout=10) as response:
        root = ET.fromstring(response.read(4_000_000))
    if name in CHANNELS and root.findtext("{*}entry/{*}channelId") != CHANNELS[name]:
        raise ValueError("channel mismatch")
    rows = []
    for entry in root.findall("{*}entry") + root.findall("./channel/item"):
        link = entry.find("{*}link")
        title = clean(entry.findtext("{*}title"))
        if link is None or not title:
            continue
        url = link.get("href") or link.text or ""
        if not url.startswith(("https://", "http://")):
            continue
        published = entry.findtext("{*}published")
        try:
            stamp = (
                datetime.fromisoformat(published.replace("Z", "+00:00"))
                if published
                else parsedate_to_datetime(entry.findtext("pubDate") or "")
            )
        except (TypeError, ValueError):
            continue
        if stamp.utcoffset() is None:
            continue
        body = (
            entry.findtext(".//{*}description")
            or entry.findtext("{*}summary")
            or entry.findtext("{*}content")
        )
        rows.append(
            dict(
                source=name,
                title=title,
                url=url,
                date=stamp.isoformat(),
                text=clean(body)[:900],
                video=url if name in CHANNELS else "",
            )
        )
    if not rows:
        raise ValueError("no dated entries")
    return rows


def fetch(name):
    try:
        return read_feed(name)
    except (OSError, ValueError, ET.ParseError) as error:
        print(f"{name}: {error}", file=sys.stderr)
        return []


def collect():
    with ThreadPoolExecutor(max_workers=6) as pool:
        return [row for rows in pool.map(fetch, SOURCES) for row in rows]


if __name__ == "__main__":
    rows = collect()
    for name, url in SOURCES.items():
        subset = [r for r in rows if r["source"] == name]
        print(
            f"| [{name}]({url}) | {len(subset)} | {max((r['date'] for r in subset), default='—')} |"
        )
