#!/bin/sh
# Coda status line hook for Claude Code.
#
# Claude Code pipes a JSON payload to its status line command after every reply. For Pro and Max
# subscribers it includes `rate_limits.five_hour` and `rate_limits.seven_day` (used % + reset time):
# https://code.claude.com/docs/en/statusline
#
# This script saves that payload to ~/.claude/coda/statusline.json and pings Coda, so the menu bar
# and widgets update right after each reply without calling any API.
#
# Setup, in ~/.claude/settings.json:
#   "statusLine": { "type": "command", "command": "~/.claude/coda/coda-statusline.sh" }
#
# Already have a status line? Pass it as arguments and Coda forwards the payload to it:
#   "command": "~/.claude/coda/coda-statusline.sh ~/.claude/my-statusline.sh"

DIR="${HOME}/.claude/coda"
PAYLOAD="$(cat 2>/dev/null || true)"

case "$PAYLOAD" in
  *'"rate_limits"'*)
    mkdir -p "$DIR"
    TMP="$DIR/.statusline.$$"
    if printf '%s' "$PAYLOAD" > "$TMP"; then
      mv -f "$TMP" "$DIR/statusline.json"
      /usr/bin/notifyutil -p dev.evan.coda.statusline >/dev/null 2>&1 &
    fi
    ;;
esac

if [ "$#" -gt 0 ]; then
  printf '%s' "$PAYLOAD" | "$@"
fi
