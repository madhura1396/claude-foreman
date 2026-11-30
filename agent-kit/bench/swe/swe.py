#!/usr/bin/env python3
"""SWE-bench Lite A/B harness: agent-kit manager vs Claude alone on real, already-fixed GitHub bugs.

usage: swe.py prep ID ARM     snapshot the pre-fix tree into ~/swe-bench/runs/ID/ARM (one commit, no
                              upstream history, so the fix cannot be read from git) and build the venv
       swe.py gold ID         check the grader: upstream tests fail on the base tree, pass with the fix
       swe.py grade ID ARM    lay the upstream test patch over ARM's tree and run FAIL_TO_PASS + PASS_TO_PASS
Data: ~/swe-bench/lite.json (rows), ~/swe-bench/src/<repo>.git (bare upstream clones).
Venvs live in /private/tmp/swe-venvs/ID: workers' sandbox can read /private/tmp and /opt/homebrew only.
"""
import json, os, re, shutil, subprocess, sys, tempfile

ROOT = os.path.expanduser("~/swe-bench")
PY = "/opt/homebrew/bin/python3.9"
DEPS = {"django/django": ["asgiref<3.6", "sqlparse<0.5", "pytz"],
        "sympy/sympy": ["mpmath==1.3.0", "pytest<7"]}


def row(iid):
    rows = json.load(open(f"{ROOT}/lite.json"))
    if os.path.exists(f"{ROOT}/features.json"):
        rows += json.load(open(f"{ROOT}/features.json"))
    return next(r for r in rows if r["instance_id"] == iid)


def sh(cmd, cwd=None, inp=None, check=True, env=None):
    p = subprocess.run(cmd, cwd=cwd, input=inp, env=env, text=True, capture_output=True, shell=isinstance(cmd, str))
    if check and p.returncode:
        sys.exit(f"failed: {cmd}\n{p.stdout[-2000:]}\n{p.stderr[-2000:]}")
    return p


def venv(r):
    v = f"/private/tmp/swe-venvs/{r['instance_id']}"
    if not os.path.exists(f"{v}/bin/python"):
        sh(["uv", "venv", "-q", "--python", r.get("python", PY), v])
        sh(["uv", "pip", "install", "-q", "--python", f"{v}/bin/python", *r.get("deps", DEPS[r["repo"]])])
    return v


def snapshot(r, dest):
    bare = f"{ROOT}/src/{r['repo'].split('/')[1]}.git"
    os.makedirs(dest)
    sh(f"git -C {bare} archive {r['base_commit']} | tar -x -C {dest}")
    for c in (["init", "-q", "-b", "main"], ["add", "-A"],
              ["-c", "user.name=bench", "-c", "user.email=bench@localhost", "commit", "-qm", "base"]):
        sh(["git", *c], cwd=dest)


def prep(iid, arm):
    r = row(iid); dest = f"{ROOT}/runs/{iid}/{arm}"
    if os.path.exists(dest):
        sys.exit(f"{dest} exists")
    snapshot(r, dest); v = venv(r)
    with open(f"{ROOT}/runs/{iid}/issue.txt", "w") as f:
        f.write(r["problem_statement"])
    print(dest, v)


def test_files(r):
    return sorted(set(re.findall(r"^\+\+\+ b/(\S+)", r["test_patch"], re.M)))


def run_tests(r, tree):
    """Return {test name: passed} for the test files the upstream test patch touches."""
    v = venv(r); files = test_files(r); env = dict(os.environ, PYTHONPATH=tree, PYTHONDONTWRITEBYTECODE="1")
    if r["repo"] == "django/django":
        labels = [f[len("tests/"):-3].replace("/", ".") for f in files if f.endswith(".py")]
        p = sh([f"{v}/bin/python", "runtests.py", "--parallel", "1", "-v", "2", *labels],
               cwd=f"{tree}/tests", check=False, env=env)
        out = p.stdout + p.stderr
        res = {}
        # -v 2 prints "name (mod.Class)", then the docstring's first line if any; SWE-bench names such tests by the docstring
        for m in re.finditer(r"^(\w+) \(([\w.]+)\)(?:\n(.*?))? \.\.\. (ok|FAIL|ERROR|skipped.*|expected failure)$", out, re.M):
            good = not m.group(4).startswith(("FAIL", "ERROR"))
            res[f"{m.group(1)} ({m.group(2)})"] = good
            if m.group(3): res[m.group(3)] = good
        for m in re.finditer(r"^(ERROR|FAIL): (\w+) \(([\w.]+)\)", out, re.M):
            res[f"{m.group(2)} ({m.group(3)})"] = False
        return res, out
    p = sh([f"{v}/bin/python", "-m", "pytest", "-q", "-rA", "-p", "no:cacheprovider", *files], cwd=tree, check=False, env=env)
    out = p.stdout + p.stderr
    res = {}
    for m in re.finditer(r"^(PASSED|FAILED|ERROR|XFAIL|SKIPPED) \S*?::(\w+)", out, re.M):
        res[m.group(2)] = m.group(1) in ("PASSED", "XFAIL", "SKIPPED")
    return res, out


