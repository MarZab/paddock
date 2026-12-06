---
id: PAD-19
title: 'Read sandbox mounts, ports, and stats from sandboxd''s socket'
status: In Progress
assignee: []
created_date: '2026-10-25 15:54'
updated_date: '2026-12-06 17:21'
labels:
  - sbx
  - core
milestone: m-3
dependencies: []
priority: low
type: feature
ordinal: 19000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
SandboxdReads does not map runtime_mounts with a value, ports (only empty lists were captured), or stats (sbx's TUI runs a shell one-liner per sandbox through POST /sandbox/N/exec) (doc: SbxService, Fast reads). CPU and memory, which sbx's dashboard shows, are in no JSON captured so far. Capture fixtures with scripts/socket-capture.py first; Paddock sends only GETs.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Fixtures for a sandbox with a mount and published ports are captured over the socket, with typed models and tests
- [ ] #2 The Filesystem page and ports read them from the socket when it is up
- [ ] #3 Whether CPU and memory can be read without POST is decided and written in the SbxService doc
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-06: /sandbox host_mounts and ports are mapped to SbxSandbox.mounts and .ports and equal sbx ls in the 0.49 and 0.58 fixtures (SandboxdTests.sandboxesMatchSbxLs); SbxSandbox.ports also decodes from sbx ls. A ports entry in a shape not captured (an inactive port of a stopped sandbox) makes ports nil, not a failed list. Left: AC 2 (the Ports page and SandboxSnapshot still call sbx ports per sandbox; switching them belongs with PAD-163 once mise run capture:cli ports shows how inactive ports are listed) and AC 3 (stats).

2026-12-06: AC 2 stays open on purpose: sbx ls and /sandbox list only the ports that forward now, not the ones a stopped sandbox keeps (capture:cli ports), so the Ports page keeps asking sbx port ls per sandbox.
<!-- SECTION:NOTES:END -->
