---
name: handoff
description: Save project memory before ending or clearing a session. Rewrites .agent/STATE.md and appends to .agent/DECISIONS.md so the next session can resume with one message.
---
Run this before `/clear`, before the end of a feature, and whenever the user says "handoff", "save state" or "wrap up".

1. If `.agent/STATE.md` does not exist, copy `~/agent-kit/templates/STATE.md` and `~/agent-kit/templates/DECISIONS.md` into `.agent/` first.
2. Rewrite `.agent/STATE.md` completely. Do not append. Fill the headings from the template:
   - `Last updated` with today's date and time and `Claude`.
   - `Branch` with the current git branch.
   - `Goal`, `Done`, `Next`, `Open questions`, `Escalated` as they stand now.
   - `Next` must start with one action a fresh session can take without asking anything. If no work remains, write exactly `1. Ask the user what to build next. Do not invent tasks.` A fresh session must never pick its own feature.
   Keep the file under 50 lines. If it is longer, delete the oldest Done bullets first, keep the newest, and move anything historical into a git commit message or DECISIONS.md. The SessionStart hook truncates at 50 lines, so anything past that is never seen.
3. Append one line per decision made this session to `.agent/DECISIONS.md`: `YYYY-MM-DD  decision  --  reason`. Only decisions that a future session would otherwise re-litigate. Never rewrite old lines.
4. Do not record anything the repo already says (file layout, test commands, git history). Memory is for intent, progress and reasons.
5. Run `bash ~/agent-kit/agent-ask --reset` so the next feature starts with a fresh question budget.
6. Tell the user in one line that state is saved and they can clear the session.

The SessionStart hook prints STATE.md and the last five decisions into the next session, so write for a reader who has nothing else.
