#!/usr/bin/env bash
# Locks down outbound network to an explicit domain allowlist using ipset + iptables.
# Must run as root (before dropping to the agent user) with NET_ADMIN/NET_RAW.
set -euo pipefail

ALLOWED_DOMAINS=(
  # Anthropic API + Claude Code telemetry
  api.anthropic.com
  sentry.io
  # OpenAI API + Codex CLI auth (ChatGPT-based login)
  api.openai.com
  chatgpt.com
  auth.openai.com
  # Z.ai GLM endpoint (optional, used by claude-glm)
  api.z.ai
  # npm registry (Claude Code / Codex install/update, node deps)
  registry.npmjs.org
  deb.nodesource.com
  # GitHub (git clone/push/pull, gh CLI)
  github.com
  api.github.com
  objects.githubusercontent.com
  codeload.github.com
  raw.githubusercontent.com
  # PyPI (pip installs)
  pypi.org
  files.pythonhosted.org
)

echo "[firewall] flushing existing rules"
# Only touch the filter table. The nat table carries Docker's own DNAT rule
# that redirects the embedded DNS resolver (127.0.0.11) to the real
# resolver process on the host; flushing it breaks DNS resolution entirely.
iptables -F
iptables -X

ipset destroy allowlist 2>/dev/null || true
ipset create allowlist hash:ip

echo "[firewall] resolving allowlisted domains"
for domain in "${ALLOWED_DOMAINS[@]}"; do
  ips="$(getent ahostsv4 "$domain" | awk '{print $1}' | sort -u || true)"
  if [[ -z "$ips" ]]; then
    echo "[firewall] WARNING: could not resolve $domain, skipping" >&2
    continue
  fi
  while read -r ip; do
    [[ -n "$ip" ]] && ipset add allowlist "$ip" 2>/dev/null || true
  done <<< "$ips"
done

# Default deny outbound, allow loopback/established/DNS/allowlisted IPs.
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -P OUTPUT DROP

iptables -A OUTPUT -o lo -j ACCEPT
iptables -A INPUT -i lo -j ACCEPT

iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

# DNS must be allowed unrestricted (needed to resolve allowlisted domains at runtime).
iptables -A OUTPUT -p udp --dport 53 -j ACCEPT
iptables -A OUTPUT -p tcp --dport 53 -j ACCEPT

iptables -A OUTPUT -m set --match-set allowlist dst -p tcp --dport 443 -j ACCEPT
iptables -A OUTPUT -m set --match-set allowlist dst -p tcp --dport 80 -j ACCEPT

echo "[firewall] rules applied. Outbound traffic restricted to allowlisted domains."
