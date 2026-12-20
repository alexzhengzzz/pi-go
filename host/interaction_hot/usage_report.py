"""Sum measured Pi usage. No guessed image costs or inferred billing."""

import json, sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone
from pathlib import Path

BASE = Path.home() / ".local/share/interaction-hot"
CN = timezone(timedelta(hours=8))
KEYS = ("input", "output", "cacheRead", "cacheWrite", "totalTokens")


def report(day, folder):
    totals = defaultdict(Counter)

    def add(stage, u):
        if not u.get("totalTokens"):
            totals[stage]["unmetered"] += 1
            return
        totals[stage].update({k: u.get(k) or 0 for k in KEYS})
        totals[stage]["calls"] += 1
        totals[stage]["uncachedIO"] += u["input"] + u["output"]

    file = folder / "usage.jsonl"
    if file.exists():
        for line in file.read_text().splitlines():
            u = json.loads(line)
            if (
                datetime.fromisoformat(u["time"]).astimezone(CN).date().isoformat()
                == day
            ):
                add(u["stage"], u)
    if folder == BASE:
        sessions = Path.home() / ".pi/agent/sessions/--Users-alexzheng-Pi Go--"
        for path in sessions.glob("*.jsonl"):
            if (
                datetime.fromtimestamp(path.stat().st_mtime, CN).date().isoformat()
                != day
            ):
                continue
            matched = False
            with path.open() as f:
                for line in f:
                    try:
                        row = json.loads(line)
                    except ValueError:
                        continue
                    msg = row.get("message") or {}
                    if not matched and msg.get("role") == "user":
                        if "Interaction Hot 每日早报" not in str(msg.get("content")):
                            break
                        matched = True
                    if matched and msg.get("role") == "assistant" and msg.get("usage"):
                        add("orca_pi", msg["usage"])
    return dict(totals)


if __name__ == "__main__":
    print(
        json.dumps(
            report(
                sys.argv[1], Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else BASE
            ),
            indent=2,
        )
    )
