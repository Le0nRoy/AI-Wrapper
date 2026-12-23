---
name: session-retro
description: >
  Retro the current conversation from the user's perspective and turn
  the pain points into concrete skill / memory improvement proposals.
  Categorises interactions into what went well (no user clarifications
  needed), what didn't (user had to clarify, correct, redirect, or
  request additional analysis), and notable patterns. For each "didn't
  go well" item, proposes a concrete fix — new skill, update to an
  existing skill, or a memory to save. Saves each report under
  $AI_SHARED_DIR/retros/ when set (else <agent home>/retros/) and counts
  recurring fixes in a cross-session ledger (<agent home>/retros/);
  never modifies skills or memory without the user's yes.
  Cross-session aggregation is the separate `retro-aggregate` skill.
  Trigger: /session-retro, "do a retro", "session retro", "retro this
  session", "retro the <topic> part".
---

# Session Retro

Analyse the conversation that just happened and report where the
assistant carried the load on its own vs. where the user had to
intervene. Turn every intervention into a concrete skill or memory
change the user can act on.

## When to Use This Skill

- User explicitly asks for a retro (`/session-retro`, "do a retro",
  "session retro", "how could we improve here").
- User names a slice ("retro the rebase part") — analyse only that
  slice.
- User asks to aggregate retros across sessions, or names other
  sessions to retro → use the `retro-aggregate` skill instead.

Do **not** auto-invoke. The user decides when to retro.

## Perspective — the measurement

The retro measures the assistant's performance from the **user's**
perspective. The unit of analysis is how much the user had to
intervene to get the outcome they wanted.

- **Good** — user's prompt was sufficient, the assistant executed
  without asking for clarification, additional analysis, or a
  redirect. The user's role after the initial ask was
  approve / confirm / hand-off to the next task.
- **Bad** — the user had to clarify requirements, correct a wrong
  direction, ask for more analysis, redirect the approach, or repeat
  guidance the assistant already had (in this session, in a skill,
  or in memory).
- **Notable** — worth remembering but not cleanly good or bad:
  surprising successes, memory hits/misses, tool failures,
  environmental gotchas, validated non-obvious judgment calls.

An assistant clarifying question counts as a **bad turn** — the user
still had to intervene before the assistant could act. But attribute
the cause honestly:

- **Agent-side gap** — the missing info was inferable from the
  codebase, prior context, an existing skill, or a memory that should
  have fired. Actionable via §4 (new skill, skill update, or memory).
- **User-side prompt gap** — the prompt was genuinely ambiguous or
  missing context the assistant could not have inferred. No skill or
  memory fixes this; record it under §4 as "No action — user-side
  prompt hygiene" with a one-sentence note on what the prompt was
  missing, so the user can spot the pattern themselves.

## Retro Structure

### 1. What went well

Bullets. Each item names the topic (or the turn) and one sentence on
why it went well — what the assistant inferred correctly, executed
without a redirect, or scoped right. Confirming a pattern worth
repeating, not complimenting.

### 2. What didn't go well

Bullets. Each item is a **user intervention**. Format:

- **[topic]** — one sentence describing the intervention.
  **Signal:** what this reveals about a gap (missing skill, stale
  skill, missing memory, wrong default, weak trigger phrasing).

### 3. Notable

Bullets. Anything else worth remembering: memory that fired usefully,
memory that should have fired and didn't, a skill that misfired,
a tool the user had to run themselves because of the sandbox,
long unproductive tangents, validated non-obvious approaches.

### 4. Recommendations

One recommendation **per** §2 bullet. Exactly one of:

- **New skill** — `<name>` · one-line purpose · trigger phrasing it
  should match · specific gap it closes.
- **Update skill** — `<skill-name>` · what to add or change · which
  section of the SKILL.md · the skill's source repo, if known.
- **Save memory** — type (user / feedback / project / reference) ·
  one-line content · why.

