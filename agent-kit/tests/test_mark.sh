#!/bin/bash
# Test claude-usage --total and agent-mark: exact phase deltas from a fixture Claude log.
set -u
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/mark-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
export CLAUDE_PROJECTS_DIR="$tmp/claude" AGENT_KIT="$kit" AGENT_KIT_LOG="$tmp/log"
mkdir -p "$CLAUDE_PROJECTS_DIR/p" "$tmp/log" "$tmp/repo"; git -C "$tmp/repo" init -q
f="$CLAUDE_PROJECTS_DIR/p/s.jsonl"
line() { printf '{"type":"assistant","timestamp":"2026-01-0%sT00:00:00Z","message":{"id":"%s","usage":{"input_tokens":%s,"output_tokens":%s}}}\n' "$1" "$2" "$3" "$4" >> "$f"; }
line 1 a 100 10; line 1 a 100 10   # duplicate message id counted once
[ "$(bash "$kit/claude-usage" --total)" = "CLAUDE total 110" ]; check "total counts each message once" $?
cd "$tmp/repo"
bash "$kit/agent-mark" spec-start
line 2 b 1000 200
bash "$kit/agent-mark" run-start
line 3 c 5 5
bash "$kit/agent-mark" run-end
out=$(bash "$kit/agent-mark" --show)
case "$out" in *"spec-start -> run-start: 1200"*) x=0;; *) x=1;; esac; check "spec phase delta ($out)" $x
case "$out" in *"run-start -> run-end: 10"*) x=0;; *) x=1;; esac; check "run phase delta" $x
grep -q ',repo,spec-start,110$' "$tmp/log/claude.csv"; check "csv row has project and total" $?
CLAUDE_PROJECTS_DIR="$tmp/none" bash "$kit/agent-mark" x; [ "$(wc -l < "$tmp/log/claude.csv")" -eq 3 ]; check "no logs: nothing recorded" $?
# session-size guard: the newest transcript's last turn decides; a small one is silent
g="$CLAUDE_PROJECTS_DIR/p/big.jsonl"
printf '{"type":"assistant","timestamp":"2026-01-04T00:00:00Z","message":{"id":"d","usage":{"input_tokens":5,"cache_read_input_tokens":200000,"cache_creation_input_tokens":1000,"output_tokens":5}}}\n' > "$g"
[ "$(bash "$kit/claude-usage" --context)" = "CLAUDE context 201005" ]; check "context = input + cache read + cache write" $?
out=$(bash "$kit/agent-mark" spec-start); case "$out" in "WARN session context 201k"*) x=0;; *) x=1;; esac; check "large session warns ($out)" $x
out=$(AGENT_CTX_WARN=300000 bash "$kit/agent-mark" spec-start); [ -z "$out" ]; check "under the limit: silent" $?
printf '{"type":"assistant","timestamp":"2026-01-05T00:00:00Z","message":{"id":"e","usage":{"input_tokens":5,"output_tokens":5}}}\n' >> "$g"
out=$(bash "$kit/agent-mark" spec-start); [ -z "$out" ]; check "latest turn wins, small session silent" $?
[ "$fails" = 0 ] || exit 1
echo PASS
