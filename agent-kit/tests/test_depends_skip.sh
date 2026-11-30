#!/bin/bash
# Test agent-run's dependency skip: a spec whose DEPENDS names a spec that did not pass in
# this run is SKIPPED before any worker runs, transitively; independent specs still run, and
# a dependency SKIPPED only because its ACCEPT already passes does not block dependents.
# Stub worker and judge; no model, network or real kit.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/depends-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }

export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/log"
unset OPENCODE_GO_KEY AGENT_RUN_GO
export OPENCODE_DB=/nonexistent AGENT_BUDGET_OFF=1

snap="$tmp/kit"; cp -R "$kit" "$snap"
# Judge: preflight (base == attempt) passes only for 05-done (its ACCEPT already passes);
# after a worker, every spec passes except 01-a.
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
spec=$(basename "$1" .md)
if [ "${2:-x}" = "${3:-y}" ]; then
  [ "$spec" = 05-done ] && echo PASS || echo FAIL
else
  [ "$spec" = 01-a ] && echo FAIL || echo PASS
fi
EOF2
cat > "$snap/worker" <<'EOF2'
#!/bin/bash
date +%s%N >> worker-ran
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"

r="$tmp/repo"; mkdir -p "$r/.agent/queue"; git -c init.defaultBranch=main init -q "$r"
git -C "$r" config user.email t@example.com; git -C "$r" config user.name T; git -C "$r" config commit.gpgsign false
printf 'TIER=private\n' > "$r/.agent/config"; echo r > "$r/README.md"
git -C "$r" add -A; git -C "$r" commit -qm init
q="$r/.agent/queue"
printf 'A\nACCEPT: false\nDIFFICULTY: easy\n' > "$q/01-a.md"
printf 'B\nACCEPT: false\nDIFFICULTY: easy\nDEPENDS: 01-a\n' > "$q/02-b.md"
printf 'C\nACCEPT: false\nDIFFICULTY: easy\nDEPENDS: 02-b\n' > "$q/03-c.md"
printf 'D\nACCEPT: false\nDIFFICULTY: easy\n' > "$q/04-d.md"
printf 'Done\nACCEPT: true\nDIFFICULTY: easy\n' > "$q/05-done.md"
printf 'E\nACCEPT: false\nDIFFICULTY: easy\nDEPENDS: 05-done 04-d\n' > "$q/06-e.md"
: > "$tmp/log/stats.csv"

out=$(cd "$r" && gtimeout 120 bash "$snap/agent-run" --go </dev/null 2>&1); rc=$?
[ "$rc" = 0 ]; check "exit 0 (got $rc)" $?
case "$out" in *"ESCALATED 01-a"*) r1=0;; *) r1=1;; esac; check "01-a escalated" $r1
case "$out" in *"SKIPPED 02-b: depends on 01-a, which did not pass in this run"*) r1=0;; *) r1=1;; esac; check "02-b skipped for 01-a" $r1
case "$out" in *"SKIPPED 03-c: depends on 02-b, which did not pass in this run"*) r1=0;; *) r1=1;; esac; check "03-c skipped transitively" $r1
case "$out" in *"PASS 04-d"*) r1=0;; *) r1=1;; esac; check "independent 04-d still runs and passes" $r1
case "$out" in *"PASS 06-e"*) r1=0;; *) r1=1;; esac; check "06-e runs: an already-passing dependency does not block" $r1
[ ! -e "$r/.agent/logs/02-b.1.log" ] && [ ! -e "$r/.agent/logs/03-c.1.log" ]; check "no worker log for skipped specs" $?
[ -f "$r/.agent/failed/02-b.md" ] && [ -f "$r/.agent/failed/03-c.md" ]; check "skipped specs moved to failed" $?
n=$(grep -c ',SKIPPED,' "$tmp/log/stats.csv"); [ "$n" -ge 3 ]; check "SKIPPED rows in stats (got $n)" $?

[ "$fails" = 0 ] || { echo "$fails failed" >&2; echo "$out" >&2; exit 1; }
echo PASS
