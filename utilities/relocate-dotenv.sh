#!/bin/bash

set -o errexit
set -o pipefail

bold=$(tput bold)
red=$(tput setaf 1)
normal=$(tput sgr0)

show_help() {
  cat << EOF
Usage: relocate-dotenv.sh [options] <project> [<project>...]

Move .env files to \$HOME/.envs and replace files with symlinks.

Arguments:
  <project>     Absolute path to project (can be specified multiple times)

Options:
  --allow-env <path|pattern>
                Skip .env files matching path (file or directory) or
                glob pattern (can be specified multiple times)
  --dry-run     Show which .env files would be relocated without
                relocating them
  -h, --help    Show this help message

Description:
  This script prevents leaking secrets to OpenCode by:
  1. Finding .env files in projects (.env.sample and .env.example
     are ignored)
  2. Moving .env files to \$HOME/.envs/<project>
  3. Replacing .env files with symlinks (which resolve on host but
     are dangling in container)
EOF
}

allow_env_values=()
dry_run=false
project_paths=()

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
    --dry-run)
      dry_run=true
      shift
      ;;
    -h|--help)
      show_help
      exit 0
      ;;
    -*)
      echo "${bold}${red}Error: unknown option: ${1}${normal}" >&2
      exit 1
      ;;
    *)
      project_paths+=("${1}")
      shift
      ;;
  esac
done

if [[ ${#project_paths[@]} -eq 0 ]]; then
  echo "${bold}${red}Error: at least one project path is required${normal}" >&2
  exit 1
fi

normalized_project_paths=()
for project_path in "${project_paths[@]}"; do
  if [[ ! -d "${project_path}" ]]; then
    echo "${bold}${red}Error: ${project_path} does not exist${normal}" >&2
    exit 1
  fi
  normalized_project_paths+=("$(cd "${project_path}" && pwd)")
done
project_paths=("${normalized_project_paths[@]}")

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

for project_path in "${project_paths[@]}"; do
  project_name=$(basename "${project_path}")
  moved=false
  while IFS= read -r env_file; do
    if [[ -z "${env_file}" ]]; then
      continue
    fi
    if env_file_allowed "${env_file}"; then
      continue
    fi
    relative_path="${env_file#"${project_path}"/}"
    destination="${HOME}/.envs/${project_name}/${relative_path}"
    if [[ -e "${destination}" || -L "${destination}" ]]; then
      echo "${bold}${red}Error: ${destination} already exists${normal}" >&2
      exit 1
    fi
    if [[ "${dry_run}" == true ]]; then
      echo "Would relocate ${env_file} to ${destination}"
    else
      mkdir -p "$(dirname "${destination}")"
      mv "${env_file}" "${destination}"
      ln -s "${destination}" "${env_file}"
      echo "Relocated ${env_file} to ${destination}"
    fi
    moved=true
  done < <(find "${project_path}" -type f \( -name ".env" -o -name ".env.*" \) ! -name ".env.sample" ! -name ".env.example" | sort)
  if [[ "${moved}" == false ]]; then
    echo "No .env files found in ${project_path}"
  fi
done
