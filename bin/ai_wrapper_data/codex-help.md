Codex Wrapper Help

This wrapper provides an interactive menu for starting Codex CLI sessions with
optional orchestration workflows, inside the same sandbox as the Claude
wrapper (bubblewrap on Linux, sandbox-exec on macOS).

## Menu Options

### 1) Start orchestration
Launches Codex with the orchestrator prompt (`orchestrator-prompt.md`)
injected as developer instructions, i.e.
`codex --dangerously-bypass-approvals-and-sandbox -c developer_instructions="<prompt>"`.
The prompt is encoded as a TOML basic string (quotes, backslashes and
control characters escaped) because Codex parses `-c` values as TOML.
Use for multi-phase development workflows: plan → implement → test → review → merge.

Note: this overrides any `developer_instructions` set in the profile's
`config.toml` for this session.

### 2) Start new conversation
Launches a plain Codex session with no additional system prompt.

### 3) Resume from list
Runs `codex resume --dangerously-bypass-approvals-and-sandbox`, which shows
Codex's session picker. `resume` is a Codex subcommand, so the wrapper puts
it before the autonomy flag.

### s) Settings
Opens the toggle-and-edit sub-menu for the `AI_SANDBOX_*` sandbox flags and
the **Account profile** (`CODEX_ACCOUNT`) under the "Account" header.
Choices persist per-workdir via the same auto-save/auto-load mechanism as
`c) Clear` below.

### c) Clear saved settings for this workdir
Removes the Codex wrapper's auto-saved settings preset for the current
directory (`<hash>-codex.env`; see the Claude wrapper help for the file
layout), resetting the menu to catalog defaults on the next open. Each
wrapper keeps its own per-workdir file, so the Claude wrapper's settings
for the same directory are not affected.

### h) Help
Shows this help document.

## Account switching

Multi-account credential profiles let you keep separate `~/.codex-<name>/`
directories (each with its own `auth.json` / `config.toml`) and switch
between them without logging in again.

- Press `s) Settings`, find **Account profile**, and type a profile name,
  or `private` to reset to the default (unsuffixed `~/.codex`).
- A profile name may contain only letters, digits, `-` and `_`, and must
  match an existing `~/.codex-<name>/` directory — the wrapper does not
  create named profiles. An unknown name fails with an error listing the
  profiles it found. Create one with e.g. `mkdir ~/.codex-work`, then log
  in once from a wrapper session using that profile.
- For the default account the wrapper creates `~/.codex` if missing, and
  refuses to launch if `~/.codex` is a non-directory. Any profile dir that
  is a symlink must resolve inside `$HOME` and outside credential dirs
  (`~/.ssh`, `~/.gnupg`, `~/.aws`, ...), or the launch is refused.
- Non-interactive launches respect `CODEX_ACCOUNT=<name>` from the
  environment, or fall back to the workdir's saved preset.

The wrapper makes `~/.codex-<name>` appear as `~/.codex` inside the sandbox
(bubblewrap `--bind SRC DST`), so Codex sees its usual config path.
<!-- os:darwin -->

**macOS limitation:** sandbox-exec has no bind-mount remapping, so a named
profile cannot appear as `~/.codex`. The wrapper refuses a named
`CODEX_ACCOUNT` on macOS (from the environment, a saved preset or the
Settings menu) with an error before any directory is created or Codex
starts. Use `CODEX_ACCOUNT=private` (or leave it unset) on macOS; named
account profiles work on Linux only (same as the Claude wrapper).
<!-- os:end -->

## Also shared with the Claude wrapper

- Shared AI folder (`AI_SANDBOX_SHARED_DIR`, on by default): `~/.ai-shared`
  (or `AI_SHARED_DIR`) is bound read-write and its path passed in
  `AI_SHARED_DIR`, so retros and skill patches survive the session;
  commit them on the host. An unsafe folder (dotfile or credential
  location, git repository, ...) is skipped with a WARN and the
  session starts without it; `AI_SANDBOX_SHARED_DIR=0` turns it off.
- Git: in a plain repo, a linked worktree (anywhere, bare repos included)
  or a submodule checkout, the git dir is bound read-write, including
  `config`, `hooks/` and `commondir`, so all git operations work. A git dir
  outside the working directory is bound only if it is a real git dir whose
  links point back to this checkout (wherever it lies, AI agent profiles
  included); otherwise a WARN is printed and git won't work.
  See `docs/owner-accepted-exceptions.md`.
- `AI_SANDBOX_PASS_GITLAB=1` also binds the glab config read-only.
- `AI_SANDBOX_MOUNT_ALL_AGENTS=1` (**Mount all other agents** in
  `s) Settings`) also mounts the other installed agents' default profiles
  read-write (their settings, skills and hooks read-only) and
  `~/.local/bin` read-only when a CLI lives there, so this session can run
  them. The agent can then read and use those agents' logins. See the
  Claude wrapper help for details.
- `AI_WRAPPER_EXTRA_PROFILE` plugins (see the Claude wrapper help,
  "Extensions via AI_WRAPPER_EXTRA_PROFILE") are loaded, including the
  `_extra_post_menu_setup` hook.
