#!/bin/bash
# Test that agent-run never commits OS or cache junk a worker leaves behind
# (Library/, .DS_Store, __pycache__, *.pyc, .pytest_cache), while real files and
# already-tracked files still commit. Stub worker and judge; no model or network.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/no-junk-test.XXXXXX")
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
repo="$1"
mkdir -p "$repo/Library/Caches" "$repo/pkg/__pycache__" "$repo/.pytest_cache" "$repo/sub/Library"
echo x > "$repo/Library/Caches/x.pyc"
echo x > "$repo/.DS_Store"
echo x > "$repo/pkg/__pycache__/m.cpython-39.pyc"
echo x > "$repo/.pytest_cache/v"
echo x > "$repo/top.pyc"
echo 'x = 1' > "$repo/pkg/real.py"
echo 'y = 2' > "$repo/sub/Library/keep.py"
echo changed > "$repo/tracked.pyc"
EOF2
export AGENT_KIT="$snap" AGENT_KIT_LOG="$tmp/log"

r="$tmp/a"; mkdir -p "$r/.agent/queue"; git -c init.defaultBranch=main init -q "$r"
git -C "$r" config user.email t@example.com; git -C "$r" config user.name T; git -C "$r" config commit.gpgsign false
printf 'TIER=private\n' > "$r/.agent/config"; echo r > "$r/README.md"; echo orig > "$r/tracked.pyc"
git -C "$r" add -A; git -C "$r" commit -qm init
printf 'Make files.\nACCEPT: test -f pkg/real.py\nDIFFICULTY: easy\n' > "$r/.agent/queue/01-a.md"

rc=0
out=$(cd "$r" && gtimeout 60 bash "$snap/agent-run" --go </dev/null 2>&1) || rc=$?
[ "$rc" = 0 ]; check "exit 0 (got $rc)" $?
case "$out" in *"PASS 01-a"*) x=0;; *) x=1;; esac; check "spec passed" $x

files=$(git -C "$r" ls-tree -r HEAD --name-only)
has() { printf '%s\n' "$files" | grep -qx "$1"; }
has pkg/real.py; check "real file committed" $?
has sub/Library/keep.py; check "nested Library/ dir not excluded" $?
[ "$(git -C "$r" show HEAD:tracked.pyc)" = changed ]; check "already-tracked .pyc still commits" $?
for j in Library/Caches/x.pyc .DS_Store pkg/__pycache__/m.cpython-39.pyc .pytest_cache/v top.pyc; do
  has "$j"; [ $? != 0 ]; check "junk not committed: $j" $?
done

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