**Skill over memory.** A rule about how work is done (a process, a
team convention, a tool recipe) goes into a skill, so agents on other
machines get it too. Save memory only for personal preferences and
facts about this machine or environment.

**Routing a skill fix.** Never put organisation-specific rules
(internal hosts, ticket systems, team names) into a public repo. A
corporate-agnostic fix goes to the generic skills repo. A corporate
fix to a generic skill goes to the company layer's appended
instructions for that skill (an overlay a `setup_skills.d` hook
appends after every install); a corporate fix to a company-owned skill
goes to the company skills repo. Take the repo names from the
`skill-sync` registry (`<agent home>/skill-sync/sources.json`,
`routing`); if none fits, say so. Name the target in the proposal.
- **No action** — one-off that does not generalise, OR a user-side
  prompt hygiene issue (missing info was not inferable). State which
  and why.

Write each recommendation so it can be decided without reopening the
session: name the user intervention behind it (the `problem`).

Recommendations are proposals. This skill does not create or edit
skills or write memory — the user picks which recommendations to
execute and invokes the follow-up work separately. The one exception is
hot-applying a `ready` ledger row on the user's yes (see Ledger).

## Saving the Report

After printing the retro, save it (slug: kebab-case session title or
topic, ≤ 6 words; add `-2` on collision):

1. `$AI_SHARED_DIR` set and a writable directory (the sandbox wrapper's
   shared AI folder, default `~/.ai-shared`; it survives the session) →
   `$AI_SHARED_DIR/retros/<YYYY-MM-DD>-<agent>-<slug>.md`, `<agent>` =
   the client (`claude`, `codex`, `agy`, `copilot`). On the host with
   the variable unset, use `~/.ai-shared/retros/` if that folder exists.
2. Otherwise `<agent home>/retros/<YYYY-MM-DD>-<slug>.md`. `<agent
   home>` is the client's own config dir (`~/.claude`, `~/.codex`, …).
   In a sandbox without the shared folder this file is lost when the
   session closes; say so in the report.

Never run git in the shared folder; it is a plain folder. Tell the user
the path you saved to. `retro-aggregate` reads both locations, so this
file format is the contract between the two skills. Body = the report
as printed. Frontmatter:

```yaml
---
date: 2026-01-31
session_id: <$CLAUDE_SESSION_ID or client equivalent; omit if unknown>
project: <cwd>
title: <session title or topic>
proposals:
  - id: 1
    target: <skill name | memory | new skill>
    change: <one line>
    problem: <one line: the user intervention behind it>
    severity: H|M|L
    status: proposed   # proposed | applied | skipped | rejected
    ledger_id: <ledger row ID> | [<ID>, ...]   # optional; absent in older files
    # a list when one proposal maps to several ledger rows
# aggregated: <YYYY-MM-DD>  -- set by retro-aggregate only on retros it
#   backfills into the ledger, never by this skill; retros counted here
#   don't need it
---
```

Do not ask for a session id. When the user later decides on or applies
a proposal in this session, update its `status` in the file.

## Ledger

`<agent home>/retros/ledger.md` counts each fix across sessions (columns
after agent-rsi). Local only; one table. If missing, create it as:

```markdown
# Retro fix ledger

<!-- Maintained by session-retro. Re-read right before every write.
Type: skill-update | new-skill | memory. Target: skill or memory name.
Sev: highest H/M/L seen. Count: distinct sessions. Score: sum over
distinct sessions of H=3 M=2 L=1. Evidence: retro files / session ids,
newest first, short. Status: open | ready | applied-installed |
committed | rejected | stale | retired <date>: <reason>.
Helped / Misled: sessions where the applied change helped / misfired. -->

| ID | Type | Target | Root cause | Change | Sev | Count | Score | Last seen | Evidence | Status | Helped | Misled |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| ledger-git-staging | memory | session-retro ledger | Ledger is local only: no history, no sync. Review ~1 month after creation | If the ledger process has proven itself, decide whether to move the ledger into a private git repo | L | 0 | 0 | <creation date> | bootstrap | open | 0 | 0 |
```

