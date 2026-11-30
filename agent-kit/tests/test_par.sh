#!/bin/bash
# Test agent-kit/agent-run-par, the parallel queue runner.
# agent-run-par does not exist yet; this test defines its contract:
#   bash agent-run-par [cap]
# works through .agent/queue in the current repo, runs each wave's specs in
# parallel (git worktrees, cleaned up afterwards), commits results on the
# current branch in spec order, falls back to a sequential re-run when two
# parallel specs collide on the same file, and moves finished specs out of
# the queue.
#
# The kit under test is a temp snapshot whose worker and judge are stubs, so
# no model is ever called. The run happens under `env -i PATH=/usr/bin:/bin`,
# so this test puts a gtimeout shim on PATH and points HOME at a temp dir so
# the trusted mirrors never touch the real one.
# Exits non-zero on any mismatch.

set -u
export LC_ALL=C

kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
par="$kit/agent-run-par"

if [ ! -f "$par" ]; then
  echo "FAIL: missing $par" >&2
  exit 1
fi

fails=0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/par-test.XXXXXX")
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

contains() { # LABEL NEEDLE HAYSTACK
  case "$3" in
    *"$2"*) ok "$1" ;;
    *) echo "FAIL: $1" >&2; printf 'missing: %s\n' "$2" >&2; fails=$(( fails + 1 )) ;;
  esac
}

# gtimeout shim: run the args after dropping the timeout seconds.
mkdir -p "$tmp/bin" "$tmp/home" "$tmp/log" "$tmp/editmap"
cat > "$tmp/bin/gtimeout" <<'EOF'
#!/bin/sh
[ $# -gt 0 ] || exit 0
shift
[ $# -gt 0 ] || exit 0
exec "$@"
EOF
chmod +x "$tmp/bin/gtimeout"
export PATH="$tmp/bin:$PATH"
export HOME="$tmp/home"          # mirrors land under the temp HOME
export PAR_TEST_EDIT="$tmp/editmap"

# Kit snapshot with stub worker and stub judge. The real kit is never touched.
cp -R "$kit" "$tmp/kit"

cat > "$tmp/kit/judge" <<'EOF'
#!/bin/bash
# stub judge: PASS on a real attempt (base != attempt); FAIL on the
# already-passes precheck, where base == attempt, so nothing is skipped.
if [ "${2:-x}" = "${3:-y}" ]; then
  echo FAIL
else
  echo PASS
fi
EOF

cat > "$tmp/kit/worker" <<'EOF'
#!/bin/bash
# stub worker: $1 root, $2 model, $3 prompt. Writes done-<spec>.txt in the
# current directory (worktree or main tree), or, when $PAR_TEST_EDIT/<spec>
# names a file, appends a line naming the spec to that file instead.
prompt=${3:-}
spec=${prompt##*task spec in }
spec=${spec%% *}
case $spec in
  *.md) ;;
  *) spec='' ;;
esac
if [ -z "$spec" ]; then
  for a in "$@"; do
    case $a in
      *.agent/queue/*.md) spec=$a ;;
    esac
  done
fi
name=${spec##*/}; name=${name%.md}
[ -n "$name" ] || name=unknown
# XDG leak probe (case 3 only, via PAR_TEST_XDG_LEAK): mimic a worker whose
# private data lives under XDG_DATA_HOME, and record where that pointed so
# the test can check the directory is gone after the run.
if [ -n "${PAR_TEST_XDG_LEAK:-}" ] && [ -n "${XDG_DATA_HOME:-}" ]; then
  mkdir -p "$XDG_DATA_HOME/opencode"
  printf 'leaked\n' > "$XDG_DATA_HOME/opencode/opencode.db"
  printf '%s\n' "$XDG_DATA_HOME" >> "$HOME/xdg-dirs.txt"
fi
edit=''
if [ -s "$PAR_TEST_EDIT/$name" ]; then
  edit=$(cat "$PAR_TEST_EDIT/$name")
  # "edited by <x>" maps to the shared target file
  case $edit in "edited by "*) edit=shared.txt ;; esac
fi
if [ -n "$edit" ]; then
  printf 'edited by %s\n' "$name" >> "$edit"
else
  printf '%s\n' "$name" > "done-$name.txt"
fi
EOF

# setup_repo DIR : fresh repo with one commit, on branch "work". The agent's
# scratch subdirs are kept out of the tree the same way agent-run does it
# (info/exclude); .agent/config is committed on purpose so the tree is clean
# under that rule.
setup_repo() {
  mkdir -p "$1"
  git -c init.defaultBranch=main init -q "$1"
  git -C "$1" config user.email test@example.com
  git -C "$1" config user.name Test
  git -C "$1" config commit.gpgsign false
  {
    echo '.agent/queue/'
    echo '.agent/done/'
    echo '.agent/failed/'
    echo '.agent/logs/'
  } > "$1/.git/info/exclude"
  mkdir -p "$1/.agent/queue"
  printf 'TIER=private\n' > "$1/.agent/config"
  echo readme > "$1/README.md"
  git -C "$1" add README.md .agent/config
  git -C "$1" commit -qm init
  git -C "$1" checkout -qb work
}

