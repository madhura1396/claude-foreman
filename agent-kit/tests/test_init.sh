#!/bin/bash
# Test agent-kit/agent-init (invoked as: bash <kit>/agent-init from the cwd
# being initialized). Creates a temp git repo, runs agent-init twice to check
# idempotence (including the .agent/config comment keys), and a temp non-repo
# to check it refuses. Exits non-zero on any failed assertion. Does NOT create
# agent-kit/agent-init itself.

set -u
export LC_ALL=C

kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
init="$kit/agent-init"

if [ ! -f "$init" ]; then
  echo "FAIL: missing $init" >&2
  exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/init-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

repo="$tmp/repo"
mkdir "$repo"
git -C "$repo" init -q

if ! (cd "$repo" && bash "$init"); then
  echo "FAIL: agent-init exited non-zero in a git repo" >&2
  exit 1
fi

for f in .agent/STATE.md .agent/DECISIONS.md AGENTS.md CLAUDE.md; do
  if [ ! -f "$repo/$f" ]; then
    echo "FAIL: agent-init did not create $f" >&2
    exit 1
  fi
done

if [ ! -d "$repo/.agent/queue" ]; then
  echo "FAIL: agent-init did not create directory .agent/queue" >&2
  exit 1
fi

for line in .agent/queue/ .agent/done/ .agent/failed/ .agent/logs/; do
  if ! grep -qxF "$line" "$repo/.gitignore"; then
    echo "FAIL: .gitignore is missing line: $line" >&2
    exit 1
  fi
done

if [ "$(grep -c . "$repo/CLAUDE.md")" -ne 1 ]; then
  echo "FAIL: CLAUDE.md does not have exactly one line" >&2
  exit 1
fi

# A fresh init must write the JUDGE_SETUP comment into .agent/config.
if [ ! -f "$repo/.agent/config" ]; then
  echo "FAIL: agent-init did not create .agent/config" >&2
  exit 1
fi
if ! grep -q 'JUDGE_SETUP' "$repo/.agent/config"; then
  echo "FAIL: fresh init did not write the JUDGE_SETUP comment to .agent/config" >&2
  exit 1
fi

if ! grep -qx 'TIER=private' "$repo/.agent/config"; then
  echo "FAIL: fresh init did not write TIER=private to .agent/config" >&2
  exit 1
fi

# Headless approvals: the allowlist names the kit commands and the hidden dir.
for rule in 'Bash(bash ~/agent-kit/agent-run:*)' 'Edit(~/.agent-kit/hidden/**)' 'Edit(~/.agent-kit/ref/**)' 'Edit(.gitignore)' 'Bash(grep:*)'; do
  if ! /usr/bin/python3 -c 'import json,sys; sys.exit(sys.argv[1] not in json.load(open(sys.argv[2]))["permissions"]["allow"])' "$rule" "$repo/.claude/settings.json"; then
    echo "FAIL: .claude/settings.json lacks $rule" >&2
    exit 1
  fi
done
if ! HOME="$HOME" /usr/bin/python3 -c 'import json,os,sys; d=json.load(open(sys.argv[1]))["permissions"]["additionalDirectories"]; sys.exit(os.path.expanduser("~/.agent-kit/hidden") not in d or os.path.expanduser("~/.agent-kit/ref") not in d)' "$repo/.claude/settings.json"; then
  echo "FAIL: .claude/settings.json lacks the hidden/ref additionalDirectories" >&2
  exit 1
fi
# An existing settings file keeps its keys and entries; a rerun adds no duplicates.
printf '{"model":"x","permissions":{"allow":["Bash(make:*)"]}}\n' > "$repo/.claude/settings.json"
(cd "$repo" && bash "$init" >/dev/null) || { echo "FAIL: init on existing settings" >&2; exit 1; }
(cd "$repo" && bash "$init" >/dev/null)
if ! /usr/bin/python3 -c '
import json,sys; d=json.load(open(sys.argv[1])); a=d["permissions"]["allow"]
x=d["permissions"]["additionalDirectories"]
sys.exit(not (d["model"]=="x" and a[0]=="Bash(make:*)" and len(a)==len(set(a)) and len(a)>10 and len(x)==len(set(x))==2))' "$repo/.claude/settings.json"; then
  echo "FAIL: settings merge lost entries or duplicated them" >&2
  exit 1
fi

# Idempotence: a second run must not overwrite AGENTS.md.
printf 'custom\n' > "$repo/AGENTS.md"
# ...and must leave an existing .agent/config unchanged.
printf 'TIER=private\n' > "$repo/.agent/config"

if ! (cd "$repo" && bash "$init"); then
  echo "FAIL: second agent-init run exited non-zero" >&2
  exit 1
fi

if [ "$(cat "$repo/AGENTS.md")" != "custom" ]; then
  echo "FAIL: second agent-init run overwrote AGENTS.md" >&2
  exit 1
fi

if [ "$(cat "$repo/.agent/config")" != "TIER=private" ]; then
  echo "FAIL: second agent-init run touched an existing .agent/config" >&2
  exit 1
fi

# Must refuse outside a git repository. The temp dir may sit under a home
# directory that is itself a git repo, so ceiling the search at the temp dir
# to stop git from finding that repo.
nogit="$tmp/nogit"
mkdir "$nogit"

if (cd "$nogit" && GIT_CEILING_DIRECTORIES="$tmp" bash "$init") 2>/dev/null; then
  echo "FAIL: agent-init exited 0 outside a git repo" >&2
  exit 1
fi

echo "ok: agent-init created files, config comment keys, gitignore entries, one-line CLAUDE.md, is idempotent, and refuses non-repos"
exit 0
