#!/bin/bash
# Test agent-kit/report (invoked as: bash agent-kit/report <stats.csv> <audit.jsonl>).
# Writes two fixture files in a mktemp dir, runs the report, and compares
# stdout exactly to the expected text with diff; exits non-zero on mismatch.
# Does NOT create agent-kit/report itself.

set -u
export LC_ALL=C

kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
report="$kit/report"

if [ ! -f "$report" ]; then
  echo "FAIL: missing $report" >&2
  exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/report-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

stats="$tmp/stats.csv"
audit="$tmp/audit.jsonl"

cat > "$stats" <<'EOF'
date,project,task,model,tier,result,secs
2026-11-13T00:00:00Z,p,t1,m/a,private,PASS,10
2026-11-13T00:00:01Z,p,t2,m/a,private,FAIL,20
2026-11-13T00:00:02Z,p,t2,m/b,private,PASS,30
2026-11-13T00:00:03Z,p,t3,m/a,private,FAIL,1
2026-11-13T00:00:04Z,p,t3,m/b,private,FAIL,40
2026-11-13T00:00:05Z,p,t3,m/b,private,RETRY-FAIL,50
2026-11-13T00:00:06Z,p,t4,-,private,SKIPPED,0
EOF

cat > "$audit" <<'EOF'
{"kind":"judge","verdict":"PASS"}
{"kind":"review","verdict":"HONEST"}
{"kind":"review","verdict":"GAMED"}
{"kind":"review","verdict":"INCOMPLETE"}
EOF

cat > "$tmp/expected.txt" <<'EOF'
model m/a tries 2 pass 1 rate 50% median 15s
model m/b tries 3 pass 1 rate 33% median 40s
escalated 1/3 33%
skipped 1
review gamed 1/3 33%
review incomplete 1/3 33%
dropped 1 rows under 3s
EOF

if ! bash "$report" "$stats" "$audit" > "$tmp/actual.txt"; then
  echo "FAIL: $report exited non-zero" >&2
  exit 1
fi

if ! diff -u "$tmp/expected.txt" "$tmp/actual.txt"; then
  echo "FAIL: report stdout differs from expected" >&2
  exit 1
fi

echo "ok: report stdout matches expected"
exit 0
