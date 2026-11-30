#!/bin/bash
# Test agent-kit/route: cost-per-success ordering and the escalation cut; no network.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
route="$real/agent-kit/route"
unset OPENCODE_GO_KEY; export OPENCODE_DB=/nonexistent
[ -f "$route" ] || { echo "FAIL: missing $route" >&2; exit 1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/route-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; log="$tmp/log"; repo="$tmp/repo"; mkdir -p "$kit" "$log" "$repo"
cp "$real/agent-kit/budget" "$kit/budget"
printf '%s\n' m/a m/b m/c '# retry-with' m/r > "$kit/models.txt"
cat > "$log/calib.csv" <<'EOT'
date,project,monthly_start,monthly_end,tokens_total
d,p,10,12,200000
d,p,12,14,200000
EOT
{ echo 'date,project,task,model,tier,result,secs,tokens'
  echo d,p,t,m/a,private,PASS,10,200000; for i in 1 2 3; do echo d,p,t,m/a,private,FAIL,10,200000; done
  echo d,p,t,m/b,private,PASS,10,50000; echo d,p,t,m/b,private,FAIL,10,50000
  echo d,p,t,m/c,private,PASS,10,100000; } > "$log/stats.csv"
cat > "$tmp/u.json" <<'EOT'
{"usage":{"rolling":{"percent":10,"resetsAt":"2026-01-01T05:00:00Z"},"weekly":{"percent":30,"resetsAt":"2026-01-05T00:00:00Z"},"monthly":{"percent":20,"resetsAt":"2026-01-21T00:00:00Z"}}}
EOT
cd "$repo" && git init -q && mkdir -p .agent/queue
printf 'DIFFICULTY: easy\nACCEPT: true\n' > .agent/queue/01-x.md

fail=0
case_() { # name expected [config line]
  if [ -n "${3:-}" ]; then echo "$3" > .agent/config; else rm -f .agent/config; fi
  got=$(AGENT_KIT="$kit" AGENT_KIT_LOG="$log" BUDGET_JSON_FILE="$tmp/u.json" BUDGET_NOW=1767225600 bash "$route" .agent/queue/01-x.md 2>&1)
  [ "$got" = "$2" ] && echo "ok: $1" || { echo "FAIL: $1"; diff <(echo "$2") <(echo "$got"); fail=1; }
}
case_ "X=2" '# X=2.0
m/b
m/c' ESCALATION_COST=2
case_ "X=20" '# X=20.0
m/b
m/c
m/a' ESCALATION_COST=20
case_ "adaptive X" '# X=8.2
m/b
m/c
m/a'
rm "$log/calib.csv"
case_ "no calibration" '# X=2.0 (list order)
m/a
m/b
m/c' ESCALATION_COST=2

# per-project token medians: under the old global median, m/b = 50000 tokens
# (90000,90000,90000 from p and 10000,10000,10000 from q) ranks first; scoped to
# project p its median is 90000, so m/c (cost 1) now ranks ahead of m/b (cost 0.9)
log2="$tmp/log2"; mkdir -p "$log2"
cat > "$log2/calib.csv" <<'EOT'
date,project,monthly_start,monthly_end,tokens_total
d,p,10,12,200000
d,p,12,14,200000
EOT
cat > "$log2/stats.csv" <<'EOT'
date,project,task,model,tier,result,secs,tokens
d,p,t,m/a,private,PASS,10,200000
d,p,t,m/a,private,FAIL,10,200000
d,p,t,m/a,private,FAIL,10,200000
d,p,t,m/a,private,FAIL,10,200000
d,p,t,m/b,private,PASS,10,90000
d,p,t,m/b,private,FAIL,10,90000
d,p,t,m/b,private,FAIL,10,90000
d,p,t,m/c,private,PASS,10,100000
d,q,t,m/b,private,PASS,10,10000
d,q,t,m/b,private,PASS,10,10000
d,q,t,m/b,private,PASS,10,10000
EOT
echo 'ESCALATION_COST=20' > .agent/config
want='# X=20.0
m/c
m/b
m/a'
got=$(AGENT_PROJECT=p AGENT_KIT="$kit" AGENT_KIT_LOG="$log2" BUDGET_JSON_FILE="$tmp/u.json" BUDGET_NOW=1767225600 bash "$route" .agent/queue/01-x.md 2>&1)
if [ "$got" = "$want" ]; then echo "ok: per-project median order"; else echo "FAIL: per-project median order"; diff <(echo "$want") <(echo "$got"); fail=1; fi
exit $fail
