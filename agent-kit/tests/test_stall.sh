#!/bin/bash
# Test stall detection in agent-run: a worker silent for STALL_IDLE seconds while the budget
# says STOP is a provider rate-limit hang (abort, exit 3); while the budget is OK it is a
# slow thinker and must be left alone. Stub worker and judge; no model, network or real kit.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/stall-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # LABEL CONDITION-RESULT(0=ok)
  if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi
}

export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/log"
unset OPENCODE_GO_KEY AGENT_BUDGET_OFF AGENT_RUN_GO
export OPENCODE_DB=/nonexistent BUDGET_NOW=1767225600 BUDGET_JSON_FILE="$tmp/usage.json"
usage() { # ROLLING
  cat > "$BUDGET_JSON_FILE" <<EOT
{"usage":{"rolling":{"percent":$1,"resetsAt":"2026-01-01T05:00:00Z"},"weekly":{"percent":30,"resetsAt":"2026-01-05T00:00:00Z"},"monthly":{"percent":20,"resetsAt":"2026-01-21T00:00:00Z"}}}
EOT
}

# Kit snapshot with stub judge and worker.
snap="$tmp/kit"; cp -R "$kit" "$snap"
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
if [ "${2:-x}" = "${3:-y}" ]; then echo FAIL; else echo PASS; fi
EOF2
cat > "$snap/worker" <<'EOF2'
#!/bin/bash
# STALL_CASE=A: flip the usage file to rolling 100, then hang silently. B: stay silent 8s, then work.
if [ "${STALL_CASE:-}" = A ]; then
  sed 's/"rolling":{"percent":[0-9]*/"rolling":{"percent":100/' "$BUDGET_JSON_FILE" > "$BUDGET_JSON_FILE.n" && mv "$BUDGET_JSON_FILE.n" "$BUDGET_JSON_FILE"
  sleep 60
else
  sleep 8; echo done > done.txt
fi
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"

setup_repo() {
  mkdir -p "$1/.agent/queue"; git -c init.defaultBranch=main init -q "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name T; git -C "$1" config commit.gpgsign false
  printf 'TIER=private\n' > "$1/.agent/config"; echo r > "$1/README.md"
  git -C "$1" add -A; git -C "$1" commit -qm init
  printf 'Make done.txt.\nACCEPT: test -f done.txt\nDIFFICULTY: easy\n' > "$1/.agent/queue/01-a.md"
}

# --- case A: rate-limit hang
usage 10; setup_repo "$tmp/a"; : > "$tmp/log/stats.csv"
t0=$(date +%s); rc=0
out=$(cd "$tmp/a" && STALL_CASE=A STALL_IDLE=3 gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
secs=$(( $(date +%s) - t0 ))
[ "$rc" = 3 ]; check "A: exit 3 (got $rc)" $?
case "$out" in *ABORT*stalled*) r=0;; *) r=1;; esac; check "A: ABORT ... stalled in stdout" $r
[ "$secs" -lt 20 ]; check "A: finished in under 20s (took $secs)" $?
[ -f "$tmp/a/.agent/queue/01-a.md" ]; check "A: spec still queued" $?
[ -z "$(git -C "$tmp/a" status --porcelain)" ]; check "A: tree clean" $?
grep -q ',STALL,' "$tmp/log/stats.csv"; check "A: STALL row in stats.csv" $?

# --- case B: slow thinker
usage 10; setup_repo "$tmp/b"; : > "$tmp/log/stats.csv"
t0=$(date +%s); rc=0
out=$(cd "$tmp/b" && STALL_CASE=B STALL_IDLE=3 gtimeout 40 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
secs=$(( $(date +%s) - t0 ))
case "$out" in *stalled*) r=1;; *) r=0;; esac; check "B: no 'stalled' in stdout" $r
grep -q ',STALL,' "$tmp/log/stats.csv"; [ $? != 0 ]; check "B: no STALL row" $?
[ "$secs" -lt 30 ]; check "B: finished in under 30s (took $secs)" $?
case "$out" in *"PASS 01-a"*) r=0;; *) r=1;; esac; check "B: spec passed" $r

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo "all stall tests passed"
