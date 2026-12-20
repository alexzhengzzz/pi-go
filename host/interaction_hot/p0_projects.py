"""Public, uncredentialed release notes by mobile interaction developers."""

import requests

PROJECTS = {
    "桌面任务 · NarYuki / Dextop": "NarYuki/Dextop",
    "小窗 · Salat39 / GSplit": "Salat39/GSplit",
    "任务栏 · alkisstam": "alkisstam/taskbarandroid",
    "启动器 · MM2-0 / Kvaesitso": "MM2-0/Kvaesitso",
    "桌面卡片 · Kieron Quinn / Smartspacer": "KieronQuinn/Smartspacer",
    "跨设备 · LocalSend": "localsend/localsend",
    "跨屏控制 · Genymobile / scrcpy": "Genymobile/scrcpy",
    "远程智能体 · mantou132 / AgentDeck": "mantou132/AgentDeck",
    "桌面Dock · axel358 / Smart Dock": "axel358/smartdock",
    "多窗 · arjunver28 / Dock": "arjunver28/dock",
}
SOURCES = {k: f"https://github.com/{v}/releases.atom" for k, v in PROJECTS.items()}


def fetch(name):
    import feedparser, re, html

    r = requests.get(SOURCES[name], timeout=(5, 12))
    r.raise_for_status()
    rows = []
    for item in feedparser.parse(r.content).entries[:8]:
        if not item.get("updated") or not item.get("link") or not item.get("title"):
            continue
        if not item.link.lower().startswith(
            "https://github.com/" + PROJECTS[name].lower() + "/releases/tag/"
        ):
            continue
        if item.link.lower().endswith(("/nightly", "/latest")):
            continue
        summary = html.unescape(re.sub("<[^>]+>", " ", item.get("summary", "")))
        rows.append(
            dict(
                source=name,
                title=PROJECTS[name] + " " + item.title,
                date=item.updated,
                url=item.link,
                text="仅订阅更新时间，需回查版本发布时间。" + summary[:1100],
                video="",
                approx=True,
            )
        )
    return rows
