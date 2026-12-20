#!/bin/bash
# Control only the Interaction Hot automation on the home Mac mini.
set -eu
case "${1:-status}" in
  status|run|report) ;;
  *) echo 'Usage: mini.sh [status|run|report]' >&2; exit 2;;
esac
ssh -o BatchMode=yes -o ConnectTimeout=8 home-local "bash -s -- ${1:-status}" <<'REMOTE'
set -eu
cd "$HOME/.local/share/interaction-hot"
orca="$HOME/.local/bin/orca"
task=3a86ab1f-dedf-48a4-a383-10b1b522458e
case "$1" in
  status)
    "$orca" automations show "$task" --json | venv/bin/python -c '
import json,sys,datetime
from zoneinfo import ZoneInfo
a=json.load(sys.stdin)["result"]["automation"]
print(a["name"],a["agentId"],a["enabled"],a["runContext"]["path"])
if a.get("nextRunAt"):
    print(datetime.datetime.fromtimestamp(a["nextRunAt"]/1000,ZoneInfo(a["timezone"])))'
    "$orca" automations runs --id "$task" --json | venv/bin/python -c '
import json,sys
for r in json.load(sys.stdin)["result"]["runs"][:3]:
    print(r["runNumber"],r["status"],r.get("error") or "")'
    launchctl print "gui/$(id -u)/dev.interaction-hot.collect" |grep -E 'run interval|last exit code'
    ;;
  run) "$orca" automations run "$task" --json;;
  report) cat "$(TZ=Asia/Shanghai date -v-8H -v-30M +%F).md";;
esac
REMOTE
