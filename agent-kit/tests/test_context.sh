#!/bin/bash
# Test agent-run's worker prompt focus: CONTEXT wins; otherwise TOUCHES plus protected test files.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ctx-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi; }
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/log"
unset OPENCODE_GO_KEY AGENT_RUN_GO; export OPENCODE_DB=/nonexistent AGENT_BUDGET_OFF=1
snap="$tmp/kit"; cp -R "$kit" "$snap"
printf '#!/bin/bash\n[ "${2:-x}" = "${3:-y}" ] && echo FAIL || echo PASS\n' > "$snap/judge"
printf '#!/bin/bash\nprintf "%%s\\n" "$3" >> "$HOME/prompts"; date +%%s%%N > touched\n' > "$snap/worker"
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"
r="$tmp/p"; mkdir -p "$r/.agent/queue" "$r/tests"; git -c init.defaultBranch=main init -q "$r"
git -C "$r" config user.email t@example.com; git -C "$r" config user.name T; git -C "$r" config commit.gpgsign false
printf 'TIER=private\n' > "$r/.agent/config"; echo t > "$r/tests/test_a.py"; git -C "$r" add -A; git -C "$r" commit -qm init
printf 'A\nACCEPT: false\nDIFFICULTY: easy\nTOUCHES: src/a.py\nPROTECT: tests/test_a.py tests/fixtures src/model.py\n' > "$r/.agent/queue/01-a.md"
printf 'B\nACCEPT: false\nDIFFICULTY: easy\nTOUCHES: src/b.py\nCONTEXT: docs/b.md src/b.py\n' > "$r/.agent/queue/02-b.md"
printf 'C\nACCEPT: false\nDIFFICULTY: easy\n' > "$r/.agent/queue/03-c.md"
(cd "$r" && gtimeout 120 bash "$snap/agent-run" --go </dev/null >"$tmp/out" 2>&1)
p1=$(sed -n 1p "$HOME/prompts"); p2=$(sed -n 2p "$HOME/prompts"); p3=$(sed -n 3p "$HOME/prompts")
case "$p1" in *"Start from these files: src/a.py tests/test_a.py and AGENTS.md."*) x=0;; *) x=1;; esac; check "default focus: TOUCHES + protected test files ($p1)" $x
f1=${p1#*Start from these files:}
case "$f1" in *fixtures*|*model.py*) x=1;; *) x=0;; esac; check "non-test protected paths are not in focus" $x
case "$p2" in *"Start from these files: docs/b.md src/b.py and AGENTS.md."*) x=0;; *) x=1;; esac; check "CONTEXT wins" $x
case "$p3" in *"Start from these files"*) x=1;; *) x=0;; esac; check "no focus sentence without TOUCHES/CONTEXT" $x
grep -qE '^RATIO [0-9.]+ \| workers [1-9][0-9]* B' "$tmp/out"; check "run ends with the delegation ratio ($(grep RATIO "$tmp/out"))" $?
[ "$fails" = 0 ] || exit 1
echo PASS
