# claude-foreman

**Claude plans. Cheap models write the code. A judge they cannot touch decides.**

![demo: the judge rejects eight hand-made cheats, then a cheap model codes a spec and passes on try 1](assets/demo.gif)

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

## Results so far

| | |
|---|---|
| First-try pass rate, last live runs | **17 / 17** specs, on new and existing code |
| Projects | greenfield web app, a Web Push server (RFC 8291 crypto), a refactor of an untested existing repo |
| Cheating attempts caught by the judge | every one in `redteam` and the judge tests (settrace hooks, fake binaries on PATH, stdlib shadowing, spec tampering, pytest conftest hooks, `os._exit`, edited tests) |
| Claude cost against a direct build | about break-even with a fresh manager session. Honest number: it does not save money yet on small, risky features. It saves your Claude quota on bulky, low-risk code. |

## What makes it different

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
claude                           # ask for a feature; Claude writes specs and runs the queue
```

Edit `agent-kit/models.txt` to pick your worker models (top to bottom).

## The tools

| Script | What it does |
|---|---|
| `agent-run` / `agent-run-par` | Run the queue: plan, budget check, worker, commit, judge, retry, escalate |
| `judge` | Decide PASS or FAIL in a clean clone. No model involved |
| `review` | Optional second-model honesty check of a passing diff |
| `agent-ask` | Read-only cheap model answers "where is X" with real `path:line` citations |
| `agent-contract-check` | Check specs before spending: ACCEPT fails now, hidden tests run, optional reference |
| `agent-plan`, `budget`, `route` | Plan before spend, read the Go meter, order models by cost per success |
| `redteam` | Prove the judge cannot be fooled, with hand-made cheating attempts |
| `agent-requeue`, `report`, `tokens`, `ratio` | Requeue failures, summarise runs, measure who wrote what |

Tests: `for t in agent-kit/tests/test_*.sh; do bash "$t"; done`

## Status

Working, tested live on three projects, macOS only. Feedback and issues welcome.

MIT licensed.
