---
id: PAD-169
title: Socket reads with sbx 0.57 (sandboxd API 0.68)
status: Done
assignee:
  - '@claude'
created_date: '2026-12-16 20:37'
updated_date: '2026-12-16 20:37'
labels: []
dependencies: []
references:
  - PAD-162
type: feature
ordinal: 181000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx 0.57.0 reports sandboxd API 0.68, which Paddock did not accept, so every read fell back to the CLI. Captured on the Mac 2026-12-16 with mise run capture:socket proxy --swap and capture:fixtures (sandboxd/0.68). Like PAD-162 for 0.58.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 SandboxdReads accepts API 0.68
- [x] #2 The 0.68 fixtures (sanitized) pass the socket-equals-CLI tests
- [x] #3 doc SbxService names 0.68
<!-- AC:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
SandboxdReads accepts API 0.68 (sbx 0.57.0). sandboxd/0.68 fixtures from the 2026-12-16 proxy-swap capture, sanitized (fixtures.py fixes in PAD-168); the socket's sandboxes, rules, log and approvals equal the CLI's output in tests. That capture had no published port, so 0.68 is not checked for ports.
<!-- SECTION:FINAL_SUMMARY:END -->
