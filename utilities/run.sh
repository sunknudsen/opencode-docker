#!/bin/bash

set -o errexit
set -o pipefail

bold=$(tput bold)
red=$(tput setaf 1)
normal=$(tput sgr0)

project_directory=$(cd "$(dirname "${0}")" && cd ../ && pwd)

version=$(cat "${project_directory}/VERSION")

colima_profile=opencode

show_help() {
  cat << EOF
Usage: run.sh [options] [<mount>[:ro|:rw]...]

Run OpenCode using Colima and Docker.

Arguments:
  <mount>       Absolute path to directory to mount as volume, append
                :ro to mount read-only (defaults to :rw)
                (can be specified multiple times, omit to run without
                bind mounts)

Options:
  --allow-env <path|pattern>
                Bypass safeguard for .env files matching path (file
                or directory) or glob pattern (can be specified
                multiple times)
  --keep-saved-permissions
                Do not reset saved permissions (“always allow”
                approvals) when starting container
  --no-stop     Do not stop Colima when exiting container
  --package <package>
                Install package in ephemeral session image
                (can be specified multiple times)
  --publish <port>[:<port>]
                Publish container port to host using <host>:<container>
                notation (defaults to same port on both ends, can be
                specified multiple times)
  -h, --help    Show this help message
  -v, --version Show version

Description:
  This script starts OpenCode by:
  1. Starting Colima with bind mounts (if any) using opencode profile
     (or joining running Colima if paths are already mounted)
  2. Building ephemeral session image (if --package is set)
  3. Running OpenCode Docker container with bind mounts as volumes
     (saved permissions are reset unless --keep-saved-permissions
     is set)
  4. Removing ephemeral session image when done (if --package is set)
  5. Stopping Colima when done (unless --no-stop is set or another
     instance is running)
EOF
}

allow_env_values=()
keep_saved_permissions=false
mount_modes=()
mount_paths=()
packages=()
publish_ports=()
stop_colima=true

while [[ $# -gt 0 ]]; do
  case "${1}" in
    --allow-env)
      if [[ -z "${2:-}" ]]; then
        echo "${bold}${red}Error: missing allow-env path or pattern${normal}" >&2
        exit 1
      fi
      allow_env_values+=("${2}")
      shift 2
      ;;
    --keep-saved-permissions)
      keep_saved_permissions=true
      shift
      ;;
    --no-stop)
      stop_colima=false
      shift
      ;;
    --package)
      if [[ -z "${2:-}" ]]; then
        echo "${bold}${red}Error: missing package name${normal}" >&2
        exit 1
      fi
      if [[ ! "${2}" =~ ^[a-z0-9][a-z0-9.+-]+$ ]]; then
        echo "${bold}${red}Error: invalid package name: ${2}${normal}" >&2
        exit 1
      fi
      packages+=("${2}")
      shift 2
      ;;
    --publish)
      if [[ -z "${2:-}" ]]; then
        echo "${bold}${red}Error: missing publish port${normal}" >&2
        exit 1
      fi
      if [[ ! "${2}" =~ ^[0-9]+(:[0-9]+)?$ ]]; then
        echo "${bold}${red}Error: invalid publish port: ${2}${normal}" >&2
        exit 1
      fi
      if [[ "${2}" == *:* ]]; then
        publish_ports+=("${2}")
      else
        publish_ports+=("${2}:${2}")
      fi
      shift 2
      ;;
    -h|--help)
      show_help
      exit 0
      ;;
    -v|--version)
      echo "opencode-docker version ${version}"
      exit 0
      ;;
    -*)
      echo "${bold}${red}Error: unknown option: ${1}${normal}" >&2
      exit 1
      ;;
    *)
      case "${1}" in
        *:ro)
          mount_modes+=(ro)
          mount_paths+=("${1%:ro}")
          ;;
        *:rw)
          mount_modes+=(rw)
          mount_paths+=("${1%:rw}")
          ;;
        *)
          mount_modes+=(rw)
          mount_paths+=("${1}")
          ;;
      esac
      shift
      ;;
  esac
done

home_directory=$(cd "${HOME}" && pwd -P)
envs_directory="${home_directory}/.envs"

