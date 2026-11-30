#!/bin/bash
# Test agent-kit/report with RETRY-PASS, TIMEOUT, STALL and 8-field rows.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/report-results.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/stats.csv" <<'EOT'
date,project,task,model,tier,result,secs,tokens
2026-11-13T00:00:00Z,p,t1,m/a,private,PASS,10,100
2026-11-13T00:00:01Z,p,t2,m/a,private,TIMEOUT,300,0
2026-11-13T00:00:02Z,p,t2,m/c,private,RETRY-PASS,20,50
2026-11-13T00:00:03Z,p,t3,m/b,private,STALL,180,0
2026-11-13T00:00:04Z,p,t3,m/b,private,FAIL,10,5
EOT
: > "$tmp/audit.jsonl"
cat > "$tmp/expected.txt" <<'EOT'
model m/c tries 1 pass 1 rate 100% median 20s
model m/a tries 2 pass 1 rate 50% median 155s
model m/b tries 1 pass 0 rate 0% median 10s
escalated 1/3 33%
skipped 0
stalled 1
EOT
bash "$kit/report" "$tmp/stats.csv" "$tmp/audit.jsonl" | head -6 > "$tmp/actual.txt"
if diff -u "$tmp/expected.txt" "$tmp/actual.txt"; then echo "ok: results report"; else echo "FAIL" >&2; exit 1; fi
