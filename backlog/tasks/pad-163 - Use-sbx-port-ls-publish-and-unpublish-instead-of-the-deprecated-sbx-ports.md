---
id: PAD-163
title: 'Use sbx port ls, publish and unpublish instead of the deprecated sbx ports'
status: In Progress
assignee:
  - '@claude'
created_date: '2026-12-06 16:53'
updated_date: '2026-12-06 17:21'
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
- [x] #1 Paddock lists, publishes and unpublishes ports with `sbx port` and no call prints the deprecation warning
- [x] #2 Fixtures of `sbx port ls --json` (active, inactive, IPv6) are captured and decoded in tests
- [ ] #3 Inactive mappings and bracketed IPv6 addresses show correctly in the Ports table
- [ ] #4 A refused overlapping mapping gives the operator a message that names the conflict
- [x] #5 The minimum sbx version, README and docs match what the new commands need
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-06: not switched yet. mise run capture:cli ports (new phase, throwaway sandbox) records what sbx port publish and unpublish take and print (Paddock passes HOST_IP:HOST_PORT:SANDBOX_PORT; unpublish with a host IP and with ::1 is not documented), how a stopped sandbox lists its kept ports as inactive in sbx port ls, sbx ports and sbx ls, and the overlap refusal. The deprecated sbx ports already asks sandboxd with include_inactive=true, so an inactive entry may fail SbxPort decoding today. Plan after the capture: commands by sbx version (port from 0.54, ports before), so the minimum stays 0.51.

2026-12-06, after mise run capture:cli ports (sbx 0.55.0): port ls/publish/unpublish by sbx version (0.54), the old commands before, so the minimum stays 0.51 and README and CLAUDE.md need no change (AC 5). Finding: a stopped sandbox lists kept ports with inactive: true and without host_ip or host_port where sbx chooses them later; the old SbxPort decoding failed on that, also through the deprecated sbx ports (a stopped sandbox with a kit dashboard port could not be read). Now SbxPortList (active, kept), SandboxSnapshot.keptPorts, PortRow.State.inactive, unpublish by what sbx still knows. sbx ls does not list kept ports. IPv6 addresses are not bracketed in JSON. The overlap refusal reads "port 127.0.0.1:18471/tcp4 is already published to sandbox port 8001"; Paddock shows sbx own text, or names the sandbox that holds or keeps the host port (AC 4: covered by the test aHostPortAStoppedSandboxKeepsNamesIt for another sandbox; a clash inside one sandbox shows sbx text). Left for the Mac: build, stop a sandbox with a published port, see it inactive in the Ports card, remove one, publish one (AC 3, 4).
<!-- SECTION:NOTES:END -->
