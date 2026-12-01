#!/bin/sh

set -e

keep_saved_permissions=false

if [ "${1:-}" = "--keep-saved-permissions" ]; then
  keep_saved_permissions=true
  shift
fi

if [ ! -f /home/opencode/.config/opencode/AGENTS.md ]; then
  cp /usr/share/opencode-docker/AGENTS.md /home/opencode/.config/opencode/AGENTS.md
fi

if [ ! -f /home/opencode/.config/opencode/opencode.json ]; then
  cp /usr/share/opencode-docker/opencode.json /home/opencode/.config/opencode/opencode.json
fi

database=/home/opencode/.local/share/opencode/opencode.db

if [ "${keep_saved_permissions}" != "true" ] && [ -f "${database}" ]; then
  sqlite3 "${database}" "DELETE FROM permission" || echo "Warning: could not reset saved permissions" >&2
fi

exec "$@"