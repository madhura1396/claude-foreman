#!/bin/bash
# Test ratio: worker bytes from the run's diff, Claude bytes from specs, protected tests, hidden dirs.
set -u
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ratio-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
r="$tmp/r"; mkdir -p "$r/tests" "$tmp/specs" "$tmp/hidden/01-a"; cd "$r"; git init -q
c() { git -c user.name=t -c user.email=t@t commit -qm "$1"; }
printf '%040d\n' 0 > tests/test_a.py; printf 'x\n' > lib.py; git add -A; c base   # contract: 41 B
b0=$(git rev-parse HEAD)
printf '%099d\n' 0 >> lib.py; mkdir .agent; echo junk > .agent/x; git add -A; c work   # worker: 100 B, .agent ignored
printf 'S\nPROTECT: tests/test_a.py lib.py\n' > "$tmp/specs/01-a.md"                        # 34 B; lib.py is not a test
printf 'S\nPROTECT: tests/test_a.py\n' > "$tmp/specs/02-b.md"                                # 27 B; test counted once
printf '%018d\n' 0 > "$tmp/hidden/01-a/test_h.py"                                            # 19 B
out=$(bash "$kit/ratio" "$b0" HEAD "$tmp/specs" "$tmp/hidden")
exp="RATIO 0.83 | workers 100 B / claude 121 B (specs 61, contracts 41, hidden 19) | target well above 1"
[ "$out" = "$exp" ] || { echo "FAIL: got '$out'"; exit 1; }
out=$(bash "$kit/ratio" "$b0" "$b0" "$tmp/none" "$tmp/hidden")
case "$out" in "RATIO n/a | workers 0 B"*) ;; *) echo "FAIL: empty run: '$out'"; exit 1;; esac
echo PASS