spec() { # DIR NAME BODY
  printf '%b' "$3" > "$1/.agent/queue/$2.md"
}

run_par() { # DIR CAP -> echoes output, sets global rc
  rc=0
  out=$(cd "$1" && AGENT_KIT="$tmp/kit" AGENT_KIT_LOG="$tmp/log" \
        bash "$par" "$2" </dev/null 2>&1) || rc=$?
}

queue_not_empty() { # DIR -> count of remaining specs
  ls "$1/.agent/queue" 2>/dev/null | grep -c '\.md$'
}

worktree_count() { # DIR
  git -C "$1" worktree list | wc -l | tr -d ' '
}

dirty_lines() { # DIR
  git -C "$1" status --porcelain | wc -l | tr -d ' '
}

# order_check DIR NAME... : every done-NAME.txt must be committed, and each
# one's first appearance in history must not come before the previous one.
order_check() {
  local repo=$1; shift
  local files ln prev=0 name
  files=$(git -C "$repo" log --reverse --name-only --pretty=format: HEAD | sed '/^$/d')
  for name in "$@"; do
    ln=$(printf '%s\n' "$files" | grep -n "^done-$name.txt$" | head -n1 | cut -d: -f1)
    if [ -z "$ln" ]; then
      echo "FAIL: done-$name.txt was never committed" >&2
      fails=$(( fails + 1 ))
      continue
    fi
    if [ "$ln" -lt "$prev" ]; then
      echo "FAIL: done-$name.txt committed before an earlier spec" >&2
      fails=$(( fails + 1 ))
    fi
    prev=$ln
  done
}

names="01-a 02-b 03-c 04-d"

# --- case 1: dependencies and TOUCHES ordering --------------------------------
# 01-a and 02-b independent; 03-c DEPENDS: 01-a; 01-a and 04-d share a
# TOUCHES path. Cap 2: wave 1 = 01-a 02-b, wave 2 = 03-c 04-d.
repo="$tmp/repo1"
setup_repo "$repo"
spec "$repo" 01-a "Independent spec a.\nACCEPT: test -f done-01-a.txt\nTOUCHES: src/a.txt\n"
spec "$repo" 02-b "Independent spec b.\nACCEPT: test -f done-02-b.txt\n"
spec "$repo" 03-c "Spec c, waits for 01-a.\nDEPENDS: 01-a\nACCEPT: test -f done-03-c.txt\n"
spec "$repo" 04-d "Spec d, shares src/a.txt with 01-a.\nTOUCHES: src/a.txt\nACCEPT: test -f done-04-d.txt\n"

run_par "$repo" 2
expect "case 1: run exits 0" 0 "$rc"
for name in $names; do
  contains "case 1: run reports PASS for $name" "PASS $name" "$out"
  expect "case 1: done-$name.txt committed with its content" "$name" \
         "$(git -C "$repo" show "HEAD:done-$name.txt" 2>/dev/null || echo MISSING)"
done
order_check "$repo" $names
expect "case 1: commits land on branch work" work "$(git -C "$repo" rev-parse --abbrev-ref HEAD)"
expect "case 1: queue ends empty" 0 "$(queue_not_empty "$repo")"
expect "case 1: only the main worktree remains" 1 "$(worktree_count "$repo")"
expect "case 1: working tree left clean" 0 "$(dirty_lines "$repo")"

# --- case 2: undeclared same-file collision -----------------------------------
# Two parallel specs edit the same file without declaring TOUCHES, so they
# land in one wave. The collision must be detected and the second spec
# re-run sequentially; both edits must survive in the committed file.
repo="$tmp/repo2"
setup_repo "$repo"
spec "$repo" 01-x "Edits shared.txt.\nEDIT: shared.txt\nACCEPT: grep -q 01-x shared.txt\n"
spec "$repo" 02-y "Also edits shared.txt.\nEDIT: shared.txt\nACCEPT: grep -q 02-y shared.txt\n"
printf 'edited by 01-x\n' > "$tmp/editmap/01-x"
printf 'edited by 02-y\n' > "$tmp/editmap/02-y"

run_par "$repo" 2
expect "case 2: run exits 0" 0 "$rc"
contains "case 2: run reports PASS for 01-x" "PASS 01-x" "$out"
contains "case 2: second spec passes via the fallback: PASS for 02-y" "PASS 02-y" "$out"
shared=$(git -C "$repo" show HEAD:shared.txt 2>/dev/null || echo MISSING)
contains "case 2: first spec's edit kept in shared.txt" "edited by 01-x" "$shared"
contains "case 2: second spec's edit applied to shared.txt" "edited by 02-y" "$shared"
expect "case 2: queue ends empty" 0 "$(queue_not_empty "$repo")"
expect "case 2: only the main worktree remains" 1 "$(worktree_count "$repo")"
expect "case 2: working tree left clean" 0 "$(dirty_lines "$repo")"

