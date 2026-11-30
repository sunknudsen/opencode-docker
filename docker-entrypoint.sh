#!/bin/sh

set -e

if [ ! -f /home/opencode/.config/opencode/AGENTS.md ]; then
  cp /usr/share/opencode-docker/AGENTS.md /home/opencode/.config/opencode/AGENTS.md
fi

if [ ! -f /home/opencode/.config/opencode/opencode.json ]; then
  cp /usr/share/opencode-docker/opencode.json /home/opencode/.config/opencode/opencode.json
fi

exec "$@"