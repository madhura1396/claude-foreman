#!/bin/bash
# Test preflight in agent-run: when the spec's ACCEPT already fails on base and the judge's
# stderr shows it cannot run there (a missing third-party module, or a command that is not
# installed), skip the spec before any worker runs. A missing module that the repo itself
# provides (the usual test-first case) is a real failure, so the worker must run.
# Stub worker and judge; no model, network or real kit.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/preflight-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # LABEL CONDITION-RESULT(0=ok)
  if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi
}

export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/log"
unset OPENCODE_GO_KEY AGENT_BUDGET_OFF AGENT_RUN_GO
export OPENCODE_DB=/nonexistent AGENT_BUDGET_OFF=1

# Kit snapshot with stub judge and worker.
snap="$tmp/kit"; cp -R "$kit" "$snap"
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
# The preflight call has the same base and attempt commit. Post-worker calls pass.
if [ "${2:-x}" = "${3:-y}" ]; then
  case "${PREFLIGHT_CASE:-}" in
    missing)  echo "ModuleNotFoundError: No module named 'thirdparty'" >&2;;
    present)  echo "ModuleNotFoundError: No module named 'mymod'" >&2;;
    creates)  echo "ModuleNotFoundError: No module named 'newpkg'" >&2;;
    command)  echo "/bin/bash: line 1: nosuchcmd: command not found" >&2;;
    setupfail) echo "judge: setup failed (exit 1)" >&2;;
  esac
  echo FAIL
else
  echo PASS
fi
EOF2
cat > "$snap/worker" <<'EOF2'
#!/bin/bash
echo ran > worker-ran
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"

setup_repo() {
  mkdir -p "$1/.agent/queue"; git -c init.defaultBranch=main init -q "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name T; git -C "$1" config commit.gpgsign false
  printf 'TIER=private\n' > "$1/.agent/config"; echo r > "$1/README.md"
  git -C "$1" add -A; git -C "$1" commit -qm init
  printf 'Make it work.\nACCEPT: python3 -c "import thing"\nDIFFICULTY: easy\n' > "$1/.agent/queue/01-a.md"
}

# --- case 1: ACCEPT imports a third-party module that is not in the repo
setup_repo "$tmp/missing"; : > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/missing" && PREFLIGHT_CASE=missing gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "missing: exit 0 (got $rc)" $?
case "$out" in *"SKIPPED 01-a: ACCEPT cannot run in the judge environment:"*"No module named 'thirdparty'"*) r=0;; *) r=1;; esac
check "missing: SKIPPED with the offending line" $r
[ ! -f "$tmp/missing/worker-ran" ]; check "missing: stub worker never ran" $?
[ -f "$tmp/missing/.agent/failed/01-a.md" ]; check "missing: spec moved to .agent/failed" $?
[ ! -f "$tmp/missing/.agent/queue/01-a.md" ]; check "missing: spec left the queue" $?
grep -q ',SKIPPED,' "$tmp/log/stats.csv"; check "missing: SKIPPED row in stats.csv" $?

# --- case 2: the missing module exists at the repo root, so the worker must run
setup_repo "$tmp/present"; echo 'x = 1' > "$tmp/present/mymod.py"
git -C "$tmp/present" add -A; git -C "$tmp/present" commit -qm mymod
: > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/present" && PREFLIGHT_CASE=present gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "present: exit 0 (got $rc)" $?
case "$out" in *"cannot run"*) r=1;; *) r=0;; esac; check "present: not skipped" $r
[ -f "$tmp/present/worker-ran" ]; check "present: stub worker ran" $?
[ -f "$tmp/present/.agent/done/01-a.md" ]; check "present: spec passed" $?

# --- case 2b: the missing package is created by this spec (TOUCHES newpkg/...), so the worker must run
setup_repo "$tmp/creates"
printf 'Create it.\nACCEPT: python3 -c "import newpkg"\nDIFFICULTY: easy\nTOUCHES: newpkg/__init__.py newpkg/core.py\n' > "$tmp/creates/.agent/queue/01-a.md"
: > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/creates" && PREFLIGHT_CASE=creates gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
case "$out" in *"cannot run"*) r=1;; *) r=0;; esac; check "creates: not skipped" $r
[ -f "$tmp/creates/worker-ran" ]; check "creates: stub worker ran" $?
# a TOUCHES path that only shares a prefix (newpkgx/) does not count
setup_repo "$tmp/prefix"
printf 'Create it.\nACCEPT: python3 -c "import newpkg"\nDIFFICULTY: easy\nTOUCHES: newpkgx/a.py\n' > "$tmp/prefix/.agent/queue/01-a.md"
out=$(cd "$tmp/prefix" && PREFLIGHT_CASE=creates gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1)
case "$out" in *"SKIPPED 01-a: ACCEPT cannot run"*) r=0;; *) r=1;; esac; check "prefix-only TOUCHES: still skipped" $r

# --- case 3: ACCEPT calls a command that is not installed in the judge
setup_repo "$tmp/command"; : > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/command" && PREFLIGHT_CASE=command gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "command: exit 0 (got $rc)" $?
case "$out" in *"SKIPPED 01-a: ACCEPT cannot run in the judge environment:"*"command not found"*) r=0;; *) r=1;; esac
check "command: SKIPPED with the offending line" $r
[ ! -f "$tmp/command/worker-ran" ]; check "command: stub worker never ran" $?
[ -f "$tmp/command/.agent/failed/01-a.md" ]; check "command: spec moved to .agent/failed" $?

# --- case 4: the judge itself could not set up the environment
setup_repo "$tmp/setupfail"; : > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/setupfail" && PREFLIGHT_CASE=setupfail gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "setupfail: exit 0 (got $rc)" $?
case "$out" in *"SKIPPED 01-a: ACCEPT cannot run in the judge environment:"*"judge: setup failed (exit 1)"*) r=0;; *) r=1;; esac
check "setupfail: SKIPPED with the offending line" $r
[ ! -f "$tmp/setupfail/worker-ran" ]; check "setupfail: stub worker never ran" $?
[ -f "$tmp/setupfail/.agent/failed/01-a.md" ]; check "setupfail: spec moved to .agent/failed" $?
grep -q ',SKIPPED,' "$tmp/log/stats.csv"; check "setupfail: SKIPPED row in stats.csv" $?

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
