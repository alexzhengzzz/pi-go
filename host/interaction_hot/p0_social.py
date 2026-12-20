"""Free community discovery. All times here are approximate; require original evidence."""

import re
from datetime import datetime, timedelta, timezone
from email.utils import parsedate_to_datetime
from urllib.parse import urlencode, urlsplit
from xml.etree import ElementTree as ET
import requests

CN = timezone(timedelta(hours=8))


def index(q):
    return "https://news.google.com/rss/search?" + urlencode(
        dict(q=q, hl="zh-CN", gl="CN", ceid="CN:zh-Hans")
    )


SOURCES = {
    "酷安 · 编辑精选": "https://www.coolapk.com/editorChoice",
    "酷安 · 官方评测": "https://www.coolapk.com/officialEvaluation",
    "抖音 · 移动设备视频索引": index('site:douyin.com/video "折叠屏" when:30d'),
    "小红书相关 · 灵动岛媒体线索": index('"小红书" "灵动岛" when:30d'),
    "小红书相关 · 分屏媒体线索": index('"小红书" "分屏" when:30d'),
}
MOBILE = re.compile(
    "手机|悬浮窗|折叠屏|折叠手机|卷轴屏|分屏|多任务|跨屏|灵动岛|小窗|AI手机|手机助手|智能体|鸿蒙|MagicOS|ColorOS|OriginOS|澎湃OS|Mate X|iPhone Duo",
    re.I,
)


def when(label):
    now = datetime.now(CN)
    if re.fullmatch(r"\d{4}-\d{2}-\d{2}", label):
        return datetime.fromisoformat(label).replace(tzinfo=CN)
    m = re.fullmatch(r"(\d+)个?(分钟|小时|天|星期|周|月)前", label)
    if m:
        return now - timedelta(
            minutes=int(m[1])
            * {
                "分钟": 1,
                "小时": 60,
                "天": 1440,
                "星期": 10080,
                "周": 10080,
                "月": 43200,
            }[m[2]]
        )
    return None


def cool(name):
    from playwright.sync_api import sync_playwright

    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True)
        page = b.new_page()
        page.goto(SOURCES[name], wait_until="domcontentloaded", timeout=20000)
        cards = page.locator('#feed-part > div[id^="feed-"]')
        cards.first.wait_for(state="visible", timeout=6000)
        values = cards.evaluate_all("els=>els.map(e=>[e.id,e.innerText])")
        b.close()
    rows = []
    for ident, body in values:
        if not re.fullmatch("feed-[0-9]+", ident):
            continue
        lines = [s.strip() for s in body.splitlines() if s.strip()]
        if len(lines) < 3:
            continue
        stamp = when(lines[1].split()[0])
        if not stamp:
            continue
        rows.append(
            dict(
                source=name,
                title=lines[2][:140],
                url="https://www.coolapk.com/feed/" + ident[5:],
                date=stamp.isoformat(),
                text=lines[0]
                + " · "
                + lines[1]
                + "，展示时间粗略。"
                + " ".join(lines[3:])[:380],
                video="",
                approx=True,
            )
        )
    return rows


def fetch(name):
    if name.startswith("酷安"):
        return cool(name)
    r = requests.get(SOURCES[name], timeout=(5, 15))
    r.raise_for_status()
    rows = []
    for n in ET.fromstring(r.content).findall("channel/item"):
        title = n.findtext("title", "")
        link = n.findtext("link", "")
        source = n.find("source")
        if (
            source is None
            or not link.startswith("https://news.google.com/rss/articles/")
            or not MOBILE.search(title)
        ):
            continue
        host = urlsplit(source.get("url", "")).hostname
        if name.startswith("抖音") and host not in {
            "www.douyin.com",
            "douyin.com",
            "m.douyin.com",
        }:
            continue
        if name.startswith("小红书") and not re.search(
            "灵动岛|分屏|一屏五用|小红书", title
        ):
            continue
        stamp = parsedate_to_datetime(n.findtext("pubDate")).astimezone(CN)
        if datetime.now(CN) - stamp > timedelta(days=31):
            continue
        rows.append(
            dict(
                source=name,
                title=title,
                url=link,
                date=stamp.isoformat(),
                text=f"{host} 的 Google News 索引，仅用于发现。未核原文、发布时间、视频或用户身份。",
                video="",
                approx=True,
            )
        )
    return rows


if __name__ == "__main__":
    from concurrent.futures import ThreadPoolExecutor

    def check(name):
        rows = fetch(name)
        print(
            name,
            len(rows),
            [
                (a["title"][:44], a["date"])
                for a in sorted(rows, key=lambda a: a["date"], reverse=True)[:5]
            ],
            flush=True,
        )

    with ThreadPoolExecutor(4) as p:
        list(p.map(check, SOURCES))