normalized_mount_paths=()
for mount_path in "${mount_paths[@]}"; do
  if [[ ! -d "${mount_path}" ]]; then
    echo "${bold}${red}Error: ${mount_path} does not exist${normal}" >&2
    exit 1
  fi
  physical_mount_path=$(cd "${mount_path}" && pwd -P)
  if [[ "${home_directory}" == "${physical_mount_path}" || "${home_directory}" == "${physical_mount_path%/}"/* ]]; then
    echo "${bold}${red}Error: ${mount_path} is home directory or one of its parents${normal}" >&2
    exit 1
  fi
  if [[ "${physical_mount_path}" == "${envs_directory}" || "${physical_mount_path}" == "${envs_directory}"/* ]]; then
    echo "${bold}${red}Error: ${mount_path} is ${HOME}/.envs or one of its subdirectories${normal}" >&2
    exit 1
  fi
  normalized_mount_paths+=("$(cd "${mount_path}" && pwd)")
done
mount_paths=("${normalized_mount_paths[@]}")

env_file_allowed() {
  local allowed
  for allowed in "${allow_env_values[@]}"; do
    if [[ -d "${allowed}" ]]; then
      allowed="${allowed%/}/*"
    fi
    if [[ "${1}" == ${allowed} ]]; then
      return 0
    fi
  done
  return 1
}

allow_env_args=()
for allow_env_value in "${allow_env_values[@]}"; do
  allow_env_args+=(--allow-env "${allow_env_value}")
done

for mount_path in "${mount_paths[@]}"; do
  env_files=""
  while IFS= read -r env_file; do
    if [[ -z "${env_file}" ]]; then
      continue
    fi
    if ! env_file_allowed "${env_file}"; then
      env_files+="${env_file}"$'\n'
    fi
  done < <(find "${mount_path}" -type f \( -name ".env" -o -name ".env.*" \) ! -name ".env.sample" ! -name ".env.example" | sort)
  env_files="${env_files%$'\n'}"
  if [[ -n "${env_files}" ]]; then
    echo "${bold}${red}Error: following .env files in ${mount_path} may contain secrets${normal}" >&2
    echo >&2
    echo "${env_files}" >&2
    echo >&2
    if [[ -t 0 ]]; then
      read -r -p "Move files to ${HOME}/.envs/$(basename "${mount_path}") and replace files with symlinks? [y/N] " reply || reply=""
      if [[ "${reply}" == "y" || "${reply}" == "Y" ]]; then
        "${project_directory}/utilities/relocate-dotenv.sh" "${allow_env_args[@]}" "${mount_path}"
        continue
      fi
    fi
    echo "Relocate files using utilities/relocate-dotenv.sh or use --allow-env to bypass safeguard" >&2
    exit 1
  fi
done

colima_mount_args=()
docker_entrypoint_args=()
docker_publish_args=()
docker_volume_args=()

if [[ "${keep_saved_permissions}" == true ]]; then
  docker_entrypoint_args+=(--keep-saved-permissions)
fi

for index in "${!mount_paths[@]}"; do
  mount_path="${mount_paths[${index}]}"
  mount_name=$(basename "${mount_path}")
  colima_mount_args+=(--mount "${mount_path}:w")
  docker_volume_args+=(--volume "${mount_path}:/home/opencode/${mount_name}:${mount_modes[${index}]}")
done

if [[ ${#colima_mount_args[@]} -eq 0 ]]; then
  colima_mount_args=(--mount none)
fi

for publish_port in "${publish_ports[@]}"; do
  docker_publish_args+=(--publish "${publish_port}")
done

minimum_colima_version=0.10.0
colima_version=$(colima version 2> /dev/null | head -n 1 | grep --extended-regexp --only-matching '[0-9]+\.[0-9]+\.[0-9]+' || true)
if [[ "$(printf '%s\n' "${minimum_colima_version}" "${colima_version}" | sort --version-sort | head -n 1)" != "${minimum_colima_version}" ]]; then
  echo "${bold}${red}Error: Colima ${minimum_colima_version} or later is required${normal}" >&2
  exit 1
fi

export DOCKER_HOST="unix://${HOME}/.colima/${colima_profile}/docker.sock"

mount_covered() {
  colima ssh --profile "${colima_profile}" -- findmnt --noheadings --target "$(printf "%q" "${1}")" --types virtiofs > /dev/null 2>&1
}

if colima status --profile "${colima_profile}" > /dev/null 2>&1; then
  missing_mount_paths=""
  for mount_path in "${mount_paths[@]}"; do
    if ! mount_covered "${mount_path}"; then
      missing_mount_paths+="${mount_path}"$'\n'
    fi
  done
  missing_mount_paths="${missing_mount_paths%$'\n'}"
  if [[ -n "${missing_mount_paths}" ]]; then
    echo "${bold}${red}Error: following paths are not mounted${normal}" >&2
    echo >&2
    echo "${missing_mount_paths}" >&2
    echo >&2
    echo "Given bind mounts cannot be added while Colima is running, exit other OpenCode instances or use paths that are already mounted" >&2
    exit 1
  fi
else
  colima start \
    --cpu 2 \
    --disk 20 \
    --memory 4 \
    "${colima_mount_args[@]}" \
    --profile "${colima_profile}"
fi

cleanup() {
  if [[ -n "${session_image:-}" ]]; then
    docker image rm --force "${session_image}" > /dev/null 2>&1 || true
  fi
  if [[ "${stop_colima}" == true ]]; then
    if [[ -n "$(docker ps --filter label=opencode-docker --quiet 2> /dev/null)" ]]; then
      echo "Colima left running (used by another OpenCode instance)"
    else
      colima stop --profile "${colima_profile}"
    fi
  fi
}
trap cleanup EXIT

env_file_args=()
if [[ -f "${project_directory}/.env" ]]; then
  env_file_args=(--env-file "${project_directory}/.env")
fi

image_version=$(docker run --entrypoint cat --pull never --rm opencode:latest /usr/share/opencode-docker/VERSION 2> /dev/null || true)
if [[ "${image_version}" != "${version}" ]]; then
  echo "${bold}${red}Error: opencode image version (${image_version:-unknown}) does not match repo version (${version})${normal}" >&2
  echo >&2
  echo "Rebuild image using upgrade section of README (Colima left running)" >&2
  stop_colima=false
  exit 1
fi

image=opencode:latest
if [[ ${#packages[@]} -gt 0 ]]; then
  session_image="opencode:session-$$"
  image="${session_image}"
  docker build \
    --build-arg packages="${packages[*]}" \
    --tag "${image}" \
    - < "${project_directory}/Dockerfile.session"
fi

docker run \
  --cap-drop ALL \
  --env LC_TERMINAL \
  --env LC_TERMINAL_VERSION \
  --env TERM_PROGRAM \
  --env TERM_PROGRAM_VERSION \
  "${env_file_args[@]}" \
  --interactive \
  --label opencode-docker \
  "${docker_publish_args[@]}" \
  --rm \
  --security-opt no-new-privileges:true \
  --tty \
  --volume opencode-config:/home/opencode/.config/opencode \
  --volume opencode-data:/home/opencode/.local/share/opencode \
  "${docker_volume_args[@]}" \
  "${image}" \
  "${docker_entrypoint_args[@]}" \
  /bin/bash
