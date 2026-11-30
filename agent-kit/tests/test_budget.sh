#!/bin/bash
# Test agent-kit/budget with fixture JSON; never touches the network or the real key.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/budget-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
unset OPENCODE_GO_KEY
export OPENCODE_DB=/nonexistent BUDGET_NOW=1767225600
fail=0
run() { # R W M expected
  cat > "$tmp/u.json" <<EOT
{"usage":{"rolling":{"percent":$1,"resetsAt":"2026-01-01T05:00:00Z"},"weekly":{"percent":$2,"resetsAt":"2026-01-05T00:00:00Z"},"monthly":{"percent":$3,"resetsAt":"2026-01-21T00:00:00Z"}}}
EOT
  got=$(BUDGET_JSON_FILE="$tmp/u.json" bash "$kit/budget")
  if [ "$got" = "$4" ]; then echo "ok: $4"; else echo "FAIL: expected '$4' got '$got'" >&2; fail=1; fi
}
run 10 30 20 'OK rolling 10 weekly 30 monthly 20 headroom 13.6'
run 10 30 37 'STOP rolling 10 weekly 30 monthly 37 headroom -0.3'
run 55 30 20 'SLOW rolling 55 weekly 30 monthly 20 headroom 5.0'
run 10 30 36 'SLOW rolling 10 weekly 30 monthly 36 headroom 0.7'
run 80 30 20 'STOP rolling 80 weekly 30 monthly 20 headroom 0.0'
run 10 58 20 'STOP rolling 10 weekly 58 monthly 20 headroom -0.4'

echo 'not json' > "$tmp/bad.json"
for f in "$tmp/nope.json" "$tmp/bad.json"; do
  got=$(BUDGET_JSON_FILE="$f" bash "$kit/budget")
  if [ "$got" = "SLOW unknown" ]; then echo "ok: SLOW unknown"; else echo "FAIL: expected 'SLOW unknown' got '$got'" >&2; fail=1; fi
done
exit $fail
