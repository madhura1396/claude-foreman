---
name: delegate
description: Hand implementation work to free OpenCode workers. Use for any code change, test writing, or mechanical edit instead of editing files yourself.
---
1. Be on a feature branch with a clean working tree. For a public or personal repo you may put `TIER=public` in `.agent/config`; anything with client code stays on the default private tier.
2. Every call you make re-reads your whole context (~18k to 45k tokens), so spend calls on specs and tests, not on checks and commits the scripts do for you. Unless the prompt says agent-manager started the session, run `bash ~/agent-kit/agent-mark spec-start` as a command of its own (not chained with `&&` or `;`: a headless session can deny the whole chain, and the phase is then never recorded). If it prints `WARN session context`, stop: run the handoff skill and clear the session first (every turn re-reads the whole session; at ~450k per turn the cheerup pilot cost Claude 2x a direct build). Then split the work into small tasks, one file or one function each. (agent-run marks run-start and run-end; `agent-mark --show` prints the manager's token cost per phase.)
3. For each task write .agent/queue/NN-short-name.md containing:
   - the goal in plain words, with exact file paths
   - what must not change
   - a line `ACCEPT: <shell command that fails now and passes when done>`
   - a line `PROTECT: <space-separated paths the worker may not edit, such as the tests>`. The judge restores PROTECT paths from the base commit (`--ship` commits them for you), so a git-ignored path (like `.agent`) makes every attempt FAIL. No spaces in PROTECT paths: the list is split on spaces.
   - a line `TOUCHES: <paths>` naming the files the worker creates or edits. Required when ACCEPT imports a module that does not exist yet (`TOUCHES: unit.py`): without it the preflight reads `No module named 'unit'` as a broken environment and SKIPS the spec.
   - optionally `CONTEXT: <paths>`: the files the worker should start from (default: TOUCHES plus the protected test files). Name the modules it must call or imitate; workers otherwise spend most tokens exploring the repo.
   - a line `DIFFICULTY: easy|medium|hard`. easy: one function, no design choice (starts at the fastest model). hard: several functions or an algorithm (starts at the strongest coder, skipping the fast ones). medium or missing: the default list order. Once the kit has calibration data, models are reordered by cost per success. easy also gets a 300 s worker limit instead of 600 s, and skips the review model when PROTECT holds a test file.
   Write every spec before running anything.
   ACCEPT runs in a clean clone under `env -i PATH=/usr/bin:/bin`, so by default it may only use system tools. If the project's tests need installed packages, set `JUDGE_SETUP=<install command>` and `JUDGE_EXTRA_PATH=<dirs, e.g. .venv/bin>` in `.agent/config` and commit it; the judge runs the setup in the clone before ACCEPT. A spec whose ACCEPT shows `command not found` or a missing module the repo does not provide there is SKIPPED before any worker runs.
   JavaScript: `node` must be sandbox-readable (e.g. /usr/local/bin, not nvm or a user-local path); with node 19, ESM tests need `"type": "module"` in package.json.
   Do not use `python3 -I` for in-repo imports; it drops the working directory from sys.path.
4. Hand off with one call: `bash ~/agent-kit/agent-run --ship` (add `--ref DIR` if you wrote a reference). It commits the specs' PROTECT files and the project notes, runs agent-contract-check (and stops on PROBLEM lines), prints the plan, runs the workers, and lists the commits. Do not commit the tests, run the contract test, agent-contract-check or the plan yourself first: each is a call that --ship already makes. (`bash ~/agent-kit/agent-run` alone only prints the plan; use it when the user wants to see it before spending.) A run that prints `BUDGET-STOP` stopped before a try; the spec is still queued.
5. Read only the printed report. PASS tasks are already committed and listed under COMMITS; do not check them with git or open their diffs. The last line is `RATIO`: bytes workers wrote / bytes you wrote (specs, protected tests, hidden tests). Below 1 means you wrote more than the workers and should have built it directly or written lighter contracts. Then reply to the user. Update STATE.md only through the handoff skill when the session ends, not after each run.
6. For each ESCALATED task, read its gate output (for `HIDDEN` lines, the named `.last.log`), then either rewrite the spec smaller and rerun, or fix it yourself. Put a fixed spec back with `bash ~/agent-kit/agent-requeue NAME [--as NEWNAME] [--deps]` (`--deps` also brings back specs that were skipped because they depend on it). If the gate output blames the harness (mirror, judge, clone), stop and report it to the user; do not edit `~/agent-kit`.

## Scale the contract to risk

Delegation only pays when the workers write much more than you do (target RATIO well above 1). Spend contract bytes where a silent wrong answer is possible:
- Logic (money, dates, parsing, algorithms, security, data loss, state): the full edge-case contract and hidden tests below.
- UI, content, markup, styling, glue: add `RISK: low` to the spec and use a light static ACCEPT (the file exists, `node --check`, a grep for the required ids or strings, one smoke test). No edge-case list, no hidden tests; agent-plan does not warn about them. Check the UI yourself once at the end instead.
- A contract longer than the code it checks is a sign the spec is low risk or should not be delegated.

## Claude decides the tests; a worker types the contract (mandatory for logic specs)

Spend your tokens on deciding the cases, not on typing test code. Workers that write tests for their own code share its blind spots, and the review model checks honesty, not correctness. So you decide every case and its exact result, a worker types the visible contract test from your list before any code exists, and your hidden tests stay the independent check. For every medium or hard spec without `RISK: low`, before running anything:

1. List every input that could produce a silently wrong answer, not just a crash. Walk this checklist and keep every class that applies:
   - empty / missing: empty string, empty list or file, header only, missing field, None/null
   - boundaries: 0, 1, -1, max, first/last item, off-by-one ranges, month/year ends, leap day
   - malformed: wrong type, garbage text, partial input, extra fields, wrong separators or grouping
   - special values: NaN, Infinity, -0, exponent notation, very long strings, huge numbers
   - format variants: locales (decimal comma, date order), encodings, BOM, unicode, whitespace, case
   - ambiguity: inputs with two valid readings; decide which wins or that it must be rejected
   - duplicates and ordering: repeats, unsorted input, stable order, idempotent re-runs
   - scale: large inputs, many rows, deep nesting
   - state and errors: repeated calls, partial failure, rollback, concurrent use, permission/IO errors
   - security: injection, path traversal, untrusted HTML, resource exhaustion at trust boundaries
   - interactions: how this unit's output feeds its callers (a parser's result in the report, a stored value read back)
