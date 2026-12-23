# Security concerns & known followups

Captured 2026-05-23 from the post-T11 review against the
`Le0nRoy/my_linux_configs` upstream contract. Items here are either gaps
between the README threat model and observed runtime behavior, or
softenings that the current hardening pass deliberately left open. See
`docs/plans/2026-05-23-sandbox-migration.md` for the proposed disposition.

The U-* and S-* IDs continue the numbering from `reports/review-001.md`
through `reports/review-004.md`. Items already tracked there are not
restated here; this file collects only what survived those reviews or
came out of the upstream comparison pass.

## Resolved 2026-05-25 (WS7)

A follow-up review (audit pass against the Le0nRoy upstream and a second
read of the SBPL profile + wrapper) surfaced eight items that survived
WS1–WS6. WS7 lands all eight in one pass. See README §"Other grants
worth knowing about" and the env-vars table for the runtime surface;
this section records the disposition.

- **3.A → SBPL native `~/AGENTS.md` / `~/CLAUDE.md` reads.** Linux
  upstream auto-binds both RO; this repo had no equivalent path, so the
  default-deny read fence (post-T11) silently hid them. Resolved by
  appending two `(literal …)` reads to the base profile's HOME-anchored
  block (no `--ro-bind` from the caller required, no hard-fail on a
  missing file).
- **3.C → `WORKDIR=~/bin` policy.** Now documented as **S-ι**: running
  the wrapper from inside the wrapper repo intentionally grants RW on
  its own scripts. The user is presumed to know the consequence; cd one
  level deeper if you want wrapper-self-modification fenced.
- **3.E / 3.F → tightened `GIT_*` and `npm_config_*` deny-lists.**
  The prefix passthroughs still match those namespaces, but the
  wrapper now `continue`s past names that are code-exec vectors
  (`GIT_ASKPASS`, `GIT_SSH`, `GIT_SSH_COMMAND`, `GIT_PROXY_COMMAND`,
  `GIT_EDITOR`, `GIT_PAGER`, `GIT_SEQUENCE_EDITOR`,
  `GIT_EXTERNAL_DIFF`) or credential vehicles (`npm_config_email`,
  `npm_config_username`, `npm_config_password`, `npm_config_otp`,
  `npm_config__auth`, the `npm_config_//*` URL-prefixed namespace,
  and any `npm_config_*authToken*` / `*authtoken*` / `*_auth` name).
