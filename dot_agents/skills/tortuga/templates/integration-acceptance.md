# Integration acceptance handoff

## Scope

- Umbrella: `OWNER/REPO#NUMBER`
- Integration PR: `URL`
- Exact head: `SHA`
- Included child issues and PRs:
  - `#ISSUE` / `#PR` — `OUTCOME`
- Preserved local configuration included: `YES/NO — DETAILS`

## Automated verification

| Check | Result | Evidence |
|---|---|---|
| Local focused tests | `PASS/FAIL` | `COMMAND OR URL` |
| Local full suite | `PASS/FAIL` | `COMMAND OR URL` |
| Latest-head CI | `PASS/FAIL` | `URL` |
| Current-head review | `APPROVED/BLOCKED` | `URL OR REVIEW ID` |

## Manual acceptance

Run or observe these owner-visible checks before approving merge:

1. `CHECK`
2. `CHECK`

Expected result: `RESULT`

## Risks and deferred work

- Blocking: `NONE OR DETAILS`
- Non-blocking: `NONE OR DETAILS`

## Decision

The integration PR is ready for acceptance testing, not yet authorized to merge.

After testing, explicitly approve or reject merging `URL` at head `SHA`.
