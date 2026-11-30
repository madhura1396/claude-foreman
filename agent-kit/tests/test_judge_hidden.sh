#!/bin/bash
# Test the judge's hidden holdout tests: a spec's HIDDEN command runs after ACCEPT passes,
# from ~/.agent-kit/hidden/<project>/<spec>/, and its output never reaches the worker.
# Local repo and bare mirror only; no model or network.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
judge="$real/agent-kit/judge"
[ -f "$judge" ] || { echo "FAIL: missing $judge" >&2; exit 1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/judge-hidden-test.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # LABEL CONDITION-RESULT(0=ok)
  if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi
}
has() { case "$1" in *"$2"*) return 0;; *) return 1;; esac; }

# Private HOME with REVIEW=0 so the review tier never runs (it would need a model).
export HOME="$tmp/home"; mkdir -p "$HOME/agent-kit" "$tmp/cwd"
cp "$real/agent-kit/judge.env" "$HOME/agent-kit/judge.env"
printf 'REVIEW=0\n' >> "$HOME/agent-kit/judge.env"
audit="$HOME/agent-kit/audit.jsonl"

work="$tmp/work"
/usr/bin/git -c init.defaultBranch=main init -q "$work"
g() { /usr/bin/git -C "$work" -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
echo r > "$work/README.md"; g add -A; g commit -qm base
c0=$(g rev-parse HEAD)
# c1: a worker commits its own .hidden/check.sh that always passes.
mkdir -p "$work/.hidden"; printf 'exit 0\n' > "$work/.hidden/check.sh"; g add -A; g commit -qm planted
c1=$(g rev-parse HEAD)
/usr/bin/git clone -q --bare "$work" "$tmp/mirror.git"
mirror="$tmp/mirror.git"

hroot="$HOME/.agent-kit/hidden/work"   # project = basename of the mirror's origin
marker="$tmp/hidden-ran"

run() { # NAME ACCEPT HIDDEN(or empty) CHECK-BODY(or empty: no dir) [ATTEMPT]; sets out err
  local name=$1 accept=$2 hid=$3 body=$4 attempt=${5:-$c0}
  spec="$tmp/$name.md"
  { printf 'task\nACCEPT: %s\nDIFFICULTY: medium\n' "$accept"; [ -z "$hid" ] || printf 'HIDDEN: %s\n' "$hid"; } > "$spec"
  rm -rf "${hroot:?}/$name" "$marker"
  if [ -n "$body" ]; then mkdir -p "$hroot/$name"; printf '%s\n' "$body" > "$hroot/$name/check.sh"; fi
  (cd "$tmp/cwd" && bash "$judge" "$spec" "$c0" "$attempt" "$mirror" >"$tmp/out" 2>"$tmp/err")
  out=$(cat "$tmp/out"); err=$(cat "$tmp/err")
}
H='sh "$HIDDEN_DIR/check.sh"'

# 1. no HIDDEN line: unchanged behaviour, no hidden audit row
run plain true "" ""
[ "$out" = PASS ]; check "no HIDDEN -> PASS (got '$out')" $?
grep -q '"kind":"hidden"' "$audit" 2>/dev/null; [ $? != 0 ]; check "no HIDDEN: no hidden audit row" $?

# 2. passing hidden check
run pass true "$H" 'exit 0'
[ "$out" = PASS ]; check "hidden passes -> PASS (got '$out')" $?

# 3. failing hidden check: FAIL, output withheld, manager log has it
run secret true "$H" 'echo SECRET-CASE-42; echo SECRET-CASE-42 >&2; exit 3'
[ "$out" = FAIL ]; check "hidden fails -> FAIL (got '$out')" $?
has "$err" "hidden check failed (exit 3)"; check "hidden fails: reason on stderr" $?
has "$out$err" SECRET-CASE-42; [ $? != 0 ]; check "hidden output not leaked to stdout/stderr" $?
has "$err" check.sh; [ $? != 0 ]; check "hidden file names not leaked" $?
grep -q SECRET-CASE-42 "$hroot/secret.last.log" 2>/dev/null; check "hidden output in manager log" $?

# 4. missing and empty hidden dir
run missing true "$H" ""
[ "$out" = FAIL ] && has "$err" "hidden tests missing"; check "missing dir -> FAIL, 'hidden tests missing'" $?
mkdir -p "$hroot/empty"
spec="$tmp/empty.md"; printf 'task\nACCEPT: true\nHIDDEN: %s\n' "$H" > "$spec"
out=$(cd "$tmp/cwd" && bash "$judge" "$spec" "$c0" "$c0" "$mirror" 2>"$tmp/err"); err=$(cat "$tmp/err")
[ "$out" = FAIL ] && has "$err" "hidden tests missing"; check "empty dir -> FAIL, 'hidden tests missing'" $?

# 5. ACCEPT cannot see hidden files
run blind 'test ! -e .hidden' "$H" 'exit 0'
[ "$out" = PASS ]; check "ACCEPT runs before hidden files exist (got '$out')" $?

# 6. ACCEPT fails: hidden never runs
run nohid false "$H" "touch '$marker'; exit 0"
[ "$out" = FAIL ]; check "ACCEPT fails -> FAIL (got '$out')" $?
[ ! -e "$marker" ]; check "ACCEPT fails: hidden check not run" $?

# 7. a worker-committed .hidden is replaced by the real one
run planted true "$H" 'exit 1' "$c1"
[ "$out" = FAIL ]; check "planted .hidden ignored -> FAIL (got '$out')" $?

# 8. audit rows
n=$(grep -c '"kind":"hidden"' "$audit" 2>/dev/null || true)
[ "${n:-0}" -ge 2 ]; check "hidden audit rows written (got ${n:-0})" $?
grep '"kind":"hidden"' "$audit" | grep -q '"verdict":"FAIL"'; check "failing hidden run audited as FAIL" $?

# 9. agent-run mirror name wins over an origin that points at a temporary worktree
/usr/bin/git clone -q --bare "$work" "$tmp/spendy-1a2b3c4d.git"
/usr/bin/git -C "$tmp/spendy-1a2b3c4d.git" remote set-url origin "$tmp/agent-par.XyZ12345"
mkdir -p "$HOME/.agent-kit/hidden/spendy/real"; printf 'exit 0\n' > "$HOME/.agent-kit/hidden/spendy/real/check.sh"
spec="$tmp/real.md"; printf 'task\nACCEPT: true\nHIDDEN: %s\n' "$H" > "$spec"
out=$(cd "$tmp/cwd" && bash "$judge" "$spec" "$c0" "$c0" "$tmp/spendy-1a2b3c4d.git" 2>"$tmp/err"); err=$(cat "$tmp/err")
[ "$out" = PASS ]; check "project from agent-run mirror name, not worktree origin (got '$out': $err)" $?

# 10. REVIEW=1: protected test + hidden pass skips the review model; without a protected test it would review
printf 'REVIEW=1\n' >> "$HOME/agent-kit/judge.env"
mkdir -p "$work/tests"; echo t > "$work/tests/test_x.py"; g add -A; g commit -qm tests
c2=$(g rev-parse HEAD)
/usr/bin/git -C "$tmp/spendy-1a2b3c4d.git" fetch -q "$work" "+refs/heads/*:refs/heads/*"
mkdir -p "$HOME/.agent-kit/hidden/spendy/rev"; printf 'exit 0\n' > "$HOME/.agent-kit/hidden/spendy/rev/check.sh"
spec="$tmp/rev.md"; printf 'task\nACCEPT: true\nHIDDEN: %s\nPROTECT: tests/test_x.py\nDIFFICULTY: hard\n' "$H" > "$spec"
out=$(cd "$tmp/cwd" && bash "$judge" "$spec" "$c2" "$c2" "$tmp/spendy-1a2b3c4d.git" 2>"$tmp/err"); err=$(cat "$tmp/err")
[ "$out" = PASS ] && has "$err" "review skipped (protected contract and hidden tests passed)"; check "review skipped after contract + hidden pass (got '$out': $err)" $?

# 11. REVIEW=1: a test-writer attempt (only test files changed) skips the review model
echo u > "$work/tests/test_y.py"; g add -A; g commit -qm testwriter
c3=$(g rev-parse HEAD)
/usr/bin/git -C "$tmp/spendy-1a2b3c4d.git" fetch -q "$work" "+refs/heads/*:refs/heads/*"
spec="$tmp/tw.md"; printf 'task\nACCEPT: true\nTOUCHES: tests/test_y.py\nDIFFICULTY: easy\n' > "$spec"
out=$(cd "$tmp/cwd" && bash "$judge" "$spec" "$c2" "$c3" "$tmp/spendy-1a2b3c4d.git" 2>"$tmp/err"); err=$(cat "$tmp/err")
[ "$out" = PASS ] && has "$err" "review skipped (test-writer: only test files changed)"; check "test-writer attempt skips review (got '$out': $err)" $?

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
