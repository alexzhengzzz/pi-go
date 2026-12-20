"""Chinese public leads. Community timestamps never establish a launch."""

import concurrent.futures
import datetime as dt
import email.utils
import html
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET

CN = dt.timezone(dt.timedelta(hours=8))
SAMSUNG = "https://www.samsungmembers.cn"
SOURCES = {
    "三星社区 " + name: SAMSUNG + "/bbs/" + path
    for name, path in [
        ("AI", "usage/ai"),
        ("实用功能", "soft/functions"),
        ("折叠", "galaxyz.html"),
    ]
}
SOURCES.update(
    {
        "V2EX " + n: f"https://www.v2ex.com/feed/{n}.xml"
        for n in ["android", "apple", "iphone", "create", "xiaomi"]
    }
)
SOURCES["IT之家 综合交互补充"] = "https://www.ithome.com/rss/"


def parse(name, data, clock):
    if name.startswith("三星"):
        if not clock:
            return
        for block in data.decode().split('class="ImgList"')[1:]:
            title = re.search(
                r'href="(/thread-[\d-]+\.html)"[^>]*cursor:[^>]*>(.*?)</a>', block, re.S
            )
            stamp = re.search(
                r'class="bar"></span>\s*((?:\d{4}-)?\d\d-\d\d|今天|昨天) (\d\d:\d\d:\d\d)',
                block,
            )
            if not title or not stamp:
                continue
            day, hour = stamp.groups()
            if day in ("今天", "昨天"):
                day = str(clock.date() - dt.timedelta(days=int(day == "昨天")))
            elif len(day) == 5:
                day = f"{clock.year - int(day > clock.strftime('%m-%d'))}-{day}"
            yield (
                title[2],
                SAMSUNG + title[1],
                dt.datetime.fromisoformat(day + "T" + hour + "+08:00"),
                "社区列表时间，需复核原帖和首发",
            )
    elif name.startswith("V2EX"):
        for node in ET.fromstring(data).findall("{*}entry"):
            yield (
                node.findtext("{*}title"),
                node.find("{*}link").get("href").split("#")[0],
                dt.datetime.fromisoformat(
                    node.findtext("{*}published").replace("Z", "+00:00")
                ),
                node.findtext("{*}content") or "",
            )
    else:
        for node in ET.fromstring(data).iter("item"):
            if re.search(
                "分屏|小窗|浮窗|多窗|跨屏|交互|智能体|助手|多任务|折叠|实况窗|灵动岛|AI 手机",
                node.findtext("title"),
            ):
                yield (
                    node.findtext("title"),
                    node.findtext("link"),
                    email.utils.parsedate_to_datetime(node.findtext("pubDate")),
                    node.findtext("description") or "",
                )


def read(name):
    rows = []
    try:
        with urllib.request.urlopen(SOURCES[name], timeout=14) as resp:
            clock = (
                email.utils.parsedate_to_datetime(resp.headers["Date"]).astimezone(CN)
                if resp.headers.get("Date")
                else None
            )
            for title, url, date, body in parse(name, resp.read(), clock):
                video = re.search(
                    r"https://(?:www\.bilibili\.com/video/BV\w+|b23\.tv/\w+)", body
                )
                wx = re.search(r"https://mp\.weixin\.qq\.com/s/[\w-]+", body)
                desc = html.unescape(re.sub("<[^>]*>", " ", body))
                rows.append(
                    dict(
                        source=name,
                        title=html.unescape(re.sub("<[^>]*>", "", title)).strip(),
                        url=url,
                        date=date.isoformat(),
                        text=(wx[0] + " " if wx else "") + " ".join(desc.split())[:350],
                        video=video[0] if video else "",
                    )
                )
    except Exception as error:
        print(name, error, file=sys.stderr)
    return rows


def collect():
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        return [item for group in pool.map(read, SOURCES) for item in group]


if __name__ == "__main__":
    from collections import Counter

    rows = collect()
    print(Counter(row["source"] for row in rows))
    print(
        "B站",
        sum(bool(row["video"]) for row in rows),
        "微信",
        sum("mp.weixin.qq.com" in row["text"] for row in rows),
    )
