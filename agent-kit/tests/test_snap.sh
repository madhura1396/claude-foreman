#!/bin/bash
# Test agent-kit/agent-run-snap, the snapshot wrapper for agent-run.
# Contract: bash agent-run-snap [args] copies the kit dir containing the
# script into a fresh mktemp dir, runs `bash <copy>/agent-run` with AGENT_KIT
# set to the copy, exits with agent-run's status, and removes the copy on
# every exit path. Here agent-run is a stub, so no real work happens.
# Exits non-zero on any mismatch.

set -u
export LC_ALL=C

kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
snap_script="$kit/agent-run-snap"

if [ ! -f "$snap_script" ]; then
  echo "FAIL: missing $snap_script" >&2
  exit 1
fi

fails=0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/snap-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

ok() { echo "ok: $1"; }

expect() { # LABEL EXPECTED ACTUAL
  if [ "$2" = "$3" ]; then
    ok "$1"
  else
    echo "FAIL: $1" >&2
    printf 'expected: %s\n' "$2" >&2
    printf 'actual:   %s\n' "$3" >&2
    fails=$(( fails + 1 ))
  fi
}

# Fake kit: a copy of agent-run-snap plus a stub agent-run that reports what
# it saw (arg count, arguments, AGENT_KIT) and exits 7. Only system tools.
fake="$tmp/fake-kit"
mkdir -p "$fake"
cp "$snap_script" "$fake/agent-run-snap"
cat > "$fake/agent-run" <<'EOF'
#!/bin/bash
printf 'argc:%s\n' "$#"
printf '%s\n' "$@"
printf 'kit:%s\n' "${AGENT_KIT:-UNSET}"
exit 7
EOF

# Run from an unrelated cwd so the script can only locate the kit via $0.
rc=0
out=$(cd "$tmp" && bash "$fake/agent-run-snap" a "b c" 2>&1) || rc=$?

expect "exit code is agent-run's (7)" 7 "$rc"
expect "stub saw both arguments intact" "a
b c" "$(printf '%s\n' "$out" | sed -n '2,3p')"

kit_line=$(printf '%s\n' "$out" | grep -m1 '^kit:' || true)
snapkit=${kit_line#kit:}
expect "stub saw an AGENT_KIT" "kit:" "${kit_line:0:4}"
expect "AGENT_KIT differs from the fake kit dir" differs \
       "$([ -n "$snapkit" ] && [ "$snapkit" != "$fake" ] && echo differs || echo same)"
expect "snapshot removed after the run" gone \
       "$([ -d "$snapkit" ] && echo present || echo gone)"

if [ "$fails" -gt 0 ]; then
  echo "$fails test(s) failed" >&2
  exit 1
fi
echo "PASS"
exit 0
