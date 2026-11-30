#!/bin/bash

set -o errexit
set -o pipefail

bold=$(tput bold)
red=$(tput setaf 1)
normal=$(tput sgr0)

project_directory=$(cd "$(dirname "${0}")" && cd ../ && pwd)

colima_profile=opencode

config_path="${project_directory}/opencode.json"

show_help() {
  cat << EOF
Usage: update-config.sh [options]

Copy opencode.json to opencode-config volume.

Options:
  -h, --help    Show this help message

Description:
  This script updates OpenCode config by:
  1. Starting Colima using opencode profile (or joining running
     Colima, for example while OpenCode is running in another
     terminal)
  2. Copying opencode.json to opencode-config volume (replacing
     ~/.config/opencode/opencode.json in container)
  3. Stopping Colima when done (unless it was already running)

  Running OpenCode instances must be restarted to load updated
  config and AGENTS.md is never touched.
EOF
}

while [[ $# -gt 0 ]]; do
  case "${1}" in
    -h|--help)
      show_help
      exit 0
      ;;
    *)
      echo "${bold}${red}Error: unknown option: ${1}${normal}" >&2
      exit 1
      ;;
  esac
done

if [[ ! -f "${config_path}" ]]; then
  echo "${bold}${red}Error: ${config_path} not found${normal}" >&2
  exit 1
fi

minimum_colima_version=0.10.0
colima_version=$(colima version 2> /dev/null | head -n 1 | grep --extended-regexp --only-matching '[0-9]+\.[0-9]+\.[0-9]+' || true)
if [[ "$(printf '%s\n' "${minimum_colima_version}" "${colima_version}" | sort --version-sort | head -n 1)" != "${minimum_colima_version}" ]]; then
  echo "${bold}${red}Error: Colima ${minimum_colima_version} or later is required${normal}" >&2
  exit 1
fi

export DOCKER_HOST="unix://${HOME}/.colima/${colima_profile}/docker.sock"

stop_colima=false

cleanup() {
  if [[ "${stop_colima}" == true ]]; then
    colima stop --profile "${colima_profile}"
  fi
}
trap cleanup EXIT

if ! colima status --profile "${colima_profile}" > /dev/null 2>&1; then
  colima start \
    --cpu 2 \
    --disk 20 \
    --memory 4 \
    --mount none \
    --profile "${colima_profile}"
  stop_colima=true
fi

if ! docker image inspect opencode:latest > /dev/null 2>&1; then
  echo "${bold}${red}Error: opencode image not found${normal}" >&2
  echo >&2
  echo "Build image using setup section of README" >&2
  exit 1
fi

# Write to temporary file first so failed copy never leaves partial config
docker run \
  --cap-drop ALL \
  --entrypoint /bin/sh \
  --interactive \
  --network none \
  --pull never \
  --rm \
  --security-opt no-new-privileges:true \
  --volume opencode-config:/home/opencode/.config/opencode \
  --workdir /home/opencode/.config/opencode \
  opencode:latest \
  -c 'cat > opencode.json.tmp && mv opencode.json.tmp opencode.json' \
  < "${config_path}"

if [[ -n "$(docker ps --filter label=opencode-docker --quiet 2> /dev/null)" ]]; then
  echo "Copied opencode.json to opencode-config volume (restart running OpenCode instances to load updated config)"
else
  echo "Copied opencode.json to opencode-config volume"
fi
