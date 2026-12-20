"""Prepare one Beijing edition for the local Orca Pi editor."""

from run import (
    CN,
    HOME,
    DAY,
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
    end = now.replace(hour=8, minute=0, second=0, microsecond=0)
    if end > now:
        end -= DAY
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
    review(day)
    data = json.loads((HOME / f"{day}.json").read_text())
    titles = HOME / f"{day}-titles.txt"
    titles.write_text(
        "\n".join(
            f"{i} {a['source']} {a['title']}" for i, a in enumerate(data["items"])
        )
    )
    print(titles)
    print("请按编号查阅当期 JSON 的 items，索引从 0 开始。")


if __name__ == "__main__":
    main()
