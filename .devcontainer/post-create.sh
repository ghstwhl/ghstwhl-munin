#!/usr/bin/env bash
# Install the current Puppet Development Kit from Puppet's protected
# package repository. Runs once when the devcontainer is created.
set -euo pipefail

# Docker's --env-file does not strip quotes, but dotenv-style files often
# include them. Tolerate both unquoted and quoted values.
FORGE_API_KEY="${FORGE_API_KEY:-}"
FORGE_API_KEY="${FORGE_API_KEY//\"/}"
FORGE_API_KEY="${FORGE_API_KEY//\'/}"

if [[ -z "${FORGE_API_KEY:-}" ]]; then
  cat >&2 <<'EOF'
ERROR: FORGE_API_KEY is empty.

PDK ships from Puppet's protected package repository, which requires a
Puppet Core/Forge API key (a free account works). Set FORGE_API_KEY in
.devcontainer/devcontainer.json (containerEnv), then run
"Dev Containers: Rebuild Container".
EOF
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

release_deb="$(mktemp /tmp/puppet8-release.XXXXXX.deb)"
trap 'rm -f "$release_deb"' EXIT

# Adds the noble (24.04) Puppet repo and its signing key. PDK is only
# published here: the resolute (26.04) dist and the puppet9 components
# carry puppet-agent and puppetdb, but no pdk. PDK's .deb is
# self-contained, so it also runs on this Ubuntu 26.04 image.
curl -fsSL --retry 3 -o "$release_deb" \
  https://apt-puppetcore.puppet.com/public/puppet8-release-noble.deb
sudo dpkg -i "$release_deb"

# Authenticate to the protected repo as a Forge API key.
sudo tee /etc/apt/auth.conf.d/apt-puppetcore-puppet.conf >/dev/null <<EOF
machine apt-puppetcore.puppet.com
  login forge-key
  password ${FORGE_API_KEY}
EOF
sudo chmod 600 /etc/apt/auth.conf.d/apt-puppetcore-puppet.conf

sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends pdk

pdk --version
