#!/bin/bash
# Test agent-kit/claude-usage with fixture transcripts; no network.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/cu-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail=0
mkdir -p "$tmp/p1" "$tmp/p2"
cat > "$tmp/p1/s1.jsonl" <<'EOT'
{"type":"assistant","timestamp":"2025-12-31T23:00:00Z","message":{"id":"m1","usage":{"input_tokens":10,"cache_creation_input_tokens":100,"output_tokens":5,"cache_read_input_tokens":9999}}}
{"type":"assistant","timestamp":"2025-12-31T23:00:00Z","message":{"id":"m1","usage":{"input_tokens":10,"cache_creation_input_tokens":100,"output_tokens":5,"cache_read_input_tokens":9999}}}
{"type":"assistant","timestamp":"2025-12-31T20:00:00Z","message":{"id":"m2","usage":{"input_tokens":1,"cache_creation_input_tokens":0,"output_tokens":1}}}
{"type":"user","timestamp":"2025-12-31T23:30:00Z","message":{"id":"u1","usage":{"input_tokens":777,"output_tokens":777}}}
this is not json
EOT
cat > "$tmp/p2/s2.jsonl" <<'EOT'
{"type":"assistant","timestamp":"2025-12-28T00:00:00Z","message":{"id":"m3","usage":{"input_tokens":50,"output_tokens":50}}}
{"type":"assistant","timestamp":"2025-12-20T00:00:00Z","message":{"id":"m4","usage":{"input_tokens":1000,"output_tokens":1000}}}
EOT
export CLAUDE_USAGE_NOW=1767225600
check() { if [ "$1" = "$2" ]; then echo "ok: $2"; else echo "FAIL: expected '$2' got '$1'" >&2; fail=1; fi; }
check "$(CLAUDE_PROJECTS_DIR="$tmp" bash "$kit/claude-usage")" 'CLAUDE 5h 117 week 217'
check "$(CLAUDE_PROJECTS_DIR="$tmp/nope" bash "$kit/claude-usage")" 'CLAUDE unknown'
exit $fail
