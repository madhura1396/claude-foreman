#!/bin/bash
# Test agent-manager with a stub `claude`: lean flags are passed, the cost summary is printed,
# and it runs under macOS bash 3.2 with no AGENT_MANAGER_MODEL (empty array under set -u).
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/manager-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
export GIT_CEILING_DIRECTORIES="$tmp" HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/bin"
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
cat > "$tmp/bin/claude" <<'EOS'
#!/bin/bash
printf '%s\n' "$@" > "$STUB_ARGS"
echo '{"type":"assistant","message":{"id":"m1","content":[]}}'
echo '{"type":"assistant","message":{"id":"m2","content":[]}}'
echo '{"type":"result","result":"built it","total_cost_usd":0.12,"usage":{"input_tokens":10,"cache_creation_input_tokens":1000,"cache_read_input_tokens":20000,"output_tokens":500}}'
echo '{"type":"result","result":"resumed","total_cost_usd":0.24,"usage":{"input_tokens":1,"output_tokens":5},"modelUsage":{"m":{"inputTokens":20,"cacheCreationInputTokens":2000,"cacheReadInputTokens":40000,"outputTokens":1000}}}'
EOS
chmod +x "$tmp/bin/claude"; export PATH="$tmp/bin:$PATH" STUB_ARGS="$tmp/args"
r="$tmp/r"; mkdir -p "$r/.claude"; git -c init.defaultBranch=main init -q "$r"; echo '{}' > "$r/.claude/settings.json"
unset AGENT_MANAGER_MODEL
out=$(cd "$r" && /bin/bash "$kit/agent-manager" "make a thing" 2>&1); rc=$?
[ "$rc" = 0 ]; check "exit 0 (got $rc): $out" $?
case "$out" in *"resumed"*"MANAGER 2 Claude calls | 12k input-eq tokens (1.0k written) | \$0.24"*) x=0;; *) x=1;; esac; check "summary counts the whole session from the last result's modelUsage: $out" $x
for f in --strict-mcp-config --plugin-dir project,local; do grep -qx -- "$f" "$tmp/args"; check "passes $f" $?; done
grep -q 'agent-run --ship' "$tmp/args"; check "prompt names --ship" $?
grep -qx -- --model "$tmp/args"; [ $? != 0 ]; check "no --model by default" $?
out=$(cd "$tmp" && mkdir -p nogit && cd nogit && /bin/bash "$kit/agent-manager" "x" 2>&1); rc=$?
[ "$rc" = 2 ]; check "refuses outside a repo" $?
[ "$fails" = 0 ] && echo "test_manager: ok"
exit $fails
