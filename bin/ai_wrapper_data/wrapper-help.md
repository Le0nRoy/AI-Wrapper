# Claude Wrapper Help

This wrapper provides an interactive menu for starting Claude CLI sessions with
optional orchestration workflows. It sandboxes Claude to the working directory,
the agent config, and read-only system paths. Network is allowed (required for
the Anthropic API).

**Platform support:** Linux (bubblewrap) and macOS (sandbox-exec /
Seatbelt). `run_sandboxed_agent()` in `ai_agent_universal_wrapper.bash`
picks the backend automatically via `uname -s` — this wrapper is the
same entry point and the same script on both OSes. An unsupported OS
exits with code 78 (EX_CONFIG). Some `AI_SANDBOX_*` flags below and the
raw sandbox-profile mechanics (SBPL vs. bwrap args) are backend-specific;
where that matters it's called out inline.

## What the sandbox does NOT protect against

The sandbox bounds *writes* — it does not bound *reads* or *network*. Be aware:

- **Read + network = exfiltration.** The agent can read any user-readable file
  (`~/.ssh`, `~/.aws`, browser data, etc.) and POST it out. Use only with
  trusted agent versions.
  The egress proxy (below) keeps the agent off this machine's services,
  your LAN and cloud metadata endpoints; public hosts stay reachable.
- **Write + exec inside WORKDIR.** The agent can drop a binary anywhere under
  the working directory and execute it; the child inherits the sandbox, so this
  is not an escape, but "sandboxed" is not the same as "cannot run code".
- **WORKDIR is the write fence.** Launch from a project directory. The wrapper
  refuses `/`, `$HOME`, top-level system paths, and dotfile dirs under HOME.
<!-- os:darwin -->
  It also refuses anything under `~/Library`.
<!-- os:end -->
  cd somewhere narrow before starting if you care about the blast radius.
