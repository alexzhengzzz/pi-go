"""Install the local hourly fetcher. The editorial job belongs to Pi-Go."""

import os, sys, subprocess, plistlib
from pathlib import Path

label = "dev.interaction-hot.collect"
root = Path.home() / ".local/share/interaction-hot"
root.mkdir(parents=True, exist_ok=True)
plist = Path.home() / "Library/LaunchAgents" / f"{label}.plist"
plist.parent.mkdir(exist_ok=True, parents=True)
spec = dict(
    Label=label,
    ProgramArguments=[
        sys.executable,
        "-B",
        str(Path(__file__).with_name("run.py").resolve()),
        "collect",
        "due",
    ],
    StartInterval=3600,
    RunAtLoad=True,
    ProcessType="Background",
    StandardOutPath=str(root / "collect.log"),
    StandardErrorPath=str(root / "collect.err"),
)
target = "gui/" + str(os.getuid())
if plist.exists() and plistlib.loads(plist.read_bytes()) != spec:
    raise SystemExit("Existing configuration differs")
plist.write_bytes(plistlib.dumps(spec))
if subprocess.run(
    ["launchctl", "print", target + "/" + label], capture_output=True
).returncode:
    subprocess.run(["launchctl", "bootstrap", target, str(plist)], check=True)
