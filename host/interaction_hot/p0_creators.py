"""Free public creator updates. Publication is not proof of feature novelty."""

import requests, feedparser, re, html
from datetime import datetime, timezone

from threading import BoundedSemaphore
from bs4 import BeautifulSoup

SOURCES = {
    "mobiscrub": "https://www.youtube.com/feeds/videos.xml?channel_id=UCGfluwZUeQNG5HvHuKfSKgw",
    "Sam Beckman": "https://www.youtube.com/feeds/videos.xml?channel_id=UC_1awbvccFZOnVRjAIkCG7Q",
    "Daniel About Tech": "https://www.youtube.com/feeds/videos.xml?channel_id=UCSlUGRuenUT-aNjKRt9d5oA",
    "The Tech Chap": "https://www.youtube.com/feeds/videos.xml?channel_id=UCzlXf-yUIaOpOjEjPrOO9TA",
    "GadgetIn": "https://www.youtube.com/feeds/videos.xml?channel_id=UC1dI4tO13ApuSX0QeX8pHng",
    "Good e-Reader": "https://www.youtube.com/feeds/videos.xml?channel_id=UCHhy08xelXhKIOwgsFssaTQ",
    "David Sparks": "https://www.macsparky.com/feed/",
    "Jarrod Blundy": "https://heydingus.net/feed.rss",
    "Matt Birchler": "https://birchtree.me/rss/",
    "Jason Snell": "https://sixcolors.com/author/jsnell/feed/",
    "Sindre Sorhus": "https://sindresorhus.com/rss.xml",
    "App Store 开发者 21 款": "https://itunes.apple.com/lookup?id=1523682319,1405459188,1236254471,1586435171,6465250302,1450936447,1476205977,905099592,1636719674,1593408455,1260915283,6479256195,1552536109,1534704608,1524540481,1607089308,6497229487,6471464415,1659667937,1425368544,1573261774",
    "Stephen Robles": "https://www.youtube.com/feeds/videos.xml?channel_id=UCpCrcUPVtIvXLDnHnexu-WQ",
    "Christopher Lawley": "https://www.youtube.com/feeds/videos.xml?channel_id=UC8raOG7HXJoCUygx219fU4A",
    "iDeviceHelp": "https://www.youtube.com/feeds/videos.xml?channel_id=UCgHj7p79mwLmlg01mgAGzVg",
    "ben's gadget reviews": "https://www.youtube.com/feeds/videos.xml?channel_id=UCYGiWMEIKXL2EhIfPSUSmvg",
    "MobileTechReview": "https://www.youtube.com/feeds/videos.xml?channel_id=UCW6J17hZ_Vgr6cQgd_kHt5A",
    "Teoh on Tech": "https://www.youtube.com/feeds/videos.xml?channel_id=UCk-UHW1Q5EBJIHB4jHkVTbA",
    "TechTablets": "https://www.youtube.com/feeds/videos.xml?channel_id=UCrI6_31b1OHRE62BHTMYN0Q",
    "zollotech": "https://www.youtube.com/feeds/videos.xml?channel_id=UCiQMYozSSTkJ2twtZM1bG9w",
}


def feed(name):
    url = SOURCES[name]
    r = requests.get(url, timeout=(4, 10))
    r.raise_for_status()
    rows = []
    if "itunes.apple.com" in url:
        for a in r.json()["results"]:
            if not a.get("currentVersionReleaseDate") or not a.get("releaseNotes"):
                continue
            # App Store pages are stable across versions. Keep one canonical URL per individual release.
            rows.append(
                dict(
                    source="App Store · " + a["artistName"],
                    title=a["trackName"] + " " + a["version"],
                    date=a["currentVersionReleaseDate"],
                    url=a["trackViewUrl"].split("?")[0] + "?version=" + a["version"],
                    video="",
                    approx=False,
                    text=a["releaseNotes"][:1200],
                )
            )
        return rows
    data = feedparser.parse(r.content)
    yt = "youtube.com/" in url
    for a in data.entries[:25]:
        if (
            not a.get("published_parsed")
            or not a.get("title")
            or not a.get("link", "").startswith(("http://", "https://"))
        ):
            continue
        if yt and a.get("yt_channelid") != url.split("=")[-1]:
            continue
        rows.append(
            dict(
                source=name,
                title=a.title,
                url=a.link,
                date=datetime(*a.published_parsed[:6], tzinfo=timezone.utc).isoformat(),
                video=a.link if yt else "",
                text=html.unescape(re.sub("<[^>]+>", " ", a.get("summary", "")))[:600],
                approx=False,
            )
        )
    return rows


players = BoundedSemaphore(2)


def channel(name):
    """Normal public channel listing, then verify precise dates on individual video pages."""
    from public_player import browser, visit

    cid = SOURCES[name].split("=")[-1]
    with players, browser() as b:
        page = b.new_page(locale="en-US")
        visit(page, "https://www.youtube.com/channel/" + cid + "/videos")
        links = page.locator('a[href^="/watch?v="]')
        links.first.wait_for(state="attached", timeout=7000)
        videos = list(
            dict.fromkeys(
                re.findall(
                    r"watch\?v=([\w-]{11})",
                    " ".join(links.evaluate_all("a=>a.map(i=>i.href)")),
                )
            )
        )
        label = page.title().split(" - YouTube")[0]
        if not label:
            return []
    rows = []
    for vid in videos[:2]:
        url = "https://www.youtube.com/watch?v=" + vid
        try:
            r = requests.get(url, timeout=(4, 9))
            r.raise_for_status()
            doc = BeautifulSoup(r.content, "html.parser")
            tag = doc.select_one('meta[itemprop="datePublished"]')
            title = doc.select_one('meta[property="og:title"]')
            if not tag or not title:
                continue
            when = datetime.fromisoformat(tag["content"])
            if not when.tzinfo:
                continue
            rows.append(
                dict(
                    source=name,
                    title=title["content"],
                    url=url,
                    date=when.isoformat(),
                    text=label + " · 频道最新视频，原片日期已查，不等同于功能首发。",
                    video=url,
                    approx=False,
                )
            )
        except (ValueError, KeyError, requests.RequestException):
            continue
    return rows


def fetch(name):
    if "youtube.com" not in SOURCES[name]:
        return feed(name)
    try:
        rows = feed(name)
        if rows:
            return rows
    except requests.RequestException:
        pass
    return channel(name)
