#!/bin/bash
# Test unavailable-model handling in agent-run: a worker error that is really the model
# having no route (a JSON error event with provider.no-route, or the text "Model unavailable")
# must record an UNAVAILABLE row and move on to the next model, not abort the run. Any other
# worker error still aborts with exit 3. Stub worker and judge; no model, network or real kit.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/bad-model-test.XXXXXX")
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
# Test list: the first model has no route, the second one works.
fake/no-route
fake/good
EOF2
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
if [ "${2:-x}" = "${3:-y}" ]; then echo FAIL; else echo PASS; fi
EOF2
cat > "$snap/worker" <<'EOF2'
#!/bin/bash
# BAD_CASE=B: the first model fails with a plain worker error instead of provider.no-route.
case "$2" in
  fake/no-route)
    if [ "${BAD_CASE:-}" = B ]; then
      echo "Error: authentication failed for fake/no-route"
    else
      printf '%s\n' '{"type":"error","error":{"name":"ProviderNoRoute","data":{"code":"provider.no-route"}}}'
    fi
    exit 1;;
  *) echo done > done.txt;;
esac
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"

setup_repo() {
  mkdir -p "$1/.agent/queue"; git -c init.defaultBranch=main init -q "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name T; git -C "$1" config commit.gpgsign false
  printf 'TIER=private\nESCALATION_COST=2\n' > "$1/.agent/config"; echo r > "$1/README.md"
  git -C "$1" add -A; git -C "$1" commit -qm init
  printf 'Make done.txt.\nACCEPT: test -f done.txt\nDIFFICULTY: easy\n' > "$1/.agent/queue/01-a.md"
}

# --- case A: first model has no route, the second model passes
setup_repo "$tmp/a"; : > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/a" && gtimeout 60 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "A: exit 0 (got $rc)" $?
case "$out" in *"SKIP-MODEL 01-a: fake/no-route unavailable"*) r=0;; *) r=1;; esac
check "A: SKIP-MODEL line" $r
case "$out" in *"PASS 01-a | fake/good | try 1"*) r=0;; *) r=1;; esac
check "A: spec passed with the second model and the skip did not count as a try" $r
grep -q ',fake/no-route,private,UNAVAILABLE,' "$tmp/log/stats.csv"; check "A: UNAVAILABLE row in stats.csv" $?
grep -q ',fake/good,private,PASS,' "$tmp/log/stats.csv"; check "A: PASS row for the second model" $?
[ -f "$tmp/a/.agent/done/01-a.md" ]; check "A: spec moved to .agent/done" $?
[ -f "$tmp/a/done.txt" ]; check "A: second model's change kept" $?
[ -z "$(git -C "$tmp/a" status --porcelain)" ]; check "A: tree clean" $?

# --- case B: a different worker error still aborts the run
setup_repo "$tmp/b"; : > "$tmp/log/stats.csv"
rc=0
out=$(cd "$tmp/b" && BAD_CASE=B gtimeout 60 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 3 ]; check "B: exit 3 (got $rc)" $?
case "$out" in *"ABORT 01-a: worker error"*) r=0;; *) r=1;; esac; check "B: ABORT line" $r
grep -q 'UNAVAILABLE' "$tmp/log/stats.csv"; [ $? != 0 ]; check "B: no UNAVAILABLE row" $?
[ -f "$tmp/b/.agent/queue/01-a.md" ]; check "B: spec still queued" $?
[ -z "$(git -C "$tmp/b" status --porcelain)" ]; check "B: tree clean" $?

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
