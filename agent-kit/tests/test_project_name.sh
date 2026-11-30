#!/bin/bash
# Test that a git worktree counts as its main repo's project (no AGENT_PROJECT needed):
# agent-plan inside a worktree uses the main repo's stats rows.
set -u
export LC_ALL=C
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/pname-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
unset AGENT_PROJECT OPENCODE_GO_KEY; export OPENCODE_DB=/nonexistent HOME="$tmp/home"; mkdir -p "$HOME"
k="$tmp/kit"; mkdir -p "$k" "$tmp/log"; printf '%s\n' m/a '# retry-with' m/r > "$k/models.txt"
{ echo date,project,task,model,tier,result,secs,tokens
  for i in 1 2 3; do echo "d,myproj,t,m/a,private,PASS,1,77777"; done
  for i in 1 2 3; do echo "d,wt-xyz,t,m/a,private,PASS,1,11111"; done; } > "$tmp/log/stats.csv"
r="$tmp/myproj"; mkdir -p "$r"; git -c init.defaultBranch=main init -q "$r"
git -C "$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$r" worktree add -q "$tmp/wt-xyz" -b side
mkdir -p "$tmp/wt-xyz/.agent/queue"; printf 'DIFFICULTY: easy\nACCEPT: true\n' > "$tmp/wt-xyz/.agent/queue/01-x.md"
out=$(cd "$tmp/wt-xyz" && AGENT_KIT="$k" AGENT_KIT_LOG="$tmp/log" bash "$kit/agent-plan" 2>&1)
case "$out" in *"PLAN 01-x | easy | m/a -> retry m/r | first 77777 "*) echo "test_project_name: ok";; *) echo "FAIL: worktree did not use main repo rows"; echo "$out"; exit 1;; esac
