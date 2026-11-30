#!/bin/bash
# Test agent-contract-check on a fixture repo with no model and no network.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ccheck-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
has() { case "$1" in *"$2"*) return 0;; *) return 1;; esac; }
export HOME="$tmp/home"; mkdir -p "$HOME/agent-kit" "$HOME/.agent-kit/tmp"
cp "$real/agent-kit/judge.env" "$HOME/agent-kit/judge.env"
export AGENT_KIT="$real/agent-kit"

r="$tmp/calc"; mkdir -p "$r/tests" "$r/.agent/queue"; git -c init.defaultBranch=main init -q "$r"
cd "$r"; git config user.email t@example.com; git config user.name T; git config commit.gpgsign false
printf 'TIER=private\n' > .agent/config
cat > tests/check_add.sh <<'X'
. ./lib.sh && [ "$(add 2 3)" = 5 ]
X
cat > tests/check_broken.sh <<'X'
python3 -c "def broken(:"
X
echo 'existing() { :; }' > old.sh
git add -A; git commit -qm init
H='sh "$HIDDEN_DIR/h.sh"'
q=.agent/queue
printf 'add\nACCEPT: sh tests/check_add.sh\nHIDDEN: %s\nPROTECT: tests/check_add.sh\nDIFFICULTY: medium\nTOUCHES: lib.sh\n' "$H" > $q/01-add.md
printf 'broken\nACCEPT: sh tests/check_broken.sh\nDIFFICULTY: easy\nTOUCHES: x.sh\n' > $q/02-broken.md
printf 'done\nACCEPT: sh old.sh\nDIFFICULTY: easy\n' > $q/03-done.md
printf 'nohidden\nACCEPT: sh tests/check_add.sh\nDIFFICULTY: hard\n' > $q/04-nohidden.md
printf 'protect\nACCEPT: sh tests/check_add.sh\nPROTECT: tests/later.sh lib.sh\nDIFFICULTY: easy\nDEPENDS: 01-add\n' > $q/05-protect.md
mkdir -p "$HOME/.agent-kit/hidden/calc/01-add"
echo '. ./lib.sh && [ "$(add 10 5)" = 15 ]' > "$HOME/.agent-kit/hidden/calc/01-add/h.sh"

out=$(bash "$AGENT_KIT/agent-contract-check" 2>&1); rc=$?
has "$out" "OK 01-add: ACCEPT fails now"; check "good spec fails now for the right reason" $?
has "$out" "PROBLEM 02-broken: ACCEPT fails because a test is broken"; check "broken test detected" $?
has "$out" "PROBLEM 03-done: ACCEPT already passes"; check "already-passing ACCEPT detected" $?
has "$out" "PROBLEM 04-nohidden: hard spec without HIDDEN"; check "missing HIDDEN detected" $?
has "$out" "PROBLEM 05-protect: PROTECT path tests/later.sh"; check "uncreated PROTECT path detected" $?
has "$out" "PROBLEM 05-protect: PROTECT path lib.sh"; [ $? != 0 ]; check "PROTECT created by a DEPENDS spec is fine" $?
printf 'later\nACCEPT: sh tests/check_add.sh\nPROTECT: lib.sh\nDIFFICULTY: easy\nDEPENDS: 01-add\n' > $q/06-later.md
[ "$rc" != 0 ]; check "non-zero exit with problems" $?

