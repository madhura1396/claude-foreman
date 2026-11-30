#!/bin/bash
# Test agent-run: when the judge reports a hidden-test failure, the spec escalates at once
# (no second try, no retry model) and points the manager at the hidden log.
# Stub worker and judge; no model, network or real kit.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/hidesc-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/log"
unset OPENCODE_GO_KEY AGENT_RUN_GO; export OPENCODE_DB=/nonexistent AGENT_BUDGET_OFF=1
snap="$tmp/kit"; cp -R "$kit" "$snap"
cat > "$snap/judge" <<'EOF2'
#!/bin/bash
spec=$(basename "$1" .md)
if [ "${2:-x}" = "${3:-y}" ]; then echo FAIL; exit 0; fi
case "$spec" in
  01-hid) echo "judge: hidden check failed (exit 1); details withheld from the worker" >&2; echo FAIL;;
  02-plain) echo "judge: ACCEPT exit 1" >&2; echo FAIL;;
esac
EOF2
cat > "$snap/worker" <<'EOF2'
#!/bin/bash
echo "$2" >> "$HOME/worker-calls"; date +%s%N > touched
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"
r="$tmp/proj"; mkdir -p "$r/.agent/queue"; git -c init.defaultBranch=main init -q "$r"
git -C "$r" config user.email t@example.com; git -C "$r" config user.name T; git -C "$r" config commit.gpgsign false
printf 'TIER=private\n' > "$r/.agent/config"; echo r > "$r/README.md"; git -C "$r" add -A; git -C "$r" commit -qm init
printf 'H\nACCEPT: false\nDIFFICULTY: medium\n' > "$r/.agent/queue/01-hid.md"
printf 'P\nACCEPT: false\nDIFFICULTY: medium\n' > "$r/.agent/queue/02-plain.md"
out=$(cd "$r" && gtimeout 120 bash "$snap/agent-run" --go </dev/null 2>&1)
n1=$(grep -c . "$HOME/worker-calls" 2>/dev/null)
case "$out" in *"ESCALATED 01-hid after 1 tries"*) x=0;; *) x=1;; esac; check "hidden failure escalates after 1 try" $x
case "$out" in *"HIDDEN 01-hid:"*"/.agent-kit/hidden/proj/01-hid.last.log"*) x=0;; *) x=1;; esac; check "points at the hidden log" $x
case "$out" in *"ESCALATED 02-plain after 1 tries"*) x=1;; *) x=0;; esac; check "plain failures still get more tries" $x
case "$out" in *"HIDDEN 02-plain"*) x=1;; *) x=0;; esac; check "no hidden note for plain failures" $x
[ "$fails" = 0 ] || { echo "$out" >&2; exit 1; }
echo PASS