After saving the report, re-read the ledger (other sessions write to
it), then:

1. **Count.** For each recommendation that is not "No action", find the
   row with the same root cause and target, judged by meaning. Match →
   unless this session's id or retro file is already in `Evidence`, add
   it, bump `Count`, add its weight to `Score`, raise `Sev`, set
   `Last seen`; a `stale` row reopens. No match → new row (stable kebab
   `ID`, `Count` 1, `Score` = its weight). Write the `ID` as the
   proposal's `ledger_id` in the saved report (a list of IDs when the
   proposal maps to several rows).
2. **Score applied rows.** When an `applied-installed` / `committed`
   row's change visibly helped this session (rule followed, problem
   avoided) or misled it (rule misfired, caused a correction), bump
   `Helped` or `Misled` and cite the turn in `Evidence`. Flag the row
   for revert review when `Misled` ≥ `Helped` + 2.
3. **Ready.** A row becomes `ready` at `Score` ≥ 10 or `Count` ≥ 3. For
   each `ready` row, ask the user whether to hot-apply it to the
   installed skill now; never apply without a yes. First check the
   target for installed-vs-source drift with `skill-sync` status mode;
   if `skill-sync` has no registry yet, diff the installed skill directly
   against its source repo copy (default branch, or the branch it was
   installed from) instead of starting onboarding mid-retro. If any skill
   has drifted, propose a branch for the drifted skills
   (`skill-sync` sync mode) before applying. After applying set
   `applied-installed`; set `committed` once the change is in the
   source repo. A no-for-good sets `rejected`.
4. **Stale.** `open` / `ready` rows with no new session in 60 days
   become `stale`. Never delete rows; `rejected`, `retired` and `stale`
   rows stay as history.

When the user marks something "for retro" mid-session, apply step 1 to
the ledger right away, with the session id as evidence.

End the printed report (and the saved one) with a short **Ledger**
section: each row touched as `ID — Count / Score — Status`, then any
`ready` rows and rows flagged for revert review.

## Analysis Approach

Read the whole session (or the named slice) before writing anything.

**Intervention signals** — feed §2:

- "no", "actually", "instead", "not that", "wait"
- "you missed", "you should have", "you forgot"
- "can you also X" arriving *after* an initial answer that should
  have covered X
- "let me clarify", "what I meant was"
- Same question re-asked
- User running the command themselves because the assistant proposed
  wrong syntax or a broken tool
- User saying "check X" for something the assistant should have
  checked

**Success signals** — feed §1:

- No follow-up clarification after a substantive request
- "perfect", "yes exactly", "proceed", "go ahead"
- A non-obvious approach the user accepted without pushback (also
  log under §3 — it's a validated judgment call)

**Notable signals** — feed §3:

- Tool errors the user had to fix themselves (permission / sandbox)
- Memory that fired usefully — a hit worth keeping
- Memory that should have fired and didn't — a miss worth fixing
- Skill invocations that misfired (wrong skill triggered, right
  skill missed)
- Long unproductive tangents

## Scope Rules

- **This session only** unless the user says otherwise. Do not pull
  in previous-session memory to inflate the report.
- If the user names a slice, stay in that slice.
- Every bullet earns its place — cite the topic / turn, don't
  paraphrase vaguely. Aim for ≤ 5 bullets per section unless the
  session genuinely warrants more.
- No gratuitous praise or blame.

## What This Skill Does Not Do

- No commits, no memory writes, and no skill edits except a ledger
  hot-apply the user approved; otherwise it writes only retro reports
  (see "Saving the Report") and the ledger.
- No further codebase investigation — works from the transcript.
- No cross-session work beyond the ledger — that is `retro-aggregate`.
- Does not chain into skill creation. The user does that afterward.
