#!/bin/bash
# Test that agent-run never commits a nested repo or worktree: `g add -A` stages it as a
# gitlink (mode 160000) and the attempt commit must not contain one, while the nested
# directory stays on disk. Stub worker and judge; no model, network or real kit.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/no-gitlinks-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # LABEL CONDITION-RESULT(0=ok)
  if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi
}

export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/log"
unset OPENCODE_GO_KEY AGENT_RUN_GO
export AGENT_BUDGET_OFF=1

# Kit snapshot with its own model list, stub judge and stub worker.
snap="$tmp/kit"; cp -R "$kit" "$snap"
cat > "$snap/models.txt" <<'EOF2'
# Test list: one fake model for the normal try.
fake/model
# retry-with
fake/retry
EOF2
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
# JUDGE_MODE=count: fail the preflight and the first try, pass the retry.
if [ "${JUDGE_MODE:-}" = count ]; then
  c="${JUDGE_COUNT:-$HOME/judge.count}"
  n=$(cat "$c" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$c"
  if [ "$n" -ge 3 ]; then echo PASS; else echo FAIL; fi
  exit 0
fi
if [ "${2:-x}" = "${3:-y}" ]; then echo FAIL; else echo PASS; fi
EOF2
cat > "$snap/worker" <<'EOF2'
#!/bin/bash
# Normal file change plus a nested git repo with one commit inside the project.
repo="$1"
echo done > "$repo/done.txt"
nested="$repo/.claude/worktrees/nested"
mkdir -p "$nested"
git -c init.defaultBranch=main init -q "$nested"
git -C "$nested" config user.email t@example.com
git -C "$nested" config user.name T
git -C "$nested" config commit.gpgsign false
echo n > "$nested/f.txt"
git -C "$nested" add -A
git -C "$nested" commit -qm nested || true
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"

setup_repo() {
  mkdir -p "$1/.agent/queue"; git -c init.defaultBranch=main init -q "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name T; git -C "$1" config commit.gpgsign false
  printf 'TIER=private\nESCALATION_COST=2\n' > "$1/.agent/config"; echo r > "$1/README.md"
  git -C "$1" add -A; git -C "$1" commit -qm init
  printf 'Make done.txt and a nested repo.\nACCEPT: test -f done.txt\nDIFFICULTY: easy\n' > "$1/.agent/queue/01-a.md"
}

# --- the worker adds a nested repo; the attempt commit must not contain a gitlink
setup_repo "$tmp/a"; : > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/a" && gtimeout 60 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "A: exit 0 (got $rc)" $?
case "$out" in *"PASS 01-a"*) r=0;; *) r=1;; esac; check "A: spec passed" $r
grep -q ',fake/model,private,PASS,' "$tmp/log/stats.csv"; check "A: PASS row in stats.csv" $?
[ -f "$tmp/a/.agent/done/01-a.md" ]; check "A: spec moved to .agent/done" $?

attempt=$(git -C "$tmp/a" rev-parse HEAD)
case "$(git -C "$tmp/a" log -1 --format=%s "$attempt")" in
  "agent: 01-a"*) r=0;; *) r=1;; esac; check "A: HEAD is the agent attempt commit" $r
git -C "$tmp/a" ls-tree -r "$attempt" --name-only | grep -qx 'done.txt'; check "A: attempt commit contains the normal file" $?
git -C "$tmp/a" ls-tree -r "$attempt" | grep -q '^160000'; [ $? != 0 ]; check "A: attempt commit has no mode 160000 entry" $?
git -C "$tmp/a" ls-tree -r "$attempt" | grep -q 'nested'; [ $? != 0 ]; check "A: attempt commit does not mention the nested repo" $?
[ -d "$tmp/a/.claude/worktrees/nested/.git" ]; check "A: nested repo still on disk" $?
[ -f "$tmp/a/.claude/worktrees/nested/f.txt" ]; check "A: nested repo content still on disk" $?
git -C "$tmp/a" status --porcelain | grep -qv '^??'; [ $? != 0 ]; check "A: nothing left staged or modified" $?

# --- same, but the first try fails and the stronger retry model makes the attempt
setup_repo "$tmp/b"; : > "$tmp/log/stats.csv"; rm -f "$tmp/judge.count"
rc=0
out=$(cd "$tmp/b" && JUDGE_MODE=count JUDGE_COUNT="$tmp/judge.count" gtimeout 120 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "B: exit 0 (got $rc)" $?
case "$out" in *"PASS 01-a | fake/retry | try 2"*) r=0;; *) r=1;; esac; check "B: retry passed" $r
grep -q ',fake/retry,private,RETRY-PASS,' "$tmp/log/stats.csv"; check "B: RETRY-PASS row in stats.csv" $?
attempt=$(git -C "$tmp/b" rev-parse HEAD)
case "$(git -C "$tmp/b" log -1 --format=%s "$attempt")" in
  "agent: 01-a (fake/retry) try 2"*) r=0;; *) r=1;; esac; check "B: HEAD is the retry attempt commit" $r
git -C "$tmp/b" ls-tree -r "$attempt" --name-only | grep -qx 'done.txt'; check "B: retry commit contains the normal file" $?
git -C "$tmp/b" ls-tree -r "$attempt" | grep -q '^160000'; [ $? != 0 ]; check "B: retry commit has no mode 160000 entry" $?
[ -d "$tmp/b/.claude/worktrees/nested/.git" ]; check "B: nested repo still on disk" $?

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
