---
id: PAD-164
title: 'Research: which sbx 0.53 to 0.55 features Paddock should use'
status: In Progress
assignee: []
created_date: '2026-12-06 16:56'
labels: []
dependencies: []
references:
  - 'https://github.com/docker/sbx-releases/releases'
type: spike
ordinal: 176000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx went from 0.51 to 0.55.0 (release notes: github.com/docker/sbx-releases, 0.52 was skipped). Several new commands touch things Paddock already shows, and none has a fixture yet, so nothing can be built before their output is captured on the Mac (`mise run capture:cli readonly` now records their help and read-only output). Candidates, by the Paddock page they would land on: Templates: `sbx df` (image, container and volume disk use, reclaimable space) and `sbx template prune --dry-run` (preview and remove unused images; Paddock removes templates one by one today), `sbx template ls --all --digests` (untagged images). Ports: `sbx port ls` with inactive mappings of stopped sandboxes (PAD-163 covers the command move). Network: `sbx policy check network` names the rule that allowed a host. System/Log: `sbx daemon logs --tail/--follow` (Paddock reads the log file path from `sbx daemon status`), `sbx diagnose --format json` with stable check ids, the daemon state "starting" apart from stopped. Info: `sbx inspect --json` (sandbox id, creation time, MCP mode). Create: `--page-size 4k|16k` for a guest, `--no-progress` on exec and run. Sandboxd socket API 0.58: `/sandbox` carries `host_mounts`, `mounts` and `ports` (PAD-19). Settings an operator may want surfaced: `clone.originFromSource` (a clone-mode sandbox fetches host commits with git fetch origin), `claude.chrome`, `mounts.allowSensitiveState`, `egress.stalledConnectionTimeoutSeconds`. Behavior changes Paddock should explain rather than use: sbx refuses mounts overlapping its own state or credential folders, refuses overlapping port bindings, and may ask again for kit permissions after the upgrade.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Help and read-only output of the new commands are captured on the Mac with sbx 0.55
- [ ] #2 Each candidate is decided with the operator: build (with its own ticket), defer, or drop, with the reason noted here
- [ ] #3 Every candidate chosen to build has a ticket with acceptance criteria and names its fixtures
<!-- AC:END -->
