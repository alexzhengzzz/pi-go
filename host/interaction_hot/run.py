"""Standalone Interaction Hot collector and editorial gate. All times are explicit."""

import csv, json, re, sys, sqlite3, importlib, html
from datetime import datetime, timedelta, timezone
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import urljoin, urlsplit, urlunsplit, parse_qsl, urlencode

HOME = Path.home() / ".local/share/interaction-hot"
DOC = Path(__file__).resolve().parents[2] / "docs/interaction-hot"
sys.path.insert(0, str(HOME / "deps"))
import requests, feedparser
from dateutil.parser import parse
from bs4 import BeautifulSoup

CN = timezone(timedelta(hours=8))
DAY = timedelta(days=1)
NOISE = re.compile(
    r"修复|补丁|问题单|故障|跑分|bug\b|bugfix|issue tracker|security (?:update|patch)|\bfix(?:es|ed)?\b|不具合|버그",
    re.I,
)


def cutoff(now=None):
    now = (now or datetime.now(CN)).astimezone(CN)
    end = now.replace(hour=8, minute=30, second=0, microsecond=0)
    return end if now >= end else end - DAY


def urlkey(url):
    u = urlsplit(url)
    if u.scheme not in ("http", "https") or not u.hostname:
        raise ValueError("URL")
    query = [
        (k, v)
        for k, v in parse_qsl(u.query)
        if not k.lower().startswith(("utm_", "fbclid", "gclid"))
    ]
    return urlunsplit((u.scheme, u.netloc.lower(), u.path, urlencode(query), ""))


def stamp(value):
    t = datetime.fromisoformat(value)
    if not t.tzinfo:
        raise ValueError("timezone")
    return t.astimezone(CN)


def extract(s):
    c = s["config"]
    url = c.get("feedUrl") or c["url"]
    r = requests.get(
        url,
        timeout=(5, 12),
        headers={
            "User-Agent": "Mozilla/5.0 (compatible; InteractionHot/1.0; feed reader)"
        },
    )
    r.raise_for_status()
    if s["kind"] == "rss":
        for a in feedparser.parse(r.content).entries:
            t = (
                a.get("published_parsed")
                or a.get("created_parsed")
                or a.get("dc_date_parsed")
            )
            if s["id"] == "ih-jpwatch" and not t:
                t = a.get("updated_parsed")  # RDF dc:date only, discovery only
            if not t or not a.get("link") or not a.get("title"):
                continue
            video = next(
                (l.href for l in a.links if l.get("type", "").startswith("video/")), ""
            )
            if "youtube.com/watch" in a.link:
                video = a.link
            yield dict(
                approx=not bool(a.get("published_parsed")),
                title=a.title,
                url=a.link,
                date=datetime(*t[:6], tzinfo=timezone.utc).isoformat(),
                text=html.unescape(re.sub("<[^>]+>", " ", a.get("summary", "")))[:600],
                video=video,
            )
    else:
        for el in BeautifulSoup(r.content, "html.parser").select(c["itemSelector"]):
            link = (
                el.select_one(c["linkSelector"])
                if c.get("linkSelector")
                else el
                if el.has_attr("href")
                else el.find("a", href=True) or el.find_parent("a", href=True)
            )
            if not link:
                continue
            try:
                if "publishedAtRegex" in c:
                    val = re.search(c["publishedAtRegex"], str(el))[1]
                else:
                    d = el.select_one(c["publishedAtSelector"])
                    val = d.get("datetime") or d.get_text(strip=True)
                val = re.sub(r"^.*?(\d{4})年(\d+)月(\d+)日.*", r"\1-\2-\3", val)
                t = parse(val, default=datetime(2000, 1, 1))
                precise = bool(re.search(r"\d:\d", val)) and (
                    t.tzinfo or c.get("publishedAtUtcOffset")
                )
                if not t.tzinfo:
                    t = t.replace(
                        tzinfo=datetime.fromisoformat(
                            "2000-01-01T00:00" + c.get("publishedAtUtcOffset", "+00:00")
                        ).tzinfo
                    )
                yield dict(
                    title=el.select_one(c["titleSelector"]).get_text(strip=True),
                    url=urljoin(url, link["href"]),
                    date=t.isoformat(),
                    approx=not bool(precise),
                    text="",
                    video="",
                )
            except (TypeError, AttributeError, KeyError, ValueError):
                continue