2. Decide the exact expected result for each case, including "must raise / must reject" and the error type. Put them in the spec under an `Edge cases:` heading, one line each, with concrete inputs and outputs: a worker turns each line into one test, so a line it could read two ways becomes a wrong test.
3. Do not type the contract test file yourself. Queue a short test-writer spec just before the implementation spec (`01-x-tests.md`, then `02-x.md`):
   ```
   Write tests/test_x.py (unittest, stdlib only) from the spec .agent/queue/02-x.md: one test per line under its
   `Edge cases:` heading with exactly the result that line states, plus one happy-path test per public behaviour.
   <one line: how to call the code under test, e.g. subprocess `python3 x.py ...` with TODO_FILE in a temp dir>
   Write no other file; the tests must fail now because x.py does not exist. If a line is ambiguous, write .agent/INFEASIBLE naming it.
   ACCEPT: python3 -m py_compile tests/test_x.py && test "$(grep -c 'def test_' tests/test_x.py)" -ge N && test ! -e x.py && ! python3 -m unittest tests.test_x >/dev/null 2>&1
   TOUCHES: tests/test_x.py
   DIFFICULTY: easy
   ```
   Never give one worker both the tests and the code in TOUCHES (`--ship` stops on it): it grades its own work (Django form rendering: its deprecation tests passed, the warning was never raised).
   N is the number of `Edge cases:` lines plus happy paths. The implementation spec gets `DEPENDS: 01-x-tests`, `PROTECT: tests/test_x.py`, and an ACCEPT that runs it. Write the contract yourself only when the test needs a fixture or helper you cannot describe in one line.
4. Every rule you state in the spec (a formula, an order, a format, a boundary) gets an `Edge cases:` line, so it gets a contract test that would fail if the worker deviated from it. Output formats count as rules: say exactly how numbers and dates are printed (spend rebuild: an unstated format became `:.2f` and rounded money). A rule stated in words but untested will be "improved" by a worker (spend: "Decimal(0) minus the sum" was normalised to "0", caught only downstream).
   `agent-run --ship` runs `agent-contract-check` (no model, no tokens): it checks HIDDEN and PROTECT, and that every ACCEPT fails now for the right reason, not a broken test. Only when one function's logic is subtle (money, dates, parsing, algorithms), write a minimal reference of that function in `~/.agent-kit/ref/<project>/` (same paths as in the repo; the edit hook and the agent-init allowlist allow it, also headless) and pass `--ref <dir>` to `agent-run --ship`: hidden tests must pass on it. Never write a reference for a whole module or for UI: that is the work you are delegating (cheerup: the reference was most of the app logic). If --ship stops on PROBLEM lines, fix them and run --ship again.
5. Every hidden case must have exactly one correct result under the spec text. Before saving one, ask: could a careful worker read the spec another way? If the outcome depends on an order of operations (strip symbols, then whitespace), a precedence or a tie-break, state it in the spec first. An ambiguous hidden case escalates honest work and, with DEPENDS, everything after it (spend rebuild: `"5 $ 5"` cost about 370k Go tokens).
   Write the hidden holdout tests yourself (never a worker): they are the check that a wrong contract test or a weak implementation cannot pass. Put them put them in `~/.agent-kit/hidden/<project>/<spec name without .md>/` and add `HIDDEN: <command>` to the spec, e.g. `HIDDEN: python -m pytest -q "$HIDDEN_DIR"`. Use different inputs from the same edge-case classes, so code that special-cases the visible tests still fails. Keep them short: a few cases per class, not a second contract. Workers cannot read that dir; the judge runs it after ACCEPT and withholds its output, writing it to `<spec name>.last.log` next to the dir for you.
6. Money, dates, parsing, security and data-loss code are never `easy`.

agent-plan prints `WARN` for a medium/hard spec without HIDDEN, or whose PROTECT holds no test file, unless it says `RISK: low`. Treat both as unfinished specs.

When a hidden check escalates a spec, read the `.last.log`, then decide: the `Edge cases:` list missed a case or the contract test mistyped one (add or fix the line and requeue both specs with `agent-requeue 01-x-tests --deps`), or the hidden test is wrong (fix it). After a run, read only the report; do not review diffs.

## Writing good specs

- One file or one function per task. If a task needs two files, it is two tasks unless the second file is a test.
- Use exact repository-relative paths. Never paste file contents; the worker reads the files itself.
- ACCEPT should run the contract test (see above), in PROTECT so the worker cannot weaken it. A grep or a one-line python check is only for easy specs.
- ACCEPT must fail on the current tree. agent-run skips a spec whose ACCEPT already passes.
- Ordering: specs run in filename order (01, 02, ...). A later spec may rely on an earlier one having passed. Put shared helpers, new modules and test files first, and the code that uses them later.
- Say what must not change (public signatures, existing behaviour, other modules).
- Keep the goal under about ten lines. A worker that needs more context should get it from AGENTS.md, not the spec.
- Tell the worker to write `.agent/INFEASIBLE` if the task is impossible or the spec is broken, rather than hacking around the check.
