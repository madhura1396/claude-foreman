#!/bin/bash
# Test agent-kit/agent-plan: routing and token estimate per queued spec, read-only.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
plan="$real/agent-kit/agent-plan"
unset OPENCODE_GO_KEY; export OPENCODE_DB=/nonexistent
[ -f "$plan" ] || { echo "FAIL: missing $plan" >&2; exit 1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/plan-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"   # hidden-test dirs are looked up under $HOME/.agent-kit/hidden
kit="$tmp/kit"; log="$tmp/log"; repo="$tmp/repo"; mkdir -p "$kit" "$log" "$repo"
printf '%s\n' m/a m/b '# hard-from' m/c '# retry-with' m/r '# review-with' m/v > "$kit/models.txt"
cat > "$log/stats.csv" <<'EOT'
date,project,task,model,tier,result,secs,tokens
d,p,t,m/a,private,PASS,1,1000
d,p,t,m/a,private,PASS,1,3000
d,p,t,m/a,private,PASS,1,2000
d,p,t,m/b,private,PASS,1,5000
d,p,t,m/c,private,PASS,1,8000
d,p,t,m/a,private,PASS,1
EOT
cd "$repo" && git init -q && mkdir -p .agent/queue
printf 'DIFFICULTY: easy\nACCEPT: true\n' > .agent/queue/01-x.md
printf 'DIFFICULTY: hard\nACCEPT: true\n' > .agent/queue/02-y.md
git add -A && git -c user.name=t -c user.email=t@t commit -qm init

fail=0
expect() { diff <(printf '%s\n' "$1") "$2" >/dev/null || { echo "FAIL: $3"; diff <(printf '%s\n' "$1") "$2"; fail=1; }; }

AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
expect 'PLAN 01-x | easy | m/a -> m/b -> retry m/r | first 2000 | max 7000 | no data: m/r
PLAN 02-y | hard | m/c -> retry m/r | first 8000 | max 8000 | no data: m/r
WARN 02-y: no HIDDEN tests; only worker-written tests check edge cases
WARN 02-y: PROTECT holds no committed test file; write the contract test first
TOTAL first 10000 | max 15000
BUDGET unknown (no key)' "$tmp/out" "plan output"

# per-project medians: this project's ("repo") m/a rows median 40000, other projects' median 9000;
# with >=3 rows for the project the plan must use 40000 instead of the all-rows median
cat >> "$log/stats.csv" <<'EOT'
d,repo,t,m/a,private,PASS,1,40000
d,repo,t,m/a,private,PASS,1,38000
d,repo,t,m/a,private,PASS,1,42000
d,other,t,m/a,private,PASS,1,9000
d,other,t,m/a,private,PASS,1,8000
d,other,t,m/a,private,PASS,1,10000
EOT
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
expect 'PLAN 01-x | easy | m/a -> m/b -> retry m/r | first 40000 | max 45000 | no data: m/r
PLAN 02-y | hard | m/c -> retry m/r | first 8000 | max 8000 | no data: m/r
WARN 02-y: no HIDDEN tests; only worker-written tests check edge cases
WARN 02-y: PROTECT holds no committed test file; write the contract test first
TOTAL first 48000 | max 53000
BUDGET unknown (no key)' "$tmp/out" "plan per-project output"

# hidden tests: a HIDDEN line whose dir is missing or empty warns; one with files does not
# override: the plan must say OFF and run everything; a manager that sees STOP waits forever
AGENT_BUDGET_OFF=1 AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" 2>&1 | tail -2 > "$tmp/out"
expect 'BUDGET OFF (AGENT_BUDGET_OFF=1 override)
RUN NOW 01-x 02-y' "$tmp/out" "budget override in plan"
mkdir -p "$HOME/.agent-kit" && touch "$HOME/.agent-kit/budget-off"
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" 2>&1 | tail -2 > "$tmp/out"
expect 'BUDGET OFF (AGENT_BUDGET_OFF=1 override)
RUN NOW 01-x 02-y' "$tmp/out" "persistent budget-off file overrides the plan"
rm "$HOME/.agent-kit/budget-off"

rm .agent/queue/*.md
printf 'DIFFICULTY: medium\nACCEPT: true\nHIDDEN: true\n' > .agent/queue/03-h.md
printf 'DIFFICULTY: hard\nACCEPT: true\nHIDDEN: true\n' > .agent/queue/04-k.md
mkdir -p "$HOME/.agent-kit/hidden/repo/04-k"
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
grep -qx "WARN 03-h: HIDDEN dir missing or empty: $HOME/.agent-kit/hidden/repo/03-h" "$tmp/out" || { echo "FAIL: HIDDEN dir missing warn"; fail=1; }
grep -qx "WARN 04-k: HIDDEN dir missing or empty: $HOME/.agent-kit/hidden/repo/04-k" "$tmp/out" || { echo "FAIL: HIDDEN dir empty warn"; fail=1; }
touch "$HOME/.agent-kit/hidden/repo/04-k/test_a.py"
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
grep -q 'WARN 04-k: HIDDEN' "$tmp/out" && { echo "FAIL: HIDDEN dir with files must not warn"; fail=1; }
grep -q 'no HIDDEN tests' "$tmp/out" && { echo "FAIL: specs with HIDDEN must not get the no-HIDDEN warn"; fail=1; }
grep -q 'WARN 03-h: PROTECT holds no committed test file' "$tmp/out" || { echo "FAIL: medium spec without protected test must warn"; fail=1; }

# a committed test file in PROTECT silences the contract warning; an uncommitted one does not
mkdir -p tests && touch tests/test_k.py && git add tests && git -c user.name=t -c user.email=t@t commit -qm t
printf 'DIFFICULTY: hard\nACCEPT: true\nHIDDEN: true\nPROTECT: tests/test_k.py\n' > .agent/queue/04-k.md
printf 'DIFFICULTY: hard\nACCEPT: true\nHIDDEN: true\nPROTECT: tests/test_new.py\n' > .agent/queue/05-n.md
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
grep -q 'WARN 04-k: PROTECT' "$tmp/out" && { echo "FAIL: committed protected test must not warn"; fail=1; }
grep -q 'WARN 05-n: PROTECT holds no committed test file' "$tmp/out" || { echo "FAIL: uncommitted protected test must warn"; fail=1; }

# RISK: low (UI/content) skips both deep-test warnings; a medium logic spec still gets them
printf 'DIFFICULTY: medium\nACCEPT: true\nRISK: low\n' > .agent/queue/06-ui.md
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
grep -q 'WARN 06-ui' "$tmp/out" && { echo "FAIL: RISK: low spec must not warn"; fail=1; }
grep -q 'WARN 05-n: PROTECT' "$tmp/out" || { echo "FAIL: RISK: low must not silence other specs"; fail=1; }
rm .agent/queue/06-ui.md

# recency: 8 old small rows then 7 new large ones; the last 10 have median 50000 (all-time: 1000)
rm .agent/queue/*.md
printf 'DIFFICULTY: hard\nACCEPT: true\nHIDDEN: true\nPROTECT: tests/test_k.py\n' > .agent/queue/07-r.md
for i in 1 2 3 4 5 6 7 8; do echo "d,repo,t,m/c,private,PASS,1,1000" >> "$log/stats.csv"; done
for i in 1 2 3 4 5 6 7; do echo "d,repo,t,m/c,private,PASS,1,50000" >> "$log/stats.csv"; done
echo "d,repo,t,m/c,private,SKIPPED,1,0" >> "$log/stats.csv"
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
grep -q '^PLAN 07-r | hard | m/c -> retry m/r | first 50000 ' "$tmp/out" || { echo "FAIL: recent median"; cat "$tmp/out"; fail=1; }

rm .agent/queue/*.md
AGENT_KIT="$kit" AGENT_KIT_LOG="$log" bash "$plan" > "$tmp/out" 2>&1
expect 'QUEUE EMPTY' "$tmp/out" "empty queue"
[ "$fail" = 0 ] && echo "test_plan: ok"
exit $fail
