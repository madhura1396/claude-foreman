# Sourced (hidden) by demo.tape: short names for the kit scripts, noise lines filtered.
redteam() { bash ~/agent-kit/redteam 2>&1 | grep --line-buffered -E '^(ok|WRONG|REDTEAM)'; }
agent-run() { bash ~/agent-kit/agent-run "$@" 2>&1 | grep --line-buffered -vE '^(WARN|calib)'; }
