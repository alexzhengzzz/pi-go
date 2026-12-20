"""Public launch discovery. Posting time never establishes feature novelty."""

import concurrent.futures
import datetime as dt
import email.utils
import html
import json
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET

SOURCES = {
    "OmaLauncher": "https://api.github.com/repos/SimonSchubert/omalauncher/releases",
    "Vesper": "https://itunes.apple.com/lookup?id=6841392694",
    "Product Hunt": "https://www.producthunt.com/feed",
    "Show HN": "https://hn.algolia.com/api/v1/search_by_date?tags=show_hn&hitsPerPage=300",
    "Beeper": "https://blog.beeper.com/feed/",
    "Google AI Products": "https://blog.google/innovation-and-ai/products/rss/",
    "F-Droid": "https://www.f-droid.org/feed.xml",
}

MOBILE = re.compile(
    r"android|\bios\b|iphone|mobile|multitask|tablet|foldable|camera|glasses|screen|voice|phone|gesture|widget|watch\b|ipad|launcher|wearable|shortcut|notification|siri\b|overlay|floating window|split view|hands.free|visionos|live activit|smart ring|headset|earbud|cross.device|app store|google play",
    re.I,
)


def clean(s):
    return " ".join(html.unescape(re.sub(r"<[^>]*>", " ", s or "")).split())


def items(name, data):
    if name == "Vesper":
        for app in json.loads(data)["results"]:
            yield (
                app["trackName"] + " " + app["version"],
                app["trackViewUrl"],
                app["currentVersionReleaseDate"],
                app.get("releaseNotes"),
            )
        return
    if name == "OmaLauncher":
        for release in json.loads(data):
            if release.get("published_at") and not release.get("draft"):
                yield (
                    "OmaLauncher " + release["tag_name"],
                    release["html_url"],
                    release["published_at"],
                    release.get("body"),
                )
        return
    if name == "Show HN":
        for hit in json.loads(data)["hits"]:
            yield (
                hit["title"],
                "https://news.ycombinator.com/item?id=" + hit["objectID"],
                hit["created_at"],
                (hit.get("url") or "") + " " + (hit.get("story_text") or ""),
            )
        return
    root = ET.fromstring(data)
    for node in root.findall("{*}entry"):
        link = node.find("{*}link")
        if link is not None:
            yield (
                node.findtext("{*}title"),
                link.get("href"),
                node.findtext("{*}published"),
                node.findtext("{*}content"),
            )
    for node in root.findall("channel/item"):
        if node.findtext("pubDate"):
            yield (
                node.findtext("title"),
                node.findtext("link"),
                email.utils.parsedate_to_datetime(node.findtext("pubDate")).isoformat(),
                node.findtext("description"),
            )


def fetch(name):
    req = urllib.request.Request(
        SOURCES[name], headers={"User-Agent": "InteractionHot/1.0 (feed reader)"}
    )
    with urllib.request.urlopen(req, timeout=12) as r:
        data = r.read(6_000_000)
    result = []
    for title, url, date, body in items(name, data):
        if not (title and url and date and url.startswith(("https://", "http://"))):
            continue
        published = dt.datetime.fromisoformat(date.replace("Z", "+00:00"))
        if published.tzinfo is None:
            continue
        text = clean(body)
        if name == "Show HN" and not MOBILE.search(title + " " + text):
            continue
        result.append(
            dict(
                source=name,
                title=clean(title),
                url=url,
                date=published.isoformat(),
                text=text[:850],
                video="",
            )
        )
    return result


def collect():
    results = []
    with concurrent.futures.ThreadPoolExecutor(len(SOURCES)) as pool:
        jobs = {name: pool.submit(fetch, name) for name in SOURCES}
        for name, job in jobs.items():
            try:
                results.extend(job.result())
            except Exception as exc:
                print(f"{name}: {exc}", file=sys.stderr)
    return results


if __name__ == "__main__":
    print(json.dumps(collect(), ensure_ascii=False))
