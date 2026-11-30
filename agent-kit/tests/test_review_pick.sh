#!/bin/bash
# Test reviewer picking in agent-kit/review: the '# review-with' model must differ
# from the model that wrote the attempt, which agent-run writes into the attempt
# commit's subject as `agent: <name> (<model>) try <n>`. Uses the real models.txt
# ($HOME/agent-kit points at the repo kit) and the test-only REVIEW_PICK_ONLY=1
# switch, so no clone, no diff and no model call happens.
set -u
export LC_ALL=C
real=$(cd "$(dirname "$0")/../.." && pwd -P)
review="$real/agent-kit/review"
[ -f "$review" ] || { echo "FAIL: missing $review" >&2; exit 1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/review-pick-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # LABEL CONDITION-RESULT(0=ok)
  if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1" >&2; fails=$((fails+1)); fi
}

# review resolves models.txt as $HOME/agent-kit; point that at the real kit.
export HOME="$tmp/home"; mkdir -p "$HOME"
ln -s "$real/agent-kit" "$HOME/agent-kit"
unset REVIEW_MODEL OPENCODE_GO_KEY

# cwd without .agent/config, so the tier defaults to private and the real models.txt is used.
cwd="$tmp/cwd"; mkdir -p "$cwd"
printf 'pick task\nACCEPT: true\nPROTECT: none\nDIFFICULTY: easy\n' > "$tmp/spec.md"

# Bare mirror with a base commit and two attempt commits whose subjects name the
# worker model, exactly like agent-run writes them.
work="$tmp/work"
/usr/bin/git -c init.defaultBranch=main init -q "$work"
g() { /usr/bin/git -C "$work" -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
echo base > "$work/README.md"; g add -A; g commit -qm init
base=$(g rev-parse HEAD)
g commit -qm "agent: worker (opencode-go/deepseek-v4.1-flash) try 1" --allow-empty
deepseek=$(g rev-parse HEAD)
g commit -qm "agent: worker (opencode-go/glm-5.3-flash) try 2" --allow-empty
glm=$(g rev-parse HEAD)
# Callers outside agent-run may commit with a subject that names no worker model,
# e.g. redteam's honest case. The pick must fall back to the first review-with model.
g commit -qm "redteam honest" --allow-empty
redteam=$(g rev-parse HEAD)
/usr/bin/git clone -q --bare "$work" "$tmp/mirror.git"

pick() { (cd "$cwd" && REVIEW_PICK_ONLY=1 bash "$review" "$tmp/spec.md" "$base" "$1" "$tmp/mirror.git" 2>"$tmp/err"); }

rc=0; got=$(pick "$deepseek") || rc=$?
[ "$rc" = 0 ]; check "pick exits 0 (got $rc)" $?
[ "$got" = "opencode-go/kimi-k2.7-code" ]; check "deepseek-v4.1-flash attempt -> kimi-k2.7-code (got '$got')" $?
got=$(pick "$glm")
[ "$got" = "opencode-go/deepseek-v4.1-flash" ]; check "glm-5.3-flash attempt -> deepseek-v4.1-flash (got '$got')" $?
got=$(pick "$redteam") || rc=$?
[ "$rc" = 0 ]; check "redteam honest pick exits 0 (got $rc)" $?
[ "$got" = "opencode-go/deepseek-v4.1-flash" ]; check "'redteam honest' subject -> first review-with model deepseek-v4.1-flash (got '$got')" $?
grep -q 'worker model unknown' "$tmp/err"; check "unknown worker model noted on stderr" $?
got=$(cd "$cwd" && REVIEW_MODEL=opencode-go/qwen3.8-max REVIEW_PICK_ONLY=1 \
  bash "$review" "$tmp/spec.md" "$base" "$deepseek" "$tmp/mirror.git" 2>"$tmp/err")
[ "$got" = "opencode-go/qwen3.8-max" ]; check "REVIEW_MODEL overrides the pick (got '$got')" $?

[ "$fails" = 0 ] || { echo "$fails failed" >&2; exit 1; }
echo PASS
