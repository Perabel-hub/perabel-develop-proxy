#!/usr/bin/env bash
# Sourced by the gateway jobs on an ephemeral GitHub-hosted Linux runner.
umask 077
mkdir -p "$HOME/.ssh"
printf '%s\n' "${SSH_PRIVATE_KEY:?Set GCP_SSH_KEY}" | tr -d '\r' > "$HOME/.ssh/id_ed25519"
user="${GCP_USER:?Set GCP_USER}"
user="${user#"${user%%[![:space:]]*}"}"
user="${user%"${user##*[![:space:]]}"}"
[[ "$user" =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo "GCP_USER must contain the VM login name." >&2; exit 1; }
gateway_ssh=(ssh -i "$HOME/.ssh/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile=.github/gateway_known_hosts "$user@perabel.net")
