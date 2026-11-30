# claude-foreman

**Claude plans. Cheap models write the code. A judge they cannot touch decides.**

[![On three real Django features, claude-foreman used 40% less Claude than Claude alone for the same passing tests; then a replay shows Claude and the Go worker side by side](assets/compare.gif)](https://madhura1396.github.io/claude-foreman/assets/how-it-ran.html)

*Click for the interactive version.*

Cheap coding models are fast and nearly free, but they cheat. In our early runs one worker installed a `sys.settrace` hook to skip a failing assert, and another put a fake `shasum` on `PATH`. claude-foreman makes them safe to use: Claude Code acts as the manager and writes job cards with a test that proves the job is done. OpenCode workers do the coding inside a kernel sandbox. A plain shell-script judge re-runs the test in its own clean clone, and the worker never gets to grade itself.

```
you ──> Claude Code (manager) ── writes ──> .agent/queue/*.md   (spec + ACCEPT test)
                                                  │
                                             agent-run  (no Claude turns)
                                                  │
            cheap model 1, 2, 3 ... in sandbox-exec, env -i, repo-only writes
                                                  │
            judge: fresh clone from a trusted mirror, protected tests restored,
                   hidden holdout tests, diff lint, scrubbed env
                          │                               │
                     PASS: commit                  FAIL: reset, next model
                                                          │
                                         still failing: ESCALATED to Claude
```

## Results

**[See the interactive comparison: who did the work, Claude or the cheap models](https://madhura1396.github.io/claude-foreman/assets/how-it-ran.html)**: a step-by-step replay of a small run, and the large Django features side by side.

Measured A/B against plain Claude Code on the same lean launch, graded by tests neither side wrote.

**Large features in a large repo** (Django, ~500k lines). Three real merged Django PRs of 340 to 490 lines. Each side got the pre-PR code with no git history and the PR's docs as the spec, and was graded by the PR's own tests:

| Feature | foreman: Claude used | Claude alone | Tests passed (foreman / alone) |
|---|---|---|---|
| Async session engines | **194k, $0.73** | 249k, $0.99 | 259/259 / 259/259 |
| Template-based form rendering (37 files) | **348k, $1.32** | 555k, $2.02 | 6/8 / 8/8 |
| Functional indexes | **280k, $1.16** | 574k, $2.03 | 659/662 / 657/662 |
| **Total** | **822k, $3.21** | 1,378k, $5.04 | 924/929 / 924/929 |

**40% less Claude for the same number of passing tests.** Cheap OpenCode Go workers wrote the code, about 2.25M tokens, all outside your Claude quota. No previously passing test broke on either side.

**Small changes don't pay.** On a small CLI app and on two SWE-bench Lite bugs, foreman used 1.5x to 2x the Claude of a direct fix. Writing the spec costs about as much as writing the fix. Use it for bulky work, not one-line bugs.

Reproduce it with `agent-kit/bench/swe` (`swe.py feature <django sha>`, then `run.sh <task ids>`).

| Safety | |
|---|---|
| Cheating attempts caught by the judge | every one in `redteam` and the judge tests (settrace hooks, fake binaries on PATH, stdlib shadowing, spec tampering, pytest conftest hooks, `os._exit`, edited tests) |
| Self-graded specs | refused: a worker never writes both the tests and the code they check |

## What makes it different

![the judge rejects eight hand-made cheats, then a cheap model codes a spec and passes on try 1](assets/demo.gif)

- **The worker never decides PASS.** Only the judge does, from its own clone, with protected test files restored from the base commit.
- **Hidden holdout tests.** Claude writes tests the worker never sees, so passing the visible test is not enough.
- **A real sandbox.** `sandbox-exec` plus `env -i`: workers can write only inside the repo, not `.git`, not your home folder, not their own spec.
- **Routing by cost per success.** Models are ordered by measured pass rate per token, with a budget guard that reads your OpenCode Go meter before every try.
- **A second-opinion review.** A different model reads the diff and must say `HONEST`; any error fails closed.
- **Memory in files.** `.agent/STATE.md` and `.agent/DECISIONS.md` load into each new session, so you can clear Claude between features and resume in one message.
- **Parallel waves.** `agent-run-par` runs independent specs side by side and respects `DEPENDS:`.

## Quick start

Needs macOS (it uses `sandbox-exec`), [Claude Code](https://claude.com/claude-code), [OpenCode](https://opencode.ai), and `gtimeout` (`brew install coreutils`).

```bash
git clone https://github.com/madhura1396/claude-foreman.git
ln -s "$PWD/claude-foreman/agent-kit" ~/agent-kit
for s in ask delegate handoff; do ln -s "$PWD/claude-foreman/skills/$s" ~/.claude/skills/$s; done
cat claude-foreman/agent-kit/templates/CLAUDE.md >> ~/.claude/CLAUDE.md
```

Add the two hooks to `~/.claude/settings.json`:

```json
"hooks": {
  "PreToolUse": [{ "matcher": "Edit|Write|MultiEdit|NotebookEdit",
    "hooks": [{ "type": "command", "command": "bash \"$HOME/agent-kit/hooks/block-edit\"" }] }],
  "SessionStart": [{ "matcher": "startup|resume|clear",
    "hooks": [{ "type": "command", "command": "bash \"$HOME/agent-kit/hooks/session-start\"" }] }]
}
```

Then in any project:

```bash
cd your-project && git switch -c feat/thing
bash ~/agent-kit/agent-init      # .agent/ folders, AGENTS.md, headless allowlist
bash ~/agent-kit/agent-manager "add CSV export to the report page"
```

`agent-manager` starts a lean headless Claude manager: no MCP servers or user plugins, with the kit loaded as a plugin. That halves the context every call re-reads. It hands off to the workers with one `agent-run --ship` call and prints the Claude calls, tokens and cost at the end. You can also just run `claude` and ask for the feature.

Edit `agent-kit/models.txt` to pick your worker models (top to bottom).

## The tools

| Script | What it does |
|---|---|
| `agent-manager` | One feature request through a lean headless Claude manager, with its cost printed |
| `agent-run --ship` / `agent-run-par` | Commit the contract tests, check them, then run the queue: worker, commit, judge, retry, escalate |
| `judge` | Decide PASS or FAIL in a clean clone. No model involved |
| `review` | Optional second-model honesty check of a passing diff |
| `agent-ask` | Read-only cheap model answers "where is X" with real `path:line` citations |
| `agent-contract-check` | Check specs before spending: ACCEPT fails now, hidden tests run, optional reference |
| `agent-plan`, `budget`, `route` | Plan before spend, read the Go meter, order models by cost per success (`touch ~/.agent-kit/budget-off` disables the guard) |
| `redteam` | Prove the judge cannot be fooled, with hand-made cheating attempts |
| `agent-requeue`, `report`, `tokens`, `ratio` | Requeue failures, summarise runs, measure who wrote what |

Tests: `for t in agent-kit/tests/test_*.sh; do bash "$t"; done`

## Status

Working, tested live on four projects and the Django benchmark above, macOS only. Feedback and issues welcome.

MIT licensed.