def connect():
    HOME.mkdir(exist_ok=True, parents=True)
    db = sqlite3.connect(HOME / "news.sqlite", timeout=30)
    db.executescript("""pragma journal_mode=WAL;
    create table if not exists articles(url text primary key, published text, body text, seen text);
    create table if not exists health(id text, checked text, n integer, error text);
    create table if not exists events(key text primary key, day text, url text, body text);
    """)
    return db


def fetch(s):
    rows = []
    try:
        data = s["reader"](s["name"]) if "reader" in s else extract(s)
        for a in data:
            try:
                t = stamp(a["date"])
                key = urlkey(a["url"])
                if not a["title"].strip():
                    continue
            except (KeyError, TypeError, ValueError, AttributeError):
                continue
            a.update(
                url=key,
                date=t.isoformat(),
                source=a.get("source") or s["name"],
                entry=s["id"],
                tier=s.get("tier", "T2"),
            )
            rows.append((key, t.isoformat(), json.dumps(a, ensure_ascii=False)))
        return rows, "" if rows else "无可解析日期记录"
    except Exception as e:
        return rows, str(e)[:160]


def inventory():
    sources = json.loads((DOC / "sources.json").read_text())["sources"]
    extra = []
    for mod, fn in [
        ("china", "read"),
        ("experts", "read_feed"),
        ("launch", "fetch"),
        ("xpublic", "fetch"),
        ("wxpublic", "fetch"),
        ("bilipublic", "fetch"),
        ("public_player", "fetch"),
        ("p0_creators", "fetch"),
        ("p0_leads", "fetch"),
        ("p0_social", "fetch"),
        ("p0_projects", "fetch"),
    ]:
        m = importlib.import_module(mod)
        for name, url in m.SOURCES.items():
            extra.append(
                dict(
                    id=mod + "-" + name,
                    name=name,
                    reader=getattr(m, fn),
                    link=url,
                    enabled=mod not in {"public_player", "p0_social", "p0_projects"}
                    and not (mod == "p0_creators" and "youtube.com/" in url),
                )
            )
    return sources, extra


def collect(db, mode):
    sources, extra = inventory()
    if mode == "retry":
        retry = {
            r[0]
            for r in db.execute(
                "select id from (select id,error,row_number() over (partition by id order by checked desc,rowid desc) rn from health) where rn=1 and error<>''"
            )
        }
        sources = [s for s in sources + extra if s["id"] in retry]
    elif mode == "creators":
        sources = [s for s in extra if s["id"].startswith("p0_creators-")]
    elif mode == "p0":
        sources = [s for s in extra if s["id"].startswith("p0_")]
    elif mode == "render":
        sources = [s for s in extra if s["id"].startswith("public_player-")]
    elif mode == "social":
        sources = [s for s in extra if s["id"].split("-")[0].endswith("public")]
    elif mode == "extra":
        sources = extra
    elif mode != "base":
        sources += extra
    now = datetime.now(CN)
    last = dict(db.execute("select id,max(checked) from health group by id"))
    if mode == "due":
        sources = [
            s
            for s in sources
            if s["id"] not in last
            or now - stamp(last[s["id"]])
            > timedelta(minutes=50 if s.get("enabled") else 340)
        ]
    with ThreadPoolExecutor(4 if mode == "p0" else 10) as pool:
        for s, (rows, err) in zip(sources, pool.map(fetch, sources)):
            with db:
                db.execute(
                    "insert into health values(?,?,?,?)",
                    (s["id"], now.isoformat(), len(rows), err),
                )
                db.executemany(
                    "insert into articles values(?,?,?,?) on conflict(url) do update set published=excluded.published,body=excluded.body,seen=excluded.seen where (json_extract(excluded.body,'$.source')='Vesper' and excluded.published>articles.published) or (excluded.published=articles.published and json_extract(excluded.body,'$.video')<>'' and json_extract(articles.body,'$.video')='')",
                    [
                        (*r, now.isoformat())
                        for r in rows
                        if (now - 35 * DAY).isoformat() < r[1] <= now.isoformat()
                    ],
                )
            if err:
                print(s["id"], err, flush=True)
    with db:
        db.execute(
            "delete from articles where published<?", ((now - 35 * DAY).isoformat(),)
        )
        db.execute(
            "delete from health where checked<?", ((now - 60 * DAY).isoformat(),)
        )
    print(len(sources), "checked")


