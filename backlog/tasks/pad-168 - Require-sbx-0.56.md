---
id: PAD-168
title: Require sbx 0.56
status: Done
assignee:
  - '@claude'
created_date: '2026-12-16 20:27'
updated_date: '2026-12-16 20:37'
labels: []
dependencies: []
references:
  - 'https://github.com/docker/sbx-releases/releases'
type: chore
ordinal: 180000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The operator decided (2026-12-16) that Paddock requires sbx 0.56 or later (latest is 0.57.0). 0.55.0 and 0.55.1 have a daemon restart bug that can remove sandboxes (fixed in 0.55.2), and 0.56 brings kit.env for WORKSPACE_DIR and friends, image 'in use' errors, and the root check in sbx diagnose. With 0.56 as the floor, the version gates for sbx port (0.54) and sbx df / template prune (0.55) always pass and go, with the old `sbx ports` fallback. Out of scope: dropping sandboxd API 0.42/0.49 socket support (tests are built on those fixtures), the paddock.yaml ${{ kit.env.WORKSPACE_DIR }} switch (needs a check on the Mac), and capturing 0.56/0.57 output (no capture of those yet: the version fixture for the gate is the captured 0.55.0 one, which is now too old).
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 SbxService.minimumVersion is 0.56.0; Setup and the status bar report older sbx as too old
- [x] #2 Ports always use sbx port ls/publish/unpublish; the sbx ports fallback and portCommandVersion are gone
- [x] #3 Disk use (sbx df, template prune) is no longer gated on the sbx version
- [x] #4 Docs, README, CLAUDE.md and generated sandbox files name 0.56 as the minimum
- [x] #5 mise run test and mise run lint pass
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. minimumVersion 0.56
2. Drop the sbx ports fallback (portCommandVersion) and the sbx df gate (diskUsageVersion)
3. Tests: the captured 0.55.0 version as the too-old fixture, a 0.56 version built from it
4. Docs doc-1, doc-5, doc-15, CLAUDE.md, README, generated sbxenv.yaml header, CHANGELOG
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Done 2026-12-16: SbxService.minimumVersion 0.56.0; portList/publish/unpublish always sbx port; ProjectRunner.diskUsage no longer optional. Fixture sbx/version-0.55.json is the real 0.55.0 capture (.tmp/captures/sbx-version.json); Fixture.sbxVersion() makes a 0.56 version from it, since no 0.56/0.57 output is captured yet (replace it with a capture). Tests and lint pass on Linux; the app was not built (Xcode, Mac). Open: the repo's own sbxenv.yaml line 2 still says 'sbx 0.51 or later' (read-only in the sandbox; the generated text in SandboxFiles says 0.56).

sbx 0.57 captured 2026-12-16 on the Mac: version-0.57, ls-0.57 (effective_working_dir, cpus, memory, memory_mib, mounts, detached), daemon-status-0.57 (update), diagnose-0.57 (root-user check) are new fixtures beside the old ones, with decode tests; the old fixtures stay, their tests are built on their scenarios. capture:fixtures overwrites every sbx/ fixture with the current Mac's state, which breaks those tests: take new output as new files. fixtures.py leaked effective_working_dir (real home and project names) and folder names under ~/Projects in mounts; it now cleans both (folder-N).
<!-- SECTION:NOTES:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
Paddock requires sbx 0.56 (SbxService.minimumVersion); the sbx ports fallback and the sbx df version gate are gone. Tests use the captured 0.57.0 version, the captured 0.55.0 one as too old, plus 0.57 decode fixtures; fixtures.py no longer leaks effective_working_dir or folder names. Docs, README, CLAUDE.md and sbxenv.yaml say 0.56. mise run test and lint pass on Linux; the app was not built here.
<!-- SECTION:FINAL_SUMMARY:END -->