- **3.I → `AI_SANDBOX_ALLOW_DOCKER` env knob.** New **S-η** entry in
  the threat model. SBPL Docker / Colima / `~/.docker` rules are now
  wrapped in `(when (equal? (param "ALLOW_DOCKER") "1") …)`. The
  default is now `0` on both backends (settings catalog, the Linux
  bwrap wrapper and the SBPL param), which omits the rules and closes
  the host-root escape path; set `1` only when the session needs the
  `docker` CLI. (This entry originally said the default stayed `1`;
  corrected by #62.)
- **3.J → BLOCK_LOCALHOST scope clarified.** README now states
  explicitly that the flag is IP-only — it does not cover Unix-domain
  sockets or link-local addresses (AWS IMDS at `169.254.169.254`).
  No code change; documentation only.
- **3.K → strict profile sanity check.** The `(version 1)` /
  `(deny default)` check now also refuses a profile that contains
  `(allow default)` (first 80 lines only until #67, S-ν), which would otherwise
  silently neutralise the `(deny default)` baseline.
  `AI_SANDBOX_PROFILE_TRUST_ME=1` bypasses this check too — single
  bypass for the whole sanity-check block.
- **4.A → `_realpath` symlink cycle detection.** The file-branch walk
  now tracks visited `cur` paths in a `seen` array; revisiting a path
  fails the walk silently (matching the existing failure contract).
  `AI_SANDBOX_DEBUG=1` adds a DEBUG line naming the cycle.
- **4.D → defensive `AI_RESUME_ARGS=()` declare.** `claude_wrapper_lib`
  now declares the array empty so the shared lib's
  `${AI_RESUME_ARGS[@]:---resume}` fallback is bash-3.2 + set-u safe by
  contract rather than by empirical testing.
- **Settings menu (new).** `ai_wrapper_lib.bash` ships a unified
  catalog driving (a) a "Current settings:" table at the top of the
  menu, (b) a new `s) Settings` sub-menu that lets the user toggle
  bools or edit string/path values for the current shell session.
  Replaces the per-flag yellow/red banner stanzas with a single
  rendering.

End-to-end testing of the settings menu surfaced **B-η** and **B-θ**
(both fixed in `5fe7417`; details in "Local bugs / brittleness" below).
The initial WS7 commit (`b1bd9b0`) shipped the menu UI but the toggles
were a no-op end-to-end; the follow-up commit fixed that. Anyone reading
this should treat WS7 as the pair `b1bd9b0` + `5fe7417` rather than
either commit alone.

## Notes on the `--ro-bind` contract (clarification, not a change)

Three pieces sometimes blur together. Stating them explicitly:

1. **The two-arg `--ro-bind SRC DST` form was intentionally removed**
   (WS1 / U-F). macOS `sandbox-exec` cannot remap paths, so the second
   positional argument would have been misleading. The flag now takes a
   single `SRC` and emits `(allow file-read* (subpath|literal SRC))`.
2. **The `--ro-bind`-as-no-op semantics were intentionally removed**
   (T11 / S1 / U2). When reads were default-allow, `--ro-bind` was a
   no-op. Post-T11 reads are default-deny, so `--ro-bind` now emits a
   real rule. Missing sources are a hard failure (exit 1), symmetric
   with `--bind`.
3. **The `--ro-bind` flag itself was preserved** as the call-site
   vocabulary for "grant the agent read access to this path." It is
   the only way (other than `AI_SANDBOX_ALLOW_RO_HOMEDIR` /
   `AI_SANDBOX_ALLOW_RO_CREDENTIALS`) for a caller to widen the read
   allowlist on the fly.

Items 1 and 2 are the "drops" in the recent history; item 3 is the
preservation. README §"Linux merge" (R9) and §"Quirks" (U2) cover the
calling-convention side; this note exists so the *intent* of each
piece is not implied — it's stated.

## Undocumented behavior

### U-A — Environment passes through unfiltered (RESOLVED, 2026-05-24, Phase 1)

`ai_agent_universal_wrapper.bash:412` used to invoke `exec sandbox-exec
…` with the parent's full environment intact. Closed by env scrub:
`exec env -i KEY=VAL… sandbox-exec …` with a baseline allowlist +
opt-in `AI_SANDBOX_PASS_*` flags. The Linux upstream's
`--clearenv` + `--setenv` posture is now mirrored on macOS.

The original concern: the agent inherited every variable the parent
shell exported — `AWS_*`, `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`,
`GITHUB_TOKEN`, `GITLAB_TOKEN`, `SSH_AUTH_SOCK`, `DOCKER_*`,
`KUBECONFIG`, plus anything custom in the user's `~/.zshrc` —
making the documented "reads + network = exfiltration risk" framing
load-bearing for env vars too, without saying so.

**Resolution.** `_run_sandboxed_agent_macos` now builds `env_allowlist`
before the exec subshell and exec's with `env -i`. Confirmed via
`AI_SANDBOX_DRYRUN=1` that the child env contains only the baseline
allowlist by default; opt-in flags surface their additions verbatim.

### U-B — `SSH_AUTH_SOCK` reachable with default flags (RESOLVED, 2026-05-24, Phase 1)

The ssh-agent socket lives under `${TMPDIR}/com.apple.launchd.*/Listeners/`
which is inside `DARWIN_USER_TEMP_DIR` — and that whole subpath is
granted `file*` by the profile (T07/S8). Pre-Phase-1, the inherited
`SSH_AUTH_SOCK` env var (U-A) let the agent invoke any ssh-agent-loaded
identity without ever needing to read `~/.ssh/id_*`, bypassing
`AI_SANDBOX_ALLOW_RO_CREDENTIALS` for the practical GitLab/GitHub
push-as-user case.

**Resolution.** Closed by U-A: env scrub drops `SSH_AUTH_SOCK` by
default. The socket file still exists in the granted subpath, but the
agent has no way to discover its path. For users who genuinely need
ssh-agent forwarding (e.g. authenticated GitLab push from inside the
sandbox), opt in via `AI_SANDBOX_PASS_SSH_AGENT=1` — yellow banner at
menu launch.

### U-C — `AI_SANDBOX_PROFILE` is an unchecked profile override (RESOLVED, 2026-05-24, WS3)

`ai_agent_universal_wrapper.bash:171` used to accept any readable
regular file as a sandbox profile replacement. A trivially permissive
substitute (`(version 1)(allow default)`) silently nullified the
fence.

**Resolution.** WS3 sanity-checks the loaded profile body: scans it
for `(version 1)` and `(deny default)` (originally the first 80
non-comment lines; the whole body since #67, see S-ν). If
either is missing, refuses to launch unless
`AI_SANDBOX_PROFILE_TRUST_ME=1` is set (red banner). The check is
intentionally cheap string-grep — false positives can be overridden;
false negatives are caught by the kernel parser downstream.

### U-D — `ALLOW_RO_HOMEDIR=1` exposes more than "non-credential files" (RESOLVED, 2026-05-24, WS2)

The README and red banner used to describe the flag as widening reads
to "all of `$HOME` except known credential dirs" while in practice
allowing `~/Library/Messages/chat.db`, Mail bodies, browser cookie
DBs, Slack/Discord auth tokens, and 1Password sync cache.

**Resolution.** WS2 extends the SBPL `(require-not …)` chain with the
high-value attractant paths: `~/Library/{Messages, Mail, Cookies}`,
`~/Library/Application Support/{Google/Chrome, Chromium, BraveSoftware,
Arc, Microsoft Edge, Firefox, Vivaldi, Slack, discord, Discord,
Bitwarden, KeePassXC}`, the regex-matched `com.1password.*` and
`com.agilebits.*` families, and `~/Library/Containers/com.apple.Safari`.
Also rewrites the README S10.2 entry and `wrapper-help.md` flag
description to enumerate the exclusions explicitly, with a note that
novel browser/chat vendors not on the list will still be exposed.

### U-E — WORKDIR under `~/Documents`, `~/Downloads`, etc. is accepted (RESOLVED, 2026-05-24, WS3)

The wrapper refused `${HOME}/.*` and `${HOME}/Library*` but accepted
any other HOME subtree. Launching from `~/Documents` grants RW on
every file under it.

**Resolution.** WS3 adds `_check_workdir_breadth` to the universal
wrapper. When WORKDIR is a direct `$HOME` child outside the
project-dir allowlist (`Workspace`/`Projects`/`src`/`code`/`bin`/
`work`/`dev`/`repos` + lowercase variants), the wrapper logs a WARN
line and exports `AI_SANDBOX_WORKDIR_WARNING=<resolved-workdir>`.
`ai_wrapper_lib.bash` reads that env var and prints a yellow banner
at menu launch. Launch is not refused — the heuristic is
informational. Called pre-menu from `claude_wrapper.bash` so the
banner fires on first render.

### U-F — `--bind` / `--ro-bind` DST silently ignored on macOS (RESOLVED, 2026-05-24, WS1)

`ai_agent_universal_wrapper.bash:119-145` used to consume both SRC and
DST but honor only SRC. Closed by dropping bubblewrap compatibility
entirely (WS1): the flags now take a single positional SRC and the
two-arg form errors out with a migration hint. A future merge with
`Le0nRoy/my_linux_configs` will need to reconcile the calling-
convention divergence; tracked as R9 in the README "Linux merge"
section.

### U-G — `setup_skills.bash` exit status never reflects SKIPs

Documented as U7; the script always returns 0 even when it skipped
links. CI consumers can't fail on partial-failure.

**Disposition (2026-05-27).** ACCEPTED. Will be migrated to chezmoi
later with additional error handling. The previously-noted `--strict`
mode is not being built in this repo; the chezmoi migration is expected
to replace `setup_skills.bash` entirely with the upstream lifecycle
hooks (`run_always_register-agent-skills.bash` and friends), at which
point the exit-status contract is owned by chezmoi conventions rather
than this script. Entry kept for history.

### U-H — `mach-register (local-name-prefix "")` is everything-local (RESOLVED, 2026-05-24, WS2)

The SBPL comment used to claim this is "limited to local-name
(per-process names)" and the README S5 entry implied a narrowing.
Both technically correct (local names are per-process) but the empty
prefix matches *any* local name; the wording over-promised.

**Resolution.** WS2 rewrites both the SBPL comment and the README S5
entry to clarify: the narrowing is scope-only (local namespace vs.
user bootstrap namespace), not name-pattern. The agent can
bootstrap_register any per-process name; what it cannot do is publish
into the user bootstrap namespace where other processes could look
up its service.

## Undocumented behaviour (now documented)

Findings from the 2026-05-26 internal audit
(`reports/audit-internal-2026-05-26.md` §"Undocumented Behavior Found").
Each is intentional; the entries below exist so the next reader does
not re-derive them from the code.

### UD-1 — `~/.claude` and `~/.claude.json` writes happen on every launch

**What the wrapper actually does.** `mkdir -p "${HOME}/.claude"` and
`touch "${HOME}/.claude.json"` run on every invocation, before the
interactive-vs-non-interactive branch. They run even when the wrapper
is launched non-interactively, when `AI_SANDBOX_DRYRUN=1` is set, and
in script-style harnesses with no controlling tty.

**Where.** `claude_wrapper.bash` lines ~62 (`mkdir -p`) and ~82
(`touch`), inside the same prelude that builds `WRAPPER_FLAGS`. The
interactive guard at the bottom of the file
(`if [[ $# -eq 0 && -t 0 && -t 1 ]]`) gates only the menu render, not
these filesystem touches.

**Why it surprised the audit.** The README's quirks section (U4 / U5)
acknowledges the touches but does not call out that they happen on
DRYRUN and non-interactive paths too. A reviewer might assume DRYRUN
is side-effect-free; it is not on the host filesystem, only on the
sandbox-exec invocation.

**Disposition.** Intentional. The writes are idempotent and required
for the bind targets to exist (Claude's atomic-write pattern needs
`~/.claude.json` present to rename into; the universal wrapper hard-
fails on missing `--bind` sources). The host-mtime bump on
`~/.claude.json` is harmless. README wording clarified to make the
unconditional path explicit.

### UD-2 — downstream-plugin binds are silently WARN-and-continue when the source is missing

**What the wrapper actually does.** Downstream plugins loaded via
`AI_WRAPPER_EXTRA_PROFILE` add their binds through the plugin hook
contract, which checks for the source's presence and — when it is
missing — logs a WARN line to stderr and continues rather than
hard-failing. The universal wrapper's general policy is that missing
`--bind` sources are a hard error (exit 1); the plugin hook path is
an exception so plugins can degrade gracefully on first-run / not-
yet-installed state.

**Why it surprised the audit.** The generic write-fence description
does not enumerate plugin binds, so a reader might expect the
fail-loud contract to apply everywhere. The silent-WARN-and-continue
path means a user can launch the wrapper without a plugin's grant in
place; the next plugin call then fails opaquely. The reviewer
expected a hard fail consistent with the universal wrapper's
missing-source policy.

**Disposition.** Accept. Hard-failing here would break first launch
on a fresh machine before a plugin is installed. The WARN line is
the documented "you forgot to install / initialise the plugin"
signal; the plugin's own docs enumerate what to `mkdir -p` to
silence it. README quirks U1 already names this pattern.

### UD-3 — `GIT_*` and `npm_config_*` deny-lists are vector-specific, not prefix-blanket

**What the wrapper actually does.** The env-scrub loop's
prefix-matched pass-through (`GIT_*`, `npm_config_*`, `CLAUDE_*`, plus
any prefixes a loaded plugin registers) lets a var through unless its
name matches one of a small set of *specific* code-exec or
credential-vehicle names. The
deny-list is the set the README lists explicitly: `GIT_ASKPASS`,
`GIT_SSH`, `GIT_SSH_COMMAND`, `GIT_PROXY_COMMAND`, `GIT_EDITOR`,
`GIT_PAGER`, `GIT_SEQUENCE_EDITOR`, `GIT_EXTERNAL_DIFF` on the GIT
side; `npm_config_email`, `npm_config_username`, `npm_config_password`,
`npm_config_otp`, `npm_config__auth`, the `npm_config_//*` URL-prefix
namespace, and any `npm_config_*authToken*` / `*authtoken*` / `*_auth`
on the npm side. Anything else under those prefixes — including future
git env-vars that grow new code-exec surface — passes through.

**Where.** `ai_agent_universal_wrapper.bash` lines ~405–438, inside
the `while IFS= read -r _e_var; do … done < <(compgen -e …)` loop.

**Why it surprised the audit.** The phrase "deny-list" can read as
"block everything matching this pattern". The deny is in fact only
on the *enumerated* names; the rest of the prefix is allow-listed.
The audit's recommendation 5 calls out this wording risk.

**Disposition.** Intentional. Most `GIT_*` and `npm_config_*` vars are
passive config and the agent legitimately needs them. README
clarified to state explicitly that the deny-list is pattern-specific,
not a blanket block on the prefix. If a future git/npm release adds
a new code-exec env var, the deny-list must be widened by hand — that
is the maintenance cost of the allow-prefix model.

## Security gaps (defaults too wide)

### S-α — Localhost and link-local fully reachable (RESOLVED, 2026-05-24, WS4)

`(allow network*)` covered all outbound, including localhost-bound
services: local Postgres/Redis, `kubectl proxy`, Spotlight IPC, dev
servers on `localhost:*`, AWS instance metadata via VPN, etc.

**Resolution.** WS4 adds opt-in `AI_SANDBOX_BLOCK_LOCALHOST=1`. The
wrapper passes `-D BLOCK_LOCALHOST=…` and the SBPL profile gates a
`(deny network-outbound (remote ip "localhost:*"))` / symmetric
inbound rule on the param. Off by default — dev DBs and other
localhost workflows keep working without the flag. Since #78 (S-ο) the
default restricted network blocks loopback anyway; the flag only
matters with `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1`.

The "localhost" string is the only host form sandbox-exec accepts
besides "*" in `(remote ip "...")` — literal IPs are rejected at
parse time. SBPL resolves "localhost" to both IPv4 (`127.0.0.1`) and
IPv6 (`::1`), so a single rule covers both loopback families.

### S-β — downstream plugins may extend authority beyond the sandbox

Downstream plugins loaded via `AI_WRAPPER_EXTRA_PROFILE` can register
MCP servers, extra binds, and extra env-scrub passthrough that widen
the agent's reach beyond what the base sandbox fences. MCP tool
traffic in particular leaves over the network and uses the user's
credentials, which the sandbox cannot inspect. A plugin's
`_extra_sandbox_setup` hook can also append host suffixes to
`AI_SANDBOX_PRIVATE_HOSTS`, opening those names' private LAN addresses
through the egress proxy for that launch (S-ξ "Private hosts"). See the
plugin repo's own security notes for the concrete authority any given
plugin adds and its per-tool allow/deny options.

### S-γ — `/private/tmp` shared with the host (RESOLVED, 2026-05-24, WS5)

`(allow file* (subpath "/private/tmp"))` is unconditional RW.
World-writable tmp; other processes write there too. The write fence
list in the README mentioned `/private/tmp` but didn't call out the
cross-process leakage.

**Resolution.** WS5 extends the write-fence threat-model bullet with
an explicit sentence: "`/private/tmp` is shared with every other
macOS process — the agent can read and write other processes'
world-writable tmp files (cross-process visibility on that path
specifically)."

### S-δ — `process-info*` and `signal` are unrestricted (RESOLVED, 2026-05-24, WS5)

Agent can `ps -ef`, `ps aux`, see every process's command line
(routinely contains `mysql -p<pwd>`, `kubectl --token=…`, transient
`curl -u user:pass …`), and can `kill(2)` any process the user's uid
can signal. Parity with the Linux upstream (bwrap shares the host
PID namespace by default).

**Resolution.** WS5 adds a §"Other grants worth knowing about" block
in the README with explicit notes on `process-info*` and `signal`.
A future tightening via `(deny process-info* (target others))` on
macOS and `--unshare-pid` on Linux is plausible but out of scope
for this pass — neither side has demand for it today.

### S-ε — `iokit-open` and `sysctl-read` are wide (RESOLVED, 2026-05-24, WS5)

Both grants are unfiltered. Low blast radius (no credentials surface
through these on macOS), but the README threat model didn't list them
anywhere.

**Resolution.** WS5 adds them to the §"Other grants worth knowing
about" block alongside `process-info*` / `signal`. Documented as
low-blast-radius but reachable.

### S-ζ — Resource limits (rlimits) not enforced (RESOLVED-BY-DROP, 2026-05-27)

The wrapper used to apply `RLIMIT_CPU`, `RLIMIT_NOFILE`, `RLIMIT_NPROC`,
and `RLIMIT_AS` to the sandboxed child via a `ulimit` subshell. As of
2026-05-27 it applies none of them.

**Resolution (2026-05-27).** RESOLVED-BY-DROP. `RLIMIT_NPROC` (`ulimit
-u`) and `RLIMIT_AS` (`ulimit -v`) were dropped earlier in the day for
being documented no-ops on Darwin (`-u` is per-user, not per-process;
`-v` is unenforced). `RLIMIT_CPU` and `RLIMIT_NOFILE` were then dropped
together with the `_apply_ulimit` helper, the `AI_SANDBOX_STRICT_RLIMIT`
knob, and the 137-exit interpretation in favour of wrapper
simplification. The user explicitly accepts the risk of unbounded CPU /
memory / file-descriptor / process consumption by the sandboxed agent
in exchange for the simpler code path. Re-evaluate if a runaway agent
causes operational pain; a real per-process fork limit on macOS would
need launchd integration, which remains out of scope. OS-level OOM
kills can still happen but the wrapper no longer claims to interpret
them as rlimit-induced.

### S-θ — Linux host dirs and the Tailscale socket bound unconditionally (RESOLVED, 2026-10, #62)

The bwrap backend bound, whenever they existed and with no setting:
`~/bin` RW (first on the sandbox PATH and on the host user's), the
shared skill source `~/ai-wrapper/.agents` RW (copied into every
client's skill dir by `setup_skills.bash`), `~/Android` RW, `~/.kind`
RW, `~/kind_dot_kube` RW *onto `~/.kube`* (a kubeconfig even with
`AI_SANDBOX_PASS_KUBE=0`), and `/run/tailscale/tailscaled.sock` RW. An
agent could plant a program or rewrite a skill that later runs outside
the sandbox, or use Kubernetes / Tailscale access nobody granted.

**Resolution.** Linux-only catalog settings (default `0`, shown only on
Linux, saved in the per-workdir preset like other toggles):

| Resource | Default | Opt-in |
|----------|---------|--------|
| `~/bin` | `--ro-bind` (runs, not writable) | `AI_SANDBOX_ALLOW_BIN_RW=1` → `--bind` |
| `~/ai-wrapper/.agents` | `--ro-bind` | `AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1` → `--bind` |
| `~/Android` | absent | `AI_SANDBOX_ALLOW_ANDROID=1` → `--bind` |
| `/run/tailscale/tailscaled.sock` | absent | `AI_SANDBOX_PASS_TAILSCALE=1` → `--ro-bind` |
| `~/.kind`, `~/kind_dot_kube`, `KIND_EXPERIMENTAL_PROVIDER` | removed (Kind support dropped) | none |

`~/.kube` / `KUBECONFIG` stay behind `AI_SANDBOX_PASS_KUBE` (RO).
Relaxed modes log a `WARNING` at launch. Missing host paths are
skipped, never created; host Kind files are left in place. The
protected binds mount before WORKDIR and the extra binds, so an
explicit grant at or above them still wins (bwrap's later mount
covers the earlier one): launching from `~/ai-wrapper`, or
`AI_SANDBOX_EXTRA_RW_DIRS=~/bin`, makes that tree writable whatever
the toggles say, and a WORKDIR inside `~/bin` stays writable while
the rest of `~/bin` stays read-only.

**Residual.**
- A read-only bind of a UNIX socket stops the socket file being
  removed or replaced, not `connect()`/`send()`. With
  `AI_SANDBOX_PASS_TAILSCALE=1` the agent talks to the LocalAPI with
  the host user's UID (`SO_PEERCRED`), so it can do whatever
  `tailscaled` allows that user — read-only for a plain user,
  settings changes for `--operator=$USER`. There is no read-only
  Tailscale API mode.
- `/run/user/$UID` (`XDG_RUNTIME_DIR`) was still bound RW; resolved
  by #63 (S-ι).
- macOS binds none of these paths; unchanged.
- Native enforcement is tested by `tests/test_linux_host_binds.bash`
  under real bubblewrap (CI `smoke-linux`), with a synthetic socket
  standing in for `tailscaled`.

### S-ι — Linux user runtime dir bound wholesale; XDG_RUNTIME_DIR lost (RESOLVED, 2026-11, #63)

The bwrap backend bound the host `$XDG_RUNTIME_DIR` (normally
`/run/user/$UID`) read-write whenever it existed. It holds the
session's sockets: D-Bus session bus, `systemd --user`, keyring / Secret
Service, Wayland / X / PipeWire / PulseAudio, SSH and GPG agents,
rootless Docker / Podman. The sandbox runs as the host UID, and these
daemons authorise callers by UID (`SO_PEERCRED`) — a read-only bind
would not have changed that. So `AI_SANDBOX_PASS_SSH_AGENT=0` and
`AI_SANDBOX_ALLOW_DOCKER=0` did not stop an agent that found the
sockets. What each socket allowed depends on that daemon. Separately,
`--setenv XDG_RUNTIME_DIR` came before `--clearenv`, so the client never
saw the variable.

**Resolution.**

| Resource | Default | Opt-in |
|----------|---------|--------|
| Runtime dir | private, empty, `--perms 0700 --dir`; host path if it lies below `/run` or `/tmp` and no other mount overlaps it, else `/run/user/UID` (also when unset/invalid) | `AI_SANDBOX_ALLOW_XDG_RUNTIME_RW=1` → `--bind` of the validated host dir |
| `XDG_RUNTIME_DIR` | set after `--clearenv` to the sandbox dir | same |
| SSH agent socket | absent | `AI_SANDBOX_PASS_SSH_AGENT=1` → `--bind` at `SSH_AUTH_SOCK`'s exact path |
| Rootless `docker.sock`, `podman/podman.sock` | absent | `AI_SANDBOX_ALLOW_DOCKER=1` → `--bind` into the sandbox runtime dir (socket, not a symlink, owned by you) |
| Session bus, `systemd/`, keyring, display, audio, other sockets | absent | broad override only |

`AI_SANDBOX_ALLOW_XDG_RUNTIME_RW` is a Linux-only red catalog setting
(saved in the per-workdir preset). It requires an existing directory,
resolved through symlinks, owned by the user, not a system root,
`$HOME`, a dotfile dir, a parent of `$HOME`, or group/world-writable;
otherwise the launch fails with the reason instead of falling back. The
permission check fails closed: if it cannot run, the launch is refused.
`AI_SANDBOX_PASS_DOCKER` still alone controls `DOCKER_HOST` and
`~/.docker`; a `DOCKER_HOST` that names the shared rootless socket via a
host spelling the sandbox does not reuse is rewritten to the mounted
path.

**Residual.**
- A wider explicit grant wins: a WORKDIR, `AI_SANDBOX_EXTRA_RW_DIRS`
  entry or plugin `--bind` that contains the host runtime dir exposes it
  and its sockets regardless of these settings. In that overlap the
  sandbox uses `/run/user/UID` so its private dir setup never touches
  the host-backed path.
- Shared sockets are full API access to that daemon for the host UID;
  bind flags do not restrict the API.
- `--perms` needs bubblewrap 0.5 or newer.
- Native enforcement is tested by `tests/test_linux_runtime_dir.bash`
  under real bubblewrap (CI `smoke-linux`), with synthetic socket
  servers standing in for the bus, `systemd`, Docker, Podman and SSH
  agents.

### S-κ — Linux process isolation: nested user namespaces, TIOCSTI, sysctl preflight (RESOLVED, 2026-11, #64)

Three gaps in the bwrap backend:

- **L3.** `--unshare-all` only *tries* a user namespace and leaves the
  sandboxed process free to create more. Each nested user namespace
  gives it namespace-root capabilities and reaches kernel code
  (filesystem mounts, netfilter, ...) an unprivileged process cannot.
- **L5.** The sandbox shared the caller's controlling terminal with no
  filter, so on kernels that still allow `ioctl(TIOCSTI)`
  (`dev.tty.legacy_tiocsti=1`, or older than 6.2) the agent could push
  keystrokes into the terminal's input queue for the shell to run after
  the session (CVE-2017-5226 class). `TIOCLINUX` offers a similar
  console-selection paste path.
- **L7.** Preflight required the `sysctl` binary and failed when
  `kernel.unprivileged_userns_clone` did not exist; it never checked that
  a namespace could actually be created.

**Resolution.**

| Control | Default | Opt-out |
|---------|---------|---------|
| Nested user namespaces | `--unshare-user --disable-userns --assert-userns-disabled` | `AI_SANDBOX_ALLOW_NESTED_USERNS=1` (red, Linux) omits them, launch `WARNING` |
| Terminal injection | seccomp filter: `ioctl(TIOCSTI)` and `ioctl(TIOCLINUX)` fail with `EPERM`; everything else allowed | `AI_SANDBOX_ALLOW_TIOCSTI=1` (yellow, Linux) omits it, launch `WARNING` |
| Knob check | `/proc/sys/kernel/unprivileged_userns_clone`, `/proc/sys/user/max_user_namespaces` read directly | none |
| Launch probe | real bwrap run of the external `true` that must create a user namespace (`--unshare-user`), with the launch's isolation options | none |

- *Filter.* `bin/ai_wrapper_data/linux_tty_seccomp.py`, run as
  `python3 -I` on the host, loads libseccomp through ctypes, resolves
  the native `ioctl` syscall through it, adds the 32-bit compat ABIs
  (`x86`/`x32` on `x86_64`, `arm` on `aarch64`; any other arch hits
  libseccomp's bad-arch kill), and matches the request on its low 32
  bits (the kernel truncates the command, so `1<<32 | TIOCSTI` is the
  same ioctl). Request values come from Python's `termios`. Before it
  prints the filter it loads the exported BPF in a forked child that
  owns a private pty and checks that `TIOCSTI` (plain and high-bit) and
  `TIOCLINUX` turn from non-`EPERM` into `EPERM` while `TIOCGWINSZ` still
  works. The wrapper accepts only whole 8-byte instructions, feeds the
  filter through a pipe to `--add-seccomp-fd` (one fresh descriptor for
  the probe, one for the launch, both closed afterwards) and never reads
  a filter from a file. A missing interpreter, library, symbol or
  architecture match, a failed self-test or a filter bwrap cannot load
  refuses the launch and names `AI_SANDBOX_ALLOW_TIOCSTI=1`. Python 3
  and the libseccomp runtime (`libseccomp2`) are Linux prerequisites.
- *Terminal behaviour.* No `--new-session`, no PTY proxy, no signal
  forwarding: the client keeps the controlling terminal, `/dev/tty`,
  raw input, window size and `SIGWINCH`, and Ctrl+C reaches it as
  `SIGINT` (the wrapper and bwrap receive it too, as before; bwrap
  exiting on it ends the session, so a clean exit 0 is not promised).
- *Caller filters.* A `--seccomp FD` added by a hook is switched to the
  equivalent `--add-seccomp-fd FD` (bwrap refuses to mix them); the
  kernel applies every filter and the strictest result wins, so ours
  never replaces or weakens it. With `AI_SANDBOX_ALLOW_TIOCSTI=1` the
  caller's flags are left as given.
- *Preflight.* An absent knob is inconclusive. One that is `0`, cannot
  be read or holds a non-number refuses the launch (no privileged fix is
  prescribed). The probe binds `/usr`, `/bin`, `/lib`, `/lib64` where they
  exist and runs `type -P true`; its output is captured in memory. The
  refusal says whether bwrap lacks an option (names the opt-out), could
  not disable nested namespaces, could not load the filter, hit a setup
  problem (`execvp`, missing path — not a namespace denial), or was
  denied a user namespace (kernel, LSM such as AppArmor, container
  runtime). The probe source paths are assigned at source time; the
  caller's environment cannot redirect or skip them.

**Residual / tradeoffs.**
- With nested user namespaces denied: nested bubblewrap / Flatpak,
  Chromium, Playwright or Puppeteer using their namespace sandbox
  (instead of `--no-sandbox`), and rootless container engines run
  *inside* the sandbox fail. Docker / Podman clients talking to a host
  daemon through a shared socket (#63) are unaffected; that daemon
  creates the namespaces outside the sandbox. A client's own
  bubblewrap-based command sandbox would also need the opt-out; the
  wrappers launch clients with their built-in sandboxes turned off.
- bwrap without `--disable-userns` / `--add-seccomp-fd` support refuses
  the protected launch; there is no warn-and-skip path.
- `TIOCSTI` is often already blocked by the kernel (`legacy_tiocsti=0`,
  `EIO`); the tests credit only `EPERM` against an unfiltered control to
  the filter. The filter is only as complete as libseccomp's arch
  support and the compat list above.
- Native coverage: `tests/test_linux_process_isolation.bash` (CI
  `smoke-linux`): nested `unshare` denial and relaxed success, ioctl
  `EPERM` versus the unfiltered control, descriptor leaks, a caller filter
  combined with ours, real knob and probe denial in a child user
  namespace, and a private PTY driving a real launch (`/dev/tty`, raw
  input, resize, Ctrl+C, cleanup). Results from one kernel/arch are not
  claims about others.

### S-λ — paths classified before resolution; broad config-symlink targets (RESOLVED, 2026-11, #65)

Three gaps (CC-1..CC-3):

- **CC-1.** The bwrap backend classified the logical `$(pwd)` with
  `_sandbox_sensitive_dir_kind` and bound it as given. Launching from
  `~/proj -> ~/.ssh` (or `-> /etc`, `-> $HOME`) passed the guard, and
  bwrap followed the link and bound the target read-write.
- **CC-2.** `AI_SANDBOX_EXTRA_{RW,RO}_DIRS` entries were only trimmed
  and `~`-expanded on both backends. On Linux a symlink, `..`
  (`~/proj/../.ssh`) or a spelling such as `//etc` slipped past the
  string classifier; macOS resolved for the check but fell back to the
  raw string when resolution failed.
- **CC-3.** `_wrapper_check_config_symlink` (B-κ) only refused targets
  outside `$HOME` and a short credential list. An agent config symlink to
  `$HOME/`, `~/.config`, `~/.local`, `~/bin`, `~/.config/gh`,
  `~/.password-store`, `~/.gitconfig` or `~/.bashrc` was accepted and
  bound RW. A dangling link was accepted too (`touch` / `mkdir -p` could
  then create its target). `claude_wrapper` bound the unresolved path.

**Resolution.**

- `_realpath` is defined once, in `ai_agent_universal_wrapper.bash`
  (the copies in `ai_wrapper_lib.bash` and `macos_sandbox_exec.bash` are
  gone; both are sourced after it).
- *WORKDIR (Linux).* The cwd is resolved; an unresolvable cwd refuses
  the launch. `_sandbox_sensitive_pair_kind` classifies the resolved path
  against the resolved `$HOME` and the logical path against the raw
  `$HOME` (so `~/.config` relocated to a data disk is still refused). The
  resolved path is bound at itself and, when the cwd came through a
  symlink, also at the logical path, and `--chdir` uses the logical path.
- *Extra dirs (both backends).* `_sandbox_resolve_extra_dir` resolves
  each entry before it is classified or granted. A missing entry is
  skipped with a WARNING, as before (a preset from another machine stays
  usable and nothing is granted). An entry that exists but does not
  resolve to a directory (dangling symlink, loop, unreadable component,
  regular file) refuses the launch; `AI_SANDBOX_ALLOW_SENSITIVE_WORKDIR=1`
  does not change that. Grants use the resolved path. The sensitivity
  guard checks both forms, and the override works as before.
- *Config symlinks.* `_wrapper_check_config_symlink` separates two kinds
  of check. **Mandatory validation:** the link must resolve, without a
  loop, to an existing target. **Authorization:** the target must be
  strictly under `$HOME`. It must not be a broad root (`~/.config`,
  `~/.local`, `~/.local/share`, `~/.local/state`, `~/.cache`,
  `~/Library`, `~/Library/Application Support`). It must not lie in, at
  or above an entry of `_WRAPPER_CONFIG_SYMLINK_DENIED`:
  - credential stores: `.ssh`, `.gnupg`, `.aws`, `.azure`, `.kube`,
    `.docker`, `.colima`, `.podman`, `.netrc`, `.npmrc`, `.pypirc`,
    `.git-credentials`, `.password-store`, gh / gcloud / glab config,
    keyrings and Keychains;
  - host-executed config: `.gitconfig`, `.config/git`, shell startup
    files, `.config/systemd`, `.config/autostart`,
    `.config/environment.d`, `.local/bin`, `Library/LaunchAgents`;
  - the #62 read-only paths `~/bin` and `~/ai-wrapper/.agents`.

  A config path whose ancestor is a symlink, so that it resolves
  elsewhere than it is spelled, gets the same check. Relocated and
  multi-account profiles (`~/.claude-<name>`, `~/.config/claude`,
  `~/.local/share/gemini`, `~/profiles/...`, `~/dotfiles/claude.json`)
  are still accepted. `claude_wrapper` binds the resolved `~/.claude*`
  dir and `.json`, as Codex, Antigravity and Copilot already did.

**Residual / owner choices.**
- The config-symlink policy is a denylist. A credential store not listed
  under `$HOME` is still an accepted target. A strict allowlist (only
  agent namespaces and non-dot paths) would close that but could reject
  existing setups, so it is left to the owner. Targets outside `$HOME`
  stay refused with no opt-in.
- Extra dirs are granted only at their resolved path. On Linux a
  symlinked entry such as `~/data -> /mnt/data` is visible inside the
  sandbox as `/mnt/data`, not `~/data`. A logical alias would add a
  writable path that the git overlays do not cover.
- Missing extra-dir entries are still skipped, not refused (compatibility
  with presets shared across machines). Making them fatal is an owner
  choice.
- Mounting at the logical WORKDIR path needs its parent to be creatable
  in the sandbox, as before this change. A cwd behind a symlink under a
  read-only mount (`~/bin/link`) fails the bwrap launch loudly.
- Coverage: `tests/test_bind_hardening.bash` (helper units, config
  policy matrix, Linux argv through a stub bwrap, claude resolved
  binds) and `tests/test_extra_bind_dirs.bash` (native refusals and
  grants through the real sandbox, CI `smoke-linux` / `smoke-macos`).

### S-μ — saved preset overrode the launch environment (RESOLVED, 2026-11, #66)

CC-6. `_preset_autoload` exported every saved setting unconditionally,
so `AI_SANDBOX_PASS_AWS=0 claude_wrapper` in a workdir whose preset held
`AI_SANDBOX_PASS_AWS=1` launched with AWS credentials anyway. Only
`AI_SANDBOX_ALLOW_GIT_CONFIG` (retired since, B-ρ) had a launch-wins check, and only that
setting WARNed when a relaxed value was restored; every other red or
yellow setting (Docker socket, SSH agent, extra RW dirs, ...) came back
silently, including for scripted launches with no menu.

**Resolution.**

- A setting already present in the launch environment (even set to an
  empty string) is never overwritten by the preset
  (`[[ -n "${!key+x}" ]]`). This replaces the one-off
  `_AI_GIT_CONFIG_SET_AT_LAUNCH` flag. Ordinary settings, red and yellow
  ones included, still persist in the preset by owner choice.
- Restoring a red or yellow setting at a non-default value WARNs on
  stderr (`Restored KEY=VAL from the saved preset (...)`) in interactive
  and scripted launches alike. Default values and info settings restore
  silently.
- The claude, codex and agy libs no longer `export *_ACCOUNT=private` at
  source time — that would count as caller-set and hide a saved account.
  `_setting_current_value` now substitutes the catalog default for an
  empty str/path, so the settings table still shows `private`.
- Retired settings (`_AI_RETIRED_SETTINGS`, B-ρ) are skipped before the
  precedence check, with at most a one-line NOTE.

**Residual.** In an interactive launch, auto-save runs after the menu and
writes the session's current values, so a one-off launch value (e.g.
`AI_SANDBOX_PASS_AWS=0`) replaces the saved one for that workdir. A
preset entry for a variable that is set at launch is skipped silently.

### S-ν — macOS: git credential files, Keychain, custom-profile check (RESOLVED, 2026-11, #67)

M3, M1, CC-4.

- **Git credential-store files (M3).** The base profile granted read on
  `(subpath ~/.config/git)` for git's XDG config (`ignore`,
  `attributes`), which also covered `~/.config/git/credentials` — the
  plaintext token file `git credential-store` uses there. Neither it nor
  `~/.git-credentials` was in the `ALLOW_RO_HOMEDIR` `(require-not …)`
  chain. **Resolution.** An explicit `(deny file-read* (literal …))` for
  both files follows every read grant in the base profile (~/.config/git,
  `ALLOW_RO_HOMEDIR`, `ALLOW_RO_CREDENTIALS`), and both are excluded from
  the `ALLOW_RO_HOMEDIR` chain. Explicit grants rendered after the base
  profile (WORKDIR, `--bind` / `--ro-bind`, `AI_SANDBOX_EXTRA_*_DIRS`)
  still win, as for every other credential path. glab's on-disk token
  stays with `AI_SANDBOX_PASS_GITLAB` (#47).
- **glab config under `ALLOW_RO_HOMEDIR` (#47).** The glab config dirs
  (`~/Library/Application Support/glab-cli`, `~/.config/glab-cli`,
  `~/.local/share/glab-cli`) were missing from the `ALLOW_RO_HOMEDIR`
  `(require-not …)` chain, so `AI_SANDBOX_ALLOW_RO_HOMEDIR=1` exposed
  the glab token while `AI_SANDBOX_PASS_GITLAB=0`. **Resolution.** All
  three are excluded from the chain; the `PASS_GITLAB` rule is now the
  only base-profile grant on them. A config relocated outside `$HOME`
  via `XDG_CONFIG_HOME` / `XDG_DATA_HOME` is not covered by either rule.
- **Keychain (M1).** Formerly S4: `~/Library/Keychains` was RW and the
  `com.apple.SecurityServer` / `com.apple.securityd` Mach lookups were
  always granted. With `(allow process-exec)`, any process in the sandbox
  could run `/usr/bin/security` against the login keychain and read any
  item whose access list admits that program without a prompt — the
  file path and the daemon path each reach items on their own.
  **Resolution.** Both the file rule and the two lookups move under
  `(when (equal? (param "ALLOW_KEYCHAIN") "1") …)`, driven by the new
  catalog setting `AI_SANDBOX_ALLOW_KEYCHAIN` (macOS only, red,
  default `0`; a restored `1` WARNs per S-μ). `trustd` / `trustd.agent`
  (TLS certificate evaluation) and `cryptoTokenKit` stay granted.
  Client evidence: Claude Code keeps its macOS OAuth login in the
  Keychain, so with the default it needs an env-var credential
  (`CLAUDE_CODE_OAUTH_TOKEN`, from `claude setup-token`; `CLAUDE_*` is
  passed through) or `AI_SANDBOX_ALLOW_KEYCHAIN=1`. Codex, agy and
  Copilot keep their state in their own dot-dirs, which the wrappers
  bind. Tests use only throwaway fixtures: a fake `*.keychain-db` file in
  the fake home for the file path, and — on CI or with
  `AI_WRAPPER_TEST_SYNTHETIC_KEYCHAIN=1` — a keychain created with
  `security create-keychain` in the fake home, named explicitly on every
  call and deleted on exit. The default keychain is never queried.
  Follow-up: the Data Protection keychain (SecItem with
  `kSecUseDataProtectionKeychain`) is brokered by secd over
  `com.apple.securityd.xpc`, which the gate did not name, so such clients
  (incident.io's `incident mcp`) failed with `errSecNotAvailable`
  (-25291) even with `ALLOW_KEYCHAIN=1`. The lookup is now inside the
  same `ALLOW_KEYCHAIN` block; default behaviour is unchanged.
- **Custom-profile check (CC-4).** U-C / 3.K inspected only the first 80
  non-comment lines and matched `(version 1)`, `(deny default)` and
  `(allow default)` as line prefixes, so `(allow default)` on line 81, after
  another form on the same line, or split across whitespace passed.
  **Resolution.** `_sandbox_profile_violation` scans the whole body:
  string literals (including `#"…"` regex strings, with escapes) are
  blanked, `;` comments dropped, the rest case-folded and
  whitespace-flattened, then token-matched. Any `allow` rule whose
  operation list names `default` is refused. Block comments (`#|`), datum
  comments (`#;`) and character literals (`#\`) outside strings refuse
  the launch, because they can hide a rule from the scanner.
  `AI_SANDBOX_PROFILE_TRUST_ME=1` still bypasses the whole check.

**Residual.** The check is a token match, not an SBPL evaluator: a rule
built at run time (`define`, `string->symbol`, macros) is not seen. A
custom profile is operator-supplied; the check guards against mistakes
and casual substitution, not against a profile author.

### S-ξ — Linux sandbox shared the host network (RESOLVED, 2026-11, #77)

The bwrap backend ran with `--share-net`: the agent could reach every
service on the host's loopback (dev databases, `kubectl proxy`, local
admin UIs), host abstract `AF_UNIX` sockets (X11 `@/tmp/.X11-unix/X0`,
D-Bus and other `@name` sockets live in the network namespace, not the
filesystem), the LAN, Tailscale peers and cloud metadata
(`169.254.169.254`), and send raw traffic anywhere.

**Resolution.** By default the sandbox gets its own network namespace
(`--unshare-net`): only its own loopback exists, so host loopback and host
abstract sockets are unaddressable and there is no route out. HTTP(S)
egress goes through the host proxy from #76
(`bin/ai_wrapper_data/ai_network_proxy.py`), which resolves each
destination itself and refuses (403) any whose resolved addresses include
loopback, link-local / metadata, private LAN (RFC 1918, RFC 6598, ULA),
multicast or reserved ranges, with IPv4-in-IPv6 unwrapped.

| Piece | Where | Detail |
|-------|-------|--------|
| Proxy | host, as the user | `python3 -I ai_network_proxy.py --socket DIR/proxy.sock --parent-pid PID`; DIR is a fresh `mktemp -d` (0700) under the host runtime dir when it is under `/run`, else `/tmp`; socket 0600. Started after the launch probe, before the filter descriptor opens (it inherits neither); stdout/stderr go to files in DIR. Own session (`setsid`): terminal Ctrl+C does not reach it. Refuses to start unless PID is its parent and stops when it no longer is (wrapper killed without cleanup). |
| Socket bind | sandbox | `--ro-bind DIR/proxy.sock /run/ai-sandbox-net/proxy.sock` (connect needs no write access to the mount) |
| Forwarder | sandbox, first program | `bin/ai_wrapper_data/ai_sandbox_net_forwarder.py`, `--ro-bind` to `/run/ai-sandbox-net/forwarder.py`, run by the system `python3` (looked up in `/usr/bin:/bin:/usr/local/bin` only). Binds `127.0.0.1:3128` on the sandbox loopback, double-forks a relay into its own session (not a child of the client, all inherited descriptors closed), then `execvp`s the client in place: same PID, terminal, descriptors and exit status (127/126 when the client cannot run). The relay copies bytes only; the proxy decides. It ends with bwrap's PID namespace, or when the client's PID is gone. |
| Client env | sandbox | `http_proxy` `https_proxy` `HTTP_PROXY` `HTTPS_PROXY` `all_proxy` `ALL_PROXY` = `http://127.0.0.1:3128`; `no_proxy` / `NO_PROXY` = `localhost,127.0.0.1,::1` (the sandbox's own loopback). Set after `AI_SANDBOX_PASS_ENV` and the `_extra_sandbox_setup` hook, so a passthrough cannot point clients elsewhere (and the namespace leaves nowhere else to go). |
| Cleanup | host | After the launch: SIGTERM (SIGKILL after 5 s), DIR removed, a `WARNING` with the number of refused requests (`AI_SANDBOX_DEBUG=1` prints the proxy log). An EXIT trap covers the shell exiting or being killed during the session; the caller's own EXIT trap is restored afterwards, in a subshell too; a trap the subshell only inherited (which `trap -p` there also reports) is never restored, so the parent's cleanup does not run when the subshell exits. |
| Fail closed | host | No `python3`, missing helper, proxy exit or no `READY unix` within 5 s, socket path over 107 bytes: launch refused, naming `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1`. |
| Opt-out | `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1` (red, networking, Linux and macOS since #78, saved in presets; a restored `1` WARNs) | `--share-net`, no proxy, launch `WARNING`. Any other value keeps the isolation. |

Why a forwarder: the proxy listens on a UNIX socket (a host TCP port
cannot be reached from another network namespace, and an unprivileged
process cannot join the sandbox's namespace from outside), while Node,
curl/git, reqwest, Go and pip only accept `http://HOST:PORT` proxies.

**Residual / tradeoffs.**
- Public internet stays reachable through the proxy, so read + network
  exfiltration (top of this file) is unchanged; the proxy filters
  destinations, not content. Its only allowlist is the name-scoped
  private-range exemption below, off unless the user opts in.
- **Private hosts** (`--allow-private-host SUFFIX`, wrapper
  `AI_SANDBOX_PRIVATE_HOSTS`): a request host equal to SUFFIX or ending
  in `.SUFFIX` may resolve to the private LAN ranges only (10/8,
  172.16/12, 192.168/16, 100.64/10, fc00::/7, also when embedded in
  IPv6). Loopback, link-local / metadata, 0/8, multicast and reserved
  stay blocked for every host; IP-literal request hosts never match;
  suffixes must be host names with two or more labels (no IPs,
  wildcards, single labels). The proxy still connects to the address it
  checked. Besides the user's list, `AI_SANDBOX_PASS_GITLAB` adds the
  GitLab hosts from `GITLAB_HOST` / `GL_HOST` and glab's `config.yml`
  (gitlab.com excluded), `AI_SANDBOX_PASS_KUBE` the kubeconfig
  `server:` host names (IP-literal servers cannot be allowed by name),
  `AI_SANDBOX_PASS_TAILSCALE` (Linux) `ts.net`, and plugins may append
  in `_extra_sandbox_setup` (per launch, never saved). Risk: whoever
  controls DNS for an allowed name (the corporate resolver, a wildcard
  record, a compromised zone) can point it at any other internal
  address, so the agent can reach internal services by a name under an
  allowed suffix. Mitigated by scoping the exemption to the private
  ranges only and only for suffixes the user opted into; the proxy logs
  the allowed suffixes at startup (`AI_SANDBOX_DEBUG=1` shows them).
- Clients that ignore the proxy variables, SSH (git `git@` remotes),
  raw TCP/UDP, DNS lookups inside the sandbox and LAN / Tailscale /
  cluster endpoints not covered by a private-host suffix fail; those
  sessions need the opt-out. Unix-socket
  grants (Docker, SSH agent, Tailscale LocalAPI) are unchanged; a host
  Docker daemon reachable through `AI_SANDBOX_ALLOW_DOCKER=1` can still
  run containers on the host network.
- The proxy dir is under the host runtime dir; with
  `AI_SANDBOX_ALLOW_XDG_RUNTIME_RW=1` the agent can see it (its own
  request log) and delete the socket (breaking only its own network).
- macOS (Seatbelt) wiring of the same proxy: S-ο (#78).
- Tests: `tests/test_linux_network_isolation.bash` (stub argv,
  lifecycle and failure handling with the real proxy; native bubblewrap:
  host abstract socket, host loopback and direct egress denied, proxy
  path refusing host loopback, `--share-net` as control; CI
  `smoke-linux`), `tests/test_sandbox_net_forwarder.py`,
  `tests/test_network_proxy.py`.

### S-ο — macOS sandbox allowed all networking (RESOLVED, 2026-11, #78)

`claude_wrapper.sb` granted `(allow network*)`: the agent could connect
to every service on the host's loopback (dev databases, `kubectl proxy`,
local admin UIs), the LAN, Tailscale peers and cloud metadata
(`169.254.169.254`), listen on any port, and send raw TCP/UDP anywhere.
`AI_SANDBOX_BLOCK_LOCALHOST=1` (S-α) only covered loopback and was off by
default.

**Resolution.** Seatbelt has no network namespaces, but filters socket
operations by remote address. By default (`ALLOW_UNRESTRICTED_NET` other
than `"1"`) the profile renders:

    (deny network*)
    (allow network* (subpath "/"))
    (allow network-outbound (remote ip (string-append "localhost:" (param "PROXY_PORT"))))

so the only IP operation left is an outbound connection to the host egress
proxy from #76 on `localhost:PROXY_PORT`. The proxy resolves and checks
every destination as on Linux (S-ξ), so `CONNECT 127.0.0.1:…` through it
is refused too. A path filter never matches an IP operation:
`(subpath "/")` re-allows only UNIX-domain socket networking, which
`(allow network*)` allowed before (mDNSResponder name resolution, the SSH
agent and Docker sockets, still gated by their own settings).

| Piece | Where | Detail |
|-------|-------|--------|
| Proxy | host, as the user | `python3 -I ai_network_proxy.py --host 127.0.0.1 --port 0 --parent-pid PID` (python3 from `PATH`); the port is read from its `READY tcp 127.0.0.1:PORT` line. stdout/stderr go to files in a fresh `mktemp -d` (0700) under `DARWIN_USER_TEMP_DIR` (per-user, 0700 parent). Own session: terminal Ctrl+C does not reach it. Refuses to start unless PID is its parent and stops when it no longer is. PID is `BASHPID`, or on bash 3.2 the `PPID` of a `sh` exec'd in a command substitution. |
| Profile | `sandbox-exec -D` | `ALLOW_UNRESTRICTED_NET=0 PROXY_PORT=<port>`; `ALLOW_UNRESTRICTED_NET=1 PROXY_PORT=0` when opted out. |
| Client env | `env -i` allowlist | `http_proxy` `https_proxy` `HTTP_PROXY` `HTTPS_PROXY` `all_proxy` `ALL_PROXY` = `http://127.0.0.1:<port>`. Entries with those names are removed and the wrapper's appended after `AI_SANDBOX_PASS_ENV` and the `_extra_sandbox_setup` hook. No `no_proxy`: a direct localhost connection is denied anyway, and through the proxy the refusal is counted. |
| Cleanup | host | As on Linux: SIGTERM (SIGKILL after 5 s), dir removed, refused-request `WARNING`, `AI_SANDBOX_DEBUG=1` proxy log; EXIT trap during the session, caller's own EXIT trap restored; a trap a subshell only inherited is never run. Under bash 3.2 (`/bin/bash`), whose subshells keep listing the parent's traps, a subshell's (or command substitution's) EXIT trap is cleared rather than restored after the launch, since its own trap cannot be told from the parent's. `AI_SANDBOX_DRYRUN=1` starts the proxy too, so it prints the real port and environment, then stops it. |
| Fail closed | host | No `python3`, missing helper, proxy exit or no `READY tcp` within 5 s, temp dir not creatable: launch refused, naming `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1`. |
| Opt-out | `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1` (red, networking, both OSes) | `(allow network*)` plus the optional `BLOCK_LOCALHOST` rules, no proxy, launch `WARNING`. Any other value keeps the restriction. |

**Residual / tradeoffs.**
- Read + network exfiltration through the proxy to public hosts is
  unchanged (as on Linux).
- The proxy port is on the host loopback: any local process of any user
  can use it while the session runs, getting the same filtered egress
  it already has directly. The sandbox cannot reach any other localhost
  port.
- Unlike the Linux namespace, the sandbox has no private loopback: dev
  servers or test fixtures inside the sandbox cannot listen on or connect
  to `localhost`; those sessions need the opt-out.
- UNIX-domain sockets stay open as before (S-α scope note); a Docker
  daemon reachable through `AI_SANDBOX_ALLOW_DOCKER=1` can still run
  containers with open networking. DNS queries through mDNSResponder
  remain possible (a low-bandwidth channel; the proxy is what connects).
- Clients that ignore the proxy variables, SSH remotes, raw TCP/UDP and
  LAN / cluster endpoints fail, as on Linux. The same private-host
  exemption (S-ξ) applies: names from `AI_SANDBOX_PRIVATE_HOSTS`,
  `AI_SANDBOX_PASS_GITLAB`, `AI_SANDBOX_PASS_KUBE` and plugins may reach
  private LAN addresses through the proxy; loopback and metadata stay
  blocked.
- A custom `AI_SANDBOX_PROFILE` decides its own network rules; the
  wrapper still passes `ALLOW_UNRESTRICTED_NET` / `PROXY_PORT` and starts
  the proxy.
- Tests: `tests/test_macos_network_isolation.bash` (profile text; stub
  `sandbox-exec` argv/env, lifecycle and failure handling with the real
  proxy on any OS; native Seatbelt: host loopback port and direct egress
  denied, proxy port reachable and refusing host loopback, opt-out as
  control; CI `smoke-macos` and `smoke-linux`).

### S-π — client profiles' persistent controls writable (IN PROGRESS, 2026-11, #48)

**Problem.** Client profile dirs (`~/.claude`, `~/.codex`, Copilot and
AGY state) are bound RW for session, history and login state, but they
also hold settings, skills, plugins, hooks and prompts that every later
session (also unsandboxed) loads. An agent could plant persistent
instructions or hooks there.

**Core (#86).** `_wrapper_protect_client_controls TAG SRC_BASE DST_BASE
CONTROL...` (`ai_wrapper_lib.bash`) pins the profile base and every
directory between it and a control (`_wrapper_add_pin`), then over-mounts
each control present at launch read-only (`_wrapper_add_ro_bind`), all
pins first. bwrap: mount points, so writes fail with `EROFS` and
rename/unlink of a control or pinned dir with `EBUSY`. Seatbelt:
`_append_ro_deny_rules` / `_append_pin_rules` write denies including the
ancestors below `$HOME`. A remapped Linux account is covered at both its
sandbox and host path. A control that is a symlink, sits behind one
inside the profile, or is neither file nor directory refuses the launch
(binding the target would protect or expose another path). Controls
inside WORKDIR stay editable (trusted maintenance from their repository);
a control containing WORKDIR stays writable with a WARN.
`AI_SANDBOX_ALLOW_SETTINGS=1` (red, Sensitive) skips the protection with
a WARN, also when restored from a preset.

**Per-client inventories (#87).** Each wrapper passes its list after the
RW profile bind and after the menu: `_CLAUDE_CLIENT_CONTROLS`
(`_bind_claude_account` in `claude_wrapper_lib.bash`),
`_CODEX_CLIENT_CONTROLS` (`_bind_codex_account`),
`_COPILOT_CLIENT_CONTROLS` / `_COPILOT_GH_CLIENT_CONTROLS`
(`_copilot_bind_config_dirs`, after the menu) and `_AGY_CLIENT_CONTROLS`
(`_bind_agy_account`, after the managed-skills sync). The lists live in
`ai_wrapper_lib.bash` so `AI_SANDBOX_MOUNT_ALL_AGENTS` (S-ρ) protects
another agent's profile with the same list. Writable on purpose: `~/.claude.json`,
`.credentials.json`, `projects/`; Codex `auth.json`, `history.jsonl`,
`sessions/`; Copilot `session-state/`, `~/.config/github-copilot/hosts.json`
and `apps.json`, `~/.local/share/copilot`; AGY's OAuth token,
conversation databases, `brain/`, `conversations/`, `config/projects`.

**Residual.** Controls absent at launch stay creatable (nothing is
created on the host); a client may also read controls from places its
inventory does not list, or that a listed setting points at (e.g. a
statusline or hook script elsewhere in `$HOME`). Clients that rewrite a
protected file themselves (Copilot `config.json` on in-sandbox `/login`
or a trust grant, Claude `settings.json` on `/model`, Codex
`config.toml` on project trust, Codex refreshing bundled
`skills/.system`, agy `config/config.json` from settings commands) fail
that write; run the change outside the sandbox or with
`AI_SANDBOX_ALLOW_SETTINGS=1`. Tests: `tests/test_bind_hardening.bash` (flag
generation; native bwrap/Seatbelt write, replace and rename probes where
a backend is installed), `tests/test_macos_ro_overlays.bash` (SBPL
rendering), `tests/test_client_persistent_controls.bash` (each wrapper's
binder; native write, replace, rename denial plus auth, session and
WORKDIR writes for all four clients).

### S-ρ — other agents' profiles in one session (OPT-IN, 2026-12, `AI_SANDBOX_MOUNT_ALL_AGENTS`)

By default a wrapper mounts only its own agent's profile, so a Claude
session cannot read Codex, Antigravity or Copilot logins.
`AI_SANDBOX_MOUNT_ALL_AGENTS=1` (red, Credentials; default 0; in every
wrapper's settings menu and saved in the per-workdir preset) lets one
session run the other agent CLIs: `_apply_post_menu_binds` calls
`_wrapper_bind_other_agents`, which, for each agent other than
`AI_WRAPPER_AGENT_ID` whose CLI is on the host PATH or whose default
profile exists, binds RW at their standard paths the default-profile
paths that exist (Claude `~/.claude` + `~/.claude.json`, Codex
`~/.codex`, AGY `~/.gemini`, Copilot `~/.copilot`,
`~/.config/github-copilot`, `~/.local/share/copilot`), then applies that
agent's control inventory (S-π) read-only with pins, and binds
`~/.local/bin` read-only once when a CLI lives there. The same
config-symlink guard (`_wrapper_check_config_symlink`, shared
`_wrapper_bind_config_dir` / `_wrapper_bind_config_file`) and control
checks apply; a refusal refuses the launch. Nothing is created on the host
and no skills are synced into the other profiles. Named account profiles
(`CODEX_ACCOUNT` etc.) are not mounted: those belong to the agent's own
wrapper.

**Trade-off.** With the setting on, the agent can read and change the
other agents' OAuth tokens, API-key files, conversation history and
session state (e.g. `~/.codex/auth.json`, `~/.claude/.credentials.json`,
`~/.claude.json`, AGY's OAuth token, `~/.config/github-copilot/hosts.json`),
and can act as those accounts. Their settings, skills, hooks and plugins
stay read-only unless `AI_SANDBOX_ALLOW_SETTINGS=1`. No extra environment
is passed: an agent that needs an API-key variable inside the sandbox still
needs `AI_SANDBOX_PASS_OPENAI` / `AI_SANDBOX_PASS_ENV`; on macOS Claude's
Keychain login still needs `AI_SANDBOX_ALLOW_KEYCHAIN` or a token. A CLI
installed elsewhere under `$HOME` (not `~/.local/bin`, or `~/bin` on Linux)
only gets a WARN; a CLI whose `~/.local/bin` entry is a symlink into
another home directory is not reachable on Linux (same as the agy
wrapper's own `~/.local/bin` bind). Tests: `tests/test_mount_all_agents.bash`.

### S-σ — shared AI folder is read-write in every session (ACCEPTED, 2026-12, owner decision)

**Need.** Sandboxed sessions lose everything outside WORKDIR when they
close: the sandbox `$HOME` holds only binds, and installed skill copies
are read-only and resynced at each launch. Retros
(`session-retro`) and skill changes (`retro-aggregate`) made in a
sandbox were therefore lost unless the session ran in the skill repo.

**Decision (owner, on by default).** `AI_SANDBOX_SHARED_DIR` (bool,
default `1`, every OS, category "Additional settings", yellow) binds one
plain folder read-write in every session of every client and workdir:
`~/.ai-shared`, or the path in `AI_SHARED_DIR`. The session gets the
bound path in `AI_SHARED_DIR` (Linux: `--setenv` through the
`AI_SANDBOX_PASS_ENV` allowlist after the preset is saved, so the list
is never persisted; macOS: the same allowlist). The skills save retros
to `retros/` and leave skill patches (full edited copy, unified diff,
README) in `skill-patches/`; applying and committing them is a
host-side step (`retro-aggregate` on the host). This is an exception to
"new access defaults off" and to "use `--ro-bind`", recorded in
`docs/owner-accepted-exceptions.md`. Off: no bind, no variable, nothing
created.

**Checks** (`_wrapper_bind_shared_dir` in `ai_wrapper_lib.bash`, run by
`_apply_post_menu_binds` in every wrapper; any failure is a WARN with
the reason: the folder is not bound or created, `AI_SHARED_DIR` is
unset so no allowlist passes the unsafe path in, and the launch
continues without the shared folder (owner decision: a bad folder must
not block work); the WARN names `AI_SANDBOX_SHARED_DIR=0` to silence
it):

- the path as configured (leading `~` expanded) and as resolved must be
  absolute, without `.` or `..` components, strictly under `$HOME`, not
  a dotfile dir or system location (`_sandbox_sensitive_dir_kind`; the
  one exception is exactly `$HOME/.ai-shared`, the default: not a path
  inside it, not another dot-dir, and still subject to every other
  check, so a `~/.ai-shared` symlink to `~/.ssh` is skipped), not
  in, at or above a credential, host-executed or broad location
  (`_wrapper_home_location_denied`: `~/.ssh`, `~/bin`, `~/.agents`,
  `~/.config`, ...), and not in the deployed wrapper tree
  `~/ai-wrapper`. A symlink is accepted only when its target passes;
  the resolved path is what is bound and exported;
- the resolved folder must be a real directory owned by the user, not
  git-dir shaped, with no `.git` in it or any ancestor up to and
  including `$HOME` and none anywhere below it (it stays a plain
  folder; a repository planted there makes later launches skip the
  folder, with a WARN, until removed); `retros/` and `skill-patches/` must not be symlinks;
- a missing folder is created (mode 0700, with `retros/` and
  `skill-patches/`) only after its nearest existing parent passed the
  same location and git checks, so nothing is created inside a
  repository or a refused location.

**Why acceptable.** The folder is narrow and dedicated, holds no code
the host runs, and is not a repository, so host git never runs hooks or
config from it. Changes reach a skill repo only through a host session
that shows the diff, refuses patch dirs with symlinks, and branches from
the latest `origin/<default>`.

**Residual.**
- Cross-session channel: whatever one session writes there, every later
  session of every client and workdir can read and change, including
  the retros of other projects and pending patches (a session could
  rewrite another session's patch before the host applies it). Review
  each `patch.diff` on the host before applying; turn the setting off
  for untrusted repositories.
- Prompt injection: retros and patch READMEs are text a later agent
  reads; treat them as data.
- The checks run at launch; a symlink or repository planted during a
  session is caught at the next launch, not before a host tool reads
  the folder. Host skills must not follow symlinks there or run git in
  it.
- Tests: `tests/test_shared_ai_dir.bash` (flags, env allowlist, creation,
  every skip case, catalog row in every wrapper on both OSes),
  `tests/test_linux_host_binds.bash` (bwrap argv: `--bind` and
  `--setenv AI_SHARED_DIR`, nothing when off, launch without bind or
  variable when the folder is unsafe).

### S-τ — gh config dir read-only with `AI_SANDBOX_PASS_GH` (OPT-IN, 2026-12, Linux)

**Need.** `AI_SANDBOX_PASS_GH` passed only `GITHUB_TOKEN` / `GH_TOKEN`.
A host that logs in with `gh auth login` keeps the token in gh's config
dir (`hosts.yml`), not in the environment, so inside the sandbox `gh`
reported "not logged into any GitHub hosts" and git had no credential
helper (the host `~/.gitconfig` is not mounted).

**Change (Linux).** With the setting on, `_sandbox_gh_config_dir`
resolves `${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}` on the
host and, when it is an existing directory, `--ro-bind`s it at the path
gh looks up; `GH_CONFIG_DIR` is set inside when that path is not
`~/.config/gh` (the sandbox gets no `XDG_CONFIG_HOME`). Missing: no bind,
nothing created. Refused with a WARN (no bind, launch continues): a dir
resolving to a system dir, `$HOME` or an ancestor of it, a broad root
(`~/.config`, `~/.local`, ...) or another credential location
(`_wrapper_home_location_denied`, e.g. `GH_CONFIG_DIR=~/.ssh`). git gets
`credential.https://github.com.helper=!gh auth git-credential` through
`GIT_CONFIG_COUNT` / `GIT_CONFIG_KEY_0` / `GIT_CONFIG_VALUE_0`, unless
`AI_SANDBOX_PASS_ENV` passes `GIT_CONFIG_COUNT` itself.

**Residual.**
- The token in `hosts.yml` is readable by the agent (read-only: it
  cannot change the host login), with the same reach as the env tokens:
  push, PRs, releases, anything its scopes allow. Network egress still
  goes through the proxy.
- A token gh keeps in the system keyring stays unreachable (the keyring
  socket is not shared); use `gh auth login --insecure-storage` or pass
  `GH_TOKEN`.
- Env tokens are still passed with `--setenv`, so they appear in the
  `bwrap` command line (`/proc/PID/cmdline`) for the session's lifetime;
  the config-dir path avoids that.
- macOS does not bind the gh config dir (the Seatbelt profile has no
  rule for it); only the env tokens are passed there.
- Tests: `tests/test_linux_host_binds.bash` (bind present, absent when
  off or missing, `GH_CONFIG_DIR` relocation, refused locations, git
  helper and its `AI_SANDBOX_PASS_ENV` opt-out).

## Local bugs / brittleness

### B-α — `mkdir -p ~/.claude` follows symlinks (RESOLVED, 2026-05-24, WS3)

`claude_wrapper.bash:39` used to do an unconditional `mkdir -p
~/.claude`. If `~/.claude` was a symlink to an unexpected target, the
bind happened on the *target*.

**Resolution.** WS3 adds the symmetric guard: refuses if `~/.claude`
exists as a non-directory, or as a symlink whose target resolves
outside `$HOME`. `~/.claude.json` has had this check since T11; WS3
closes the asymmetry.

**Codex wrapper (2026-10, codex parity).** `codex_wrapper.bash` had the
same unguarded `mkdir -p ~/.codex` + RW bind. `_bind_codex_account`
(`codex_wrapper_lib.bash`) now applies the identical guard to the default
`~/.codex`. The same change gives the Codex wrapper the Claude wrapper's
other binds — so its sandbox surface now matches Claude's rather than
widening past it: a named `~/.codex-<name>/` profile (RW, bound at
`~/.codex`, replacing — not added to — the default dir), a `git worktree`'s
shared `.git` (RW, only when it lies outside WORKDIR), and glab config
(RO, only with `AI_SANDBOX_PASS_GITLAB=1`). The worktree/glab logic now
lives once in `ai_wrapper_lib.bash` and is shared by both wrappers.

### B-ι — git worktree common dir is attacker-controlled (RESOLVED, 2026-10)

The worktree bind (`_wrapper_bind_git_common_dir`, originally inline in
`claude_wrapper.bash`) RW-bound whatever `git rev-parse --git-common-dir`
returned. That value comes from WORKDIR's `.git` file and the `commondir`
file it points to — both controlled by an untrusted checkout. A crafted
repo could name any git-shaped directory (another private repo's `.git`,
whose `hooks/` then run on the host; `$HOME` or a dotfile dir that
happens to contain `HEAD`/`objects`/`refs`) and get it bound RW.
Pre-existing in the Claude wrapper; inherited by Codex when the logic
moved to `ai_wrapper_lib.bash`.

**Resolution.** `_wrapper_git_common_dir_ok` validates the resolved
path first: a real directory strictly under `$HOME`; not sensitive per
`_sandbox_sensitive_dir_kind` (the classifier both backends use for
WORKDIR / `AI_SANDBOX_EXTRA_*_DIRS`, see B-ξ); basename `.git` or
`<name>.git` with `HEAD`, `objects/`, `refs/`; and WORKDIR's own gitdir
must resolve to `<common>/worktrees/<name>` (an attacker who can only
write inside WORKDIR cannot create that back-link). Failure WARNs and
skips the bind; the launch continues. `AI_SANDBOX_ALLOW_SENSITIVE_WORKDIR`
does not relax it. **Behaviour change:** worktrees of repos outside
`$HOME` (or under a `$HOME` dotfile dir) no longer get the shared `.git`
bound automatically. Superseded by B-ρ (2026-11): any worktree or
submodule checkout whose links verify gets its git dir bound read-write,
on any disk; the basename rule was dropped (worktrees of bare
repositories named without `.git`, e.g. `.bare`, work) and the location
rules were dropped (structural and link checks only).

### B-ρ — Git metadata is writable by the agent (ACCEPTED, 2026-11, owner decision)

Short list of what must stay as it is: `docs/owner-accepted-exceptions.md`.

**Decision.** Git must work inside the wrapper by default, with no
switch to turn it off, in plain repositories, linked worktrees (inside or
outside the repository root, on any disk, worktrees of bare repositories
included) and submodule checkouts (nested and slash-named included). The
agent gets full read-write access to the repository's git dir, including
`config`, `hooks/`, `config.worktree`, `commondir`, `info/`, `modules/`
and `worktrees/`:

- plain repository (`WORKDIR/.git` is a directory): through the WORKDIR
  bind, with no read-only overlays, pins or placeholders;
- linked worktree: the whole common dir (`<repo>/.git` or a bare
  repository), bound read-write by `_wrapper_bind_git_common_dir`;
- submodule checkout: exactly its module git dir
  `<super>/.git/modules/<name>` (nested submodules below its `modules/`
  included), never `<super>/.git` or sibling submodules.

So `git config`, `remote add`, `push -u`, hook installers,
`git worktree add/prune`, branch deletion, `git gc` and submodule
updates all work in the sandbox.

**Accepted risk.** Host git runs hooks and commands named in config
(`core.fsmonitor`, `core.hooksPath`, `core.sshCommand`, aliases,
filter and diff drivers, credential helpers) outside the sandbox. The
agent can plant any of them, and they run on the host the next time the
user runs git in that repository — a shell prompt that calls
`git status` is enough to trigger `core.fsmonitor`. For a worktree the
same applies to the main checkout and every other worktree of the
repository; for a submodule, to that submodule's checkout. The owner
accepts this for usability; review `.git/config` and `.git/hooks/`
after sessions in repositories whose content you do not trust. The
same holds for repositories the agent creates (`git init`, clones) and
for any git dir reachable through `AI_SANDBOX_EXTRA_RW_DIRS`.

**Pointer sanity (kept).** A git dir outside WORKDIR is found through
the checkout's `.git` file (and the `commondir` it points at), which a
crafted repository controls. Without checks it could get any directory
bound read-write: `~/.ssh`, `$HOME`, `/etc`, another repository's
`.git`. `_wrapper_git_common_dir_ok` therefore still requires, on
realpath-resolved paths:

1. a real directory (not a symlink), not `$HOME` itself;
2. shaped like a git dir (regular `HEAD` and `config`, `objects/`,
   `refs/`); below `<super>/.git/modules/` it must follow git's module
   layout (`_wrapper_git_module_dir_ok`: `<super>/.git` a real git dir,
   no symlinks on the chain, never inside a module's `objects/`,
   `refs/` or `worktrees/`);
3. forward and reverse links naming this checkout: for a worktree,
   WORKDIR's git dir is `<common>/worktrees/<name>` and its `gitdir`
   file (written by git in the repository, not writable from the
   checkout) points back at `<checkout>/.git`; for a submodule
   checkout, the checkout's `.git` gitfile names the module git dir and
   the module's `core.worktree` names the checkout.

(3) is what stops a crafted pointer. The reverse link is a file
**inside the target** that names this checkout. The agent controls the
checkout's own `.git` file, but not the target: unless the user's git
wrote that file (the user made this worktree or submodule), passing (3)
needs someone who can already write the target. So a pointer can only
reach a directory the agent could already write, and binding that adds
nothing. `~/.ssh`, `/etc` or an unrelated repository have no such file
and fail (3) however they are shaped. One gap: a stale worktree entry
(worktree deleted without `git worktree remove` or `prune`) still names
its old path; if an agent can write that path, it can recreate the
checkout there, and a later launch started from that path binds the
repository's git dir. Prune stale worktrees of sensitive repositories. (1) and (2) keep the forms git
itself would not accept (symlinked git dirs, `$HOME`, fake module
layouts). Only the validated dir itself is bound. Nothing inside it
picks a bind target: launched from the main checkout the wrapper binds
nothing extra (its `.git` comes with WORKDIR), and `worktrees/*/gitdir`
of other worktrees, `commondir`, `objects/info/alternates` or symlinks
in `objects/` and `refs/` are never followed to a path to bind. A
planted `<repo>/.git/commondir` fails (3) at the next launch. So what
the agent writes in a git dir cannot make a later launch bind a host
path it could not already write. A failed check binds nothing and prints `git won't work in
this checkout because its git dir ... failed a pointer check: <reason>`;
the launch continues. `AI_SANDBOX_ALLOW_SENSITIVE_WORKDIR` does not
relax the checks.

**No location blocklist (owner decision, 2026-11).** The earlier
location rules are gone: system and temp trees outside `$HOME`
(`_wrapper_git_external_location_ok`), the dotfile dir directly under
`$HOME`, and credential or host-executed locations under it
(`_wrapper_git_home_location_ok`, which used `_wrapper_home_location_denied`;
that list now serves only the config-symlink guard). Given (3) they
only refused real repositories the user had made (a worktree of
`~/.password-store`, a repository on a disk under `/tmp` or `/opt`).
A git dir that holds credentials or client settings is the user's own
repository; B-ρ applies to it like to any other, AI agent profiles
included (next paragraph).

**Agent profile and state directories (not refused, owner-accepted
exception, 2026-11).** A git dir that is, contains or is inside an AI
agent profile or state directory gets no special treatment: it is bound
read-write when it passes the link checks. The cross-client scenario
(one agent plants a git dir in its own writable profile, a later session
of another agent gets that profile read-write) and what still limits it
are in [`docs/owner-accepted-exceptions.md`](owner-accepted-exceptions.md)
→ "Git dirs inside AI agent profile/state directories are not refused".
Do not reintroduce a refusal without owner approval.

**Bind order (read-only overlays stay on top).** The git dir is passed
as `--under-bind` (`_wrapper_add_under_bind`), not `--bind`. Before, it
was appended after the client persistent-control overlays (#48), so
on bwrap, where the later mount wins, a git dir that contained a
profile (e.g. a profile relocated into a repository's `.git`) or sat
inside a control (a repository under `~/.codex/skills/`) reopened those
controls read-write. Seatbelt reopened the second case too: a `--bind`
nested in an `--ro-bind` dir is carved out of its write deny. Now:

- bwrap (`_run_sandboxed_agent_linux`): under-binds are mounted right
  after the virtual filesystems, before `~/bin`, the skill source,
  `~/AGENTS.md`/`~/CLAUDE.md`, the profile binds, pins and control
  overlays, credential overlays and `AI_SANDBOX_EXTRA_RO_DIRS`. Every
  read-only overlay and pin wins wherever it sits relative to the git
  dir. A git dir inside a read-only overlay is then read-only too (git
  reads work, writes do not). A user RO extra dir strictly above
  WORKDIR or an RW extra dir is the exception: it mounts before them,
  so they stay writable and RO binds nested inside them still apply,
  matching macOS.
- Seatbelt (`macos_sandbox_exec.bash`): `--under-bind` renders the same
  `(allow file* (subpath ...))` as `--bind`, but is never an exception
  in `_append_ro_deny_rules`. The write denies and pins are rendered
  after every allow and Seatbelt applies the last matching rule, so
  they win when equal to, inside or containing the git dir. WORKDIR and
  RW extra dirs count as nested RW paths too, so an
  `AI_SANDBOX_EXTRA_RO_DIRS` entry above WORKDIR or an RW extra dir
  does not mask them; they stay writable. Seatbelt has no other
  read-only overlays: credential paths are simply not granted, as on
  bwrap where they are not mounted.

Coverage: `tests/test_git_dirs.bash` (bwrap argv order through a stub
bwrap, e2e on both OSes with a read-only extra dir inside a git dir and
a git dir inside one; a planted git dir in a client profile accepted),
`tests/test_macos_ro_overlays.bash` (rendering and native Seatbelt
checks).

**Removed** (dead code deleted, not disabled): read-only overlays and
pins on WORKDIR's `.git` entries and on submodule git dirs
(`_wrapper_protect_workdir_git` and its module scan with its depth and
count limits), placeholder `hooks/` / `config.worktree` creation, the
absent-entry WARN, the Linux exit quarantine and its session-cleanup
trap wiring (the egress-proxy EXIT trap is back to its earlier form),
the macOS `--deny-write` flag with its case-insensitive regex rendering,
the read-only plan for a linked worktree's shared `.git`, the
repository-root admission rule, the indirection WARNs, the
`AI_SANDBOX_EXTRA_RW_DIRS` git WARN, and the settings
`AI_SANDBOX_ALLOW_GIT_CONFIG`, `AI_SANDBOX_ALLOW_EXTERNAL_WORKTREES`
(with the session-only preset mechanism that existed only for it) and
`AI_SANDBOX_BLOCK_LINKED_GIT_DIRS`. A saved preset still naming one of
them is read without the unknown-setting WARN (`_AI_RETIRED_SETTINGS`);
a saved value other than `0` prints one NOTE, and the next auto-save
drops the key. This supersedes the earlier hardening entries for
WORKDIR git metadata (#10, #12), worktree eligibility (#13), the shared
`.git` read-only plan and absent `commondir` / `config.worktree`
handling.

**Check-to-mount race (#14).** The checks run on paths before the
launch. A concurrent session that can write next to the git dir (one
started in the main checkout `<repo>`, with `<repo>/.git` under its
WORKDIR) could swap `<repo>/.git` for a symlink to `~/.ssh` between
another session's check and its mount; bwrap resolves a path bind when
it mounts, so that session would get `~/.ssh` read-write. Fixed on
bwrap 0.8 and newer: the backend opens each under-bind just before the
launch, keeps the descriptor only when `/proc/self/fd` names exactly
the checked path (a symlink or another path swapped in fails it: WARN,
nothing bound, the launch continues) and passes it as `--bind-fd`;
bwrap mounts the descriptor, verifies the mount matches it and closes
it before the client starts. Remaining: a swap for another real
directory at the same path before the open (the swapped-in directory
must already be writable by the session doing it, and renames cannot
cross bind mounts), and older bwrap without `--bind-fd`, where the path
is bound as before with an INFO line naming the gap (the default
nested-namespace protection already needs 0.8). macOS has no such
race: Seatbelt checks every access against the profile's resolved
paths, so a symlink swapped in later leads to a path the profile does
not grant.

**Residual (nested launch).** In a nested launch (the wrapper started inside
another sandbox that exposes only a submodule's module git dir), the
superproject's `.git` is not a full git dir there, so the module layout
check fails and git does not work in that submodule.

### B-ξ — macOS backend duplicated the sensitive-path lists (RESOLVED, 2026-10, #15)

**Problem.** `macos_sandbox_exec.bash` kept its own inline system-root,
`$HOME` and dotfile/`~/Library` checks for WORKDIR and
`AI_SANDBOX_EXTRA_*_DIRS` instead of `_sandbox_sensitive_dir_kind`, so
the lists could drift. They had: neither knew `/private/etc`, so
launching from `/etc` (which `pwd -P` resolves to `/private/etc`) was
accepted on macOS. An extra dir of `/` also slipped past the macOS
inline list (trailing-slash stripping left an empty string it did not
match), but it never reached a client: `_resolve_bind_target` refuses
an empty subpath before launch. The shared classifier now refuses it
earlier, with the same system-location message as Linux; effective
access is unchanged.

**Resolution.** The macOS backend classifies with
`_sandbox_sensitive_dir_kind` and fails closed (`ERROR`, no launch) if
the function is not loaded. `/private/etc` joins the Darwin system list.
System entries stay exact roots: children (`/private/etc/x`,
`/Volumes/<disk>/<project>`) and sibling prefixes (`/etcx`) are not
refused; `/Volumes` is unchanged (accepted). Each backend keeps its own
enforcement:

| Kind | Linux | macOS |
|------|-------|-------|
| WORKDIR system root | refused; `AI_SANDBOX_ALLOW_SENSITIVE_WORKDIR=1` overrides | refused; **not** overridable |
| WORKDIR `$HOME` / dotfile dir (macOS also `~/Library`) | refused; overridable | refused; overridable |
| extra dir: system / `$HOME` / dotfile | refused; overridable | refused; overridable |

Platform lists differ by design (Linux `/home`, `/root`, `/mnt`, `/media`,
`/srv`, `/opt`, `/proc`, …; macOS `/Users`, `/System`, `/Applications`,
`/Library`, the `/private/...` canonical forms of `/tmp`, `/var`, `/etc`).
Git dirs bound from outside WORKDIR have no location guard (B-ρ): only
structural and link checks.

Coverage: `tests/test_sensitive_path_parity.bash` (CI `smoke-linux` and
`smoke-macos`): classifier tables for both OS rule sets (shadowed
`uname`), macOS backend refusals and overrides (native on macOS; mocked
`uname`/`getconf`/`sandbox-exec` elsewhere), classifier-missing
fail-closed, and native refusals through `run_sandboxed_agent` on the
host backend: a stub client prints a marker on stdout, which must be
absent for refusals and present for the project / override launches.

### B-κ — symlinked account paths (RESOLVED, 2026-10)

Named profiles (`~/.claude-<name>`, `~/.claude-<name>.json`,
`~/.codex-<name>`) and `~/.claude.json` were bound RW without checking
whether they were symlinks, and `~/.claude` / `~/.codex` only refused
targets outside `$HOME`. `_wrapper_check_config_symlink`
(`ai_wrapper_lib.bash`) now refuses any of these that is a symlink
resolving outside `$HOME` or into a credential location (`~/.ssh`,
`~/.gnupg`, `~/.aws`, `~/.kube`, `~/.docker`, `~/.colima`, `~/.netrc`,
`~/.npmrc`, `~/.pypirc`, gcloud and glab config). The `~/.claude.json`
check runs before `touch`, so a dangling symlink target is never
created. The Codex wrapper binds the resolved path. Widened in #65
(S-λ): dangling links, broad roots, shell / git / session startup
files and paths behind a symlinked parent are refused too, and
`claude_wrapper` binds resolved paths.

### B-μ — AGY host-side Python and profile file operations (MITIGATED, 2026-10, #44)

Before launch, the agy wrapper lists/renames/deletes conversations and
rewrote `antigravity-cli/settings.json` on the host. It ran `python3 -`
(CWD first on `sys.path`, so a checkout `json.py` ran on the host), followed
symlinked `antigravity-cli/`, `brain/`, `conversations/`, database and
`.wrapper_title` paths, and wrote `settings.json.tmp.$$` (predictable,
followed if pre-created as a symlink).

**Mitigation.** One embedded helper (`_agy_host_py`, run as `python3 -I -`)
does the conversation operations. `settings.json` is not touched at all
since #85 (see "Settings are never written" below). It opens the resolved profile component by component with
`O_NOFOLLOW` and `*at` calls, refuses symlinked directories, database,
SQLite sidecars and title files before changing anything, unlinks symlinked
artifact leaves without traversal, opens SQLite with `mode=rw|ro` (never
creates a database) and checks that SQLite's descriptor is the inode it
verified. Without `python3`, or without dir-fd/`O_NOFOLLOW`/`flock`
support, these operations fail closed; the old `jq`/`sqlite3` fallbacks
are gone.

- **SQLite sidecars.** SQLite opens `-journal`/`-wal`/`-shm` itself, by
  path, so the helper cannot open them for it. It relies on two SQLite
  behaviours instead: sidecars are opened with `O_NOFOLLOW`, and a write is
  refused once the database path no longer names the open file
  (`SQLITE_READONLY_DBMOVED`). Before any profile database is opened, the
  helper proves both on the running library in a private temp dir (a
  symlinked sidecar per kind, and a directory swapped mid-transaction) and
  refuses the operation if either fails. Tests swap each sidecar for a
  symlink at open and at write time, and swap `antigravity-cli/` for a
  directory holding same-named sidecars; the external bytes stay unchanged.
- **Settings are never written (#85).** Sandbox autonomy comes from the
  `--dangerously-skip-permissions` command-line flag only. Earlier agy
  releases also took session-only `--settings '<JSON>'`; current agy
  removed that flag (it exits 2 on it), so the wrapper no longer passes
  it. The wrapper never creates, rewrites, chmods or replaces
  `settings.json` (or a symlink target) and never creates
  `antigravity-cli/`, so unwrapped `agy` sessions keep the user's own
  policy, parallel wrappers in different workdirs cannot race, and a
  killed wrapper leaves nothing to restore. Tests run the real wrapper
  through a stub `bwrap` (normal, missing, symlinked `settings.json`, four
  parallel workdirs, a SIGKILL at launch) and check that file and its
  directory keep their content, inode, mode and mtime, and that no
  `--settings` reaches the agent argv.
- **Title writes (rename).** `.wrapper_title` is replaced by an `O_EXCL`
  temp file + `renameat` in the held directory, after re-checking the file
  (inode, size, mtime) and re-walking the parent; a changed file fails the
  rename (nothing is reported as renamed) instead of being overwritten.
  Every wrapper instance holds an exclusive advisory `flock` on the
  conversation directory from the read to the rename, so two wrappers never
  interleave; a lock held for more than 10 s fails the rename. The lock is
  taken and the temp file written before the database title changes, so a
  lock or permission failure leaves the database untouched. Failures name
  the path and tell the user to retry.

**Residual limits.**

- **Non-cooperating title writers (accepted by the owner).** The `flock`
  is advisory and a re-check followed by `rename` is not a compare-and-swap.
  A process that does not take the lock (agy itself, or a sandboxed agent
  still running on the same profile) and writes `.wrapper_title` exactly
  between the final re-check and the rename loses that write, and the
  wrapper cannot detect it. No portable POSIX call closes this. The owner
  kept rename available under this limit (concurrent renames are
  unlikely); it no longer affects `settings.json`, which is never written.
  A test pins the behaviour so this section stays accurate.
- A title change detected after the database title was updated (the final
  re-check) fails the rename and says the database already holds the new
  title while the picker still shows the old `.wrapper_title`; retrying the
  rename resolves it.
- SQLite's two guards are library behaviours, verified per run rather
  than enforced by the helper. On macOS the probe dir is in `$TMPDIR`,
  which the sandbox can write; a running agent could make the probe fail
  (a refusal) but cannot change how the library behaves.
- `~/bin` was bound RW into the sandbox on Linux. Since #62 it is
  read-only unless `AI_SANDBOX_ALLOW_BIN_RW=1` (S-θ); the trust check
  counts it as writable only then, or when a wider grant (WORKDIR,
  `AI_SANDBOX_EXTRA_RW_DIRS`, a `--bind` in `WRAPPER_FLAGS`) covers it.

### B-β — `_realpath` fallback chain has multiple silent branches (RESOLVED, 2026-05-24, WS6)

Three resolvers tried in order: `realpath`, `perl -MCwd=abs_path`,
and a hand-rolled `cd $dir && pwd -P` walker (with two sub-branches
for files vs. directories). Each could fail for slightly different
reasons. The caller only saw pass/fail.

**Resolution.** WS6 adds `AI_SANDBOX_DEBUG=1` opt-in. Each
successful branch of `_realpath` emits one `echo_log "DEBUG"` line
naming which resolver succeeded (`realpath`, `perl-abs_path`,
`cd-pwd-dir`, `cd-pwd-symlink-walk-dir`, or
`cd-pwd-symlink-walk-file`) and the input path. Off by default; the
success path is otherwise unchanged. README documents the new flag.

### B-γ — Profile size has no upper bound (DEFERRED, 2026-05-24, post-WS1)

Each `--bind` / `--ro-bind` appends to the profile string passed to
`sandbox-exec -p`. With hundreds of binds the arg-list can hit
`ARG_MAX` (~256 KiB on macOS) silently.

**Disposition.** Deferred. The bind-array growth pattern this
concerned was largely a Linux-side artifact (the upstream bwrap
wrapper auto-bound `~/.kube`, `~/.kind`, `~/Android`, `~/bin`,
`~/.agents`, etc., growing the array fast; since #62 only `~/bin` and
`~/ai-wrapper/.agents` are bound by default, read-only, see S-θ). Post-WS1 the macOS flag
surface is single-arg and the wrapper only adds three to four binds
in practice. Revisit if a future caller ever needs hundreds of binds
or if the auto-bind set grows substantially.

### B-δ — `darwin_user_signpost` rule references unbound param on the fallback path (RESOLVED, 2026-05-24, WS2)

On the B7 fallback (DARWIN_USER_TEMP_DIR not ending in `/T`), the
`-D DARWIN_USER_SIGNPOST_DIR=…` was omitted but the SBPL `(allow
file* (subpath (param "DARWIN_USER_SIGNPOST_DIR")))` rule stayed in
the profile. Today sandbox-exec resolves unbound params to empty
string; future macOS may get stricter.

**Resolution.** WS2 adds a new `ENABLE_SIGNPOST` `-D` param that the
wrapper always sets to `0` or `1`. The signpost rule is now wrapped
in `(when (equal? (param "ENABLE_SIGNPOST") "1") …)` so it renders
only when the corresponding path was successfully derived. The
profile no longer references any potentially-unbound param.

### B-ε — `~/.gitignore`'d `reports/` still on disk

`.gitignore` excludes `reports/` (intentional — local-only scratch).
But `reports/clarifications-001.md` and the review-XXX files contain
the full threat-model derivation, including which softenings were
considered and rejected. If `~/bin` is ever tarred for backup, shared,
or used as a chezmoi source directory, the threat-model archive bleeds
with it.

**Fix.** Move `reports/` outside the repo (e.g. `~/Documents/bin-reports/`)
or accept the leak risk and add an explicit comment in `.gitignore`.

### B-ζ — `bash 3.2` reliance is implicit (RESOLVED, 2026-05-24, WS5)

`#!/usr/bin/env bash` picks whatever's first in `PATH`. On default
macOS this is `/bin/bash` 3.2; Homebrew installs bash 5 ahead of it.
Code worked on both, but the supported range wasn't pinned.

**Resolution.** WS5 adds a §"Compatibility" section to the README
naming the tested range: bash 3.2.57 (macOS default) and bash 5.x
(Homebrew). bash 4.x is plausibly OK but not regularly smoke-tested.
The section also lists the cross-version constructs the wrapper
relies on (`compgen -e`, indirect expansion, `${arr[@]:-default}`)
and the rule that any future bash 4+ syntax should be called out at
the call site.

### B-η — Settings-menu toggles lost in `$()` subshell (RESOLVED, 2026-05-25, post-WS7)

The original WS7 menu (`b1bd9b0`) shipped a settings sub-menu where the
user could toggle bools and edit string/path values via `export
NAME=value`. The catch: `claude_wrapper.bash` invoked the main menu as
`action=$(show_main_menu)`, which runs the entire menu loop —
including `toggle_settings_menu` — in a subshell. Every `export` made
inside that subshell died when the subshell exited, so the toggles
never reached `run_sandboxed_agent`'s env-scrub / SBPL profile
plumbing. End-to-end the menu looked like it worked (the table
re-rendered with `[x]` after a flip, because `_setting_current_value`
reads the same subshell's env) but the wrapper itself launched with
the old values.

**How it slipped past WS7 review.** The unit-level tests in the agent
brief exercised the catalog helpers (`_parse_setting_entry`,
`_setting_current_value`, `_render_settings_table`) in isolation; they
passed because those functions were correct. The bug was in the
*calling convention* between `claude_wrapper.bash` and the menu, not
in the menu itself. A post-merge end-to-end test (drive `show_main_menu`
via heredoc input, observe parent-shell env after return) is what
caught it.

**Resolution.** `show_main_menu` no longer echoes its chosen action to
stdout. It sets a global `WRAPPER_MENU_CHOICE` instead and returns;
`claude_wrapper.bash` calls it directly (no `$()`) and reads the
global. The menu now runs in the parent shell so `export`s
propagate.

**Implications for future menu additions.** Anything in
`ai_wrapper_lib.bash` that needs to mutate the parent shell's env
must be reached through `show_main_menu`'s direct-call contract.
Never re-introduce a stdout-capture pattern at the call site.

### B-θ — Menu read loops could spin forever on EOF (RESOLVED, 2026-05-25, post-WS7)

Found alongside B-η during end-to-end testing. The menu's `read -r
choice </dev/tty` paths returned non-zero on EOF (closed tty,
exhausted stdin in a non-interactive harness, etc.) but the
case-default branch ("Invalid choice. Press Enter to continue…") had
no handling for that — it printed the message, called `read -r
</dev/tty` again, got EOF again, and looped tight enough to peg a
CPU.

Production impact is small (`/dev/tty` doesn't normally EOF), but
any future change that opens stdin to the menu — or any operational
fault that closes the controlling tty mid-session — would spin the
shell forever.

**Resolution.** Every `read -r` in `show_main_menu` and
`toggle_settings_menu` is now guarded: on EOF, the menu aborts
gracefully (`show_main_menu` returns 1 with `WRAPPER_MENU_CHOICE=""`;
`toggle_settings_menu` treats EOF as "back"; the str/path edit
branch treats EOF as "empty input" which matches the documented
"empty to unset" contract).

## Plugin threat-model entries

Downstream plugins loaded via `AI_WRAPPER_EXTRA_PROFILE` may introduce
their own threat-model entries (e.g. workflow backends, extra MCP
channels, extra machine-wide policy files). Those live in the plugin
repo's own security notes rather than here, because they only apply
when that plugin is loaded.

## Carry-overs from earlier reviews (still open by design)

- **S2** — `(allow network*)`. Closed: Linux isolates the network since
  #77 (S-ξ), macOS since #78 (S-ο); both route HTTP(S) through the
  filtering egress proxy, and `(allow network*)` remains only under
  `AI_SANDBOX_ALLOW_UNRESTRICTED_NET=1`. Private LAN destinations open
  only by name for opted-in host suffixes (S-ξ "Private hosts").
- **S4** — `~/Library/Keychains` RW. Closed by #67 (S-ν): gated on
  `AI_SANDBOX_ALLOW_KEYCHAIN`, default off.
- **S7** — `~/Library/Caches/claude-cli-nodejs` RW. Today log-only, no
  write→exec gadget. Documented.
- **S9** — `--dangerously-skip-permissions`. By design; sandbox is the
  fence. Documented.
- **S11** — Symlink bypass: if a user *symlinks* a credential dir's
  target outside HOME, the `(require-not (subpath ...))` rule matches
  on the kernel's canonical path. Theoretical; flag for documentation.

## Decisions / Non-goals

Explicit decisions not to pursue an item the audit considered or that
upstream `Le0nRoy/my_linux_configs` ships. Recorded so a future reader
does not re-open the question.

- **Multi-account profile picker** (upstream `850462f`, the
  `CLAUDE_ACCOUNT` env var + `~/.claude-<name>/` directory layout) —
  not needed. Single-account workflow is sufficient for current needs.
  Re-evaluate if a second account is required. (Was tracked as R2 in
  the README "Linux merge" section; both the env-var row and the R2
  paragraph have been removed; this entry is the breadcrumb.)
- **Tailscale integration** — the Linux wrapper did carry an
  unconditional `--bind` of `/run/tailscale/tailscaled.sock` (from
  upstream `cb4aaa5`) despite this entry saying it was not pulled.
  Since #62 it is off by default and only `AI_SANDBOX_PASS_TAILSCALE=1`
  RO-binds the socket (S-θ); macOS has no Tailscale grant. Historical
  references to Tailscale inside
  `docs/plans/2026-05-23-sandbox-migration.md` and
  `docs/plans/2026-05-23-sandbox-hardening-context.md` stay as
  upstream-example context — they are not active grants.
- **`gh` CLI** — not needed in this sandbox. GitHub remote access
  (when required) is via `git` with HTTPS; no GitHub API calls
  planned from the sandbox. `gh` is not installed and is not part of
  the wrapper's tool requirements.
- **Resource limits (rlimits)** — not enforced. User accepts risk of
  unbounded CPU / memory / file-descriptor / process consumption by
  the sandboxed agent. Re-evaluate if a runaway agent causes
  operational pain. (Decision date 2026-05-27; see S-ζ
  RESOLVED-BY-DROP above for the full history.)

## Items NOT included here

The following were considered and rejected as "not really concerns":

- `(allow ipc-posix-shm)` — required for notification center / Foundation.
- `(allow pseudo-tty)` — required for interactive Claude CLI (`setRawMode`).
- `(literal "/")` read — needed for `realpath` ancestor stat walks. No
  subpath grant; the root inode itself is harmless.
- `(allow process-fork)` + `(allow process-exec)` — agents routinely
  run `git`, `npm`, `node`. Subprocess inheritance keeps them in the
  sandbox. Documented as the write→exec gadget caveat.
