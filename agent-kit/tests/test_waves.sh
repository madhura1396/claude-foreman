#!/bin/bash
# Test agent-kit/waves.
# Builds temp queue dirs and checks the wave grouping rules.
# Exits non-zero on any mismatch.

set -u
export LC_ALL=C

kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
waves="$kit/waves"

if [ ! -f "$waves" ]; then
  echo "FAIL: missing $waves" >&2
  exit 1
fi

fails=0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/waves-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

ok() { echo "ok: $1"; }

expect() { # LABEL EXPECTED ACTUAL
  if [ "$2" = "$3" ]; then
    ok "$1"
  else
    echo "FAIL: $1" >&2
    printf 'expected:\n%s\n--\n' "$2" >&2
    printf 'actual:\n%s\n--\n' "$3" >&2
    fails=$(( fails + 1 ))
  fi
}

# queue DIR NAME [BODY] : write one spec
queue() {
  mkdir -p "$1"
  printf '%b' "${3:-}" > "$1/$2.md"
}

run() { # DIR CAP(omit for default)
  if [ $# -ge 2 ]; then
    bash "$waves" "$1" "$2"
  else
    bash "$waves" "$1"
  fi
}

# 1. all independent, cap 2: pairs
d="$tmp/pairs"
queue "$d" a; queue "$d" b; queue "$d" c; queue "$d" d
out=$(run "$d" 2)
expect "independent specs with cap 2 pair up" "a b
c d" "$out"
expect "independent specs with cap 2 exit 0" 0 "$?"

# 2. default cap is 2
out=$(run "$d")
expect "default cap is 2" "a b
c d" "$out"

# 3. DEPENDS chain: one spec per wave, deps first
d="$tmp/chain"
queue "$d" a "DEPENDS: b\n"
queue "$d" b "DEPENDS: c\n"
queue "$d" c
out=$(run "$d" 2)
expect "dependency chain gives one name per wave" "c
b
a" "$out"

# 4. a spec waits for a later-sorted dependency (filename order is not placement order)
d="$tmp/wait"
queue "$d" a "DEPENDS: b\n"
queue "$d" b
out=$(run "$d" 2)
expect "dependent spec sorts after its later-named dependency" "b
a" "$out"

# 5. shared TOUCHES path splits two specs even though cap would fit both
d="$tmp/touch"
queue "$d" a "TOUCHES: src/x.py\n"
queue "$d" b "TOUCHES: src/x.py\n"
out=$(run "$d" 2)
expect "shared TOUCHES path splits two specs" "a
b" "$out"

# 6. an unrelated spec still packs into the first wave
d="$tmp/touch3"
queue "$d" a "TOUCHES: src/x.py\n"
queue "$d" b "TOUCHES: src/x.py\n"
queue "$d" c
out=$(run "$d" 2)
expect "unrelated spec packs with the first toucher" "a c
b" "$out"

# 7. cap 3 packs three independents on one wave
d="$tmp/pack"
queue "$d" a; queue "$d" b; queue "$d" c
out=$(run "$d" 3)
expect "cap 3 packs three" "a b c" "$out"

# 8. cap 3 with a fourth spec: overflow goes to wave 2
d="$tmp/pack4"
queue "$d" a; queue "$d" b; queue "$d" c; queue "$d" d
out=$(run "$d" 3)
expect "cap 3 with four specs overflows to a second wave" "a b c
d" "$out"

# 9. unknown dependency names are ignored
d="$tmp/ghost"
queue "$d" a "DEPENDS: ghost nothing\n"
queue "$d" b
out=$(run "$d" 2)
expect "unknown dependencies are ignored" "a b" "$out"

# 10. dependencies shared across waves: placement goes after the latest one
d="$tmp/spread"
queue "$d" a
queue "$d" b
queue "$d" c
queue "$d" d
queue "$d" e "DEPENDS: a b\n"
out=$(run "$d" 2)
expect "spec lands after every wave holding its dependencies" "a b
c d
e" "$out"

# 11. touch conflicts are per path, not global
d="$tmp/paths"
queue "$d" a "TOUCHES: src/x.py\n"
queue "$d" b "TOUCHES: src/y.py\n"
out=$(run "$d" 2)
expect "different TOUCHES paths do not conflict" "a b" "$out"

# 12. empty queue: no output, exit 0
d="$tmp/empty"
mkdir -p "$d"
out=$(run "$d" 2)
expect "empty queue prints nothing" "" "$out"

# 13. usage errors exit non-zero
bash "$waves" >/dev/null 2>&1
expect "missing queuedir arg exits non-zero" 2 "$?"

if [ "$fails" -gt 0 ]; then
  echo "$fails test(s) failed" >&2
  exit 1
fi
echo "all wave tests passed"
exit 0