# --- case 3: xdg-leak -----------------------------------------------------------
# agent-run-par sets each worker's XDG_DATA_HOME to a directory inside its git
# worktree, so agent-run's `git add -A` commit sweeps the worker's data files
# (opencode.db, logs) into the project history. The stub worker writes such a
# file under XDG_DATA_HOME (recording the path under $HOME) before writing its
# spec's output file. Every commit the run makes on the branch must touch only
# the spec's own output file, no opencode.db may exist under the repo, and the
# XDG directory must be gone with the removed worktree.
repo="$tmp/repo3"
setup_repo "$repo"
spec "$repo" 01-z "Writes private data under XDG_DATA_HOME.\nACCEPT: test -f done-01-z.txt\n"
base=$(git -C "$repo" rev-parse HEAD)
rm -f "$HOME/xdg-dirs.txt"
PAR_TEST_XDG_LEAK=1
export PAR_TEST_XDG_LEAK
run_par "$repo" 2
unset PAR_TEST_XDG_LEAK

expect "case 3: run exits 0" 0 "$rc"
contains "case 3: run reports PASS for 01-z" "PASS 01-z" "$out"
expect "case 3: done-01-z.txt committed with its content" "01-z" \
       "$(git -C "$repo" show "HEAD:done-01-z.txt" 2>/dev/null || echo MISSING)"
expect "case 3: queue ends empty" 0 "$(queue_not_empty "$repo")"
expect "case 3: only the main worktree remains" 1 "$(worktree_count "$repo")"
expect "case 3: working tree left clean" 0 "$(dirty_lines "$repo")"
expect "case 3: worker recorded its XDG_DATA_HOME" recorded \
       "$([ -s "$HOME/xdg-dirs.txt" ] && echo recorded || echo missing)"

ncommits=$(git -C "$repo" rev-list --count "$base..HEAD")
if [ "$ncommits" -lt 1 ]; then
  echo "FAIL: case 3: run made no commits on the branch" >&2
  fails=$(( fails + 1 ))
fi

# Every commit the run made must list only the spec's own output file.
leaked=''
for c in $(git -C "$repo" rev-list --reverse "$base..HEAD"); do
  files=$(git -C "$repo" show --name-only --format= "$c")
  if [ "$files" != "done-01-z.txt" ]; then
    leaked="$leaked|$files"
  fi
done
expect "case 3: every commit lists only the spec's output file" "" "${leaked#|}"

# No opencode.db path anywhere under the repo: not tracked, not on disk.
expect "case 3: opencode.db not tracked by git" 0 \
       "$(git -C "$repo" ls-files | grep -c 'opencode\.db')"
expect "case 3: opencode.db not on disk under the repo" 0 \
       "$(find "$repo" -name '*opencode.db*' | wc -l | tr -d ' ')"

# The directory XDG_DATA_HOME pointed at must be gone with its worktree.
xdg_dir=$(head -n1 "$HOME/xdg-dirs.txt" 2>/dev/null || true)
expect "case 3: XDG_DATA_HOME dir removed with the worktree" gone \
       "$([ -n "$xdg_dir" ] && [ ! -d "$xdg_dir" ] && echo gone || echo present)"

# --- case 4: DEPENDS across waves, and one calibration row for the run ------------
# 01-f fails; 02-g DEPENDS on it and must be SKIPPED without a worker run, as agent-run
# does sequentially. Children skip calibration; the parallel run writes one row itself.
repo="$tmp/repo4"
setup_repo "$repo"
spec "$repo" 01-f "Fails.\nACCEPT: test -f done-01-f.txt\n"
spec "$repo" 02-g "Needs 01-f.\nDEPENDS: 01-f\nACCEPT: test -f done-02-g.txt\n"
cat > "$tmp/kit/judge" <<'EOF2'
#!/bin/bash
case "$(basename "$1")" in 01-f*) echo FAIL; exit 0;; esac
[ "${2:-x}" = "${3:-y}" ] && echo FAIL || echo PASS
EOF2
cat > "$tmp/kit/budget" <<EOF2
#!/bin/bash
[ -e "$tmp/b1" ] && m=11 || { touch "$tmp/b1"; m=10; }
echo "OK rolling 1 weekly 1 monthly \$m headroom 5"
EOF2
printf '#!/bin/bash\necho 100\n' > "$tmp/kit/tokens"
rm -f "$tmp/log/calib.csv"
run_par "$repo" 2
contains "case 4: dependent of a failed spec is skipped" "SKIPPED 02-g: depends on 01-f" "$out"
expect "case 4: no worker output for the skipped spec" 0 "$(git -C "$repo" ls-files | grep -c done-02-g)"
expect "case 4: skipped spec moved to failed" yes "$([ -f "$repo/.agent/failed/02-g.md" ] && echo yes || echo no)"
expect "case 4: one calibration row for the parallel run" 1 "$(grep -c ',repo4,10,11,' "$tmp/log/calib.csv" 2>/dev/null || echo 0)"

if [ "$fails" -gt 0 ]; then
  echo "$fails test(s) failed" >&2
  exit 1
fi
echo "all agent-run-par tests passed"
exit 0
