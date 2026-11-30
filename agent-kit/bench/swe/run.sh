#!/bin/bash
# A/B on SWE-bench Lite tasks and feature tasks (swe.py feature): agent-kit manager (kit) vs Claude alone (direct), both on the same lean launch.
# usage: bash run.sh ID...    results append to ~/swe-bench/results.txt; per-arm logs in ~/swe-bench/runs/ID/
set -u
here=$(cd "$(dirname "$0")" && pwd -P); R=~/swe-bench
for id in "$@"; do
  d=$R/runs/$id
  [ -e "$d" ] && { echo "skip $id: $d exists"; continue; }
  /usr/bin/python3 "$here/swe.py" prep "$id" kit >/dev/null && /usr/bin/python3 "$here/swe.py" prep "$id" direct >/dev/null || exit 1
  v=/private/tmp/swe-venvs/$id
  case "$id" in
    django*) how="cd tests && PYTHONPATH=.. $v/bin/python runtests.py --parallel 1 <module, e.g. model_fields>";;
    *) how="PYTHONPATH=. $v/bin/python -m pytest -q <test file>";;
  esac
  case "$id" in
    *-feat-*) intro="Implement this feature in this repository (the code is checked out just before it was added):"
              outro="Add tests for it, and commit on the current branch when done.";;
    *) intro="Fix this GitHub issue in this repository (the code is checked out just before the fix):"
       outro="Add or update a regression test, and commit on the current branch when done.";;
  esac
  task="$intro

$(cat "$d/issue.txt")

Python with the dependencies installed: $v/bin/python. Run tests with: $how
$outro"
  ( cd "$d/kit" && printf 'TIER=public\nJUDGE_EXTRA_PATH=%s/bin\n' "$v" > .agent-config.tmp && mkdir -p .agent && mv .agent-config.tmp .agent/config \
    && bash ~/agent-kit/agent-init >/dev/null 2>&1 && git checkout -qb fix && git add -A && git commit -qm agent-init \
    && AGENT_MANAGER_BUDGET=5 bash ~/agent-kit/agent-manager "$task" > "$d/kit.out" 2>&1 ) &
  ( cd "$d/direct" && git checkout -qb fix && claude -p "$task" --setting-sources project,local --strict-mcp-config \
      --permission-mode acceptEdits --allowedTools Bash --disallowedTools WebFetch WebSearch \
      --output-format stream-json --verbose --max-budget-usd 5 < /dev/null > "$d/direct.jsonl" 2> "$d/direct.err" ) &
  wait
  for arm in kit direct; do /usr/bin/python3 "$here/swe.py" grade "$id" "$arm" | tee -a "$R/results.txt"; done
done