WEIGHTS = {k: [2, 4, 2, 1, 1] for k in ("mobile", "handoff", "ai_task", "study")}


def check_source(a, data):
    from focus import evidence

    i = a.get("id")
    if type(i) != int or i not in data["selected"]:
        raise ValueError("不在当期复核候选")
    r = data["items"][i]
    if (
        r.get("approx")
        or urlkey(r["url"]) != urlkey(a["proof"])
        or stamp(r["date"]) != stamp(a["publication"])
        or a["quote"] not in evidence(r)
    ):
        raise ValueError("原文或精确日期不匹配")


def score(a, end):
    if a.get("verified") is not True or NOISE.search(
        " ".join(a[k] for k in ("title", "action", "insight"))
    ):
        raise ValueError("未核实或维护类")
    for k in ["publication", "release"]:
        if not end - DAY <= stamp(a[k]) < end:
            raise ValueError("过期或越界")
    if not re.fullmatch("[a-z0-9-]{6,120}", a["key"]):
        raise ValueError("事件键")
    urlkey(a["proof"])
    if not all(a[k].strip() for k in ["title", "action", "insight", "proof", "basis"]):
        raise ValueError("缺少证据")
    if a.get("video"):
        urlkey(a["video"])
        from vision import record

        proof = record(a["video"])
        if not proof.exists():
            raise ValueError("缺少原视频画面分析")
        evidence = json.loads(proof.read_text())
        if (
            not evidence["demo"]
            or evidence["url"] != a["video"]
            or a.get("timecode") != evidence["timecode"]
            or a.get("reviewed") is not True
        ):
            raise ValueError("视频时间码或复核状态不符")
        if not a.get("scene") or not a.get("timecode"):
            raise ValueError("缺少演示时间和画面")
    from focus import DIRECT, TASK

    group = a.get("group")
    quote = a.get("quote", "").strip()
    if (
        group not in ("S", "A", "B", "C")
        or not 8 <= len(quote) <= 180
        or not (DIRECT.search(quote) or TASK.search(quote))
    ):
        raise ValueError("缺少窗口或任务状态变化的原文")
    v = a["scores"]
    if (
        len(v) != 5
        or any(type(i) != int or not 0 <= i <= 10 for i in v)
        or min(v[0], v[2]) < 7
        or v[1] < 8
        or (group == "C" and v[1] > 8)
    ):
        raise ValueError("动作、窗口相关性或证据不合格")
    result = min(
        sum(x * y for x, y in zip(v, WEIGHTS[a["kind"]])),
        {"live": 100, "preview": 80, "prototype": 78}[a["stage"]],
    )
    if result < {"T1": 70, "T1_5": 74, "T2": 76}[a["tier"]]:
        raise ValueError("分数不足")
    return result


