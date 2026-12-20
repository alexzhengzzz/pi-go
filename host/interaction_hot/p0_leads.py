"""First-party Weibo posts on public Sina profile pages. No session or keys."""

from datetime import datetime, timezone, timedelta
from urllib.parse import urljoin
import re
import requests
from bs4 import BeautifulSoup

PROFILES = {
    "魏旭_小米": ("2201852545", "小米工业设计总监"),
    "小米张雷": ("7495395256", "小米集团手机部副总裁、可穿戴部总经理"),
    "ColorOS": ("3402761920", "智能终端设备操作系统官方微博"),
    "华为智慧生活": ("3815743488", "华为智慧生活官方微博"),
    "ColorOS陈希": ("1645677583", "ColorOS设计总监"),
    "vivo周围": ("1704666863", "vivo OS产品副总裁"),
    "荣耀贵利": ("7447686191", "荣耀MagicOS产品总监"),
    "荣耀席迎军": ("6267838038", "荣耀全场景软件主理人"),
    "荣耀李坤": ("7884475361", "旗舰手机产品经理"),
    "OPPO张若星": ("7961189469", "OPPO Reno产品经理"),
    "刘作虎": ("1110411735", "OPPO首席产品官"),
}
SOURCES = {
    "微博一手 · " + user: "https://www.sina.cn/media/" + uid
    for user, (uid, _) in PROFILES.items()
}
CN = timezone(timedelta(hours=8))


def fetch(name):
    user = name.split(" · ")[-1]
    r = requests.get(SOURCES[name], timeout=(5, 10))
    r.raise_for_status()
    doc = BeautifulSoup(r.content, "html.parser")
    role = PROFILES[user][1]
    if (
        not doc.title
        or not doc.title.get_text().startswith(user + "的微博")
        or role not in doc.get_text(" ", strip=True)[:400]
    ):
        raise ValueError("需复核昵称或任职信息")
    rows = []
    for post in doc.select("a.post-link[href]"):
        link = post["href"]
        if not re.fullmatch(r"/news/detail/\d+\.html", link):
            continue
        author = post.select_one(".uname")
        content = post.select_one(".post-text")
        time = post.select_one(".time")
        if not author or author.get_text(strip=True) != user or not content or not time:
            continue
        stamp = re.match(r"\d{4}-\d\d-\d\d \d\d:\d\d", time.get_text(strip=True))
        if not stamp:
            continue
        body = " ".join(content.get_text(" ", strip=True).replace("\u200b", "").split())
        if not body or "此微博已不可见" in body or post.select_one(".post-repost"):
            continue
        rows.append(
            dict(
                source=name,
                title=body[:96],
                url=urljoin(SOURCES[name], link),
                date=datetime.fromisoformat(stamp[0]).replace(tzinfo=CN).isoformat(),
                text=role + " · " + body[:480],
                video="",
                approx=False,
            )
        )
    return rows