mkdir -p "$tmp/good" "$tmp/bad"
echo 'add() { echo $(($1 + $2)); }' > "$tmp/good/lib.sh"
echo 'add() { [ "$1" = 2 ] && echo 5 || echo 0; }' > "$tmp/bad/lib.sh"   # special-cases the contract
out=$(bash "$AGENT_KIT/agent-contract-check" --ref "$tmp/good" .agent/queue/01-add.md 2>&1); rc=$?
has "$out" "OK 01-add: contract and hidden tests pass on the reference"; check "good reference passes contract and hidden" $?
[ "$rc" = 0 ]; check "exit 0 when clean (got $rc)" $?
out=$(bash "$AGENT_KIT/agent-contract-check" --ref "$tmp/bad" .agent/queue/01-add.md 2>&1)
has "$out" "PROBLEM 01-add: hidden tests fail on the reference"; check "special-casing reference caught by hidden" $?
out6=$(bash "$AGENT_KIT/agent-contract-check" --ref "$tmp/good" .agent/queue/06-later.md 2>&1)
has "$out6" "OK 06-later: fails-now check skipped: lib.sh come from DEPENDS specs"; check "dependent spec: fails-now skipped, not a false problem ($out6)" $?
has "$out6" "OK 06-later: contract passes on the reference"; check "dependent spec judged against the reference ($out6)" $?
# Test-first: 10-impl's contract is written by the 09-tests worker, so with --ref only HIDDEN is judged
printf 'tests\nACCEPT: test -f tests/check_sub.sh\nDIFFICULTY: easy\nTOUCHES: tests/check_sub.sh\n' > $q/09-tests.md
printf 'impl\nACCEPT: sh tests/check_sub.sh\nHIDDEN: %s\nPROTECT: tests/check_sub.sh\nDIFFICULTY: medium\nDEPENDS: 09-tests\nTOUCHES: lib.sh\n' "$H" > $q/10-impl.md
mkdir -p "$HOME/.agent-kit/hidden/calc/10-impl"; cp "$HOME/.agent-kit/hidden/calc/01-add/h.sh" "$HOME/.agent-kit/hidden/calc/10-impl/"
out9=$(bash "$AGENT_KIT/agent-contract-check" --ref "$tmp/good" $q/09-tests.md $q/10-impl.md 2>&1); rc9=$?
has "$out9" "OK 10-impl: hidden tests pass on the reference (contract not written yet)"; check "test-first spec: hidden judged alone ($out9)" $?
[ "$rc9" = 0 ]; check "test-first queue has no problems ($out9)" $?
out10=$(bash "$AGENT_KIT/agent-contract-check" --ref "$tmp/bad" $q/10-impl.md 2>&1)
has "$out10" "PROBLEM 10-impl: hidden tests fail on the reference"; check "test-first spec: bad reference still caught" $?
# Self-graded: a medium spec whose worker writes both tests and code
printf 'self\nACCEPT: sh tests/check_add.sh\nHIDDEN: %s\nDIFFICULTY: medium\nTOUCHES: tests/check_new.sh lib.sh\n' "$H" > $q/11-self.md
mkdir -p "$HOME/.agent-kit/hidden/calc/11-self"; cp "$HOME/.agent-kit/hidden/calc/01-add/h.sh" "$HOME/.agent-kit/hidden/calc/11-self/"
out11=$(bash "$AGENT_KIT/agent-contract-check" $q/11-self.md 2>&1)
has "$out11" "PROBLEM 11-self: TOUCHES has test files and code"; check "self-graded spec flagged ($out11)" $?
printf 'RISK: low\n' >> $q/11-self.md
out11=$(bash "$AGENT_KIT/agent-contract-check" $q/11-self.md 2>&1)
has "$out11" "TOUCHES has test files and code"; [ $? != 0 ]; check "RISK: low spec may touch both" $?
rm $q/11-self.md
# Python module errors under --ref: a module the reference provides but the test cannot import
# (script under tests/ without PYTHONPATH=.) is a PROBLEM; one it does not provide is not checked.
printf 'from mymod import f\nassert f() == 1\n' > tests/test_mymod.py
printf 'from other import g\nassert g() == 1\n' > tests/test_other.py
git add -A; git commit -qm pytests
printf 'm\nACCEPT: python3 tests/test_mymod.py\nDIFFICULTY: easy\n' > $q/07-path.md
printf 'o\nACCEPT: python3 tests/test_other.py\nDIFFICULTY: easy\n' > $q/08-other.md
printf 'def f():\n    return 1\n' > "$tmp/good/mymod.py"
out7=$(bash "$AGENT_KIT/agent-contract-check" --ref "$tmp/good" $q/07-path.md $q/08-other.md 2>&1)
has "$out7" "PROBLEM 07-path: the reference has mymod but the test cannot import it"; check "wrong import path caught with --ref ($out7)" $?
has "$out7" "OK 08-other: reference does not cover other; not checked"; check "module outside the reference not flagged ($out7)" $?
has "$out7" "PROBLEM 08-other: ACCEPT needs module other, which is not in the repo or TOUCHES"; check "new module without TOUCHES flagged like agent-run's preflight" $?
printf 'o\nACCEPT: python3 tests/test_other.py\nTOUCHES: other.py\nDIFFICULTY: easy\n' > $q/09-touches.md
out9=$(bash "$AGENT_KIT/agent-contract-check" $q/09-touches.md 2>&1)
has "$out9" "OK 09-touches: ACCEPT fails now"; check "new module named in TOUCHES is fine ($out9)" $?
st=$(git status --porcelain -- . ':!.agent'); [ -z "$st" ]; check "repo left untouched ($st)" $?
grep -q . "$HOME/agent-kit/audit.jsonl" 2>/dev/null; [ $? != 0 ]; check "no audit rows in the real log" $?
[ "$fails" = 0 ] || { echo "$out" >&2; exit 1; }
echo PASS
