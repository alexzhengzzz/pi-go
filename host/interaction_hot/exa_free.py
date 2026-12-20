"""Keyless public Exa MCP only. No API credentials, account sessions or paid fallback."""

from http.client import HTTPSConnection
import json
from pathlib import Path


def search(query):
    conn = HTTPSConnection("mcp.exa.ai", timeout=15)
    try:
        payload = {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": {
                "name": "web_search_exa",
                "arguments": {"query": query, "numResults": 4},
            },
        }
        conn.request(
            "POST",
            "/mcp",
            json.dumps(payload),
            {
                "Content-Type": "application/json",
                "Accept": "application/json, text/event-stream",
            },
        )
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError(f"HTTP {response.status}")
        raw = response.read(500000).decode()
        obj = json.loads(
            next(
                (s[5:].strip() for s in raw.splitlines() if s.startswith("data:")), raw
            )
        )
        result = obj.get("result", {})
        if obj.get("error") or result.get("isError"):
            raise ValueError("MCP unavailable")
        text = "\n".join(
            c.get("text", "")
            for c in result.get("content", [])
            if c.get("type") == "text"
        )
        if not text or "rate limit" in text.lower():
            raise ValueError("no free results")
        return text[:10000]
    finally:
        conn.close()


def supplement(end, home):
    file = Path(home) / f"{end.date()}-exa.json"
    if not file.exists():
        from datetime import timedelta

        dates = f"{(end - timedelta(days=1)).date()} {end.date()}"
        results = []
        for query in [
            dates + " 手机厂商新发布 分屏 多窗 悬浮窗 跨屏接续 官方操作演示",
            dates
            + " new mobile multitasking split screen on-device AI task handoff official demo release notes",
        ]:
            try:
                results.append({"query": query, "text": search(query)})
            except Exception as e:
                results.append({"skipped": str(e)[:90]})
                break
        file.write_text(json.dumps(results, ensure_ascii=False, indent=2))
    return file


if __name__ == "__main__":
    from run import HOME, cutoff

    print(supplement(cutoff(), HOME))
