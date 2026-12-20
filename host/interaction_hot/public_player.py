"""Rendered public pages in a fresh desktop browser. Respect preview limits."""

import json, re, sys, time
from pathlib import Path
from datetime import datetime, timezone, timedelta
from urllib.parse import urlsplit, quote
from contextlib import contextmanager

BASE = Path.home() / ".local/share/interaction-hot"
sys.path.insert(0, str(BASE / "deps"))
from playwright.sync_api import sync_playwright
from PIL import Image

CN = timezone(timedelta(hours=8))
BV = re.compile(r"https://www\.bilibili\.com/video/BV[\da-zA-Z]{10}/?")
SOURCES = {
    "B站 · 最新手机交互": "https://search.bilibili.com/all?keyword="
    + quote("手机分屏")
    + "&order=pubdate"
}


@contextmanager
def browser():
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True)
        try:
            yield b
        finally:
            b.close()


def visit(page, url):
    r = page.goto(url, wait_until="domcontentloaded", timeout=22000)
    if not r or r.status != 200:
        raise ValueError("网页不可读")
    page.wait_for_timeout(1800)


def article(url):
    if not url.startswith("https://mp.weixin.qq.com/s/"):
        raise ValueError("非微信文章")
    with browser() as b:
        page = b.new_page()
        visit(page, url)
        body = page.locator("#js_content")
        text = body.inner_text(timeout=6000).strip()
        if not text:
            raise ValueError("没有可见正文")
        return dict(
            title=page.title(),
            chars=len(text),
            text=text[:520],
            players=body.locator("video,iframe,mpvideo").count(),
        )


def fetch(name):
    found = {}
    with browser() as b:
        page = b.new_page()
        visit(page, SOURCES[name])
        loc = page.locator('a[href*="/video/BV"]')
        loc.first.wait_for(state="attached", timeout=6000)
        pairs = loc.evaluate_all(
            'els=>els.map(e=>[e.href.split("?")[0],e.innerText.trim()])'
        )
        for url, title in pairs:
            if (
                not BV.fullmatch(url)
                or not re.search("分屏|悬浮|多窗|多任务|四个应用|跨屏|小窗", title)
                or re.search("模板|转场|手机壳|单卡全网通|剪辑|二手|回收|壁纸", title)
            ):
                continue
            found[url] = title
        rows = []
        for url, title in list(found.items())[:4]:
            try:
                visit(page, url)
                text = page.locator("body").inner_text(timeout=4000)
                m = re.search(r"20\d\d-\d\d-\d\d \d\d:\d\d:\d\d", text[:600])
                if not m or not page.locator("video").count():
                    continue
                rows.append(
                    dict(
                        source=name,
                        title=title,
                        url=url,
                        date=datetime.fromisoformat(m[0])
                        .replace(tzinfo=CN)
                        .isoformat(),
                        video=url,
                        text="B 站公开视频页标注时间，须复核功能首次上线。",
                    )
                )
            except Exception as exc:
                print(str(exc)[:80], file=sys.stderr)
        return rows


def capture(url, work):
    if not BV.fullmatch(url) and not re.fullmatch(
        r"https://www.youtube.com/watch\?v=[\w-]{11}", url
    ):
        raise ValueError("非公开播放页")
    times = []
    with browser() as b:
        page = b.new_page(viewport={"width": 1280, "height": 880})
        visit(page, url)
        v = page.locator("video").first
        v.wait_for(state="visible", timeout=9000)
        if v.evaluate("v=>v.paused"):
            v.evaluate("v=>{v.muted=true;return v.play()}")
        start = time.monotonic()
        while len(times) < 12 and time.monotonic() - start < 34:
            page.wait_for_timeout(350)
            t = v.evaluate("v=>v.currentTime")
            if t >= 29:
                break
            if t < 0.2 or (times and t < times[-1] + 1.9):
                continue
            if page.locator(".ad-showing").count():
                raise ValueError("播放器广告")
            file = work / f"frame{len(times):03}.jpg"
            v.screenshot(path=file, timeout=3500)
            img = Image.open(file)
            img.thumbnail((900, 620))
            img.save(file, quality=92)
            times.append(t)
    if len(times) < 4:
        raise ValueError("公开播放不足四帧")
    return times


if __name__ == "__main__":
    print(
        json.dumps(
            article(sys.argv[1]) if len(sys.argv) > 1 else fetch(next(iter(SOURCES))),
            ensure_ascii=False,
        )
    )