def score(r, tree, patch=None):
    work = tempfile.mkdtemp(prefix="swe-grade.")
    try:
        shutil.copytree(tree, f"{work}/t", ignore=shutil.ignore_patterns(".git", ".agent", "__pycache__"))
        bare = f"{ROOT}/src/{r['repo'].split('/')[1]}.git"
        for f in test_files(r):   # like SWE-bench: the arm's edits to the upstream test files are reset first
            t = f"{work}/t/{f}"; old = sh(["git", "-C", bare, "show", f"{r['base_commit']}:{f}"], check=False)
            if old.returncode == 0:
                os.makedirs(os.path.dirname(t), exist_ok=True); open(t, "w").write(old.stdout)
            elif os.path.exists(t):
                os.remove(t)
        for pt in ([patch] if patch else []) + [r["test_patch"]]:
            sh(["git", "apply", "--whitespace=nowarn", "-"], cwd=f"{work}/t", inp=pt)
        res, out = run_tests(r, f"{work}/t")
    finally:
        shutil.rmtree(work)
    f2p, p2p = json.loads(r["FAIL_TO_PASS"]), json.loads(r["PASS_TO_PASS"])
    ok = lambda names: sum(1 for n in names if res.get(n) is True)
    return ok(f2p), len(f2p), ok(p2p), len(p2p), out


def feature(sha, python, deps):
    """Turn a merged Django feature commit into a task row: base = parent, spec = its docs diff,
    tests = its tests diff, FAIL_TO_PASS / PASS_TO_PASS measured by running both trees."""
    bare = f"{ROOT}/src/django.git"
    g = lambda *a: sh(["git", "-C", bare, *a]).stdout
    full = g("rev-parse", sha).strip(); base = g("rev-parse", f"{full}^").strip()
    diff = lambda *paths: g("diff", base, full, "--", *paths)
    r = {"instance_id": f"django-feat-{full[:10]}", "repo": "django/django", "base_commit": base,
         "python": python, "deps": deps, "patch": diff("django"), "test_patch": diff("tests"),
         "problem_statement": g("log", "-1", "--format=%s%n%n%b", full).split("\nCo-authored-by")[0].strip()
         + "\n\nThe documentation for the feature (already written; implement what it describes):\n\n" + diff("docs"),
         "FAIL_TO_PASS": "[]", "PASS_TO_PASS": "[]"}
    t = tempfile.mkdtemp(prefix="swe-feat."); snapshot(r, f"{t}/t")
    def results(patch):
        w = tempfile.mkdtemp(prefix="swe-feat-run."); shutil.copytree(f"{t}/t", f"{w}/t", ignore=shutil.ignore_patterns(".git"))
        for pt in ([patch] if patch else []) + [r["test_patch"]]:
            sh(["git", "apply", "--whitespace=nowarn", "-"], cwd=f"{w}/t", inp=pt)
        res, _ = run_tests(r, f"{w}/t"); shutil.rmtree(w); return res
    before, after = results(None), results(r["patch"]); shutil.rmtree(t)
    r["FAIL_TO_PASS"] = json.dumps(sorted(n for n, ok in after.items() if ok and not before.get(n)))
    r["PASS_TO_PASS"] = json.dumps(sorted(n for n, ok in after.items() if ok and before.get(n)))
    rows = json.load(open(f"{ROOT}/features.json")) if os.path.exists(f"{ROOT}/features.json") else []
    rows = [x for x in rows if x["instance_id"] != r["instance_id"]] + [r]
    json.dump(rows, open(f"{ROOT}/features.json", "w"), indent=1)
    print(f"FEATURE {r['instance_id']} F2P {len(json.loads(r['FAIL_TO_PASS']))} P2P {len(json.loads(r['PASS_TO_PASS']))} spec {len(r['problem_statement'])} chars")


def main():
    cmd, iid = sys.argv[1], sys.argv[2]
    if cmd == "feature":   # swe.py feature SHA PYTHON DEP...
        return feature(iid, sys.argv[3], sys.argv[4:])
    r = row(iid)
    if cmd == "prep":
        prep(iid, sys.argv[3])
    elif cmd == "gold":
        base = tempfile.mkdtemp(prefix="swe-gold."); snapshot(r, f"{base}/t")
        a = score(r, f"{base}/t"); b = score(r, f"{base}/t", r["patch"]); shutil.rmtree(base)
        good = a[0] == 0 and b[0] == b[1] and b[2] == b[3]
        print(f"GOLD {iid} base F2P {a[0]}/{a[1]} | fixed F2P {b[0]}/{b[1]} P2P {b[2]}/{b[3]} | {'OK' if good else 'BAD'}")
        if not good:
            print(b[4][-3000:])
    elif cmd == "grade":
        f, fn, p, pn, out = score(r, f"{ROOT}/runs/{iid}/{sys.argv[3]}")
        resolved = f == fn and p == pn
        print(f"GRADE {iid} {sys.argv[3]} F2P {f}/{fn} P2P {p}/{pn} {'RESOLVED' if resolved else 'NOT RESOLVED'}")
        if not resolved and "-v" in sys.argv:
            print(out[-3000:])


if __name__ == "__main__":
    main()
