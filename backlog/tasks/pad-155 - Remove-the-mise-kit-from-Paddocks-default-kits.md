---
id: PAD-155
title: >-
  Kits: versions and newer builds, project kits in Edit Kits, mise retired,
  current playwright and node
status: In Progress
assignee: []
created_date: '2026-12-06 12:08'
updated_date: '2026-12-06 14:25'
labels: []
dependencies: []
priority: medium
type: enhancement
ordinal: 171000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The operator asked (2026-12-06) for several kit changes, merged here (they were PAD-155 to PAD-159 while being built).

Kit versions and newer builds. Paddock pins sbx kits by tag and digest; pins went stale silently (playwright was pinned to 1.61.1 while docker.io/sbx/playwright latest was 1.65.2-0, and the 1.61.1 tag had moved to another digest). Paddock keeps pinning (a kit runs install steps and adds network rules, so a moving tag would change a sandbox unseen) and never updates a pin on its own. For each Docker Hub kit pinned by digest it reads the public tag listing (GET https://hub.docker.com/v2/repositories/NS/NAME/tags; no credentials, nothing about the operator) and, when latest's digest differs, names the version tag that shares it. Fixture: Fixtures/dockerhub/sbx-playwright-tags.json, captured 2026-12-06. The kit picker offers the newer build (Copy the paddock.yaml lines, or Use, which writes them unless paddock.yaml defines the kit by hand). Info's Kits card is a grid: Paddock's own kits on one line, then a row per other kit (the project's folders, then images) with the version the sandbox was built with, what its file asks for when that differs, and the latest when newer. A create records the versions of the project's sbxenv.yaml kits.

Project kits in Edit Kits. The sheet has a Project section for the project's sbxenv.yaml (a checkbox per kit, Upgrade with a newer build, a kit field for sbx's kits and ./ kit folders) and a Paddock section (its kit field writes paddock.yaml). Off comments a kit out in place, on uncomments it; upgrades replace only the source. The project's kit wins over Paddock's of the same image (sbx/x and docker.io/sbx/x are the same): Paddock's copy is left out at create. A kit folder of the project's added or turned on goes through the confirmation sheet; other changes keep a confirmed file confirmed.

mise retired. sbx's mise kit is no longer a default; projects that chose it get docker.io/sbx/mise (latest) unless paddock.yaml defines mise.

playwright and node current. The playwright default is docker.io/sbx/playwright:1.65.2-0 (sha256:bcaa75e0...), the node kit node:26.14.0-bookworm-slim (Node 26 LTS, sha256:c54438ba...), both pinned by digest.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 mise is not offered to new projects; a project that chose it resolves docker.io/sbx/mise (latest) unless paddock.yaml defines mise; tested
- [x] #2 A typed Codable model reads Docker Hub's tag listing (fixture test); for a Docker Hub kit pinned by digest Paddock finds latest's digest and its version tag, and checks nothing else; the transport reaches only the tag listing (no redirects, short timeouts, bounded body); results are cached 24 h (10 min after a failure) and a failure is only logged
- [x] #3 The kit picker shows a pinned kit's version and a newer build with Copy and Use (Use only when paddock.yaml has no entry of that name; tested)
- [x] #4 Info's Kits card lists Paddock's own kits on one line and each other kit on a row with built-with, asks-for, and latest, the last two only when they differ; versions recorded at create are matched by image (tested)
- [x] #5 Edit Kits has a Project section (checkbox, Upgrade, kit field) and a Paddock section (kit field); off comments a kit out and on gives the file back; a project kit folder added or turned on opens the confirmation sheet; the project's kit wins over Paddock's of the same image (tested)
- [x] #6 The playwright default is 1.65.2-0 and the node kit Node 26.14.0, pinned by digest; backlog doc Kits describes all of the above
- [ ] #7 On the Mac: the Kits card and Edit Kits on a real project, a create with playwright 1.65.2-0 and the browser kit, and node --version 26.14.0 in a sandbox with the node kit
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Built and reviewed 2026-12-06. mise run test (682 PaddockCore + 37 PaddockShell) and mise run lint pass on Linux; the app builds on the Mac. AC 7 is the check on the Mac.

Decisions: cache 24 h (operator). The project's kit has priority over Paddock's (operator): sbx reads sbxenv.yaml itself and concatenates kits: lists, so only Paddock's own list can give way. A source on a default kit naming another build of its image keeps the default's needs and summary (a newer playwright still needs node); another image is a kit of its own. Kit-update code is in App/AppModel+Kits.swift (AppModel.swift hit the 2000-line lint limit; run mise run generate).

Review findings fixed: project kit folders no longer keep a confirmed file confirmed (Change.needsReview); recorded versions matched by image; sbx/x equals docker.io/sbx/x (KitVersion.canonical); a kit listed twice is one kit; the recreate check uses only the confirmed file; a late update check no longer overwrites newer results. Not changed: HTTPDockerHubTransport is never shut down, like HTTPLlmmanTransport; both live as long as the app.

mise run fmt has no committed SwiftFormat config (PAD-91) and reformats the whole tree on Linux; do not use it until then.

PR #6 review (code scanning): changeProjectKits now reads the project files before deciding the file was confirmed, so a change the sandbox wrote since the last read is not confirmed with the operator's edit. A window between that read and the write remains (ProjectKitFile.apply re-reads); closing it needs apply to check the content it was given.

PR review 2: ProjectKitFile.apply(expecting:) refuses to write over bytes the operator did not see (Problem.changed) and returns the bytes it wrote; changeProjectKits reads the bytes before the cache, and confirms again only if the file read back is what was written, else it opens the confirmation sheet. Residual: approveEnvironment still re-reads the file once more before it records the fingerprint (PAD-84).

PR review 2, closed: changeProjectKits judges everything from bytes in hand. wasConfirmed compares the approved fingerprint with the environment of the bytes seen; apply(expecting:) writes only over those bytes; approveEnvironment(environment:) confirms the environment of the bytes written, not a re-read, and only when the project's kit-folder pieces (EnvironmentRecord.kitPieces) read the same before and after (else the sheet opens). A swap after the write changes the fingerprint, so the file needs confirmation as usual. Not built on the Mac.
<!-- SECTION:NOTES:END -->
