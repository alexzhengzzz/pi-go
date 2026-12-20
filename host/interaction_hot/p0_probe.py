"""Probe candidate URLs on the deployment host, without editing the active configuration."""

from run import DOC, HOME, fetch, json, datetime, CN, stamp, DAY, cutoff, importlib
import sys
from concurrent.futures import ThreadPoolExecutor


def probe(modules):
    known = {
        s["config"].get("feedUrl") or s["config"].get("url")
        for s in json.loads((DOC / "sources.json").read_text())["sources"]
    }
    for name in [
        "china",
        "experts",
        "launch",
        "xpublic",
        "wxpublic",
        "bilipublic",
        "public_player",
    ]:
        known.update(importlib.import_module(name).SOURCES.values())
    for mod in modules:
        m = importlib.import_module(mod)
        sources = []
        for k, url in m.SOURCES.items():
            if url in known:
                print("URL重复", mod, k)
                continue
            sources.append(dict(id=mod + "-" + k, name=k, link=url, reader=m.fetch))
            known.add(url)
        result = []
        end = cutoff()
        with ThreadPoolExecutor(3) as pool:
            for s, (rows, error) in zip(sources, pool.map(fetch, sources)):
                fresh = [
                    json.loads(b) for _, d, b in rows if end - DAY <= stamp(d) < end
                ]
                info = dict(
                    module=mod,
                    name=s["name"],
                    url=s["link"],
                    n=len(rows),
                    latest=max((d for _, d, _ in rows), default=""),
                    window=len(fresh),
                    error=error,
                    checked=datetime.now(CN).isoformat(),
                )
                result.append(info)
                print(mod, s["name"], len(rows), len(fresh), error[:45], flush=True)
        (HOME / (mod + "-probe.json")).write_text(
            json.dumps(result, ensure_ascii=False, indent=2)
        )


if __name__ == "__main__":
    probe(sys.argv[1:])
