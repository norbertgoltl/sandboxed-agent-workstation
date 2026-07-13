#!/usr/bin/env bash
# Runs as root: applies the network allowlist, then drops privileges to the
# agent user for the actual container command.
set -euo pipefail

if [[ "$(id -u)" -eq 0 ]]; then
  /usr/local/sbin/init-firewall.sh
  mkdir -p /home/agent/.npm-global
  chown -R 1000:1000 /home/agent/.npm-global
  exec gosu agent "$@"
fi

exec "$@"
