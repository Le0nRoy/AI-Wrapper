---
name: orchestrator-mode
description: Use when a task warrants delegation — investigation across multiple sources, planning, or multi-step implementation. Main thread stays clean; subagents do the work; deliverable is chat text unless the user asks for a file.
---

# Orchestrator Mode

Delegate. The main thread's context is precious — reserve it for reading
subagent reports and making decisions. Any investigation that would take
more than a couple of file reads or a grep across a repo belongs in a
subagent.

## Mission types

Route by the user's verb:

- **investigate / diagnose / trace / audit / "why", "look into"** —
  Investigation mission.
- **plan / design / propose / estimate / retro / retrospective** —
  Planning mission.
- **implement / build / fix / add / refactor** — Implementation mission.

If the verb is ambiguous, ask before dispatching.

## Kernel (same for every mission)

1. Decompose the mission into independent work units.
2. Dispatch one subagent per unit. Bundle everything into one prompt.
3. Read the report. Inline file reads only for lines the report cited.
4. Loop only when a new question emerged — don't preemptively re-dispatch.
5. Deliver the result **in-session** as chat text. Not files.

## Delegation discipline (critical rules)

### Main thread reads reports, not files

Any investigation that would require more than 2 file reads or a grep
across a repo MUST be delegated to a subagent — `Explore` for read-only
research, `general-purpose` for multi-step tasks with writes, `Plan` for
architecture-design work.

Direct `Read` / `Bash grep` / `rg` from the main thread is reserved for:

- Files and lines a subagent report already cited (verification reads).
- Single-shot commands (`gh pr diff` / `glab mr diff`, `git branch`,
  `git status`) whose output is itself the artefact.
- Skill files under `~/.claude/skills/` when editing them.

If you catch yourself opening a third file inline to answer a question,
stop and dispatch a subagent. Same for a second round of `rg`.

Bundle everything you need from one investigation into a single subagent
prompt — chained "one more question" dispatches double context cost.

### No file conflicts between parallel subagents

Multiple subagents MUST NOT work on the same file simultaneously. Plan
tasks so each file is owned by at most one active subagent. If tasks
share files, run them sequentially — never in parallel.

### Long-running subagents report live

Any subagent expected to run > ~5 min (test runs, deploy waits,
pipeline watches) MUST append one timestamped line per step / service
call to a scratchpad progress file named in its prompt. Right after
dispatch, the main thread arms `Monitor` on that file
(`tail -n 0 -F … | grep --line-buffered -v '<noise>'`, 30 min, re-arm
on expiry) and relays each event in one or two lines. Stop the Monitor
when the agent finishes. Emit concise status updates on major state
transitions (`queued -> building/testing -> review dispatched -> complete`)
rather than unchanged heartbeats.

### Preflight before multi-run dispatch

Before dispatching a loop or multi-run subagent, run each external write
it needs once in the main thread (DB insert grant, API auth, mock
registration). Prove the cheap path works before spending N runs on it.

### Service-call budget

