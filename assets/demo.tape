# Demo GIF for the README. Render: vhs assets/demo.tape (from the repo root).
# Needs a demo repo at ~/foreman-demo on a clean feature branch with the spec queued.
Output assets/demo.gif
Set Shell bash
Set FontSize 15
Set Width 1100
Set Height 640
Set Padding 18
Set Theme "Catppuccin Mocha"
Set TypingSpeed 35ms

Hide
Type "cd ~/foreman-demo && export PS1='\[\e[1;35m\]foreman-demo\[\e[0m\] $ ' AGENT_BUDGET_OFF=1 && clear"
Enter
Type `source ~/opencode-anthropic-agent/assets/demo-rc.sh; clear`
Enter
Sleep 500ms
Show

Type "# Cheap models cheat. Can they fool the judge? (no model, hand-made cheats)"
Enter
Sleep 400ms
Type "redteam"
Enter
Wait+Line@120s /foreman-demo \$\s*$/
Sleep 2.5s
Type "clear"
Enter

Type "# A spec Claude wrote: goal, edge cases, a test that proves it"
Enter
Type "cat .agent/queue/01-roman.md"
Enter
Sleep 3s
Type "agent-run --go    # a cheap worker codes it, the judge decides"
Enter
Wait+Line@400s /foreman-demo \$\s*$/
Sleep 1s
Type "git log --oneline -1"
Enter
Sleep 4s
