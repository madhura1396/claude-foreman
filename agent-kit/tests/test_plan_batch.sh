#!/bin/bash
# Test agent-plan batching lines (BUDGET, EST, RUN NOW) with fixture usage JSON; no network.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
plan="$real/agent-kit/agent-plan"
unset OPENCODE_GO_KEY; export OPENCODE_DB=/nonexistent
[ -f "$plan" ] || { echo "FAIL: missing $plan" >&2; exit 1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/planbatch-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"; unset AGENT_BUDGET_OFF   # the real ~/.agent-kit/budget-off would hide the verdicts under test
kit="$tmp/kit"; log="$tmp/log"; repo="$tmp/repo"; mkdir -p "$kit" "$log" "$repo"
printf '%s\n' m/a m/b '# hard-from' m/c '# retry-with' m/r > "$kit/models.txt"
cp "$real/agent-kit/budget" "$kit/budget"
cat > "$log/stats.csv" <<'EOT'
date,project,task,model,tier,result,secs,tokens
d,p,t,m/a,private,PASS,10,200000
d,p,t,m/b,private,PASS,10,200000
d,p,t,m/c,private,PASS,10,300000
d,p,t,m/r,private,PASS,10,100000
EOT
cat > "$log/calib.csv" <<'EOT'
date,project,monthly_start,monthly_end,tokens_total
d,p,10,12,200000
d,p,12,14,200000
EOT
cat > "$tmp/u.json" <<'EOT'
{"usage":{"rolling":{"percent":10,"resetsAt":"2026-01-01T05:00:00Z"},"weekly":{"percent":30,"resetsAt":"2026-01-05T00:00:00Z"},"monthly":{"percent":32,"resetsAt":"2026-01-21T00:00:00Z"}}}
EOT
cd "$repo" && git init -q && mkdir -p .agent/queue
printf 'DIFFICULTY: easy\nACCEPT: true\n' > .agent/queue/01-x.md
printf 'DIFFICULTY: hard\nACCEPT: true\n' > .agent/queue/02-y.md
printf 'DIFFICULTY: easy\nACCEPT: true\n' > .agent/queue/03-z.md

fail=0
expect() { diff <(printf '%s\n' "$1") "$2" >/dev/null || { echo "FAIL: $3"; diff <(printf '%s\n' "$1") "$2"; fail=1; }; }
run() { AGENT_KIT="$kit" AGENT_KIT_LOG="$log" BUDGET_JSON_FILE="$tmp/u.json" BUDGET_NOW=1767225600 bash "$plan" 2>&1 | tail -n "$1" > "$tmp/out"; }

run 3
expect 'BUDGET OK rolling 10 weekly 30 monthly 32 headroom 4.7
EST 01-x 2.0% | 02-y 3.0% | 03-z 2.0%
RUN NOW 01-x | LATER 02-y 03-z' "$tmp/out" "calibrated batch"

rm "$log/calib.csv"
run 2
expect 'EST unknown (no calibration yet)
RUN NOW 01-x | LATER 02-y 03-z (calibrating)' "$tmp/out" "no calibration"

bash "$real/agent-kit/tests/test_plan.sh" >/dev/null 2>&1 || { echo "FAIL: test_plan.sh"; fail=1; }
[ "$fail" = 0 ] && echo "test_plan_batch: ok"
exit $fail
