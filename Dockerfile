FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash ca-certificates curl git jq less nano vim tmux tree \
    ripgrep fd-find fzf htop procps \
    python3 python3-pip python3-venv \
    iptables ipset iproute2 dnsutils gosu \
    && rm -rf /var/lib/apt/lists/*

# NodeSource 22 LTS — Claude Code requires Node >=22; Ubuntu 24.04's apt package is v18.
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# Reuse UID 1000 if already present; otherwise create agent.
RUN if getent passwd 1000 >/dev/null; then \
      existing="$(getent passwd 1000 | cut -d: -f1)"; \
      usermod -l agent "$existing" || true; \
      usermod -d /home/agent -m agent || true; \
    else \
      useradd -m -u 1000 -s /bin/bash agent; \
    fi \
    && mkdir -p /home/agent /workspaces /cache /logs \
    && chown -R 1000:1000 /home/agent /workspaces /cache /logs

# Let the agent user install npm globals without root (used for Claude Code, etc).
ENV NPM_CONFIG_PREFIX=/home/agent/.npm-global
ENV PATH="/home/agent/.npm-global/bin:${PATH}"

COPY --chmod=755 bin/init-firewall.sh /usr/local/sbin/init-firewall.sh
COPY --chmod=755 bin/entrypoint.sh /usr/local/sbin/entrypoint.sh

WORKDIR /workspaces
ENTRYPOINT ["/usr/local/sbin/entrypoint.sh"]
CMD ["tmux", "new-session", "-A", "-s", "sandboxed-agent-workstation"]
