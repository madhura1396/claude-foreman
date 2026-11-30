#!/bin/bash
# Test the judge's optional per-project setup step: JUDGE_SETUP and JUDGE_EXTRA_PATH
# are read from the BASE commit's .agent/config, run before ACCEPT, and ignored when
# they only exist in the attempt. Local repo and bare mirror only; no model or network.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
judge="$real/agent-kit/judge"
[ -f "$judge" ] || { echo "FAIL: missing $judge" >&2; exit 1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/judge-setup-test.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # LABEL CONDITION-RESULT(0=ok)
  if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi
}

# The judge resolves its env and audit log through $HOME/agent-kit. Use a private
# copy with REVIEW=0 so the review tier never runs (it would need a model).
export HOME="$tmp/home"; mkdir -p "$HOME/agent-kit" "$tmp/cwd"
cp "$real/agent-kit/judge.env" "$HOME/agent-kit/judge.env"
printf 'REVIEW=0\n' >> "$HOME/agent-kit/judge.env"

work="$tmp/work"
/usr/bin/git -c init.defaultBranch=main init -q "$work"
g() { /usr/bin/git -C "$work" -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false "$@"; }

# c0: no .agent/config at all.
echo r > "$work/README.md"; g add -A; g commit -qm base
c0=$(g rev-parse HEAD)

# c1: base config creates tools/bin/mytool and puts that dir on ACCEPT's PATH.
mkdir -p "$work/.agent"
cat > "$work/.agent/config" <<'EOF'
TIER=private
JUDGE_SETUP=mkdir -p tools/bin && printf '#!/bin/sh\necho ok\n' > tools/bin/mytool && chmod +x tools/bin/mytool
JUDGE_EXTRA_PATH=tools/bin
EOF
g add -A; g commit -qm "add judge setup config"
c1=$(g rev-parse HEAD)

# c2: setup command that must fail the attempt with exit 7.
printf 'TIER=private\nJUDGE_SETUP=exit 7\n' > "$work/.agent/config"
g add -A; g commit -qm "setup exits 7"
c2=$(g rev-parse HEAD)

/usr/bin/git clone -q --bare "$work" "$tmp/mirror.git"
mirror="$tmp/mirror.git"
spec="$tmp/spec.md"
printf 'setup task\nACCEPT: mytool | grep -q ok\nDIFFICULTY: easy\n' > "$spec"

run_judge() { # BASE ATTEMPT; sets out, err, rc
  rc=0
  (cd "$tmp/cwd" && bash "$judge" "$spec" "$1" "$2" "$mirror" >"$tmp/out" 2>"$tmp/err") || rc=$?
  out=$(cat "$tmp/out")
  err=$(cat "$tmp/err")
}

# --- case 1: base config runs setup, creates the tool, and EXTRA_PATH finds it
run_judge "$c1" "$c1"
[ "$rc" = 0 ]; check "setup present: judge exits 0 (got $rc)" $?
[ "$out" = PASS ]; check "setup present -> PASS (got '$out')" $?
[ -d "$HOME/.agent-kit/cache/work" ]; check "setup present: AGENT_CACHE created for the project" $?

# --- case 2: no config means no setup and no PATH entry, so ACCEPT cannot run
run_judge "$c0" "$c0"
[ "$rc" = 0 ]; check "no config: judge exits 0 (got $rc)" $?
[ "$out" = FAIL ]; check "no config -> FAIL (got '$out')" $?

# --- case 3: a failing setup command fails the attempt and names its exit code
run_judge "$c2" "$c2"
[ "$rc" = 0 ]; check "setup exit 7: judge exits 0 (got $rc)" $?
[ "$out" = FAIL ]; check "setup exit 7 -> FAIL (got '$out')" $?
case "$err" in *"setup failed (exit 7)"*) r=0;; *) r=1;; esac
check "setup exit 7: 'setup failed (exit 7)' on stderr" $r

# --- case 4: config added only in the attempt commit is not trusted
run_judge "$c0" "$c1"
[ "$rc" = 0 ]; check "attempt-only config: judge exits 0 (got $rc)" $?
[ "$out" = FAIL ]; check "attempt-only config -> FAIL (got '$out')" $?
case "$err" in *"setup failed"*) r=1;; *) r=0;; esac
check "attempt-only config: setup was never run" $r

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
