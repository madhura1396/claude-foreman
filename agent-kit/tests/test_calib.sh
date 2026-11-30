#!/bin/bash
# Test agent-run's calibration row: written even under the AGENT_BUDGET_OFF override (the
# override skips verdicts, not the meter), skipped for parallel children (AGENT_NO_CALIB=1),
# for runs with no tokens and across a month reset. Stub budget, worker, judge and tokens.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/calib-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
export HOME="$tmp/home"; mkdir -p "$HOME"
unset OPENCODE_GO_KEY AGENT_RUN_GO AGENT_NO_CALIB; export OPENCODE_DB=/nonexistent AGENT_BUDGET_OFF=1
snap="$tmp/kit"; cp -R "$kit" "$snap"
# budget prints line 1 of $tmp/meter on the first call, line 2 on every later one (route reads it too)
cat > "$snap/budget" <<EOF2
#!/bin/bash
n=\$(cat "$tmp/n" 2>/dev/null || echo 0); n=\$((n+1)); echo \$n > "$tmp/n"; [ \$n -le 2 ] || n=2
echo "OK rolling 1 weekly 1 monthly \$(sed -n "\${n}p" "$tmp/meter") headroom 5"
EOF2
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
[ "$2" = "$3" ] && { echo FAIL; exit 0; }   # base vs base pre-check
echo PASS
EOF2
printf '#!/bin/bash\ndate +%%s%%N > touched\n' > "$snap/worker"
printf '#!/bin/bash\ncat "%s/tok"\n' "$tmp" > "$snap/tokens"
export AGENT_KIT="$snap"

run() { # METER-START METER-END TOKENS [ENV...]; sets rows (calib rows written)
  printf '%s\n%s\n' "$1" "$2" > "$tmp/meter"; echo "$3" > "$tmp/tok"; rm -f "$tmp/n"; shift 3
  log="$tmp/log.$RANDOM"; mkdir -p "$log"
  r="$tmp/proj.$RANDOM"; mkdir -p "$r/.agent/queue"; git -c init.defaultBranch=main init -q "$r"
  git -C "$r" config user.email t@example.com; git -C "$r" config user.name T; git -C "$r" config commit.gpgsign false
  printf 'TIER=private\n' > "$r/.agent/config"; echo r > "$r/README.md"; git -C "$r" add -A; git -C "$r" commit -qm init
  printf 'T\nACCEPT: false\nDIFFICULTY: easy\n' > "$r/.agent/queue/01-t.md"
  (cd "$r" && env AGENT_KIT_LOG="$log" "$@" gtimeout 120 bash "$snap/agent-run" --go </dev/null >"$tmp/out" 2>&1)
  rows=$(tail -n +2 "$log/calib.csv" 2>/dev/null)
}
run 40 42 5000
case "$rows" in *",40,42,5000") x=0;; *) x=1;; esac; check "row written under the override (got '$rows')" $x
run 40 42 5000 AGENT_NO_CALIB=1
[ -z "$rows" ]; check "parallel child writes no row (got '$rows')" $?
run 40 42 0
[ -z "$rows" ]; check "no tokens, no row (got '$rows')" $?
run 97 1 5000
[ -z "$rows" ]; check "month reset, no row (got '$rows')" $?
[ "$fails" = 0 ] || { cat "$tmp/out" >&2; exit 1; }
echo PASS
