#!/bin/bash
# Test retry-pick: best pass rate over >=5 judged tries among worker models, skipping excluded ones.
set -u
kit=$(cd "$(dirname "$0")/.." && pwd -P)  # -P: cp -R of a symlinked kit would copy the link, and stubs would overwrite the real kit
tmp=$(mktemp -d "${TMPDIR:-/tmp}/rpick-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
fail=0
want() { got=$(bash "$kit/retry-pick" "$tmp/models.txt" "$tmp/stats.csv" "$2"); [ "$got" = "$1" ] || { echo "FAIL: exclude '$2' -> '$got', want '$1'"; fail=1; }; }
printf '%s\n' '# list' m/a m/b '# hard-from' m/c m/d '# retry-with' auto '# review-with' m/v > "$tmp/models.txt"
{ echo date,project,task,model,tier,result,secs,tokens
  for i in 1 2 3 4 5 6 7 8 9 10; do echo "d,p,t,m/a,private,PASS,1,1"; done                  # 10/10 but excluded below
  for i in 1 2 3 4 5 6 7 8; do echo "d,p,t,m/c,private,PASS,1,1"; done; echo "d,p,t,m/c,private,FAIL,1,1"; echo "d,p,t,m/c,private,TIMEOUT,1,1"   # 8/10
  for i in 1 2 3 4; do echo "d,p,t,m/d,private,PASS,1,1"; done                                  # 4 tries: too few
  for i in 1 2 3 4 5; do echo "d,p,t,m/b,private,FAIL,1,1"; done                                # 0/5
  for i in 1 2 3 4 5 6; do echo "d,p,t,m/v,private,PASS,1,1"; done                              # reviewer, not a worker
  echo "d,p,t,m/c,private,UNAVAILABLE,1,1"; echo "d,p,t,m/c,private,SKIPPED,1,1"; } > "$tmp/stats.csv"
want m/a ""
want m/c "m/a"
want m/c "m/a m/b"
want m/d "m/a m/c"          # m/b is proven 0%; untested m/d is preferred
want m/b "m/a m/c m/d"       # nothing else left
want m/a "m/x"
rm "$tmp/stats.csv"; want m/b "m/a"   # no stats: list order
[ "$fail" = 0 ] && echo "test_retry_pick: ok"
exit $fail
