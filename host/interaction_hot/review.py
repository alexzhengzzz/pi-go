"""Read public originals and review up to two high-priority clips per edition."""

import json
from run import HOME, cutoff
from public_player import article
from vision import inspect, record


def review(day):
    file = HOME / f"{day}.json"
    data = json.loads(file.read_text())
    result = []
    articles = clips = 0

    from focus import shortlist, packet, rank

    data["selected"] = shortlist(data)
    for i in data["selected"]:
        a = data["items"][i]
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
        if not video or a.get("approx") or rank(a) < 5 or clips >= 2:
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
    (HOME / f"{day}-focus.json").write_text(
        json.dumps(packet(data), ensure_ascii=False)
    )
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
    review(cutoff().date())
