Antigravity CLI (`agy`) Wrapper Help

This wrapper provides an interactive menu for starting Antigravity CLI (`agy`)
sessions with optional orchestration workflows, inside the same sandbox as the
Claude and Codex wrappers (bubblewrap on Linux, sandbox-exec on macOS).

## Menu Options

### 1) Start orchestration
Launches Antigravity CLI with the orchestrator prompt (`orchestrator-prompt.md`)
injected into the interactive session, i.e.
`agy --dangerously-skip-permissions --prompt-interactive "<prompt>"`.
Managed skills from `~/ai-wrapper/.agents/skills/` (including
`orchestrator-mode`) are synced into the active profile's `config/skills/`
directory so Antigravity discovers them automatically.
Use for multi-phase development workflows: plan → implement → test → review → merge.

### 2) Start new conversation
Launches a plain Antigravity CLI session with no initial prompt.

### 3) Resume from list
Lists saved top-level conversations from the active profile's
`antigravity-cli/conversation_summaries.db` (and `brain/` transcripts),
prioritizing the current working directory. From the picker you can:
- Select a conversation by number (`1`-`N`, `Enter` for `1`) or UUID prefix to
  launch `agy --dangerously-skip-permissions --conversation=<id>`.
- Press `r` (or `r <num> [new title]`) to rename a saved conversation in place.
  The new title is written to the database and to `brain/<id>/.wrapper_title`
  (which the picker shows first). If the rename fails (permissions, a lock
  held by another wrapper for over 10 s, the title file changed by a running
  agy), the picker says so, names the path, and nothing is reported as
  renamed; fix the cause and press `r` again. A title written by a running
  agy at the very instant of the rename can still be lost (see
  `docs/security-concerns.md`, B-μ).
- Press `d` (or `d <num>[,<num>...]`, e.g. `d 1,3`) to delete one or more saved
  conversations (and their `brain/` artifacts and child subagent entries) with
  confirmation. A single invalid token aborts the batch without deleting
  anything.
  If `conversation_summaries.db` is locked, the delete waits up to
  `AGY_DB_BUSY_TIMEOUT_MS` (default 1000 ms) and then fails without touching
  any artifacts.
- Listing, rename and delete stay inside the selected profile: a symlinked
  `antigravity-cli/`, `brain/`, `conversations/`, database or `.wrapper_title`
  is refused (nothing is changed). A symlinked conversation artifact is
  deleted by unlinking the link itself; its target is never touched. A
  missing database is never created. These host-side steps need `python3`.
- Press `c` to resume the most recent conversation via `--continue`, or `q` to
  cancel.

### s) Settings
Opens the toggle-and-edit sub-menu for the `AI_SANDBOX_*` sandbox flags and
the **Account profile** (`AGY_ACCOUNT`) under the "Account" header.
Choices persist per-workdir via the same auto-save/auto-load mechanism as
`c) Clear` below.

### c) Clear saved settings for this workdir
Removes the Antigravity wrapper's auto-saved settings preset for the current
directory (`<hash>-agy.env`; see the Claude wrapper help for the file
layout), resetting the menu to catalog defaults on the next open. Each
wrapper keeps its own per-workdir file, so the Claude and Codex wrappers'
settings for the same directory are not affected.

### h) Help
Shows this help document.

## Permissions inside the sandbox

Because the OS sandbox (bubblewrap on Linux, Seatbelt on macOS) already
confines filesystem writes to `WORKDIR`, `~/.gemini`, and `/tmp`, the wrapper
grants `agy` full autonomy inside the sandbox boundary:

- Passes `--dangerously-skip-permissions` on the command line. Current
  `agy` has no `--settings` flag, so the wrapper passes no session
  settings.

The wrapper never creates or edits `<profile>/antigravity-cli/settings.json`
(it is read-only inside the sandbox): your own settings there still apply,
and `agy` launched outside the wrapper keeps your normal permission
prompts. Sessions in different working directories can run in parallel.

The profile's persistent controls (that `settings.json`, hooks, MCP
config, rules, workflows, plugins, skills and prompt files; see
`AI_SANDBOX_ALLOW_SETTINGS` in the general help) are read-only inside the
sandbox. A symlinked one (e.g. a dotfiles-managed `settings.json`) refuses
the launch, because the link itself could still be replaced: make it a
regular file, or set `AI_SANDBOX_ALLOW_SETTINGS=1` to leave the controls
writable.

## Account switching

Multi-account credential profiles let you keep separate `~/.gemini-<name>/`
directories (each with its own OAuth token, conversation history, and
settings) and switch between them without logging in again.

- Press `s) Settings`, find **Account profile**, and type a profile name,
  or `private` to reset to the default (unsuffixed `~/.gemini`).
- A profile name may contain only letters, digits, `-` and `_`, and must
  match an existing `~/.gemini-<name>/` directory — the wrapper does not
  create named profiles. An unknown name fails with an error listing the
  profiles it found. Create one with e.g. `mkdir ~/.gemini-work`, then log
  in once from a wrapper session using that profile.
- For the default account the wrapper creates `~/.gemini` if missing, and
  refuses to launch if `~/.gemini` is a non-directory. Any profile dir that
  is a symlink must resolve inside `$HOME` and outside credential dirs
  (`~/.ssh`, `~/.gnupg`, `~/.aws`, ...), or the launch is refused.
- Non-interactive launches respect `AGY_ACCOUNT=<name>` from the
  environment, or fall back to the workdir's saved preset.

The wrapper makes `~/.gemini-<name>` appear as `~/.gemini` inside the sandbox
(bubblewrap `--bind SRC DST`), so Antigravity sees its usual config path.
<!-- os:darwin -->

**macOS limitation:** sandbox-exec has no bind-mount remapping, so a named
profile cannot appear as `~/.gemini`. The wrapper refuses a named
`AGY_ACCOUNT` on macOS (from the environment, a saved preset or the
Settings menu) with an error before skills are synced or Antigravity
starts. Use `AGY_ACCOUNT=private` (or leave it unset) on macOS; named account profiles work on Linux only (same as the
Claude and Codex wrappers).
<!-- os:end -->

## Also shared with the Claude and Codex wrappers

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
