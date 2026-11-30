#!/bin/bash
# Test agent-kit/hooks/block-edit: which Edit/Write paths Claude may touch directly.
set -u
real=$(cd "$(dirname "$0")/../.." && pwd -P)
hook="$real/agent-kit/hooks/block-edit"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/block-edit-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; unset AGENT_KIT_ALLOW_EDIT
fail=0
want() { # EXIT PATH
  printf '{"tool_input":{"file_path":"%s"}}' "$2" | bash "$hook" 2>/dev/null; r=$?
  [ "$r" = "$1" ] || { echo "FAIL: $2 -> $r, want $1"; fail=1; }
}
want 0 "$HOME/.agent-kit/hidden/p/s/test_x.py"
want 2 "$HOME/.agent-kit/hiddenx/a.py"
want 2 "/opt/repo/.agent-kit/hidden/a.py"
want 0 "$HOME/.agent-kit/ref/p/mcp_server/tools/positions.py"
want 0 "/opt/repo/.gitignore"
want 2 "/opt/repo/.gitignore.py"
want 0 "$HOME/opencode-anthropic-agent/agent-kit/judge"
want 0 "$HOME/agent-kit/judge"
want 2 "$HOME/opencode-anthropic-agentx/judge"
want 2 "$HOME/spend/spend/money.py"
want 2 "/opt/repo/src/a.py"
want 0 "/opt/repo/README.md"
want 0 "/opt/repo/tests/test_money.py"
want 0 "/opt/repo/pkg/money_test.go"
want 0 "/opt/repo/web/app.test.ts"
want 0 "/opt/repo/web/app.spec.js"
want 0 "/opt/repo/web/__tests__/app.js"
want 0 "/opt/repo/conftest.py"
want 2 "/opt/repo/test_helpers/real_code.py"
want 2 "/opt/repo/src/contest.py"
want 2 "/opt/repo/src/latest.py"
want 0 "/opt/repo/.agent/queue/01.md"
printf '' | bash "$hook" 2>/dev/null || { echo "FAIL: empty input must be allowed"; fail=1; }
[ "$fail" = 0 ] && echo "test_block_edit: ok"
exit $fail
