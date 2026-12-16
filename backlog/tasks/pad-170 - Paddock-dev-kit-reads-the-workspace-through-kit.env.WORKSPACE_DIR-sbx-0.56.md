---
id: PAD-170
title: >-
  Paddock dev kit reads the workspace through ${{ kit.env.WORKSPACE_DIR }} (sbx
  0.56)
status: In Progress
assignee:
  - '@claude'
created_date: '2026-12-16 20:40'
updated_date: '2026-12-16 20:43'
labels: []
dependencies: []
references:
  - PAD-168
type: chore
ordinal: 182000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx 0.51 refused ${{ kit.env.WORKSPACE_DIR }} in a kit (doc M0 findings), so the repo's dev kit (tools/sandbox/paddock/paddock.yaml) read $WORKSPACE_DIR from the shell in its startup hook. sbx 0.56 sets WORKSPACE_DIR, SANDBOX_NAME, SANDBOX_ID and IS_SANDBOX itself and lets kits read them through ${{ kit.env.NAME }}; Paddock requires 0.56 since PAD-168. The kit schema allows ${{ kit.env.NAME }} in capability config strings, lifecycle commands included.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 The startup hook takes the workspace from ${{ kit.env.WORKSPACE_DIR }}, and the kit's version is bumped
- [ ] #2 On the Mac, mise run sandbox:create --replace builds the kit, and in the sandbox ~/.config/mise/config.toml trusts the workspace's real path and mise install ran
- [ ] #3 doc M0 findings notes that 0.56 lifts the refusal
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
paddock.yaml 0.2.1: the startup hook writes and cds into ${{ kit.env.WORKSPACE_DIR }}. Not yet run on the Mac (AC 2), so the ticket stays In Progress; the M0 findings note waits for that run.
<!-- SECTION:NOTES:END -->
