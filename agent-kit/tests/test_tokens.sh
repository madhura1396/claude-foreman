#!/bin/bash
# Test agent-kit/tokens: sums step_finish tokens of an OpenCode JSON log.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/tokens-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "FAIL: $1 expected '$2' got '$3'" >&2; fail=1; fi
}

cat > "$tmp/a.log" <<'EOT'
{"type":"step_start","part":{"type":"step-start"}}
{"type":"step_finish","part":{"type":"step-finish","tokens":{"input":6895,"output":3,"reasoning":11,"cache":{"read":1664,"write":0}},"cost":0}}
{"type":"text","part":{"type":"text","text":"hello"}}
Error: boom
{"type":"step_finish","part":{"type":"step-finish","tokens":{"input":100,"output":20,"cache":{"read":0,"write":0}},"cost":0}}
EOT
: > "$tmp/empty.log"

check "mixed log" 7029 "$(bash "$kit/tokens" "$tmp/a.log")"
check "empty file" 0 "$(bash "$kit/tokens" "$tmp/empty.log")"
check "missing file" 0 "$(bash "$kit/tokens" "$tmp/nope.log")"
exit $fail
