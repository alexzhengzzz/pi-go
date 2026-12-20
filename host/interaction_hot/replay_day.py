"""Run a dated, isolated re-evaluation without mutating the production issue or its event history."""

from pathlib import Path
import json, sys, sqlite3
import run, review


def replay(end, dest, picks):
    source = run.HOME
    dest = Path(dest).resolve()
    if dest == source.resolve() or dest.exists():
        raise FileExistsError(dest)
    dest.mkdir(parents=True)
    db = sqlite3.connect(":memory:")
    live = run.connect()
    live.backup(db)
    live.close()
    day = str(end.date())
    db.execute("delete from events where day>=?", (day,))
    db.commit()
    old = review.HOME
    try:
        run.HOME = review.HOME = dest
        data = run.prepare(db, end)
        review.review(day)
        extra = [r for r in data["items"] if r.get("entry", "").startswith("p0_")]
        (dest / "additional.json").write_text(
            json.dumps(extra, ensure_ascii=False, indent=2)
        )
        if picks is None:
            from morning import write_draft

            return write_draft(json.loads((dest / f"{day}.json").read_text()), dest)
        for item in picks:
            if not any(
                r["url"].split("?")[0] == item["proof"].split("?")[0]
                and run.stamp(r["date"]) == run.stamp(item["publication"])
                and not r.get("approx")
                for r in data["items"]
            ):
                raise ValueError("未在该时段找到精确的原始发布记录 " + item["key"])
        run.publish(db, end, picks)
    finally:
        db.close()
        run.HOME = source
        review.HOME = old


if __name__ == "__main__":
    replay(
        run.cutoff(),
        sys.argv[1],
        None if "--draft" in sys.argv else json.load(sys.stdin),
    )
