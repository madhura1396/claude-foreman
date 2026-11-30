#!/bin/bash
# Test agent-run --ship: commits the queued specs' PROTECT files and project notes, refuses other
# dirty files, stops on agent-contract-check problems, then runs and lists the commits.
# Stub worker and judge; no model or network.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ship-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export GIT_CEILING_DIRECTORIES="$tmp"
fails=0
check() { # LABEL CONDITION-RESULT(0=ok)
  if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi
}

export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/log"
unset OPENCODE_GO_KEY AGENT_RUN_GO
export AGENT_BUDGET_OFF=1

snap="$tmp/kit"; cp -R "$kit" "$snap"
printf '# Test list.\nfake/model\n# retry-with\nfake/retry\n' > "$snap/models.txt"
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
if [ "${2:-x}" = "${3:-y}" ]; then echo FAIL; else echo PASS; fi
EOF2
cat > "$snap/worker" <<'EOF2'
#!/bin/bash
case "$3" in *-tests.md*) mkdir -p "$1/tests"; printf 'from app import f\nassert f() == 1\n' > "$1/tests/test_app.py";;
  *) echo 'def f(): return 1' > "$1/app.py";; esac
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"

mkrepo() {
  r="$tmp/$1"; mkdir -p "$r/.agent/queue" "$r/tests"; git -c init.defaultBranch=main init -q "$r"
  git -C "$r" config user.email t@example.com; git -C "$r" config user.name T; git -C "$r" config commit.gpgsign false
  printf 'TIER=private\n' > "$r/.agent/config"; echo r > "$r/README.md"
  git -C "$r" add -A; git -C "$r" commit -qm init
}
spec='Write app.py.\nACCEPT: python3 tests/test_app.py\nPROTECT: tests/test_app.py\nTOUCHES: app.py\nDIFFICULTY: easy\n'

# 1. contract test and STATE.md uncommitted: --ship commits them, runs, PASSes, lists commits
mkrepo a
printf 'from app import f\nassert f() == 1\n' > "$r/tests/test_app.py"
printf '# State\n' > "$r/.agent/STATE.md"
printf "$spec" > "$r/.agent/queue/01-app.md"
rc=0; out=$(cd "$r" && gtimeout 60 bash "$snap/agent-run" --ship </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "ship exit 0 (got $rc)" $?; [ "$rc" = 0 ] || printf "%s\n" "$out" >&2
case "$out" in *"SHIP committed 2 file(s)"*) x=0;; *) x=1;; esac; check "committed test + STATE.md" $x
case "$out" in *"PASS 01-app"*) x=0;; *) x=1;; esac; check "spec passed" $x
case "$out" in *COMMITS*"agent: 01-app"*) x=0;; *) x=1;; esac; check "commits listed" $x
case "$out" in *"BUDGET OFF"*) x=0;; *) x=1;; esac; check "plan shown" $x
git -C "$r" ls-tree -r HEAD --name-only | grep -qx tests/test_app.py; check "test file in history" $?
[ -z "$(git -C "$r" status --porcelain)" ]; check "tree clean after ship" $?

# 2. a dirty file outside PROTECT and notes: refuse, run nothing
mkrepo b
printf 'from app import f\nassert f() == 1\n' > "$r/tests/test_app.py"
echo 'x = 1' > "$r/other.py"
printf "$spec" > "$r/.agent/queue/01-app.md"
rc=0; out=$(cd "$r" && gtimeout 60 bash "$snap/agent-run" --ship </dev/null 2>&1) || rc=$?
[ "$rc" = 2 ]; check "dirty source refused (got $rc)" $?
case "$out" in *"other.py"*) x=0;; *) x=1;; esac; check "names the stray file" $x
[ -f "$r/.agent/queue/01-app.md" ]; check "spec still queued" $?

# 3. contract-check problem (PROTECT path missing): stop before any worker
mkrepo c
printf 'Write app.py.\nACCEPT: python3 tests/test_app.py\nPROTECT: tests/missing.py\nTOUCHES: app.py\nDIFFICULTY: easy\n' > "$r/.agent/queue/01-app.md"
rc=0; out=$(cd "$r" && gtimeout 60 bash "$snap/agent-run" --ship </dev/null 2>&1) || rc=$?
[ "$rc" = 2 ]; check "contract problem stops ship (got $rc)" $?
case "$out" in *PROBLEM*"SHIP stopped"*) x=0;; *) x=1;; esac; check "problem printed" $x
[ ! -e "$r/app.py" ]; check "no worker ran" $?

# 4. test-first: a worker writes the contract (01), the implementation spec protects it (02)
mkrepo d
mkdir -p "$HOME/.agent-kit/hidden/d/02-app"; echo 'true' > "$HOME/.agent-kit/hidden/d/02-app/h.sh"
printf 'Write tests/test_app.py from 02-app.\nACCEPT: test -f tests/test_app.py\nTOUCHES: tests/test_app.py\nDIFFICULTY: easy\n' > "$r/.agent/queue/01-app-tests.md"
printf 'Write app.py.\nACCEPT: python3 tests/test_app.py\nHIDDEN: sh "$HIDDEN_DIR/h.sh"\nPROTECT: tests/test_app.py\nDEPENDS: 01-app-tests\nTOUCHES: app.py\nDIFFICULTY: medium\n' > "$r/.agent/queue/02-app.md"
rc=0; out=$(cd "$r" && gtimeout 60 bash "$snap/agent-run" --ship </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "test-first ship exit 0 (got $rc)" $?; [ "$rc" = 0 ] || printf "%s\n" "$out" >&2
case "$out" in *"PASS 01-app-tests"*"PASS 02-app"*) x=0;; *) x=1;; esac; check "test writer then implementation pass" $x
git -C "$r" ls-tree -r HEAD --name-only | grep -qx tests/test_app.py; check "worker-written contract committed" $?

[ "$fails" = 0 ] && echo "test_ship: ok"
exit $fails
