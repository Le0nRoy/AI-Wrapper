---
name: retro-aggregate
description: >
  Periodic (about monthly) pass over the session-retro fix ledger.
  Counts retros that never reached the ledger (older files, retros
  only in a transcript), verifies open / ready rows against current
  skill and memory files, renders one table for decisions, applies the
  approved changes on fresh branches (from a sandbox: leaves skill
  patches in the shared AI folder for the host), promotes hot-applied
  rows to
  their source repo, and writes final statuses back to the ledger.
  session-retro counts fixes per session and may hot-apply a ready row
  on the user's yes; this skill is the periodic review of everything
  that accumulated. Trigger: /retro-aggregate, "aggregate retros",
  "batched retro", "weekly retro", "monthly retro", "ledger pass",
  "review the ledger", "retro sessions with <prefix>", "sessions
  pending retro", "merge retro proposals".
---

# Retro Aggregate

Review the cross-session fix ledger with the user row by row, then
carry out the decisions. The retro file format and the ledger
(columns, Count / Score / Ready / Stale / Helped-Misled rules,
statuses) are defined in `session-retro` (Saving the Report, Ledger);
this skill follows those rules and does not restate them. Retro files
are `$AI_SHARED_DIR/retros/*.md` and `<agent home>/retros/*.md`; the
ledger is `<agent home>/retros/ledger.md`.

**Shared AI folder.** `$AI_SHARED_DIR` (set by the sandbox wrapper,
default `~/.ai-shared`; on the host with the variable unset, use
`~/.ai-shared` if it exists) is a plain read-write folder that survives
sandboxed sessions: `retros/` holds their reports, `skill-patches/`
holds skill changes a sandbox could not commit. Never run git inside
it.

Do **not** auto-invoke. Run on demand, intended about monthly.

## 1. Backfill

On the host, first list pending skill patches (`skill-patches/*/` of
the shared folder, not `applied/`) with their README summary and offer
to apply them (step 4, "Pending skill patches").

Count into the ledger every retro that has no `aggregated:` field and
whose proposals lack `ledger_id` (retros written before the ledger, or
never counted). Sources:

- Saved files in the shared folder's `retros/` and in every readable
  `~/.*/retros/` (which also matches `~/.ai-shared/retros/`; read each
  file once).
- Retros that exist only in a session transcript (Claude Code:
  `~/.claude/projects/*/*.jsonl`; match session titles via
  `custom-title` entries when the user names sessions or a prefix such
  as `[retro]`). A transcript contains the `session-retro` skill text
  itself, so detect the retro by the assistant's own output (its "What
  went well" heading), not by the heading text anywhere in the file.
  Save each such retro as a file in the `session-retro` format first.

Named files or `since <date>` narrow the input. Sessions the user named
that have no retro: report them as "no retro yet"; never re-run a retro
that already ran.

Per proposal, apply `session-retro` Ledger step 1 (Count) and write the
row `ID` back as the proposal's `ledger_id` (a single ID or a list of
IDs; read both forms). A proposal whose `status` is `applied` or
`rejected` creates or matches its row with that ledger status
(`applied` → verify in step 2) instead of counting as an open vote.
Older statuses: `skipped` and `deferred` count as a normal vote and the
row stays `open`; `declined` maps like `rejected`. Then apply Ledger
step 4 (Stale) to the whole ledger.

## 2. Verify

For each `open` / `ready` row and each applied row flagged for revert
review, grep the target SKILL.md / memory (`MEMORY.md`) for the change.
Result: `open`, `partial` (e.g. in memory but not in the skill),
`applied`, or `cannot verify`.

- Never trust an `applied` claim without the text being present.
- Already applied → set the ledger Status to `committed` if the text is
  in the source repo, `applied-installed` if only in the installed copy.
- A target skill not found locally (its repo may be reachable only from
  the originating session) → `cannot verify`, with what is needed.
