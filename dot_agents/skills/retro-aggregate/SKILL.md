---
name: retro-aggregate
description: >
  Merge session retros from many sessions into one ranked, decidable
  backlog of skill / memory changes, then apply the approved ones.
  Finds each session's retro (saved file or transcript), gets a
  missing retro run in a live session, dedupes and scores proposals,
  verifies their status against current skill and memory files, and
  renders one table with a problem column for decisions. After
  approval, applies changes on fresh branches (from a sandbox: leaves
  skill patches in the shared AI folder for the host) and hands off to
  skill-sync. Trigger: /retro-aggregate, "aggregate retros", "batched
  retro", "weekly retro", "retro sessions with <prefix>", "sessions
  pending retro", "merge retro proposals".
---

# Retro Aggregate

Turn many per-session retros into one backlog the user can decide on
row by row, then carry out those decisions. The per-session report and
its file format belong to `session-retro`; this skill only reads that
contract (`$AI_SHARED_DIR/retros/*.md` and `<agent home>/retros/*.md`,
frontmatter `proposals[]`, `aggregated:`).

**Shared AI folder.** `$AI_SHARED_DIR` (set by the sandbox wrapper,
default `~/.ai-shared`; on the host with the variable unset, use
`~/.ai-shared` if it exists) is a plain read-write folder that survives
sandboxed sessions: `retros/` holds their reports, `skill-patches/`
holds skill changes a sandbox could not commit. Never run git inside
it.

Do **not** auto-invoke. The user decides when to aggregate.

## 1. Collect

On the host, first list pending skill patches (`skill-patches/*/` of
the shared folder, not `applied/`) with their README summary and offer
to apply them (step 5, "Pending skill patches").

Saved retros are read from the shared folder's `retros/` and from every
readable `~/.*/retros/` (which also matches `~/.ai-shared/retros/`; read
each file once). Input, first match wins:

- Named files → those.
- `since <date>` → saved retros with `date` ≥ it.
- Session titles or a title prefix (e.g. `[retro]`) → one entry per
  session. List live sessions with the client's session list, then
  match titles in transcripts (Claude Code:
  `~/.claude/projects/*/*.jsonl`, `custom-title` entries).
- Default → saved retros without an `aggregated:` field.

For every session, report one status **before** proposing anything:

| Status | Meaning | Action |
|---|---|---|
| saved | retro file exists | read it |
| in transcript | retro output in transcript, no file | extract it; save it later (step 6) |
| missing, live | no retro, session still running | ask that session to run and save `session-retro`, then wait for its reply |
| missing, closed | no retro, session gone | report it; skip |

Never offer to re-run a retro that already ran. A transcript contains
the `session-retro` skill text itself, so detect the retro by the
assistant's own output (its "What went well" heading), not by the
heading text anywhere in the file.

## 2. Merge and score

1. Collect every proposal, deduping items that ask for the same change
   in different words.
2. Per item: stable row id, target (skill / memory / new skill),
   concrete change, **problem** (the user intervention that caused it,
   in one line), sessions that raised it, severity H/M/L,
   score = count × weight (H=3, M=2, L=1).
3. Choose the target with the `session-retro` rule: process rules go to
   skills, personal or environment facts go to memory (preferring the
   provider-agnostic `second-brain` at
   `${HERMES_SECOND_BRAIN_DIR:-$HOME/.hermes/second-brain}` (`RULES.md`
   / `INDEX.md`) over provider-specific `MEMORY.md` in every session).
   Retarget a proposal when its retro picked memory for a process rule,
   or provider-specific `MEMORY.md` for a shared environment/project fact.

## 3. Verify status

Grep each target SKILL.md / memory (checking `second-brain` first, then
provider-specific `MEMORY.md`) for the proposed text. Status is
one of `open`, `partial` (e.g. in memory but not in the skill),
`applied`, or `cannot verify`.

- Never trust an `applied` claim without the text being present.
- If the target skill is not found locally (it may live in a repo
  only the originating session can reach), ask the originating live
  session to locate and verify it. Use `cannot verify` only when no
  such session exists.
- Flag conflicts: proposals that contradict each other, and memories
  that contradict a skill. The later user rule wins, but ask the user
  when the conflict touches a rule they set.

## 4. Render

One table sorted by score:

`# | score | sev | change | problem | target | sessions | status`

Then:

