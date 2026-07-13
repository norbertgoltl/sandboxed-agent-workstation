# Sandboxed Agent Workstation

A minimal, host-controlled Docker + tmux workstation for running CLI coding
agents — [Claude Code](https://github.com/anthropics/claude-code) and
[Codex](https://github.com/openai/codex) — in full-autonomy ("YOLO") mode
without giving them direct access to your machine.

The container has no Docker socket, no SSH keys, no mounted host home
directory, and no capabilities beyond what it needs. Outbound network access
is locked to an explicit allowlist by an in-container firewall, so even a
misbehaving or compromised agent can't exfiltrate data or reach arbitrary
hosts.

## Why

Agentic CLI tools are most useful when they can act without asking for
approval on every command — but that's also what makes them dangerous to run
directly on your host. This project gives them a box to run in instead:

- **No host access.** No Docker socket, no SSH keys, no `$HOME` mount. The
  container can't reach your host filesystem or escape via Docker.
- **Locked-down capabilities.** `cap_drop: ALL` plus only the four
  capabilities actually needed (`NET_ADMIN`/`NET_RAW` for the firewall,
  `SETUID`/`SETGID` for dropping root), `no-new-privileges`, and resource
  limits (`pids_limit`, `mem_limit`, `cpus`).
- **Network allowlist, not a free-for-all.** An `iptables`/`ipset` firewall
  runs on container start and default-denies all outbound traffic except to
  a small set of domains (Anthropic, OpenAI, GitHub, npm, PyPI). Everything
  else — including plain internet browsing — is blocked.
- **Workspace isolation.** Each named workspace is its own directory under
  `workspaces/`, mounted into the container. Agents only ever see the
  workspace they're pointed at.

This is not a hardened multi-tenant sandbox and it doesn't try to be a VM
boundary — it's a pragmatic, review-friendly setup for running trusted
agentic tools with reduced blast radius on a single-user dev machine.

## Requirements

- Docker + Docker Compose v2 (`docker compose ...`)
- [`just`](https://github.com/casey/just) (optional, but recommended — thin
  wrapper around the CLI below)

## Quick start

```bash
./bin/saw doctor        # sanity-check the host
./bin/saw create demo   # create a workspace
./bin/saw up demo       # build image, start container, attach tmux
```

Or with `just`:

```bash
just create demo
just cc demo   # Claude Code, in its own tmux window
just cx demo   # Codex, in its own tmux window
```

Both agents are installed automatically into the container on first use —
there's nothing to pre-bake into the image or install by hand. The first
time you launch each one, it'll walk you through its own login flow
(`claude login` / Codex's ChatGPT or API-key sign-in).

### Optional: Claude Code against a GLM-compatible endpoint

`just ccglm demo` starts Claude Code pointed at a
[Z.ai](https://z.ai) GLM endpoint instead of the Anthropic API, using the
`ANTHROPIC_BASE_URL` / `ANTHROPIC_AUTH_TOKEN` override that Claude Code
supports for OpenAI/Anthropic-compatible providers. A template lands at
`sandbox-home/.glm.env.example` on first run — copy it to
`sandbox-home/.glm.env` and fill in your real API key:

```bash
cp sandbox-home/.glm.env.example sandbox-home/.glm.env
# then edit ANTHROPIC_AUTH_TOKEN in sandbox-home/.glm.env
```

`.glm.env` itself is gitignored and never generated automatically — only
the `.example` template is, since the real file holds a credential.
`claude-glm` sources it in a subshell before launching `claude`, so the
override never leaks into your regular shell or into plain `just cc`
sessions. If `sandbox-home/.glm.env` doesn't exist, `claude-glm` just falls
back to the normal Anthropic-backed `claude`.

## Model

- One Docker container: `sandboxed-agent-workstation`.
- One tmux session per workspace: `saw-demo`, `saw-flora`, etc.
- One tmux window per agent inside that session: `claude`, `codex`.
- Workspaces live on the host under `workspaces/<name>` and are mounted into
  the container at `/workspaces/<name>`.
- The container's `$HOME` (`/home/agent`) is persisted on the host under
  `sandbox-home/`, so agent logins, shell config, and tool settings survive
  container rebuilds.

## Commands

```
saw doctor                            # check docker/compose are available
saw build                             # build the image
saw create <workspace>                # create a workspace directory
saw up [workspace]                    # build + attach (default: "default")
saw attach [workspace]                # attach to an existing session
saw shell [workspace]                 # plain shell in the workspace
saw agent start <claude|codex|claude-glm> [workspace]
saw list                              # list known workspaces
saw status                            # container + tmux session status
saw down                              # stop the container
saw reset                             # stop + remove volumes
```

`just --list` shows the equivalent short recipes (`cc`, `cx`, `ccglm`, `sh`,
`up`, `create`, `list`, `status`, `down`, `reset`, `doctor`).

## Security model

**Container hardening** ([`compose.yaml`](compose.yaml)):
- `cap_drop: ALL`, then `cap_add` only `NET_ADMIN`, `NET_RAW` (firewall
  setup) and `SETUID`, `SETGID` (dropping from root to the unprivileged
  `agent` user via `gosu`).
- `security_opt: no-new-privileges:true`.
- `pids_limit`, `mem_limit`, `cpus` caps to contain runaway processes.
- No Docker socket, no SSH keys, no host `$HOME` mounted.

**Network allowlist** ([`bin/init-firewall.sh`](bin/init-firewall.sh)):
The container starts as root, runs an `iptables`/`ipset` script that
resolves a fixed list of domains (Anthropic API, OpenAI API, Z.ai, GitHub,
npm, PyPI) into an ipset, defaults outbound traffic to `DROP`, and only opens
80/443 to IPs in that set — plus DNS, loopback, and established/related
connections. It then drops privileges to the `agent` user via
[`bin/entrypoint.sh`](bin/entrypoint.sh) before handing off to tmux. Add
domains to the `ALLOWED_DOMAINS` array in `init-firewall.sh` as needed.

**Claude Code permissions** ([`sandbox-home/.claude/settings.json`](sandbox-home/.claude/settings.json),
generated on first run): runs in `bypassPermissions` mode (no per-action
prompts — the container is the trust boundary), with an explicit `deny`
list blocking reads/writes to `.env`, `.env.local`, private keys, and
credential directories (`~/.ssh`, `~/.aws`, `~/.gnupg`, etc.) regardless of
mode.

**Codex permissions** ([`sandbox-home/.codex/config.toml`](sandbox-home/.codex/config.toml),
generated on first run): `approval_policy = "never"` and
`sandbox_mode = "danger-full-access"` — same reasoning as Claude Code, the
Docker sandbox is the actual boundary rather than Codex's own approval
layer.

### What this does *not* protect against

- A determined process running as `agent` inside the container can still
  read/write anything under `/workspaces` and `/home/agent`, and reach any
  host on the allowlist. Don't put secrets in workspace files you wouldn't
  want an agent to see.
- This is namespace/cgroup isolation (standard Docker), not a VM-grade
  boundary (no gVisor/Firecracker). Treat it as blast-radius reduction, not
  as a boundary for running untrusted code from strangers.
- The firewall allowlist is IP-based (resolved at container start). Domains
  behind CDNs with frequently-rotating IPs may need periodic container
  restarts to pick up new addresses.

## Repo layout

```
bin/
  saw               # main CLI — workspaces, tmux sessions, agent lifecycle
  entrypoint.sh      # root init: runs the firewall, then drops to `agent`
  init-firewall.sh   # iptables/ipset outbound allowlist
Dockerfile           # Ubuntu 24.04 + Node 22 + dev tooling
compose.yaml         # container hardening, mounts, resource limits
Justfile             # short recipes wrapping the CLI
workspaces/          # per-workspace working directories (gitignored)
sandbox-home/        # container $HOME, persisted (gitignored)
cache/, logs/        # scratch mounts for future use (gitignored)
```

## Notes

- The image does not ship Claude Code or Codex — both install to
  `/home/agent/.npm-global` on first use, no root required.
- `workspaces/`, `sandbox-home/`, `cache/`, and `logs/` are gitignored:
  they hold per-machine runtime state (workspace contents, agent
  credentials, npm caches), not project source.
