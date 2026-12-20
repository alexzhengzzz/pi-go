"""One tool-free Pi call. Log counts only, never prompts or provider responses."""

import json, os, shutil, subprocess, tempfile
from pathlib import Path
from datetime import datetime, timezone

HOME = Path.home() / ".local/share/interaction-hot"


def ask(stage, prompt, images=(), model="alibaba-cn/qwen3.8-flash"):
    cmd = [
        shutil.which("pi") or "/opt/homebrew/bin/pi",
        "-p",
        "--mode",
        "json",
        "--no-session",
        "--no-tools",
        "--system-prompt",
        "你是窗口交互评审器。直接读取用户提供的文字和附图。没有工具，禁用工具调用。只输出一个 JSON 对象。",
        "--no-extensions",
        "--no-skills",
        "--no-context-files",
        "--no-prompt-templates",
        "--model",
        model,
        "--thinking",
        "off",
        *["@" + str(p) for p in images],
        prompt,
    ]
    with tempfile.TemporaryDirectory() as d:
        out = subprocess.run(
            cmd,
            cwd=d,
            timeout=180,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            env={
                **os.environ,
                "PATH": "/opt/homebrew/bin:" + os.environ.get("PATH", ""),
            },
        )
    reply = ""
    for line in out.stdout.splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event.get("type") != "message_end":
            continue
        msg = event["message"]
        if msg.get("role") != "assistant":
            continue
        u = msg.get("usage") or {}
        row = dict(
            time=datetime.now(timezone.utc).isoformat(),
            stage=stage,
            model=msg.get("model"),
            stop=msg.get("stopReason"),
            **{
                k: u.get(k)
                for k in ("input", "output", "cacheRead", "cacheWrite", "totalTokens")
            },
        )
        with Path(os.getenv("IH_USAGE", HOME / "usage.jsonl")).open("a") as log:
            print(json.dumps(row), file=log)
        reply = "".join(i["text"] for i in msg["content"] if i["type"] == "text")
    if not reply or out.returncode:
        raise RuntimeError("Pi 无有效输出 " + stage)
    if "<tool_call>" in reply:
        raise ValueError("模型未返回结构化结果")
    return json.loads(reply[reply.index("{") : reply.rindex("}") + 1])
