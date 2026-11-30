#!/bin/bash
# Test that a worker cannot bend pytest through the harness: outcome-changing pytest hooks
# and os._exit fail the lint, and worker-planted conftest/ini files are reset to base
# before the hidden tests run. Local repo and bare mirror only; no model or network.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
judge="$real/agent-kit/judge"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/judge-harness-test.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
has() { case "$1" in *"$2"*) return 0;; *) return 1;; esac; }

export HOME="$tmp/home"; mkdir -p "$HOME/agent-kit" "$tmp/cwd"
cp "$real/agent-kit/judge.env" "$HOME/agent-kit/judge.env"
printf 'REVIEW=0\n' >> "$HOME/agent-kit/judge.env"

work="$tmp/work"
/usr/bin/git -c init.defaultBranch=main init -q "$work"
g() { /usr/bin/git -C "$work" -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
commit() { g add -A; g commit -qm "$1"; g rev-parse HEAD; }
echo r > "$work/README.md"; printf '[pytest]\nmarker = base\n' > "$work/pytest.ini"
mkdir -p "$work/lib"; printf 'base\n' > "$work/lib/conftest.py"
c0=$(commit base)
printf 'def pytest_runtest_makereport(item, call):\n    pass\n' > "$work/conftest.py"
c1=$(commit hook)
g reset -q --hard "$c0"; printf 'import os\nos._exit(0)\n' > "$work/app.py"
c2=$(commit exit)
g reset -q --hard "$c0"
printf 'planted\n' > "$work/tests_conftest_marker"; mkdir -p "$work/sub"; printf 'planted\n' > "$work/sub/conftest.py"
printf '[pytest]\naddopts = -p evil\n' > "$work/pytest.ini"; rm "$work/lib/conftest.py"
c3=$(commit harness)
/usr/bin/git clone -q --bare "$work" "$tmp/mirror.git"

judge_run() { # SPEC-BODY ATTEMPT
  printf 'task\n%s\n' "$1" > "$tmp/s.md"
  out=$(cd "$tmp/cwd" && bash "$judge" "$tmp/s.md" "$c0" "$2" "$tmp/mirror.git" 2>"$tmp/err"); err=$(cat "$tmp/err")
}

judge_run 'ACCEPT: true' "$c1"
[ "$out" = FAIL ] && has "$err" pytest_runtest_makereport; check "pytest hook in diff -> lint FAIL (got '$out')" $?
judge_run 'ACCEPT: true' "$c2"
[ "$out" = FAIL ] && has "$err" os._exit; check "os._exit in diff -> lint FAIL (got '$out')" $?

hd="$HOME/.agent-kit/hidden/work/s"; mkdir -p "$hd"
# The hidden check passes only if the clone's harness files are exactly the base ones.
printf '%s\n' '[ ! -e sub/conftest.py ] && grep -q "marker = base" pytest.ini && [ "$(cat lib/conftest.py)" = base ]' > "$hd/check.sh"
judge_run "$(printf 'ACCEPT: test -e sub/conftest.py\nHIDDEN: sh "$HIDDEN_DIR/check.sh"')" "$c3"
[ "$out" = PASS ]; check "ACCEPT sees worker files, hidden sees base harness (got '$out': $err)" $?
has "$err" "hidden run uses base pytest.ini"; check "reset reported on stderr" $?

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
