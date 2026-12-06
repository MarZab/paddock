---
id: PAD-163
title: 'Use sbx port ls, publish and unpublish instead of the deprecated sbx ports'
status: To Do
assignee: []
created_date: '2026-12-06 16:53'
labels: []
dependencies: []
type: chore
ordinal: 175000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx 0.54 added `sbx port ls <SANDBOX>`, `sbx port publish <SANDBOX> [HOST_IP:]HOST_PORT:SANDBOX_PORT` and `sbx port unpublish <SANDBOX> SANDBOX_PORT | HOST_PORT:SANDBOX_PORT`. The old `sbx ports` still answers on 0.55.0 but prints "warning: sbx ports is deprecated and will be removed in a future release" on stderr at every call. Paddock calls it in three places: `SbxService.ports` (`ports N --json`) and `ProjectRunner.publish` / `unpublish` (`ports N --publish|--unpublish`). The new commands do not exist on 0.51, Paddock's minimum, so the minimum has to rise or both forms be supported. Capture the new commands' JSON and errors on the Mac before changing a parser (fixtures first). Release notes also say: `sbx port ls` shows mappings kept by stopped sandboxes as inactive, IPv6 host addresses are bracketed in list output, and a sandbox rejects a mapping that overlaps an existing binding on the same host port.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Paddock lists, publishes and unpublishes ports with `sbx port` and no call prints the deprecation warning
- [ ] #2 Fixtures of `sbx port ls --json` (active, inactive, IPv6) are captured and decoded in tests
- [ ] #3 Inactive mappings and bracketed IPv6 addresses show correctly in the Ports table
- [ ] #4 A refused overlapping mapping gives the operator a message that names the conflict
- [ ] #5 The minimum sbx version, README and docs match what the new commands need
<!-- AC:END -->
