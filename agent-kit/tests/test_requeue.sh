#!/bin/bash
# Test agent-requeue: move back, rename with hidden copy and DEPENDS rewrite, transitive --deps.
set -u
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/requeue-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
export HOME="$tmp/home"
r="$tmp/proj"; mkdir -p "$r/.agent/failed" "$r/.agent/queue"; git -c init.defaultBranch=main init -q "$r"; cd "$r"
printf 'x\nDEPENDS: 01-base\n' > .agent/failed/31-cli.md
printf 'y\nDEPENDS: 31-cli 05-other\n' > .agent/failed/40-ui.md
printf 'z\nDEPENDS: 40-ui\n' > .agent/failed/41-serve.md
printf 'w\nDEPENDS: 31-clix\n' > .agent/failed/50-unrelated.md
printf 'q\nDEPENDS: 31-cli\n' > .agent/queue/60-queued.md
mkdir -p "$HOME/.agent-kit/hidden/proj/31-cli"; echo h > "$HOME/.agent-kit/hidden/proj/31-cli/t.py"
out=$(bash "$kit/agent-requeue" 31-cli --as 33-cli --deps 2>&1)
[ -f .agent/queue/33-cli.md ] && [ ! -e .agent/failed/31-cli.md ]; check "renamed into the queue" $?
[ -f "$HOME/.agent-kit/hidden/proj/33-cli/t.py" ]; check "hidden tests copied to the new name" $?
grep -qx 'DEPENDS: 33-cli 05-other' .agent/queue/40-ui.md; check "DEPENDS rewritten in a failed dependent ($(grep DEPENDS .agent/queue/40-ui.md 2>/dev/null))" $?
grep -qx 'DEPENDS: 33-cli' .agent/queue/60-queued.md; check "DEPENDS rewritten in a queued spec" $?
[ -f .agent/queue/40-ui.md ] && [ -f .agent/queue/41-serve.md ]; check "--deps requeues direct and transitive dependents" $?
[ -f .agent/failed/50-unrelated.md ] && grep -qx 'DEPENDS: 31-clix' .agent/failed/50-unrelated.md; check "similar names untouched" $?
bash "$kit/agent-requeue" 99-none >/dev/null 2>&1; [ $? = 2 ]; check "missing spec exits 2" $?
[ "$fails" = 0 ] || { echo "$out"; exit 1; }
echo PASS
