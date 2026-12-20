"""Prepare one Beijing edition for the local Orca Pi editor."""

from run import (
    DOC,
    CN,
    HOME,
    cutoff,
    collect,
    connect,
    datetime,
    prepare,
    stamp,
    timedelta,
    inventory,
)
from review import review
import json


def main():
    now = datetime.now(CN)
    end = cutoff(now)
    day = end.date()
    report = HOME / f"{day}.md"
    if report.exists():
        print(report.read_text())
        return
    db = connect()
    recent = dict(db.execute("select id,max(checked) from health group by id"))
    if any(
        s["id"] not in recent
        or stamp(recent[s["id"]]) < max(end, now - timedelta(minutes=15))
        for group in inventory()
        for s in group
    ):
        collect(db, "all")
    collect(db, "retry")
    data = prepare(db, end)
    if not data["ok"]:
        raise RuntimeError("未取得有效信源")
    from exa_free import supplement

    print(supplement(end, HOME))
    review(day)
    data = json.loads((HOME / f"{day}.json").read_text())
    write_draft(data, HOME)


def write_draft(data, home):
    from focus import draft

    day = data["end"][:10]
    try:
        rows = draft(data, DOC)
    except Exception as exc:
        print("草稿失败，按精简候选人工核验", type(exc).__name__)
        rows = []
    (home / f"{day}-draft.json").write_text(json.dumps(rows, ensure_ascii=False))
    print(
        day,
        len(data["coarse"]),
        len(data["selected"]),
        len(rows),
        data.get("screen_error", ""),
    )


if __name__ == "__main__":
    main()