- **Git metadata is writable.** The repository's git dir (`config`, `hooks/`,
  `commondir`; for a worktree the shared `.git`, for a submodule its git dir)
  is read-write in the sandbox, so the agent can plant hooks or config such
  as `core.fsmonitor` that run on the host the next time you run git there
  (a shell prompt's `git status` is enough). Details: the git entries
  under Environment variables.
- **`--dangerously-skip-permissions` is on by design** because the sandbox is
  the fence. If you loosen the sandbox profile, reconsider that flag.

## Environment variables

- `AI_SANDBOX_ALLOW_SENSITIVE_WORKDIR=1` — override the refusal to launch
  from `$HOME` or a HOME dotfile dir, and to accept such dirs or top-level
  system dirs in `AI_SANDBOX_EXTRA_RW_DIRS` / `AI_SANDBOX_EXTRA_RO_DIRS`.
  Use only when you're deliberately editing one of those locations and
  accept the wider write fence. The cwd and each extra-dir entry are
  judged after resolving symlinks and `..`, so a symlink into one of these
  locations is refused the same way; extra dirs are granted at their
  resolved path. A missing extra-dir entry is skipped with a warning; one
  that exists but does not resolve to a directory (dangling symlink,
  loop, file) refuses the launch, and this override does not change that.
<!-- os:linux -->
  Also overrides the refusal to launch from a top-level system directory
  (`/`, `/etc`, `/tmp`, `/home`, ...).

<!-- os:darwin -->
  Also covers `~/Library`. Launching from a top-level system directory
  (`/`, `/etc` = `/private/etc`, `/tmp`, `/Users`, `/Library`, ...) stays
  refused on macOS; the setting does not override it.

- `AI_SANDBOX_ALLOW_RO_HOMEDIR=1` — widen the read allowlist to `$HOME`
  except the credential exclusions in the SBPL profile (the 9 credential
  dotfiles, `~/.git-credentials`, `~/.config/git/credentials`, the glab
  config dirs (readable only with `AI_SANDBOX_PASS_GITLAB=1`),
  `~/Library/Keychains`, `~/Library/{Messages, Mail, Cookies}`,
  Chrome/Chromium/Brave/Arc/Edge/Firefox/Vivaldi profiles,
  `~/Library/Containers/com.apple.Safari`, Slack/Discord state,
  1Password/Bitwarden/KeePassXC sync caches). **The flag still exposes
  most of `$HOME`** — see the README's S10.2 entry for the complete
  exclusion list, and add any extra browser/chat vendor you care about
  to the `(require-not …)` chain in `ai_wrapper_data/claude_wrapper.sb`
  before relying on the flag. macOS only — no Linux backend.
<!-- os:end -->
- `AI_SANDBOX_ALLOW_RO_CREDENTIALS=1` — widen the read allowlist to the
  residual credential subdirs/files without a dedicated `PASS_*` flag
  (~/.config/gcloud, ~/.gnupg, ~/.netrc, ~/.npmrc, ~/.pypirc). The
  per-service cred dirs (~/.ssh, ~/.aws, ~/.kube, ~/.docker) are
  enabled by their matching `AI_SANDBOX_PASS_*` flag instead. Red banner.
<!-- os:darwin -->
- git credential-store files (`~/.git-credentials`,
  `~/.config/git/credentials`) are always unreadable, whatever
  `AI_SANDBOX_ALLOW_RO_HOMEDIR` / `AI_SANDBOX_ALLOW_RO_CREDENTIALS` say;
  the rest of `~/.config/git` stays readable. Only an explicit grant of
  the file or a parent (WORKDIR, extra dirs, `--bind`) exposes them.
- `AI_SANDBOX_ALLOW_KEYCHAIN=1` — grant RW on `~/Library/Keychains` and
  lookups of the `com.apple.SecurityServer` / `com.apple.securityd`
  keychain daemons and of secd (`com.apple.securityd.xpc`, the Data
  Protection keychain some CLIs such as incident.io's use).
  **Off by default:** the agent cannot read keychain
  files or ask securityd for items. Claude Code keeps its macOS login in
  the Keychain, so with the default either pass `CLAUDE_CODE_OAUTH_TOKEN`
  (from `claude setup-token`) or set this to `1`. When on, the agent can
  read, add or change any keychain item whose access list lets the
  calling program in without a prompt. Red banner. macOS only.
<!-- os:end -->
- `AI_SANDBOX_ALLOW_SETTINGS=1` — leave the client profile's persistent
  controls (settings, skills, plugins, hooks, prompts) writable. By
  default (0) the ones present at launch are read-only and the profile
  directory and the directories leading to them are pinned (cannot be
  renamed away and replaced), so the agent cannot change how later
  sessions, also unsandboxed ones, behave. Session, history and login
  state stay writable. Controls absent at launch stay creatable; nothing
  is created on the host. A control that is a symlink (or behind one
  inside the profile) refuses the launch. Controls inside WORKDIR stay
  editable, so maintaining them from their own repository works. A value
  set at launch wins over the saved per-workdir preset. Red banner.
  Protected per client: Claude `~/.claude` settings(.local).json,
  CLAUDE.md, AGENTS.md, RTK.md, agents, commands, hooks, output-styles,
  plugins, skills; Codex `~/.codex` config.toml, config.json, hooks.json,
  AGENTS(.override).md, agents, hooks, plugins, prompts, rules, skills;
  Copilot `~/.copilot` config.json, settings.json, mcp-config.json,
  copilot-instructions.md, AGENTS.md, agents, hooks, installed-plugins,
  plugins, skills (and `~/.config/github-copilot/config.json`); AGY
  `~/.gemini` antigravity-cli/settings.json and hooks.json, the config/
  settings, MCP, hooks, rules, prompts, workflows, sidecars, agents,
  plugins and skills, GEMINI.md, AGENTS.md, settings.json, commands,
  extensions. A client command that saves one of these (e.g. Copilot
  `/login` into config.json, Claude `/model`) fails in the sandbox.
- `AI_SANDBOX_MOUNT_ALL_AGENTS=1` — also mount the other installed
  agents so this session can run them (e.g. `codex` or `agy` from a
  Claude session). For each agent other than this wrapper's whose CLI is
  on your PATH or whose default profile exists, the default-profile paths
  that exist are bound read-write at their usual place: Claude
  `~/.claude` and `~/.claude.json`, Codex `~/.codex`, Antigravity
  `~/.gemini`, Copilot `~/.copilot`, `~/.config/github-copilot`,
  `~/.local/share/copilot`. Their persistent controls (the lists under
  `AI_SANDBOX_ALLOW_SETTINGS` above) stay read-only. `~/.local/bin` is
  bound read-only when one of their CLIs lives there; a CLI elsewhere in
  `$HOME` gets a WARN. Nothing is created and no skills are synced into
  the other profiles; named account profiles (`CODEX_ACCOUNT=work`, ...)
  are not mounted, only the default ones. A profile path that fails the
  symlink checks refuses the launch. **Security trade-off:** the agent
  can read and change the other agents' logins, tokens and conversation
  history and act as those accounts. No environment variables are added;
  API keys still need their `AI_SANDBOX_PASS_*` setting. Red banner.
- Git works without any setting in plain repositories, linked worktrees
  (inside or outside their repository's root, on any disk, worktrees of
  bare repositories included) and submodule checkouts (nested and
  slash-named submodules included). The agent has full read-write access
  to the git dir: a plain repository's `.git` through WORKDIR; for a
  worktree the repository's shared `.git`, for a submodule checkout
  exactly its `<superproject>/.git/modules/<name>` (not the
  superproject's `.git` or sibling submodules), bound read-write as a
  whole. `config`, `hooks/`, `commondir`, `config.worktree`, `info/`,
  `worktrees/` and `modules/` are all writable, so `git config`,
  `remote add`, `push -u`, hook installers, `git worktree add/prune`,
  `git gc` and submodule updates work. **The agent can therefore plant
  hooks or config (`core.fsmonitor`, `core.hooksPath`, aliases, filter
  drivers) that run on the host the next time you run git there,
  including a shell prompt's `git status`.** Review `.git/config` and
  `.git/hooks/` after sessions in untrusted repositories.
- The `.git` file of a worktree or submodule checkout is part of the
  checkout, so a crafted repository could point it anywhere. Before
  binding a git dir outside WORKDIR the wrapper checks, on resolved
  paths, that it is a real directory (not a symlink) shaped like a git
  dir (`HEAD`, `config`, `objects/`, `refs/`), that its links name this
  checkout (worktree: `<common>/worktrees/<name>/gitdir` points back at
  the checkout; submodule: the checkout's `.git` file names the git dir
  and its `core.worktree` names the checkout), and that it is not
  `$HOME`. The link back to the checkout is a file inside the git dir,
  so a crafted pointer can only reach a directory a session could
  already write. A failed check binds nothing and prints one WARN
  ("git won't work in this checkout because ..."); the launch continues.
- There is no location refusal, AI agent profile and state directories
  (`~/.claude`, `~/.codex`, `~/.copilot`, named account profiles, ...)
  included: a git dir there that passes the checks is bound read-write.
  Each client can write its own profile, so a git dir planted there can
  hand that client's tokens to a later session of another client
  launched from a matching checkout. Owner-accepted; see
  `docs/owner-accepted-exceptions.md`.
- Read-only overlays stay on top of the git dir: client settings,
  skills and hooks (and `~/bin`, credential overlays, read-only extra
  dirs) keep their protection when the git dir contains them or sits
  inside one; a git dir inside a protected dir is then read-only too.
- No setting turns git off or makes the git dir read-only:
  `AI_SANDBOX_ALLOW_GIT_CONFIG`, `AI_SANDBOX_ALLOW_EXTERNAL_WORKTREES`
  and `AI_SANDBOX_BLOCK_LINKED_GIT_DIRS` are retired (see "Retired
  settings" under the per-workdir preset below).
- `AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1` — bind the shared skill sources
  `~/ai-wrapper/.agents` and `~/.agents` read-write. Off by default (read-only):
  `setup_skills.bash` copies them into every client's skill directory, so a
  writable copy lets the agent rewrite skills other sessions load and plant
  post-sync hooks (`~/.agents/setup_skills.d/`) that run unsandboxed on the
  next sync. Red banner.
- `AI_SANDBOX_SHARED_DIR` — shared AI folder, **on by default**
  (owner-accepted exception). Binds one plain folder read-write in every
  session of every client: `~/.ai-shared`, or the path in
  `AI_SHARED_DIR`. The session finds the path in `AI_SHARED_DIR`.
  Created 0700 with `retros/` and `skill-patches/` when missing.
  `session-retro` saves reports to `retros/`; `retro-aggregate` in a
  sandbox leaves skill patches in `skill-patches/` and applies them on
  the host (fresh branch, you commit). The folder is skipped with a
  WARN (not bound or created, no `AI_SHARED_DIR`; the session still
  starts) when it is `$HOME`, outside it, another dotfile dir (only `~/.ai-shared` itself is
  allowed), a credential, `~/bin` or
  `~/ai-wrapper` location (or a symlink to one), or is, contains or
  sits inside a git repository. What one session writes there, later
  sessions can read and change. `AI_SANDBOX_SHARED_DIR=0` turns it off.
<!-- os:linux -->
- `AI_SANDBOX_ALLOW_BIN_RW=1` — bind `~/bin` read-write. Off by default:
  `~/bin` is read-only, so its programs still run (it is first on the
  sandbox PATH) but cannot be added, replaced or deleted. On, the agent
  can plant programs you later run outside the sandbox. Red banner.
- `AI_SANDBOX_ALLOW_ANDROID=1` — bind `~/Android` (SDK, emulator images,
  debug keystores) read-write. Off by default: not visible in the sandbox.
- `AI_SANDBOX_PASS_TAILSCALE=1` — bind `/run/tailscale/tailscaled.sock`
  read-only. Off by default: no socket in the sandbox. The read-only bind
  only stops the socket file being replaced or removed; it does **not**
  make the Tailscale API read-only. `tailscaled` authorises each LocalAPI
  request by the caller's user ID, and the sandbox runs as your user, so
  the agent can do whatever `tailscaled` allows your user (with
  `tailscale set --operator=$USER`, that includes changing settings).
  Red banner.
- User runtime dir: the host `$XDG_RUNTIME_DIR` (`/run/user/UID`) is
  **not** shared. The sandbox gets its own empty runtime dir (mode
  `0700`), exported as `XDG_RUNTIME_DIR` — the host path when it lies
  under `/run` or `/tmp` and nothing else is mounted there, otherwise
  `/run/user/UID`; also when the host value is unset or invalid. Files
  and sockets created there vanish with the sandbox. Only named sockets
  are shared: the SSH agent socket at its own path
  (`AI_SANDBOX_PASS_SSH_AGENT=1`) and the rootless Docker
  (`$XDG_RUNTIME_DIR/docker.sock`) and Podman
  (`$XDG_RUNTIME_DIR/podman/podman.sock`) sockets
  (`AI_SANDBOX_ALLOW_DOCKER=1`; a `DOCKER_HOST` passed by
  `AI_SANDBOX_PASS_DOCKER=1` that names the rootless socket is pointed at
  where it is mounted). The D-Bus session bus, `systemd --user`,
  keyring, display and audio servers are not reachable.
- `AI_SANDBOX_ALLOW_XDG_RUNTIME_RW=1` — bind the host `$XDG_RUNTIME_DIR`
  read-write (the behaviour before this setting existed). It must exist,
  be yours, and not be a system directory, `$HOME`, a dotfile directory,
  a parent of `$HOME`, or writable by others; otherwise the launch stops
  with the reason. Every socket in it becomes reachable with your user ID,
  whatever the SSH-agent and Docker settings say. What the agent can then
  do depends on each service (through the session bus or
  `systemd --user` this may include starting programs outside the
  sandbox). Red banner and a launch `WARNING`.

- Nested user namespaces: the sandbox runs with `--unshare-user
  --disable-userns --assert-userns-disabled`, so the agent cannot create
  user namespaces of its own. Ordinary tools, git and Docker/Podman
  clients using a shared host socket are unaffected; nested bubblewrap
  or Flatpak, Chromium/Playwright without `--no-sandbox` and container
  engines run inside the sandbox fail. If bubblewrap cannot enforce this
  (no `--disable-userns` support), the launch stops with the reason.
  Needs the opt-in: `npx playwright test` or headless Chrome with its own
  sandbox, rootless `podman run` / `buildah bud` inside the sandbox,
  `bwrap ...`, `flatpak run`, `unshare -Ur`. Works without it: `docker` /
  `podman` through the host's socket, Chromium with `--no-sandbox`.
- `AI_SANDBOX_ALLOW_NESTED_USERNS=1` — launch without that restriction.
  Each nested namespace gives the agent namespace-root capabilities and
  more kernel attack surface. Red banner and a launch `WARNING`.
- Terminal injection: a seccomp filter makes `ioctl(TIOCSTI)` and
  `ioctl(TIOCLINUX)` fail with `EPERM`, so the agent cannot type
  commands into your terminal that run after the session. Nothing else
  changes: `/dev/tty`, raw input, window resize and Ctrl+C work as
  usual. The filter is built on the host with `python3 -I` and the
  libseccomp runtime library (`libseccomp2`); if either is missing or
  the filter fails its self-test, the launch stops with the reason.
- `AI_SANDBOX_ALLOW_TIOCSTI=1` — launch without the terminal filter. On
  kernels that still allow `TIOCSTI` the agent can then inject input.
  Yellow banner and a launch `WARNING`.
- Preflight: reads `/proc/sys/kernel/unprivileged_userns_clone` and
  `/proc/sys/user/max_user_namespaces` directly (no `sysctl` binary). A
  knob your kernel does not have is fine; one set to `0` stops the
  launch. Before the client starts, a minimal bubblewrap sandbox with the
  same isolation options runs `true`; if it fails, the launch stops and
  says whether user namespaces are denied (kernel, AppArmor, container),
  bubblewrap lacks an option, the filter could not load, or it is a
  setup problem.
- Network: the sandbox has its own network namespace (`--unshare-net`):
  services on this machine (`127.0.0.1`, `::1`), abstract UNIX sockets
  such as X11 or D-Bus, and your LAN are not reachable, and nothing can
  connect out directly. HTTP and HTTPS go through an egress proxy the
  wrapper starts on the host for the session: `http_proxy`,
  `https_proxy`, `HTTP_PROXY`, `HTTPS_PROXY`, `all_proxy` and `ALL_PROXY`
  are `http://127.0.0.1:3128` (the sandbox's own loopback, relayed to the
  proxy's private UNIX socket), and `no_proxy` / `NO_PROXY` keep
  `localhost` direct, so dev servers inside the sandbox still work. The
  proxy refuses (403) any destination that resolves to loopback, private
  LAN (RFC 1918, `100.64.0.0/10` incl. Tailscale, IPv6 ULA), link-local /
  cloud metadata (`169.254.169.254`), multicast or reserved addresses
  (private LAN only for names allowed by `AI_SANDBOX_PRIVATE_HOSTS`, see
  below); at exit the wrapper reports how many requests it refused
  (`AI_SANDBOX_DEBUG=1` lists them). Clients that ignore the proxy
  variables, SSH (`git@github.com:` remotes; use `https://`), raw TCP/UDP
  and LAN or cluster endpoints (`kubectl` to a LAN cluster) do not work.
  Unix-socket grants (Docker, SSH agent, Tailscale) are unaffected.
  `AI_SANDBOX_PASS_TAILSCALE=1` also lets the proxy reach `*.ts.net`
  (MagicDNS) names on Tailscale addresses. The
  wrapper needs a `python3` in `/usr/bin`, `/bin` or `/usr/local/bin`
  for the in-sandbox relay; if the proxy cannot start the launch stops
  with the reason.
- `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1` — share the host network
  (`--share-net`, the behaviour before this setting existed) and start no
  proxy. The agent can then reach everything on this machine and your
  network, including cloud metadata endpoints. Red banner and a launch
  `WARNING`. Also available on macOS (Seatbelt).

These controls are Linux-only (except
`AI_SANDBOX_ALLOW_UNRESTRICTED_NET`) and ordinary settings: saved to and
restored from the per-workdir preset like the other toggles. A path
missing on the host is skipped, never created. An explicit wider grant
still applies: launching from (or `AI_SANDBOX_EXTRA_RW_DIRS` on) a
directory at or above `~/bin` or `~/ai-wrapper/.agents` makes that tree
writable whatever these toggles say; likewise a WORKDIR or
`AI_SANDBOX_EXTRA_RW_DIRS` entry that contains the host runtime dir
exposes it and its sockets whatever the runtime settings say. Kind
support was removed: `~/.kind` and `~/kind_dot_kube` are never mounted
and `KIND_EXPERIMENTAL_PROVIDER` is not passed; Kubernetes access is `AI_SANDBOX_PASS_KUBE` (`~/.kube`,
`KUBECONFIG`).
<!-- os:end -->
<!-- os:darwin -->
- `AI_SANDBOX_PROFILE=<path>` — point at an alternative SBPL profile (absolute
  path, or relative to the universal wrapper's directory). Replaces the base
  profile entirely; per-call `--bind` rules are still appended. The wrapper
  refuses to load a profile that lacks `(version 1)` or `(deny default)`, or
  has an `allow` rule naming `default` (e.g. `(allow default)`), anywhere
  outside comments and strings; forms split across lines still match.
  Block comments (`#|`), datum comments (`#;`) and character literals
  (`#\`) are refused too, since they can hide a rule from the check. Set
  `AI_SANDBOX_PROFILE_TRUST_ME=1` to bypass the check — required only for
  legitimately permissive profiles, red banner. macOS only — bwrap has no
  equivalent profile-file mechanism.
- `AI_SANDBOX_DRYRUN=1` — print the resolved sandbox-exec argv, the post-scrub
  child environment, and the rendered SBPL profile, then exit. Nothing
  launches. macOS only — not yet implemented on the bwrap backend.
- Network: Seatbelt denies IP networking. The only IP connection the
  sandbox can make is outbound TCP to the egress proxy the wrapper starts
  on the host for the session (`127.0.0.1`, a free port picked at
  launch): `http_proxy`, `https_proxy`, `HTTP_PROXY`, `HTTPS_PROXY`,
  `all_proxy` and `ALL_PROXY` are `http://127.0.0.1:<port>`, set after
  `AI_SANDBOX_PASS_ENV` so a passthrough cannot replace them. Direct
  connections (public hosts, your LAN, `169.254.169.254`, other
  `localhost` ports such as dev databases) and listening on IP ports fail
  with `Operation not permitted`. The proxy refuses (403) any destination
  that resolves to loopback, private LAN (RFC 1918, `100.64.0.0/10` incl.
  Tailscale, IPv6 ULA), link-local / cloud metadata, multicast or
  reserved addresses (private LAN only for names allowed by
  `AI_SANDBOX_PRIVATE_HOSTS`, see below); at exit the wrapper reports how many requests it
  refused (`AI_SANDBOX_DEBUG=1` lists them). Clients that ignore the proxy
  variables, SSH (`git@github.com:` remotes; use `https://`), raw TCP/UDP,
  LAN or cluster endpoints and dev servers inside the sandbox do not
  work. UNIX-domain sockets are unaffected (name resolution through
  mDNSResponder, the SSH agent and Docker sockets still follow their own
  settings). The proxy needs a `python3` on `PATH`; if it cannot start
  the launch stops with the reason.
- `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1` — open networking
  (`(allow network*)`, the behaviour before this setting existed) and no
  proxy. The agent can then reach everything on this machine and your
  network, including cloud metadata endpoints. Red banner and a launch
  `WARNING`. Saved in presets like other settings.
- `AI_SANDBOX_BLOCK_LOCALHOST=1` — with
  `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1`, emit SBPL `(deny network-outbound (remote
  ip "localhost:*"))` and the symmetric inbound rule. Blocks IPv4 + IPv6
  loopback (sandbox-exec resolves "localhost" to both). The restricted
  default already blocks loopback; set this with the unrestricted network
  when you want the agent unable to reach dev DBs / kubectl proxy on
  loopback. **Scope caveat:** the flag is IP-only. Unix-domain sockets
  (`/var/run/docker.sock`, `~/.colima/*.sock`) and link-local addresses
  (AWS IMDS at `169.254.169.254`) are **not** covered — fence those at
  the network or firewall layer if they matter. macOS only — no Linux
  backend.
<!-- os:end -->
- `AI_SANDBOX_PRIVATE_HOSTS="corp.example gitlab.corp.example"` — space-
  or comma-separated host suffixes the egress proxy may connect to when
  they resolve to private LAN addresses (`10/8`, `172.16/12`,
  `192.168/16`, `100.64/10`, `fc00::/7`); a suffix also covers its
  subdomains (`corp.example` allows `git.corp.example`, not
  `evilcorp.example`). Loopback, link-local / cloud metadata, multicast
  and reserved addresses stay blocked for these names, and IP addresses
  typed into a request are never matched. Entries need two or more labels;
  IP addresses, wildcards (`*.x`) and single labels are ignored with a
  `WARNING`. Service settings add their own hosts: `AI_SANDBOX_PASS_GITLAB`
  adds `GITLAB_HOST` / `GL_HOST` and the `hosts:` keys and `api_host:`
  values of glab's `config.yml` (gitlab.com excluded);
  `AI_SANDBOX_PASS_KUBE` adds the host names of the kubeconfig `server:`
  URLs (a server given as an IP address cannot be allowed by name; use
  its DNS name). `AI_SANDBOX_DEBUG=1` logs every host added. Risk: whoever
  controls DNS for an allowed name can point it at any other internal
  address; list only names you trust. Saved in presets like other text
  settings.
- `AI_SANDBOX_EXTRA_RW_DIRS` entries that are a git dir or a repository
  work tree get a WARN: the raw grant has none of the read-only `config` /
  `hooks/` layers, so the agent can make host git run commands. For a
  linked worktree, launch from the worktree instead (with
  `AI_SANDBOX_ALLOW_EXTERNAL_WORKTREES=1` when the repository is outside
  `$HOME`). The grant itself still applies.
- `AI_SANDBOX_ALLOW_DOCKER=1` — emit RW rules for
  `/var/run/docker.sock`, `~/.colima`, `~/.docker`. **Off by default.**
  **WARNING:** when on and the Docker / Colima daemon is running, the
  agent can `docker run -v /:/host --privileged` to obtain root on the
  host filesystem — a full sandbox escape. Set to `1` only when the
  session legitimately needs `docker` from inside the sandbox.
<!-- os:darwin -->
- `--ro-bind SRC` adds a read-allowlist rule for SRC (single positional
  argument post-WS1; no DST — sandbox-exec cannot remap paths) and denies
  writes to it, even under a broader `--bind`, WORKDIR or
  `AI_SANDBOX_EXTRA_RW_DIRS` grant. Only a `--bind` nested strictly inside
  SRC stays writable. The source path must exist at launch — a missing
  source is a hard error (exit 1), not a silent skip. This matches
  `--bind` strictness and prevents typo-induced silent failures.
<!-- os:end -->
<!-- os:linux -->
- `--bind SRC DST` / `--ro-bind SRC DST` (two positional arguments) adds a
  bind mount from SRC to DST inside the sandbox — bubblewrap can remap
  paths, unlike sandbox-exec. The source path must exist at launch — a
  missing source is a hard error (exit 1), not a silent skip.
<!-- os:end -->
- An `AI_SANDBOX_EXTRA_RO_DIRS` entry that contains WORKDIR or an
  `AI_SANDBOX_EXTRA_RW_DIRS` entry does not mask them; they stay writable.

### Env scrubbing (Phase 1, 2026-05-24)

The wrapper `env -i`'s the parent environment before exec. The child sees
only a curated allowlist (locale, terminal, PATH, language-toolchain
pointers, `GIT_*`, `npm_config_*`, `CLAUDE_*`). Everything else —
including `SSH_AUTH_SOCK`, `AWS_*`, `GITHUB_TOKEN`, `GITLAB_TOKEN`,
`ANTHROPIC_API_KEY`, `OPENAI_*` — is dropped unless the matching
`AI_SANDBOX_PASS_*` flag is set.

Yellow-banner opt-ins (scope widening; the agent still needs further auth
to weaponize — daemons gate on identity):

(none — see red list below; the SSH/Docker/Kube flags are red since
they now grant RO on the matching on-disk cred dir.)

Red-banner opt-ins (raw credential material):

- `AI_SANDBOX_PASS_SSH_AGENT=1` — pass `SSH_AUTH_SOCK` AND RO-grant
  `~/.ssh` so the agent reads private keys / `known_hosts` directly.
- `AI_SANDBOX_PASS_DOCKER=1` — pass `DOCKER_HOST`, `DOCKER_CONFIG`,
  `DOCKER_CERT_PATH`, `DOCKER_BUILDKIT` AND RO-grant `~/.docker`
  (registry auth tokens).
- `AI_SANDBOX_PASS_KUBE=1` — pass `KUBECONFIG`, `KUBE_EDITOR` AND
  RO-grant `~/.kube` (cluster certs / tokens).
- `AI_SANDBOX_PASS_AWS=1` — pass all `AWS_*` env vars AND RO-grant
  `~/.aws` (shared credentials file).
- `AI_SANDBOX_PASS_GH=1` — pass `GITHUB_TOKEN`, `GH_TOKEN`.
<!-- os:linux -->
  Also RO-binds gh's config dir
  (`${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-~/.config}/gh}`: `hosts.yml`,
  `config.yml`) when it exists, at the path gh looks it up (with
  `GH_CONFIG_DIR` set inside when that is not `~/.config/gh`), so `gh`
  works with the host login. The login token in `hosts.yml` becomes
  readable (not writable) by the agent; a token gh keeps in the system
  keyring stays out of reach (log in with `gh auth login --insecure-storage`
  or pass `GH_TOKEN` instead). A dir resolving to a system dir, `$HOME`,
  a broad root (`~/.config`) or another credential location is skipped
  with a WARN. git inside gets `gh auth git-credential` as credential
  helper for `https://github.com` (via `GIT_CONFIG_COUNT`, skipped when
  `AI_SANDBOX_PASS_ENV` passes `GIT_CONFIG_COUNT`), so HTTPS push works.
<!-- os:end -->
- `AI_SANDBOX_PASS_GITLAB=1` — pass `GITLAB_TOKEN`, `CI_JOB_TOKEN`, AND
  RO-bind glab's on-disk config dir so `glab` works even when the env
  vars are unset.
<!-- os:darwin -->
  Binds `~/Library/Application Support/glab-cli`.
<!-- os:end -->
<!-- os:linux -->
  Binds the XDG paths: `~/.config/glab-cli` and `~/.local/share/glab-cli`.
<!-- os:end -->
- `AI_SANDBOX_PASS_OPENAI=1` — pass all `OPENAI_*` env vars.
- `AI_SANDBOX_PASS_ENV="VAR1,VAR2"` — generic escape hatch for any other
  vars (e.g. `PASS_ENV=ANTHROPIC_API_KEY` to forward an Anthropic key
  when Claude is not authenticated via `~/.claude.json`). Names must
  match `[A-Za-z_][A-Za-z0-9_]*`; whitespace ignored.
- Claude Code UI settings — `CLAUDE_CODE_NO_FLICKER`,
  `CLAUDE_CODE_DISABLE_MOUSE`, `CLAUDE_CODE_DISABLE_MOUSE_CLICKS`,
  `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN`, `CLAUDE_CODE_SCROLL_SPEED` —
  reach the Claude client whenever they are set (non-empty) in the launch
  environment, e.g. `CLAUDE_CODE_NO_FLICKER=1 claude_wrapper.bash` for the
  fullscreen renderer with mouse-wheel scrolling. Claude wrapper only;
  other agents never receive them. Unset names are not passed.
<!-- os:linux -->
  The Claude wrapper adds the set ones to `AI_SANDBOX_PASS_ENV` for this
  launch only (not saved in the workdir preset).
<!-- os:end -->

Additional passthrough / bind rules can be registered by a downstream
plugin's `_extra_sandbox_setup` — see "Extensions via
AI_WRAPPER_EXTRA_PROFILE" below.

<!-- os:darwin -->
Use `AI_SANDBOX_DRYRUN=1` to inspect the exact child env without launching.
<!-- os:end -->

<!-- os:darwin -->
  **Behavior change (since v0):** pre-T11, `--ro-bind` was a no-op on macOS
  because the base profile granted `file-read*` everywhere. Post-T11, reads
  are default-deny + allowlist, and `--ro-bind` emits a real
  `(allow file-read* ...)` rule per path. The old silent-no-op semantics are
  gone — we chose hard-fail symmetric with `--bind` to catch typos. Callers
  that want best-effort optional reads must gate the flag at the call site
  (e.g. `[[ -e X ]] && WRAPPER_FLAGS+=(--ro-bind X X)`).
<!-- os:end -->

## Menu Options

### 1) Start orchestration
Launches Claude with the `orchestrator-mode` skill pre-loaded as a system prompt.
Use for multi-phase development workflows: plan → implement → test → review → merge.

**Phases:**
- Phase 0: Project verification
- Phase 1: Planning (produces `docs/plans/YYYY-MM-DD-<feature>.md`)
- Phase 2: Implementation (TDD, per-task subagents)
- Phase 3: Testing (test plan + automated tests)
- Phase 4: Code review
- Phase 5: Documentation
- Phase 6: Finalization (merge options)

### 2) Start new conversation
Launches a plain Claude session with no additional system prompt.

### 3) Resume from list
Resumes a previous Claude session (Claude will show a session picker).

### s) Settings
Opens the toggle-and-edit sub-menu. Lists every `AI_SANDBOX_*` knob the
wrapper honours, grouped into categories (Debug, Additional settings,
Sensitive directories, Credentials, Networking) in that order from top
to bottom — the most frequently used groups sit closest to the input
prompt so they don't require scrolling.

Pick a number to flip a bool or edit a string/path value. Multiple
numbers can be supplied at once as a comma-separated list (e.g.
`1,4,7` — whitespace is ignored) to toggle several bools in one pass;
any string/path entries in the batch prompt for a new value in turn.
A single invalid or out-of-range token aborts the whole batch without
toggling anything.

Mutations are `export`ed into the wrapper's current shell, so they
apply to subsequent launches from the same menu session. To persist
across menu invocations, set the variable in `~/.zshrc` (or wherever
you invoke `claude_wrapper` from) instead. `b` / Enter returns to the
main menu.

Each entry shows what it does, what Off means and a `Use when:` line.
The list is taller than most terminals, so type `?N` (or `?N,M`) to see
the full help of entry N on its own screen: the variable name, type,
default and current value, and the complete text. Enter returns to the
list. The start menu lists only settings that differ from their default.

When to turn each setting on (the `Use when:` text of the menu; the
account row exists in the Claude, Codex and AGY wrappers):

- **Show verbose internal logging** (`AI_SANDBOX_DEBUG`): a bind, preset or launch refusal behaves unexpectedly, or to list the requests the egress proxy refused.
- **Pass extra env vars by name** (`AI_SANDBOX_PASS_ENV`): a build or tool inside the sandbox needs one variable from your shell, e.g. JAVA_HOME, GOFLAGS or a project config path; not for secrets you would not hand the agent.
- **Extra read-write bind directories** (`AI_SANDBOX_EXTRA_RW_DIRS`): the task must write outside WORKDIR, e.g. a sibling repo changed together with this one or a shared build output dir.
- **Extra read-only bind directories** (`AI_SANDBOX_EXTRA_RO_DIRS`): the agent must read material outside WORKDIR without changing it, e.g. another checkout, an SDK, docs or datasets.
- **Allow launch from sensitive dirs** (`AI_SANDBOX_ALLOW_SENSITIVE_WORKDIR`): you deliberately let the agent edit your dotfiles or $HOME itself (e.g. maintaining ~/.config) and accept that write fence.
- **Allow editing client settings and skills** (`AI_SANDBOX_ALLOW_SETTINGS`): you edit the client's own settings, skills, plugins or hooks from a session (e.g. developing a skill in place) and review the result.
- **Let agent read residual credential files** (`AI_SANDBOX_ALLOW_RO_CREDENTIALS`): a tool in the session needs one of them, e.g. the gcloud CLI, gpg signing or verification, npm or pip with private registries or publishing, .netrc-authenticated downloads.
- **Share SSH agent + ~/.ssh** (`AI_SANDBOX_PASS_SSH_AGENT`): the agent must use your SSH keys, e.g. git over SSH (also needs unrestricted network), ssh or scp to your hosts, SSH commit signing.
- **Share Kubernetes context + ~/.kube** (`AI_SANDBOX_PASS_KUBE`): the agent runs kubectl, helm or k9s against your clusters.
- **Share AWS credentials + ~/.aws** (`AI_SANDBOX_PASS_AWS`): the agent runs the aws CLI, terraform or SDK code against your AWS account.
- **Share GitHub token** (`AI_SANDBOX_PASS_GH`): the agent uses gh (PRs, issues, releases) or pushes to GitHub over HTTPS.
- **Share GitLab token + glab config** (`AI_SANDBOX_PASS_GITLAB`): the agent uses glab or pushes to GitLab over HTTPS.
- **Mount all other agents (profiles + CLIs)** (`AI_SANDBOX_MOUNT_ALL_AGENTS`): the agent should call another agent CLI from inside the session, e.g. claude asking codex or agy for a second opinion.
- **Share OpenAI credentials** (`AI_SANDBOX_PASS_OPENAI`): code the agent runs (tests, scripts, evals) calls the OpenAI API with your key.
- **Allow unrestricted network access** (`AI_SANDBOX_ALLOW_UNRESTRICTED_NET`): SSH git remotes (git@github.com:...), ssh, scp or rsync; tools that ignore http_proxy; reaching localhost dev servers or databases on the host; LAN or Tailscale hosts; raw TCP/UDP.
- **Reach internal hosts by name through the proxy** (`AI_SANDBOX_PRIVATE_HOSTS`): the agent must reach internal HTTP(S) APIs, package mirrors, artifact registries or docs on private LAN addresses without opening unrestricted network access.
- **Mount Docker / Colima socket** (`AI_SANDBOX_ALLOW_DOCKER`): the session must build or run containers (docker build, docker compose up, testcontainers) and you accept the host-root risk.
- **Share Docker client env vars + ~/.docker** (`AI_SANDBOX_PASS_DOCKER`): the docker client needs your DOCKER_HOST, contexts or registry logins, e.g. pulling private images or docker push.
- **Account profile** (`CLAUDE_ACCOUNT`, `CODEX_ACCOUNT`, `AGY_ACCOUNT`): this session should run under another login, e.g. a work account kept in `~/.claude-work` (`~/.codex-work`, `~/.gemini-work`).
- **Allow editing the shared agent-skill source** (`AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW`): developing or editing the shared skills themselves from a session.
- **Shared AI folder (~/.ai-shared, read-write)** (`AI_SANDBOX_SHARED_DIR`): on unless a session must neither read nor leave notes for other sessions, e.g. an untrusted repo; turn it off then.
<!-- os:linux -->
- **Share ~/Android (read-write)** (`AI_SANDBOX_ALLOW_ANDROID`): building or testing Android apps (gradle, adb, the emulator) from the sandbox.
- **Allow writing ~/bin** (`AI_SANDBOX_ALLOW_BIN_RW`): the task is to add or update your own scripts in ~/bin and you review them before running them.
- **Share the whole user runtime dir (read-write)** (`AI_SANDBOX_ALLOW_XDG_RUNTIME_RW`): the agent must reach a session service the named sockets do not cover, e.g. systemctl --user or other D-Bus clients, a GPG agent, the keyring, Wayland or X11 apps, PipeWire audio; prefer the SSH-agent and Docker settings when they suffice.
- **Allow nested user namespaces** (`AI_SANDBOX_ALLOW_NESTED_USERNS`): the agent runs tools that build their own sandbox or containers inside this one. Needs it: npx playwright test, headless Chrome with its own sandbox, podman run / buildah bud inside the sandbox, bwrap, flatpak run, unshare -Ur. Not needed: docker/podman via the host socket, Chromium --no-sandbox. Each namespace gives the agent namespace-root capabilities and more kernel attack surface. Off: creating a user namespace fails; the launch is refused if bubblewrap cannot enforce that.
- **Allow terminal input injection (TIOCSTI)** (`AI_SANDBOX_ALLOW_TIOCSTI`): that refusal blocks you: the host lacks python3 or the libseccomp runtime, an unsupported CPU architecture, a bubblewrap too old for --add-seccomp-fd, or the kernel rejects the filter. Usually harmless where sysctl dev.tty.legacy_tiocsti=0 (Linux 6.2+ then refuses TIOCSTI to unprivileged processes).
- **Share Tailscale daemon socket** (`AI_SANDBOX_PASS_TAILSCALE`): the agent runs the tailscale CLI (status, ping, serve) through your daemon.
<!-- os:end -->
<!-- os:darwin -->
- **Dry run — print plan, don't launch** (`AI_SANDBOX_DRYRUN`): checking which argv, environment and SBPL rules a settings change produces before a real launch, or attaching that plan to a bug report.
- **Custom sandbox profile override** (`AI_SANDBOX_PROFILE`): you maintain your own SBPL restrictions, e.g. a stricter profile for untrusted repos.
- **Skip safety check on custom profile** (`AI_SANDBOX_PROFILE_TRUST_ME`): your reviewed custom profile is deliberately permissive and fails that check.
- **Share home directory (read-only)** (`AI_SANDBOX_ALLOW_RO_HOMEDIR`): the task reads files spread across your home (other projects, notes, tool configs) and you accept that most of $HOME is readable.
- **Allow macOS Keychain access** (`AI_SANDBOX_ALLOW_KEYCHAIN`): a client must use its Keychain login and you cannot pass a token, or a tool needs Keychain items (e.g. git credential-osxkeychain).
- **Block localhost network access** (`AI_SANDBOX_BLOCK_LOCALHOST`): you need unrestricted networking (e.g. SSH remotes) but the agent must not reach dev databases, kubectl proxy or other services on loopback.
<!-- os:end -->

### Account switching

Claude and Codex wrappers (the Codex wrapper uses `CODEX_ACCOUNT` and
`~/.codex-<name>/` — see its own help). Multi-account credential profiles let you keep
separate `~/.claude-<name>/` directories (e.g. work vs. personal) and
switch between them without re-authenticating each time.

- Press `s) Settings`, find **Account profile** under the "Account"
  header, and type a profile name, or `private` to reset to the
  default (unsuffixed `~/.claude`).
- A profile name must match an existing `~/.claude-<name>/` directory —
  the wrapper does **not** create new named profiles for you. Launching
  with an unknown name fails with a clear error listing the profiles it
  found.
- If `~/.claude-<name>.json` also exists it's used for that profile's
  session/account metadata; otherwise the shared `~/.claude.json` is
  used.
- The choice persists per-workdir (in the Claude wrapper's own preset
  file) via the same auto-save/auto-load mechanism as every other setting (see `c) Clear` below) — pick an
  account once per project and it's remembered on the next launch from
  that directory.
- `CLAUDE_ACCOUNT=<name>` set in the launch environment wins over the
  workdir's saved preset; when unset, the saved account is used.

Account switching relies on bind-mount remapping — the wrapper makes
`~/.claude-<name>` appear as `~/.claude` inside the sandbox so the Claude
CLI sees its expected config path. On Linux (bubblewrap) this works via
`--bind SRC DST`.
<!-- os:darwin -->

**macOS limitation:** sandbox-exec / Seatbelt has no bind-mount remapping;
the path grant is a single-argument ACL, so a named account directory is
accessible at its real path (`~/.claude-<name>`) but cannot be remapped to
appear as `~/.claude`. Rather than silently running on the default account,
the wrapper refuses a named profile on macOS: `CLAUDE_ACCOUNT=work`
(from the environment, a saved preset or the Settings menu) exits with
an error before any directory is created or Claude starts. Use
`CLAUDE_ACCOUNT=private` (or leave it unset) on macOS; named account
profiles work on Linux only.
<!-- os:end -->

### c) Clear saved settings for this workdir

The wrapper automatically saves your current settings when you pick a
launch option (1/2/3) and restores them the next time you open the
menu from the same directory. This is a silent, per-workdir,
per-agent operation — no naming, no confirmation, no sub-menu required.

**How it works:**

- **Auto-save** — fires after you choose a launch mode, before the
  session starts. Writes every catalog setting (including explicit
  `bool=0` values) to
  `${XDG_CONFIG_HOME:-$HOME/.config}/ai-wrapper/last-preset/<hash>-<agent>.env`
  where `<hash>` is the first 12 hex chars of the SHA-256 of the
  resolved (physical) working directory path, computed with
  `sha256sum` (GNU coreutils, Linux) or `shasum -a 256` (macOS) — one
  of them must be on `PATH` — and `<agent>` is `claude`, `codex`,
  `agy` or `copilot`. One file per workdir and agent, so running the Claude and
  Codex wrappers in the same directory never clobbers the other's
  settings.
- **Auto-load** — fires when the menu opens, and before a
  non-interactive launch. Restores the saved settings; if the file does
  not exist (first run or after a clear) the menu starts with catalog
  defaults. A dim `(restored from <path>)` line appears in the header
  when settings are in effect.
- **Launch environment wins** — a setting already set in the environment
  you launch with (even `=0` or empty) is never overwritten by the
  preset, e.g. `AI_SANDBOX_PASS_AWS=0 claude_wrapper` keeps AWS off
  even if the preset saved `1`. In an interactive launch the next
  auto-save then stores that value for the workdir.
- **Restore warnings** — restoring a red or yellow setting (credentials,
  Docker socket, extra dirs, ...) at a non-default value
  prints `WARN: ... Restored KEY=VALUE from the saved preset` on
  stderr, so scripted launches see what was relaxed.
- **Retired settings** — a key the wrapper no longer has (today
  `AI_SANDBOX_ALLOW_GIT_CONFIG`, `AI_SANDBOX_ALLOW_EXTERNAL_WORKTREES`,
  `AI_SANDBOX_BLOCK_LINKED_GIT_DIRS`) is skipped without the
  unknown-setting WARN; a saved value other than `0` prints one
  `NOTE: ... Ignoring retired setting` line on stderr. The next
  auto-save drops it.
- **Upgrade from the shared file** — older releases wrote one shared
  `<hash>.env` per workdir for all agents. Until this agent has saved
  its own `<hash>-<agent>.env`, auto-load reads that legacy file
  instead (keys belonging to other agents are skipped silently). The
  legacy file is never modified by auto-save, so each agent migrates
  from it on its own first launch.
- **`c) Clear`** — removes this agent's preset file for the current
  workdir (plus the legacy shared `<hash>.env`, if still present, so
  it can't be re-loaded as a fallback) and unsets the restored-from
  marker so the header line disappears on the next render. Other
  agents' `<hash>-<agent>.env` files are left alone. No confirmation.
  Use this as the escape hatch to start fresh from catalog defaults.
- **Fails closed** — if the workdir hash cannot be computed (neither
  `sha256sum` nor `shasum` on `PATH`, the command fails or prints
  something other than a SHA-256 digest, or `pwd -P` fails), the wrapper
  prints an `ERROR:` line, the header shows `Saved settings disabled`,
  and nothing is restored, saved or cleared for that session. The
  session itself still launches with the current settings; other
  workdirs' presets are never read or touched as a fallback. Install
  coreutils or perl's `shasum` to restore presets.

The preset file is plain `KEY=VALUE` per line with a comment header
(`# workdir: <path>` and `# agent: <id>`); you can
`grep -r workdir: ~/.config/ai-wrapper/last-preset/` to find a file by
its workdir path.

**Known limitation — cross-OS preset portability:** The preset file
stores every catalog key, including OS-specific ones (e.g.
`AI_SANDBOX_ALLOW_RO_HOMEDIR`, which is macOS-only, and
`AI_SANDBOX_BLOCK_LOCALHOST`, also macOS-only). If you save a preset on
macOS with `ALLOW_RO_HOMEDIR=1` and then load it on Linux, the key is
restored into the environment but silently has no effect — Linux has no
backend for it. The setting will still appear as `1` in the preset file
and in the env, which can be misleading. Clear the preset (`c)`) after
switching OS if you rely on macOS-only settings.

### h) Help
Shows this help document.

## Extensions via AI_WRAPPER_EXTRA_PROFILE

Set `AI_WRAPPER_EXTRA_PROFILE=/path/to/plugin.bash` to have the wrapper
source a downstream bash file once at startup. Use for site-local or
proprietary tweaks (extra binds, extra env passthrough, extra menu
options, per-machine defaults) that don't belong upstream. A single env
var — not a directory scan — keeps the extension point auditable at
`env | grep AI_WRAPPER`.

The plugin can define any of these optional callbacks; the wrapper invokes
each one only when it exists, so an unset env var or a plugin missing a
particular callback is a zero-behavior-change no-op:

- `_extra_sandbox_setup` — fires in both backends right before binds bake
  into the SBPL profile (Darwin) / bwrap exec (Linux). Append to
  `binds_rw` / `binds_ro` / `binds_meta` / `env_allowlist` on macOS or to
  `bwrap_args` on Linux. It runs before the egress proxy starts, so it can
  also append host suffixes to `AI_SANDBOX_PRIVATE_HOSTS` (e.g.
  `AI_SANDBOX_PRIVATE_HOSTS+=" mcp.corp.example"`) to open internal
  services the plugin needs; the addition applies to that launch only and
  is never saved to the preset.
- `_extra_post_menu_setup` — fires after the interactive menu (and on the
  non-interactive path) before dispatch. Mutate `AGENT_FLAGS` /
  `AI_SANDBOX_PROFILE` / any env-var toggle.
- `_extra_settings_register` — append rows to the `_AI_SETTINGS_LIST`
  catalog so plugin knobs show up in the `s) Settings` sub-menu and header
  banner.
- `_extra_category_label KEY` — render a user-facing label for a plugin-
  registered category; return 0 to consume, non-zero to fall through.
- `_extra_header_extras` — render extra status lines under the settings
  table in the menu header (e.g. a background-service indicator).
- `_extra_menu_options` — print extra numbered / lettered menu entries
  right before the "Choose an option" prompt.
- `_extra_menu_dispatch CHOICE` — first shot at unknown menu choices;
  return 0 = handled (re-render), non-zero = invalid-choice fallthrough.
- `_extra_system_prompt` — called with no args at launch; its stdout is
  extra system prompt text. Orchestrated sessions get the orchestrator
  prompt, a blank line, then this text. Plain sessions get it only on
  agents with a real system prompt flag (Claude `--append-system-prompt`,
  Codex `developer_instructions`); Antigravity and Copilot skip it, since
  their flag sends a user message. Empty output or a non-zero exit adds
  nothing (non-zero logs a WARN; the launch continues).

Opt-in only: the plugin should early-return unless its own opt-in env var
is set, so merely pointing `AI_WRAPPER_EXTRA_PROFILE` at a plugin doesn't
silently activate every knob it ships.

## Skills

Skills live in `~/ai-wrapper/.agents/skills/`. The setup script
`setup_skills.bash` copies each one into every wrapped client's native skill
directory, including existing named account profiles. Copies are used instead
of symlinks because sandbox-exec on macOS resolves file rules against the
canonical real path. Each managed copy carries a
`.setup_skills_managed` marker file recording its source path, so reruns
refresh the copy in place; non-managed entries in destination skill
directories are left untouched. Each copy is staged and marked before it
replaces the previous entry, so a failed copy keeps the old one; setup then
exits nonzero and a rerun completes the sync. `--dry` writes nothing.

Post-sync hooks let downstream layers append their own instructions to the
installed skills after every sync. Both `setup_skills.bash` (run on every
`chezmoi apply`) and the wrapper's launch-time auto-sync refresh managed
copies, which wipes earlier appends, so each sync then runs every executable
regular file in `~/.agents/setup_skills.d/` in lexical order, passing the
absolute paths of the skill directories it synced (setup: every client and
profile directory; launch: the active client's directory). A hook that exits
nonzero logs a WARN and the next hook runs; the sync result is unaffected.
Non-executable files are skipped, a missing directory is a no-op, and
`--dry` runs no hooks. `~/.agents` is read-only inside the sandbox unless
`AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1`.

Run setup with:
```sh
~/ai-wrapper/bin/setup_skills.bash
```

Key skills:
- `orchestrator-mode` — Delegated investigation, planning, and implementation
- `retro-aggregate` — Monthly pass over the retro fix ledger: review rows, decide, and apply approved changes
- `session-retro` — Session analysis and saved retros
- `skill-sync` — Keep installed skills in sync with their source repos
- `caveman` — Concise responses without losing technical substance
- `ponytail` — Smallest complete solution and evidence-based scope pushback
- `tortuga` — On-demand use of the existing GitHub runner

## Keyboard Shortcuts

In Claude CLI:
- `Ctrl+C`: Cancel current operation
- `Ctrl+D`: Exit session
- `/help`: Show Claude CLI help
