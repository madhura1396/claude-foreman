---
name: ask
description: Answer a "where is X" or "how does Y work" question about the repo through a free read-only OpenCode model instead of opening files yourself. Use before reading more than two or three files.
---
1. Phrase one specific question with the names you already know: `bash ~/agent-kit/agent-ask "where is the retry limit for workers set and what is its default?"`.
2. Read the answer that is printed. Every line carries a `path:line` citation; the script has already checked the cited files exist.
3. Spot-check one citation cheaply, for example `sed -n '12p' path` for the line it names. If that line does not say what the answer claims, distrust the whole answer and read the file yourself.
4. Do not open the full log in `.agent/logs/*-ask.log` unless the printed answer was cut off. Each file read is the Claude turn this skill exists to avoid.
5. Budget: 10 questions per repo between handoffs. The script refuses past that and says so. A refusal means read the file, not rerun.
6. If the model says it is not sure, or the question needs whole-repo context (architecture, data flow across many modules), read the two or three key files yourself instead of asking again.
7. Never put client-identifying facts in the question that the files do not already contain; the question goes to the model chosen by the project's data-policy tier (`TIER=` in `.agent/config`).
