"""Read public originals and review up to four high-priority clips per edition."""

import json, re
from run import HOME, datetime, CN, DAY
from public_player import article
from vision import inspect, record


def review(day):
    file = HOME / f"{day}.json"
    data = json.loads(file.read_text())
    result = []
    articles = clips = 0

    def rank(a):
        return int(
            bool(
                re.search(
                    "分屏|浮窗|小窗|多窗|悬浮|窗口|split.screen|multiwindow|跨屏|foldable",
                    a["title"],
                    re.I,
                )
            )
        ) * 2 + int(
            bool(
                re.search(
                    "相机|交互|手机|助手|实时|音乐|讲解|spin|iOS|android|agent|widget|手势|任务接续",
                    a["title"],
                    re.I,
                )
            )
        )

    for a in sorted(data["items"], key=rank, reverse=True):
        url = a["url"]
        if url.startswith("https://mp.weixin.qq.com/s/") and articles < 5:
            articles += 1
            try:
                original = article(url)
                result.append(
                    dict(
                        url=url,
                        title=original["title"],
                        chars=original["chars"],
                        players=original["players"],
                    )
                )
                a.update(original=original)
            except Exception as e:
                result.append(dict(url=url, error=type(e).__name__))
        video = a.get("video")
        if not video or not rank(a) or a.get("approx") or clips >= 4:
            continue
        clips += 1
        try:
            info = (
                json.loads(record(video).read_text())
                if record(video).exists()
                else inspect(video)
            )
            a["analysis"] = info
            result.append(info)
        except Exception as e:
            result.append(dict(url=video, error=type(e).__name__))
    file.write_text(json.dumps(data, ensure_ascii=False, indent=2))
    (HOME / f"{day}-review.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2)
    )
    print(
        articles,
        "articles",
        clips,
        "videos",
        sum("error" in r for r in result),
        "errors",
    )


if __name__ == "__main__":
    now = datetime.now(CN)
    review((now if now.hour >= 8 else now - DAY).date())
