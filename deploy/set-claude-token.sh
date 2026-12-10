#!/bin/bash
# Store a Claude Code login token on echo-dash, for the podcast runs there. See DEPLOYMENT.md.
# First run `claude setup-token` (it opens a browser and prints a token that lasts about a year), then run this
# and paste the token. It is not shown, and goes only into ~/.config/podcast-digest.env (mode 600) on the server.
set -euo pipefail
HOST=${1:-podcast@echo-dash}
read -r -s -p "Paste the token from claude setup-token: " TOKEN; echo
[ -n "$TOKEN" ] || { echo "No token given." >&2; exit 1; }
printf '%s' "$TOKEN" | ssh "$HOST" 'umask 077; f=~/.config/podcast-digest.env; touch $f
  t=$(cat); grep -v "^CLAUDE_CODE_OAUTH_TOKEN=" $f > $f.new || true
  printf "CLAUDE_CODE_OAUTH_TOKEN=%s\n" "$t" >> $f.new; mv $f.new $f; chmod 600 $f
  set -a; . $f; set +a
  cd /tmp && ~/.local/bin/claude -p --tools "" --strict-mcp-config --no-session-persistence "Reply with the single word OK." </dev/null'
echo "(If the line above says OK, Claude works on $HOST.)"
