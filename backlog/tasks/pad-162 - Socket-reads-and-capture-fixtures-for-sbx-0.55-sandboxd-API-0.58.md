---
id: PAD-162
title: Socket reads and capture fixtures for sbx 0.55 (sandboxd API 0.58)
status: Done
assignee: []
created_date: '2026-12-06 16:53'
updated_date: '2026-12-06 16:54'
labels: []
dependencies: []
type: chore
ordinal: 174000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx was updated to 0.55.0 on 2026-12-06; its daemon reports API 0.58.0. Paddock reads from sandboxd's socket only for captured API versions (0.42, 0.49), so every read fell back to the CLI. `mise run capture:fixtures` also failed on the new captures: `sbx ls` lists sbx-kit-builder without workspaces and every sandbox with mounts, the socket capture holds terminal bytes that `splitlines()` breaks at, sbx now lists with `GET /sandbox?include_unusable=true`, and `/sandbox` entries carry a `mounts` map with host folders. The CLI shapes of 0.55 (ls, version, daemon status, policy ls/log/approval ls, ports, template ls, settings, events, llmman) decode with the current models (checked 2026-12-06 against `mise run capture:cli readonly`). Not exercised by any capture yet: kit permission re-confirmation at create (0.54), the overlapping-port and sensitive-folder refusals (0.55), and the daemon state while it is still starting.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 `mise run capture:fixtures` runs on captures from sbx 0.55 and leaves no home path in what it writes
- [x] #2 Sanitized socket answers of API 0.58 are fixtures next to sbx output for the same requests
- [x] #3 SandboxdReads accepts API 0.58 and its sandboxes, rules, network log and approvals equal the sbx output in tests
- [x] #4 Backlog doc SbxService names API 0.58 and its fixtures
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Fix fixtures.py for the 0.55 shapes. 2. Generate sandboxd/0.58 from the proxy --swap capture of 2026-12-06. 3. Add 0.58 to SandboxdReads.supportedAPIVersions and the tests. 4. Doc and changelog.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
The sandbox list: sbx 0.55 asks GET /sandbox?include_unusable=true, Paddock still asks GET /sandbox; both gave the same 13 sandboxes in the capture of 2026-12-06. API 0.58 /sandbox entries also carry host_mounts and a mounts map (kit host mounts), which Paddock does not map (mounts still come from sbx ls).
<!-- SECTION:NOTES:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
fixtures.py runs on sbx 0.55 captures: a sandbox without workspaces (sbx-kit-builder) keeps that shape, the mounts of sbx ls and the mounts map of /sandbox are sanitized, the traffic file is split on newlines only, and the list answer is taken from ?include_unusable=true when sbx sent that. New fixtures sandboxd/0.58 from the proxy --swap capture of 2026-12-06 (sbx 0.55.0, API 0.58.0); SandboxdReads accepts 0.58 and its sandboxes, rules, network log and approvals equal the sbx output (SandboxdTests, three API versions). mise run test and mise run lint pass in the sandbox. The sbx and llmman fixtures were left as they are: regenerating them from a current Mac breaks tests that assert on their content, and that run left a real name in template-ls.json, which the leftover check does not catch. Follow-ups: PAD-163 (sbx port); not exercised on 0.55: kit permission re-confirmation at create, overlapping-port and sensitive-folder refusals, the daemon starting state.
<!-- SECTION:FINAL_SUMMARY:END -->
