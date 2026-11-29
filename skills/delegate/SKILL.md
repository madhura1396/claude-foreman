---
name: delegate
description: Hand implementation work to free OpenCode workers. Use for any code change, test writing, or mechanical edit instead of editing files yourself.
---
1. Be on a feature branch with a clean working tree. For a public or personal repo you may put `TIER=public` in `.agent/config`; anything with client code stays on the default private tier.
2. Run `bash ~/agent-kit/agent-mark spec-start` as a command of its own (not chained with `&&` or `;`: a headless session can deny the whole chain, and the phase is then never recorded). If it prints `WARN session context`, stop: run the handoff skill and clear the session first (every turn re-reads the whole session; at ~450k per turn the cheerup pilot cost Claude 2x a direct build). Then split the work into small tasks, one file or one function each. (agent-run marks run-start and run-end; `agent-mark --show` prints the manager's token cost per phase.)
3. For each task write .agent/queue/NN-short-name.md containing:
   - the goal in plain words, with exact file paths
   - what must not change
   - a line `ACCEPT: <shell command that fails now and passes when done>`
   - a line `PROTECT: <space-separated paths the worker may not edit, such as the tests>`. Only committed files: the judge restores PROTECT paths from the base commit, so an uncommitted or git-ignored path (like `.agent`) makes every attempt FAIL. No spaces in PROTECT paths: the list is split on spaces.
   - a line `TOUCHES: <paths>` naming the files the worker creates or edits. Required when ACCEPT imports a module that does not exist yet (`TOUCHES: unit.py`): without it the preflight reads `No module named 'unit'` as a broken environment and SKIPS the spec.
   - optionally `CONTEXT: <paths>`: the files the worker should start from (default: TOUCHES plus the protected test files). Name the modules it must call or imitate; workers otherwise spend most tokens exploring the repo.
   - a line `DIFFICULTY: easy|medium|hard`. easy: one function, no design choice (starts at the fastest model). hard: several functions or an algorithm (starts at the strongest coder, skipping the fast ones). medium or missing: the default list order. Once the kit has calibration data, models are reordered by cost per success. easy also gets a 300 s worker limit instead of 600 s, and skips the review model when PROTECT holds a test file.
   Write every spec before running anything.
   ACCEPT runs in a clean clone under `env -i PATH=/usr/bin:/bin`, so by default it may only use system tools. If the project's tests need installed packages, set `JUDGE_SETUP=<install command>` and `JUDGE_EXTRA_PATH=<dirs, e.g. .venv/bin>` in `.agent/config` and commit it; the judge runs the setup in the clone before ACCEPT. A spec whose ACCEPT shows `command not found` or a missing module the repo does not provide there is SKIPPED before any worker runs.
   JavaScript: `node` must be sandbox-readable (e.g. /usr/local/bin, not nvm or a user-local path); with node 19, ESM tests need `"type": "module"` in package.json.
   Do not use `python3 -I` for in-repo imports; it drops the working directory from sys.path.
4. Run bash ~/agent-kit/agent-run. Without `--go` it starts no worker: it prints the plan (model route and token estimate per spec, a BUDGET line, and RUN NOW / LATER). If the budget says STOP, wait. Otherwise run once: bash ~/agent-kit/agent-run --go. (`AUTO=1` in `.agent/config` skips the plan step.) A run that prints `BUDGET-STOP` stopped before a try; the spec is still queued.
5. Read only the printed report. PASS tasks are already committed. Do not open their diffs. The last line is `RATIO`: bytes workers wrote / bytes you wrote (specs, protected tests, hidden tests). Below 1 means you wrote more than the workers and should have built it directly or written lighter contracts; note it in STATE.md.
6. For each ESCALATED task, read its gate output (for `HIDDEN` lines, the named `.last.log`), then either rewrite the spec smaller and rerun, or fix it yourself. Put a fixed spec back with `bash ~/agent-kit/agent-requeue NAME [--as NEWNAME] [--deps]` (`--deps` also brings back specs that were skipped because they depend on it). If the gate output blames the harness (mirror, judge, clone), stop and report it to the user; do not edit `~/agent-kit`.

## Scale the contract to risk

Delegation only pays when the workers write much more than you do (target RATIO well above 1). Spend contract bytes where a silent wrong answer is possible:
- Logic (money, dates, parsing, algorithms, security, data loss, state): the full edge-case contract and hidden tests below.
- UI, content, markup, styling, glue: add `RISK: low` to the spec and use a light static ACCEPT (the file exists, `node --check`, a grep for the required ids or strings, one smoke test). No edge-case list, no hidden tests; agent-plan does not warn about them. Check the UI yourself once at the end instead.
- A contract longer than the code it checks is a sign the spec is low risk or should not be delegated.

## Tests are Claude's job (mandatory for logic specs)

Spend your tokens up front on the test contract, not on reviewing afterwards. Workers write tests for the code they just wrote, so their tests share its blind spots, and the review model checks honesty, not correctness. Edge cases are covered only if you write them down as tests. For every medium or hard spec without `RISK: low`, before running anything:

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
2. Decide the exact expected result for each case, including "must raise / must reject" and the error type. Put them in the spec under an `Edge cases:` heading, one line each, so the worker reads the requirements in words.
3. Write the contract test file yourself (the edit hook allows test files: `tests/`, `test_*`, `*_test.*`, `*.test.*`, `*.spec.*`). One test per `Edge cases:` line, plus the happy paths and every public behaviour the spec names. Commit it before the spec runs and put it in PROTECT; ACCEPT runs it. Do not write test-writer specs for workers.
4. Every rule you state in the spec (a formula, an order, a format, a boundary) gets at least one contract test that would fail if the worker deviated from it. Output formats count as rules: say exactly how numbers and dates are printed (spend rebuild: an unstated format became `:.2f` and rounded money). A rule stated in words but untested will be "improved" by a worker (spend: "Decimal(0) minus the sum" was normalised to "0", caught only downstream).
   Then run `bash ~/agent-kit/agent-contract-check` (no model, no tokens): it checks HIDDEN and PROTECT, and that every ACCEPT fails now for the right reason, not a broken test. Only when one function's logic is subtle (money, dates, parsing, algorithms), write a minimal reference of that function in `~/.agent-kit/ref/<project>/` (same paths as in the repo; the edit hook and the agent-init allowlist allow it, also headless) and add `--ref <dir>`: contract and hidden tests must both pass on it. Never write a reference for a whole module or for UI: that is the work you are delegating (cheerup: the reference was most of the app logic). Fix every PROBLEM line before running the queue.
   Run the contract test yourself before queueing. It must fail only because the behaviour is missing (an assertion, or the module/function not existing yet), never because the test itself is broken or two tests contradict each other. Then check every test against the spec once: could any code pass all of them at the same time?
5. Every hidden case must have exactly one correct result under the spec text. Before saving one, ask: could a careful worker read the spec another way? If the outcome depends on an order of operations (strip symbols, then whitespace), a precedence or a tie-break, state it in the spec first. An ambiguous hidden case escalates honest work and, with DEPENDS, everything after it (spend rebuild: `"5 $ 5"` cost about 370k Go tokens).
   Write hidden holdout tests too: put them in `~/.agent-kit/hidden/<project>/<spec name without .md>/` and add `HIDDEN: <command>` to the spec, e.g. `HIDDEN: python -m pytest -q "$HIDDEN_DIR"`. Use different inputs from the same edge-case classes as the contract, so code that special-cases the visible tests still fails. Workers cannot read that dir; the judge runs it after ACCEPT and withholds its output, writing it to `<spec name>.last.log` next to the dir for you.
6. Money, dates, parsing, security and data-loss code are never `easy`.

agent-plan prints `WARN` for a medium/hard spec without HIDDEN, or whose PROTECT holds no test file, unless it says `RISK: low`. Treat both as unfinished specs.

When a hidden check escalates a spec, read the `.last.log`, then decide: the contract test missed a case (add it to the contract and the `Edge cases:` list) or the hidden test is wrong (fix it). After a run, read only the report; do not review diffs.

## Writing good specs

- One file or one function per task. If a task needs two files, it is two tasks unless the second file is a test.
- Use exact repository-relative paths. Never paste file contents; the worker reads the files itself.
- ACCEPT should run the contract test you wrote (see above), in PROTECT so the worker cannot weaken it. A grep or a one-line python check is only for easy specs.
- ACCEPT must fail on the current tree. agent-run skips a spec whose ACCEPT already passes.
- Ordering: specs run in filename order (01, 02, ...). A later spec may rely on an earlier one having passed. Put shared helpers, new modules and test files first, and the code that uses them later.
- Say what must not change (public signatures, existing behaviour, other modules).
- Keep the goal under about ten lines. A worker that needs more context should get it from AGENTS.md, not the spec.
- Tell the worker to write `.agent/INFEASIBLE` if the task is impossible or the spec is broken, rather than hacking around the check.