- Flag conflicts: rows that contradict each other, and memories that
  contradict a skill. The later user rule wins, but ask the user when
  the conflict touches a rule they set.

## 3. Render

One table: rows with status `open` / `ready` sorted by Score, then
Count; then applied rows flagged for revert review; then rows that just
went `stale`.

`ID | Score | Count | Sev | Target | Change | Root cause | Status | verify`

Then:

- **Conflicts**, each with the options. When the user already stated
  a rule on the point in this session, that rule is the default
  option; do not recommend against it.
- **Cannot verify**, with what is needed.
- Ask for a decision per row ID: approve / decline / modify / defer /
  need details. Score, Count and Sev are inputs to the user's
  judgement; a low-score row can still be approved.

For "need details", answer per row: what happened in the source
sessions (quote the intervention from `Evidence`), the current skill
text if any, the proposed change, and a recommendation (approve,
decline, or retarget).

Write every change and root cause in plain terms. Do not copy a term
from a source session that the user would need context to decode (an
internal nickname, "the auto check"): explain it.

Decline → `rejected`. Defer → status unchanged. Modify → apply the
modified change.

## 4. Apply (approved rows, plus `applied-installed` rows to promote)

Choose the target with the `session-retro` rule: process rules go to
skills, personal or environment facts go to memory. Retarget a row
when it picked memory for a process rule.

- **Where.** Edit the skill's source repo, not only the installed
  copy. Fetch first, then branch from the latest `origin/<default>`
  (use a worktree inside the repo if the user's checkout is dirty).
  Never build on a stale local clone. Install the result afterwards.
  `applied-installed` rows go to the source repo the same way.
- **Repo visibility.** Route each change by the `session-retro` rule
  (Routing a skill fix); retarget a row that picked the wrong repo, or
  ask.
- **Repos you can't reach.** Send the change to the originating
  session, or to the session the user names. Include the root cause,
  the exact change, and "branch from latest origin, wait for the
  user's approval before any write".
- **One home per rule.** Before writing a rule, grep every target
  skill for an existing copy. Give the rule one home and turn the other
  copies into one-line pointers. Company skills never point to private
  skills the team does not have.
- **Subagent briefs.** One brief per skill / file set. Before
  dispatching, map **every** approved row ID to a brief, and after
  dispatch check that each row ID comes back as landed.
- **Review.** Review subagent results against the user's exact
  wording. A subagent may read a rule more broadly than the user
  meant (e.g. turn a target rule into an approval exception).
  Diff every hunk for changed facts: never alter a quoted real example
  (test case, version, observed behaviour), and trace every new factual
  claim to a source. Revert any claim with no source.
- **Shared-repo hygiene.** No personal paths or memory-file
  references. SKILL.md text stays product-neutral; product names and
  product facts go to a REFERENCE.md next to it. Follow the file's
  character set convention. Bump plugin versions where installs depend
  on them.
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
- **Memory.** Persist approved memory rows to provider memory
  (`MEMORY.md`). When a rule moves into a skill, delete or slim the
  memories that held it, and repoint links to them.

Then hand off to `skill-sync` (commit / MR) when the user asks. Never
commit, push, or open an MR without the user's explicit request.

## 5. Close

- Re-read the ledger right before writing (sessions write to it
  concurrently), then write the final statuses: `rejected`,
  `applied-installed`, `committed` once in the source repo.
- Add `aggregated: <YYYY-MM-DD>` to every backfilled retro file.
- Report what remains: deferred and `open` rows, uncommitted branches,
  `applied-installed` rows not yet in a source repo, pending replies
  from other sessions.
- Mention the `ledger-git-staging` row when it is due (about a month
  after its `Last seen`).

## What This Skill Does Not Do

- Does not write the per-session retro; `session-retro` does.
- Never applies, commits, or pushes without the user's decision.
- Never deletes ledger rows.
- Never asks another session to do something this session was
  denied permission to do.