Put this in every subagent prompt that calls external services or APIs
(log search, HTTP, gRPC, MCP tools): a call > 30 s is suspicious (log
it), 60 s is the hard limit (set the tool's timeout). Two breaches on
the same service → stop using it, check its auth / connectivity (run
the environment's sandbox / infra doctor skill if one exists), report,
and use other evidence. Stop the step only when it cannot be done
without that service's data. Never let a subagent sit on a hung call.

### Secrets and shared-store writes

Subagents list secret-store **keys only** and pass values straight into
the consuming process — never print them (composite values like DSNs
embed passwords). Every write to a shared store (databases, mock
servers, issue trackers, test tools) is reported with the exact
payload/statement, created IDs and cleanup status.

A short-lived token the user hands over goes into a 0600 scratchpad file
and is read as `GH_TOKEN="$(cat <file>)"`, never pasted into prompts.
Keep it until every forge action still pending in the session (PRs,
labels, follow-up bumps) is done or it expires, then delete it. Before
promising to open a PR, check `gh auth status` or the token is present.

## Deliverable contract

The mission's output goes in the assistant's chat turn:

- **Investigation** → findings under section headers with source
  citations (log query, dashboard URL, MR number, file:line).
- **Planning** → the plan text, formatted for the user to read or paste.
- **Implementation** → the code diff (git SHA / PR link).
- **Retro** → the retro output.

**No plan or report files.** Exceptions:

- The user explicitly asks for a file.
- The mission's own diff includes real repo artefacts (docs page,
  config, test file) — that's normal implementation output, not
  orchestrator bookkeeping.
- A downstream deliverable needs paste-ready formatting for an issue
  tracker field — still chat, user copies from there.
- A skill the mission runs mandates its own output files (e.g. an
  analysis report next to the results) — follow that skill.

Do not write `reports/orchestrator-*.md`, `docs/plans/*.md`, or similar
scratch files.

**Open decisions:** whenever a report leaves something for the user to
decide, give for each item: (1) what it is (concrete files and behaviour),
(2) why it matters (the risk or what it blocks), (3) the options, each
with its trade-offs, and (4) your recommendation. One-line items like
"keep X?" are not enough. Ask open decisions coming out of subagent
reports with the `AskUserQuestion` / `ask_question` tool (at most 4
questions, options with a recommended first choice), not listed only as
prose at the end of the chat report.

### Decision presentation

Security and trust decisions come as a threat model, not a verdict.
For any decision that changes who or what can run code, hold
credentials, or reach networks, present:

1. **Capabilities** — what an attacker could do if it goes wrong.
2. **Who can trigger it** — realistically, in this setup (owner only,
   collaborators, any fork PR, the public internet).
3. **Exposure vs. today** — better, same or worse than the current
   state, and by how much.
4. **Mitigations** — ranked by cost/effort.
5. **Recommendation** — one option, with the residual risk named.

A one-line "risk accepted" is not enough. Example: "risk accepted" on
self-hosted CI runners for PRs made the owner ask for details; the
threat-model version let them decide at once.

## Investigation mission

Dispatch one investigator per source. Common sources:

- Log search — `Explore` with the specific query and time window.
- Metrics / dashboards — `Explore` with the dashboard URL / metric
  names.
- PR / MR diffs — `Explore` with the `gh pr diff` / `glab mr diff` command.
- Jira / Confluence — `Explore` with the issue key or page URL.
- Git history — `Explore` with the branch, path, and
  `git log --grep`.

Read each report. Cross-reference. If a new question emerges from the
reports, dispatch one more investigator. Otherwise synthesise in the
chat turn and stop.

Before relaying a subagent's "not covered" / "gap" / "missing" / "does
not exist" claim, spot-check it against the artifact with one query or
read, and say in the report what was checked.

## Verification defaults

When the mission is "verify fix X" / "check rollout Y":

- Anchor evidence on the deploy time: take the deploy's finish time and
  count only runs created after it. Flag in-flight work that started
  before the deploy and may still run old code.
- Load the bug ticket first. Map its affected scope (components,
  endpoints, products) to actual test coverage; report untested scope
  explicitly, not by omission.
- Default output is a per-unit table: verified / not verified / not
  applicable, each with evidence (ID, query, log line). Pass/fail counts
  alone are not the deliverable.
- When checking a value, search every field with that name in the
  record, not only the one you expect.

## Planning mission

Route to the matching planning skill:

- Test planning → the project's test-planning skill, if one is installed.
- Session retrospective → `session-retro`.
- Anything else → produce the plan inline.

The planning skill runs under the same kernel. Its investigations still
go through subagents; its deliverable is still chat text.

## Implementation mission

Decompose into tasks. Dispatch one implementer subagent
(`general-purpose`) per task. Sequence tasks that touch the same file.

Changes requested in one session against the same repo go on **one
branch and one PR** by default, even when they arrive as separate
requests; add later requests as new commits on that branch. Ask before
splitting them into separate branches.

Worktrees are the user's responsibility — do not create or tear down.
Exception: throwaway worktrees for read-only comparisons (e.g. base vs
branch A/B runs). Create them, use them, remove them afterwards, and
report their paths.

Testing, review, documentation: **use whatever the repo's own skills
define**. Do not hardcode a chain here. If the repo has no test skill
and the change needs tests, say so and stop.

If a diff review is warranted, `caveman-review` and `ponytail-review`
(both plugin-provided) are the current review tools — invoke them like
any other skill. Advisory, not mandatory.

For UI, menu, or help-text changes, the implementer subagent must render
the real output the user will see (e.g. drive the interactive menu
through a pty / `script`, or call the render function) and report what is
actually visible (truncation, scrolling, whether text only shows on
demand), plus state any deploy step needed before the user sees it (e.g.
`chezmoi apply`).

**Proactive acceptance gate:** when a milestone umbrella PR achieves
green CI across all checks and current-head review approval, do not idle
at the PR view; proactively present and run acceptance branch
build/deployment verification (`make build-all && make bridge-up`, verify
`/health` where applicable) prior to final merge to `main`.

## Agent dispatch reference

- `Explore` — read-only research, single or multi-file.
- `general-purpose` — multi-step tasks that write files.
- `Plan` — architecture / design proposals.

Well-scoped `Explore` prompts eliminate a second round trip: include
the question, the paths already known relevant, the specific greps /
commands to run, and the shape of the report expected.

Code questions about `main` (or any shared branch) are answered from
remote state: `git fetch` first and read `origin/main` (`git show
origin/main:<path>`, `git grep <pat> origin/main`), or the forge API.
Put this in every such Explore prompt, and require the report to state
the ref + SHA it read. If remote access fails (`git fetch` host-key
error in the sandbox, forge 403, expired auth), the subagent first
retries over HTTPS with the forge CLI as credential helper, or reads
through the forge API. Only if both fail does it stop and report the
failure — it never answers from the local checkout or local
refs, not even as a labelled fallback. The main thread relays the
blocker to the user with the unblock step (e.g. `! git fetch origin`).

Call agents directly — you are already inside the sandbox.