- **Conflicts**, each with the options. When the user already stated
  a rule on the point in this session, that rule is the default
  option; do not recommend against it.
- **Cannot verify**, with what is needed.
- Ask for a decision per row id: approve / decline / modify / need
  details.

For "need details", answer per row: what happened in the source
session (quote the intervention), the current skill text if any, the
proposed change, and a recommendation (approve, decline, or retarget).

Write every change and problem in plain terms. Do not copy a term from
a source session that the user would need context to decode (an
internal nickname, "the auto check"): explain it, or ask the
originating session what it means.

## 5. Apply (only approved rows)

- **Where.** Edit the skill's source repo, not only the installed
  copy. Fetch first, then branch from the latest `origin/<default>`
  (use a worktree inside the repo if the user's checkout is dirty).
  Never build on a stale local clone. Install the result afterwards.
- **Repo visibility.** Never put organisation-specific rules into a
  public repo. Retarget them, or ask.
- **Repos you can't reach.** Send the change to the originating
  session, or to the session the user names. Include the problem, the
  exact change, and "branch from latest origin, wait for the user's
  approval before any write".
- **One home per rule.** Before writing a rule, grep every target
  skill for an existing copy. Give the rule one home and turn the other
  copies into one-line pointers. Company skills never point to private
  skills the team does not have.
- **Subagent briefs.** One brief per skill / file set. Before
  dispatching, map **every** approved row id to a brief, and after
  dispatch check that each row id comes back as landed.
- **Review.** Review subagent results against the user's exact
  wording. A subagent may read a rule more broadly than the user
  meant (e.g. turn a target rule into an approval exception).
  Diff every hunk for changed facts: never alter a quoted real example
  (test case, version, observed behaviour), and trace every new factual
  claim to a source. Revert any claim with no source.
- **Shared-repo hygiene.** No personal paths or memory-file
  references. SKILL.md text stays product-neutral; product names and
  product facts go to a REFERENCE.md next to it. Follow the file's character set convention. Bump plugin
  versions where installs depend on them.
- **Blocked writes** (sandbox / permissions: the source repo is not
  writable or git cannot commit): with a writable `$AI_SHARED_DIR`,
  write one patch dir per skill,
  `$AI_SHARED_DIR/skill-patches/<YYYY-MM-DD>-<skill>/`, holding the
  edited full copy of the skill (`<skill>/`), `patch.diff` (unified
  diff from the copy you read, paths relative to the source repo root,
  e.g. `a/dot_agents/skills/<skill>/SKILL.md`), and `README.md`: skill,
  source repo (path, remote, default branch), the base you diffed
  against, row ids with change and problem, and the retro files. Tell
  the user to run `/retro-aggregate` on the host to apply and commit
  it. Without the shared folder, stage the edits in the scratchpad and
  give the user one copy command. Don't try other routes around the
  block.
- **Pending skill patches** (host only, user approval per patch): show
  the README and `patch.diff`. Refuse a patch dir that contains
  symlinks (`find <dir> -type l`). In the source repo fetch, branch
  from the latest `origin/<default>` (worktree if the checkout is
  dirty), `git apply --check` then `git apply patch.diff`; if it no
  longer applies, merge from the full copy by hand and show the result.
  Then move the patch dir to `skill-patches/applied/` and add the
  branch name to its README. Commit only when the user asks.
- **Memory.** Persist approved memory proposals to the provider-agnostic
  `second-brain` (`${HERMES_SECOND_BRAIN_DIR:-$HOME/.hermes/second-brain}`,
  updating its `INDEX.md` and `log.md` per `RULES.md`) rather than
  provider-specific `MEMORY.md`. When a rule moves into a skill, delete
  or slim the memories that held it, and repoint links to them.

Then hand off to `skill-sync` (commit / MR) when the user asks. Never
commit, push, or open an MR without the user's explicit request.

## 6. Close

- Save each retro that existed only in a transcript as a file, using
  the `session-retro` format.
- Set each proposal's `status` from the user's decisions.
- Add `aggregated: <YYYY-MM-DD>` to every input file.
- Report what remains: unapplied rows, uncommitted branches, and
  pending replies from other sessions.

## What This Skill Does Not Do

- Does not write the per-session retro; `session-retro` does.
- Never applies, commits, or pushes without the user's decision.
- Never asks another session to do something this session was
  denied permission to do.
