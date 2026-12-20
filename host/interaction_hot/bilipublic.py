"""Public Bilibili discovery. Never treat the index time as feature evidence."""

from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import json, re
from urllib.parse import urlencode, quote, urlsplit
from urllib.request import urlopen
import xml.etree.ElementTree as ET

BASE = (
    "https://raw.githubusercontent.com/BlackishGreen33/BiliBili-Analyzer/result/result/"
)
DAILY = "B站 · 公开日榜 BV"
SOURCES = {DAILY: BASE + "list.json"}
for name, terms in {
    "多窗": "分屏 OR 小窗 OR 悬浮窗 OR 多任务",
    "折叠接续": "折叠屏 OR 跨屏 OR 跨设备",
    "手机系统": "ColorOS OR OriginOS OR 澎湃OS OR OneUI",
    "手机助手": "鸿蒙 OR 小艺 OR 小爱同学 OR 手机助手 OR AI手机 OR 豆包手机",
}.items():
    SOURCES["B站 · 新闻索引 " + name] = (
        "https://news.google.com/rss/search?"
        + urlencode(
            dict(
                q=f"site:bilibili.com/video {terms} when:2d",
                hl="zh-CN",
                gl="CN",
                ceid="CN:zh-Hans",
            )
        )
    )
MOBILE = re.compile(
    r"平板|体感|手势|眼镜|分屏|小窗|悬浮窗|多任务|手机|跨屏|跨设备|折叠|跨端|小艺|小爱同学|鸿蒙|ColorOS|OriginOS|One ?UI|澎湃OS|Fold\d|iPhone|iPad|安卓|Android|三星Galaxy",
    re.I,
)
NOISE = re.compile(
    r"死机|销量|转场|剪辑模板|AE模板|片头|手机壳|钢化膜|分屏效果|手机壁纸|贴膜|手机支架|手机游戏",
    re.I,
)


def read(url):
    with urlopen(url, timeout=15) as response:
        return response.read(8_000_000)


def fetch(name):
    data = read(SOURCES[name])
    rows = []
    if name == DAILY:
        stamp = json.loads(data)[0]
        if not re.fullmatch(r"[0-9T+\-]+", stamp):
            raise ValueError("Unexpected archive name")
        day = json.loads(read(BASE + quote(stamp) + ".json"))
        for video in day["video"]:
            bv = video.get("bvid", "")
            when = video.get("pubdate")
            title = video["title"]
            tags = " ".join(video.get("tags", {}).get("ordinaryTags", []))
            if not when or not re.fullmatch(r"BV[0-9A-Za-z]{10}", bv):
                continue
            if not MOBILE.search(title) or NOISE.search(title):
                continue
            url = "https://www.bilibili.com/video/" + bv + "/"
            rows.append(
                dict(
                    source=name,
                    title=title,
                    url=url,
                    video=url,
                    date=datetime.fromtimestamp(when, timezone.utc).isoformat(),
                    text=f"{video.get('UP')} · {video.get('duration')} 秒 · {tags[:110]}。公开榜单元数据，须核验原片和功能日期。",
                )
            )
        return rows
    for node in ET.fromstring(data).findall("channel/item"):
        source = node.find("source")
        if source is None or urlsplit(source.get("url", "")).hostname not in {
            "www.bilibili.com",
            "m.bilibili.com",
            "bilibili.com",
        }:
            continue
        title = re.sub(r"(_哔哩哔哩)? - Bilibili$", "", node.findtext("title", ""))
        url = node.findtext("link", "")
        if (
            not MOBILE.search(title)
            or NOISE.search(title)
            or not url.startswith("https://news.google.com/rss/articles/")
        ):
            continue
        rows.append(
            dict(
                source=name,
                title=title,
                url=url,
                video="",
                date=parsedate_to_datetime(node.findtext("pubDate")).isoformat(),
                approx=True,
                text="Google News 索引时间，须另找 BV 原片与首次发布记录。",
            )
        )
    return rows
