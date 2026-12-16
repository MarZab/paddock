---
id: PAD-173
title: 'Add a volume to a project: volume@1 in its own kit, then recreate'
status: In Progress
assignee: []
created_date: '2026-12-16 21:35'
updated_date: '2026-12-16 21:35'
labels:
  - app
  - sbx
dependencies:
  - PAD-172
ordinal: 185000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Let the operator add (and remove) a persistent volume for a project from Paddock (follows PAD-172). sbx makes a local volume only from a kit's volume@1 at sandbox create (sbx volume create is --cloud only), so Paddock adds a volume@1 entry (path in the sandbox, size in bytes since sbx 0.57 refuses 'Mi', optional octal mode) to the project's own kit in its folder (tools/sandbox/<kit>/, as SandboxFiles writes it; a project without one gets it first, with the operator's confirmation), the kit's fingerprint changes, the sbxenv confirmation sheet shows it, and the sandbox is recreated. Chosen over a per-project kit in Paddock's data folder (operator, 2026-12-16): it keeps the rule that Paddock's own kits come only from paddock.yaml, lives in the repo, and works with sbx env run. Paddock edits only the capabilities list of that kit file and keeps the rest of the file as it was. First extend capture:cli volumes: does a kit volume appear at sbx create or only at the first run; what a recreate does when the kit's volume path, size, or mode changes or the volume is dropped (old volume left over, a new one made, refused?).
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 capture:cli volumes covers create vs first run and recreating with a changed and a dropped volume; fixtures and notes say what sbx does
- [ ] #2 Info's Volumes card has Add Volume...: path in the sandbox (absolute, under the agent's home or another allowed place, refused when it overlaps the workspace or another volume), size (MiB, written in bytes), optional mode; it writes volume@1 into the project's own kit, keeping the rest of the file, after a confirmation that names the file
- [ ] #3 A kit volume added in Paddock can be removed from the kit the same way; what happens to its data (left over, then sbx volume rm) follows the capture
- [ ] #4 The change goes through the usual confirmation sheet (kit fingerprint) and a recreate; tests cover the kit edit, the validation, and that nothing outside the kit's capabilities changes
- [ ] #5 doc UI and doc Kits describe it; CHANGELOG line
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
capture:cli volume-changes (2026-12-16): one kit (paddock-volume-change), rewritten before each recreate of sandbox <run>-volc: 1 vol-a 64 MiB (volume ls after create, before run), 2 vol-a 128 MiB mode 0700, 3 vol-b, 4 no volume, 5 vol-a again (data back?), 6 rm and sbx volume rm. Output volc-* in .tmp/captures, each step's kit file as volc-N-kit.yaml. Not yet run.
<!-- SECTION:NOTES:END -->