def prepare(db, end):
    sources, extra = inventory()
    statuses = {
        k: (t, n, e)
        for k, t, n, e in db.execute(
            "select id,checked,n,error from health order by checked"
        )
    }
    with (HOME / "sources.csv").open("w", encoding="utf-8-sig") as f:
        writer = csv.writer(f)
        writer.writerow(
            ["入口", "地址", "间隔分钟", "最近检查", "解析数含历史", "异常"]
        )
        for s in sources + extra:
            c = s.get("config", {})
            writer.writerow(
                [
                    s["name"],
                    c.get("url") or c.get("feedUrl") or s.get("link"),
                    60 if s["enabled"] else 360,
                    *statuses.get(s["id"], ("", 0, "未查")),
                ]
            )
    rows = [
        json.loads(r[0])
        for r in db.execute(
            "select body from articles where published>=? and published<? order by published desc",
            ((end - DAY).isoformat(), end.isoformat()),
        )
    ]
    history = [
        r[0]
        for r in db.execute("select key from events where day<?", (str(end.date()),))
    ]
    active = {s["id"] for s in sources + extra}
    statuses = {k: v for k, v in statuses.items() if k in active}
    ok = sum(
        not e and n > 0 and stamp(t) > datetime.now(CN) - timedelta(hours=8)
        for t, n, e in statuses.values()
    )
    data = dict(
        end=end.isoformat(),
        ok=ok,
        total=len(sources + extra),
        history=history,
        items=[a for a in rows if not NOISE.search(a["title"])],
    )
    data["raw"] = len(rows)
    (HOME / f"{end.date()}.json").write_text(
        json.dumps(data, ensure_ascii=False, indent=2)
    )
    print(end, ok, data["total"], len(rows), len(data["items"]))
    return data


def validated_items(items, data, end):
    """Partial rejection must not discard separately verified entries."""
    if not isinstance(items, list) or len(items) > 5:
        raise ValueError("只接受最多五条的数组")
    accepted = []
    for pos, item in enumerate(items):
        try:
            score(item, end)
            check_source(item, data)
        except (KeyError, ValueError, TypeError, AttributeError, IndexError) as e:
            print(f"第 {pos + 1} 条未通过校验 {e}", file=sys.stderr)
        else:
            accepted.append(item)
    if items and not accepted:
        raise ValueError("整批未通过，请逐条核验。不要将索引错误当作空稿")
    return accepted


def publish(db, end, items):
    day = str(end.date())
    data = json.loads((HOME / f"{day}.json").read_text())
    if not data["ok"]:
        raise ValueError("采集不可用")
    out = [
        f"# Interaction Hot 每日早报｜{day}",
        f"北京时间 {end:%H:%M} 截稿 · 过去 24 小时 · {len(items)} 条精选",
    ]
    if not items:
        out.append("本期未核实到符合条件的新窗口或任务交互。")
    if len(items) > 5:
        raise ValueError("最多五条")
    for a in items:
        a["score"] = score(a, end)
        check_source(a, data)
    with db:
        db.execute("begin immediate")
        if db.execute("select count(*) from events where day=?", (day,)).fetchone()[0]:
            raise ValueError("已有成稿，请直接读取当日 Markdown")
        for a in sorted(items, key=lambda x: -x["score"]):
            db.execute(
                "insert into events values(?,?,?,?)",
                (a["key"], day, urlkey(a["proof"]), json.dumps(a, ensure_ascii=False)),
            )
            out.extend(
                [
                    f"## {a['title']} · {a['score']} 分",
                    a["action"],
                    "**多窗设计启发**　" + a["insight"],
                    f"[{a['basis']}]({a['proof']}) · 北京时间 {stamp(a['release']):%m 月 %d 日 %H:%M}",
                ]
            )
            if a.get("video"):
                out.append(f"[演示 {a['timecode']}]({a['video']})　{a['scene']}")
        out.append(
            f"本期采集覆盖 {data['ok']}/{data['total']} 个入口，时段内 {data['raw']} 条去重线索。"
        )
        report = "\n\n".join(out) + "\n"
        (HOME / f"{day}.md").write_text(report)
    print(report)


if __name__ == "__main__":
    if sys.argv[1] == "collect":
        db = connect()
        collect(db, sys.argv[2] if len(sys.argv) > 2 else "all")
        if len(sys.argv) == 2:
            collect(db, "retry")
        sys.exit(0)
    now = datetime.now(CN)
    end = cutoff(now)
    if sys.argv[1] == "prepare":
        prepare(connect(), end)
    if sys.argv[1] == "publish":
        data = json.loads((HOME / f"{end.date()}.json").read_text())
        accepted = validated_items(json.load(sys.stdin), data, end)
        publish(connect(), end, accepted)
        (HOME / f"{end.date()}-picks.json").write_text(
            json.dumps(accepted, ensure_ascii=False, indent=2)
        )
