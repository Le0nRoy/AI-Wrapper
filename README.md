# ai-wrapper

AI orchestration tools, sandboxed wrappers, and agent skills for Claude, Codex, Antigravity (`agy`), and GitHub Copilot.

Managed with [chezmoi](https://www.chezmoi.io/). Compatible with any Linux machine — no Linux desktop config required.

## What This Deploys

Paths assume the chezmoi destination `~/ai-wrapper` that the scripts expect (`run_after_register-agent-skills.bash` runs `~/ai-wrapper/bin/setup_skills.bash`).

| Chezmoi source | Deployed path | Description |
|----------------|---------------|-------------|
| `bin/executable_claude_wrapper.bash` | `~/ai-wrapper/bin/claude_wrapper.bash` | Sandboxed Claude CLI launcher with account selection |
| `bin/executable_codex_wrapper.bash` | `~/ai-wrapper/bin/codex_wrapper.bash` | Sandboxed Codex CLI launcher with account selection |
| `bin/executable_agy_wrapper.bash` | `~/ai-wrapper/bin/agy_wrapper.bash` | Sandboxed Antigravity CLI (`agy`) launcher with account selection |
| `bin/executable_copilot_wrapper.bash` | `~/ai-wrapper/bin/copilot_wrapper.bash` | Sandboxed GitHub Copilot CLI launcher |
| `bin/executable_setup_ai_kube_access.bash` | `~/ai-wrapper/bin/setup_ai_kube_access.bash` | Kubernetes RBAC setup for AI agents |
| `bin/ai_agent_universal_wrapper.bash` | `~/ai-wrapper/bin/ai_agent_universal_wrapper.bash` | Bubblewrap sandbox library (sourced by wrappers) |
| `bin/ai_wrapper_data/` | `~/ai-wrapper/bin/ai_wrapper_data/` | Prompt templates and per-agent wrapper libs |
| `dot_agents/skills/` | `~/ai-wrapper/.agents/skills/` | Agent skills (synced to every wrapped client's native skill directory via `setup_skills.bash`) |
| `AGENTS.md` | `~/ai-wrapper/AGENTS.md` | System-wide AI agent rules (the sandbox RO-binds `~/AGENTS.md` when present) |
| `CLAUDE.md` | `~/ai-wrapper/CLAUDE.md` | Claude Code guidelines redirect (the sandbox RO-binds `~/CLAUDE.md` when present) |

The Cursor Agent wrapper was retired (#43). On the next `chezmoi apply`, `run_once_retire_cursor_wrapper.bash` removes unmodified copies of its launcher, lib and help file from `~/ai-wrapper/bin/` and a legacy `~/bin/`, and moves modified copies and symlinks to `~/ai-wrapper/.retired-cursor-wrapper/`. Cursor's own state, saved presets and the `cursor-agent` package are left alone. Preview with `bash run_once_retire_cursor_wrapper.bash --dry` from the source checkout.

## Prerequisites

- Linux (tested on Arch Linux) or macOS
- [`chezmoi`](https://www.chezmoi.io/) installed
- Linux: `bubblewrap` (`bwrap`) with `--disable-userns` and `--add-seccomp-fd` support, unprivileged user namespaces enabled (a launch probe checks), and `python3` plus the libseccomp runtime library (`libseccomp2`) for the terminal-injection filter
- macOS: `sandbox-exec` (ships with the OS)
- The target AI CLI tools installed (`claude`, `codex`, `agy`, `copilot` as applicable)

## Setup

```bash
# Clone
git clone https://github.com/Le0nRoy/ai-wrapper.git ~/.local/share/ai-wrapper

# Apply with chezmoi
chezmoi init --source ~/.local/share/ai-wrapper
chezmoi apply
```

If you already use chezmoi with another dotfiles repo, apply this as a secondary source:

```bash
CHEZMOI_SOURCE_DIR="$HOME/.local/share/ai-wrapper" chezmoi apply
```

## Skills

The active shared set is `caveman` (concise chat), `orchestrator-mode` (delegated investigation, planning, and implementation), `ponytail` (smallest complete changes and evidence-based scope pushback; owner default: ultra), `retro-aggregate` (monthly pass over the retro fix ledger: review, decide, apply approved changes), `session-retro` (single-session analysis and saved retros, in the shared AI folder `~/.ai-shared` when the wrapper provides it), `skill-sync` (keeps installed skills in sync with their source repos), `tortuga` (on-demand use of the existing GitHub runner), and `tortuga-operations` (Tortuga operational workflows). Redundant development workflow skills are no longer deployed. On upgraded installs `setup_skills.bash` moves their leftover source copies and managed client copies to `~/ai-wrapper/.retired-skills/`, outside discovery roots; unmanaged same-name skills are left alone.

In the secondary-source installation, source files are `dot_agents/skills/`, deployed to `~/ai-wrapper/.agents/skills/`. `~/.agents/skills` is the agent-neutral alias on this host. Each wrapper (`claude`, `codex`, `agy`, `copilot`) automatically syncs skills from `~/ai-wrapper/.agents/skills/` and `~/.agents/skills/` into the active profile's native skill directory on launch (and mounts it read-only), and `~/ai-wrapper/bin/setup_skills.bash` syncs all existing profiles at once while preserving unmanaged skills. After each sync, both run the executable files in `~/.agents/setup_skills.d/` (lexical order, synced skill dirs as arguments) so downstream layers can append their own instructions to the installed skills; a failing hook only warns. Hermes uses `skills.external_dirs` pointing to `~/.agents/skills` and auto-loads only caveman/ponytail. Other skills remain discoverable on demand. Installing a skill does not guarantee a running client has activated it.

Tortuga's small `scripts/gh.py` helper reuses `make get-github-token REPO=OWNER/REPO` and `gh`; it does not create an executor, queue, permanent credential store or service. Set `TORTUGA_HOME` on another machine. Explicit `--repo` works outside a checkout; default targeting uses the caller's GitHub origin. App access and project-specific verification settings are still required. No automatic GitHub App installation, task launch or arbitrary local-folder execution is provided.

## Sandbox Architecture

The wrappers dispatch to an OS-appropriate sandbox backend (`ai_agent_universal_wrapper.bash` picks one via `uname -s`):
- **Linux:** [bubblewrap](https://github.com/containers/bubblewrap) — read-only filesystem mounts (except specific project paths), a private network namespace (`--unshare-net`) whose HTTP(S) egress goes through a host proxy that refuses loopback, LAN and link-local / cloud metadata destinations (internal hosts you name in `AI_SANDBOX_PRIVATE_HOSTS`, or that `AI_SANDBOX_PASS_GITLAB` / `AI_SANDBOX_PASS_KUBE` / `AI_SANDBOX_PASS_TAILSCALE` need, may resolve to private LAN addresses; `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1` shares the host network instead; see `docs/security-concerns.md` S-ξ), no access to `~/.ssh`, `~/.gnupg`, or credentials outside the sandbox unless opted in via `AI_SANDBOX_PASS_*` flags (`AI_SANDBOX_PASS_GH` also binds gh's config dir read-only, so the token in its `hosts.yml` is readable by the agent; see `docs/security-concerns.md` S-τ). `~/bin` is read-only unless enabled with the Linux-only `AI_SANDBOX_ALLOW_BIN_RW`, `~/Android` and the Tailscale socket are absent unless enabled with the Linux-only `AI_SANDBOX_ALLOW_ANDROID` and `AI_SANDBOX_PASS_TAILSCALE` settings (the Tailscale socket bind is read-only, but the Tailscale API is not; see `docs/security-concerns.md` S-θ), and the skill sources `~/ai-wrapper/.agents` and `~/.agents` are read-only unless enabled with `AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW`. The host `$XDG_RUNTIME_DIR` is not shared: the sandbox gets a private one, and only the SSH agent and rootless Docker/Podman sockets are shared when their settings are on; `AI_SANDBOX_ALLOW_XDG_RUNTIME_RW` restores the whole directory (S-ι). Kind is not supported inside the sandbox.
- **macOS:** `sandbox-exec` (Seatbelt), profile at `bin/ai_wrapper_data/claude_wrapper.sb` — same default-deny, opt-in-credential-gating model as the Linux backend. `~/ai-wrapper/.agents` and `~/.agents` are read-only unless enabled with `AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW`. IP networking is denied except outbound TCP to the same host egress proxy on a localhost port (with the same `AI_SANDBOX_PRIVATE_HOSTS` exemption; `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1` restores open networking; see `docs/security-concerns.md` S-ο).

Git works in the sandbox by default, with full read-write access to the repository's git dir: a plain repository's `.git` through WORKDIR, a linked worktree's shared `.git` (inside or outside the repository root, bare repositories included) and a submodule checkout's `<superproject>/.git/modules/<name>` (only that dir, not the superproject's `.git`). `config`, `hooks/` and `commondir` are writable too, so the agent can plant hooks or config (e.g. `core.fsmonitor`) that run on the host the next time you run git there — an owner-accepted risk with no switch to turn it off. A git dir outside WORKDIR is bound only after pointer sanity checks (real git dir, not `$HOME`, forward and reverse links naming this checkout); there is no location refusal, not even for a git dir in an AI agent profile or state directory (owner-accepted: a git dir planted in one client's profile can hand it to another client's session). A failed check leaves git unavailable in that checkout with one WARN. It is mounted under every read-only overlay (client settings and skills, `~/bin`, credential overlays), which stay read-only wherever the git dir sits, and on Linux it is bound by file descriptor so a path swapped after the check is not mounted. See `docs/security-concerns.md` B-ρ and `docs/owner-accepted-exceptions.md`.

Each wrapper mounts only its own agent's profile. On both backends, `AI_SANDBOX_MOUNT_ALL_AGENTS=1` (any wrapper's `s) Settings`, off by default) also mounts the other installed agents' default profiles read-write (their settings, skills and hooks read-only) and `~/.local/bin` read-only when one of their CLIs lives there, so one session can run the others; the agent then holds those agents' logins too (see `docs/security-concerns.md` S-ρ).

Shared AI folder (both backends, **on by default**, owner-accepted exception): `AI_SANDBOX_SHARED_DIR=1` binds one plain, non-git folder read-write in every session of every client, `~/.ai-shared` or the path in `AI_SHARED_DIR`, and passes its resolved path in `AI_SHARED_DIR`. It is created 0700 with `retros/` and `skill-patches/` when missing. `session-retro` saves reports there and `retro-aggregate` leaves skill patches there from a sandbox, so both survive the session; applying and committing a patch happens on the host (`/retro-aggregate` there). The folder is skipped with a WARN (not bound or created, no `AI_SHARED_DIR`; the session still starts) when it is `$HOME`, outside it, in another dotfile dir (only `~/.ai-shared` itself is allowed), a credential, `~/bin` or `~/ai-wrapper` location (also through a symlink), or is, contains or sits inside a git repository. Any session can read and change what others left there; set `AI_SANDBOX_SHARED_DIR=0` for untrusted repositories. See `docs/security-concerns.md` S-σ.

Resource-limit enforcement (`RLIMIT_*` via `prlimit`) was removed 2026-09 and is not currently reintroduced on either backend; see `AGENTS.md` Section 3.

See `AGENTS.md` → Section 3 (Security) and `docs/security-concerns.md` for details.

## Testing

See `docs/testing.md` for safe test commands, test isolation (tests never
launch an installed AI client), per-OS scope and CI mapping.
