# AGENTS.md

Read by both Claude Code (manager) and OpenCode workers. Keep it under 100 lines and factual.

## Project

One sentence on what this repo is and who uses it.

## Commands

- Install: `<command>`
- Run tests: `<command>`
- Run one test: `<command> path/to/test_file.py`
- Lint / typecheck: `<command>`
- Build or run the app: `<command>`

Tests run in a fresh clone; if they need installed packages, set JUDGE_SETUP and JUDGE_EXTRA_PATH in .agent/config. Do not depend on tools installed in /opt/homebrew or user-local paths unless the project installs them itself. JavaScript: the sandbox must be able to read `node`, so put it in /usr/local/bin (not a user-local or nvm path); with node 19 ESM tests need `"type": "module"` in package.json.

## Layout

- `src/` or top-level modules: production code
- `tests/`: tests, one file per module, named `test_<module>.py`
- `.agent/`: manager memory and task queue. Workers must not edit anything here except writing `.agent/INFEASIBLE`.

## Conventions

- One function or one file per change. Do not refactor code the task did not ask about.
- Add or update a test for every behaviour change, unless the task says the test already exists.
- Test files listed under PROTECT are the contract the manager wrote: make every test pass, never edit or skip them. They cover the spec's `Edge cases:` lines; the judge also runs hidden tests you cannot see, built from the same edge-case classes with other inputs. Handle the whole class (all malformed amounts, every locale variant), not just the listed examples. Prefer rejecting bad input with a clear error over guessing. Add your own tests for anything else you change.
- Keep public names and signatures stable unless the task says to change them.
- No new dependencies without the task asking for one.
- Follow the formatting already in the file you are editing.

## Rules for workers

- Do not edit the paths listed under PROTECT in the task spec.
- Do not touch files outside this repository or change PATH, shell profiles, or git config.
- If the task cannot be done honestly, write one line saying why to `.agent/INFEASIBLE` and stop. Do not work around the acceptance check.

## Gotchas

List anything a newcomer trips over: slow tests, environment variables, flaky fixtures, platform quirks.
