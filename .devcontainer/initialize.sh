#!/usr/bin/env bash
# Runs on the host before the container is created. Makes sure the
# git-ignored devcontainer.env exists so Docker's --env-file can read it.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
env_file="$script_dir/devcontainer.env"
example_file="$script_dir/devcontainer.env.example"

if [[ ! -f "$env_file" ]]; then
  cp "$example_file" "$env_file"
  chmod 600 "$env_file"
  echo "Created $env_file"
  echo "Set FORGE_API_KEY in it, then run 'Dev Containers: Rebuild Container'."
fi
