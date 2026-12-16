---
id: PAD-173
title: 'Add a volume to a project: volume@1 in its own kit, then recreate'
status: In Progress
assignee: []
created_date: '2026-12-16 21:35'
updated_date: '2026-12-16 21:53'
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
- [x] #1 capture:cli volumes covers create vs first run and recreating with a changed and a dropped volume; fixtures and notes say what sbx does
- [ ] #2 Info's Volumes card has Add Volume...: path in the sandbox (absolute, under the agent's home or another allowed place, refused when it overlaps the workspace or another volume), size (MiB, written in bytes), optional mode; it writes volume@1 into the project's own kit, keeping the rest of the file, after a confirmation that names the file
- [ ] #3 A kit volume added in Paddock can be removed from the kit the same way; what happens to its data (left over, then sbx volume rm) follows the capture
- [x] #4 The change goes through the usual confirmation sheet (kit fingerprint) and a recreate; tests cover the kit edit, the validation, and that nothing outside the kit's capabilities changes
- [x] #5 doc UI and doc Kits describe it; CHANGELOG line
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
capture:cli volume-changes (2026-12-16): one kit (paddock-volume-change), rewritten before each recreate of sandbox <run>-volc: 1 vol-a 64 MiB (volume ls after create, before run), 2 vol-a 128 MiB mode 0700, 3 vol-b, 4 no volume, 5 vol-a again (data back?), 6 rm and sbx volume rm. Output volc-* in .tmp/captures, each step's kit file as volc-N-kit.yaml. Not yet run.

capture:cli volume-changes ran (2026-12-16, sbx 0.57), raw output volc-* in .tmp/captures:
- A kit volume is made at sbx create, before the first run (in_use and mounted true right after create).
- Changing the size of a retained volume (same path) makes sbx create FAIL: 'volume at "/home/agent/vol-a" differs from the storage retained for sandbox "..." in size (retained "67108864", requested "134217728"); restore the earlier setting, or remove the retained storage before changing it'. Mode was not reached (same step); assume the same. So after Recreate's sbx rm, the sandbox is gone and the create refuses: Paddock must check a kit's volumes against sbx volume ls --sandbox before removing anything.
- A changed path makes a new volume; the old one stays with in_use true and mounted false while the sandbox exists (in_use means the sandbox name exists, mounted means the kit declares it now).
- A kit with no volume: both stay, in_use true, mounted false.
- The first path brought back: the same volume and its data return (mounted true again).
- sbx volume rm --force --json removed both after sbx rm.
Open: whether sbx volume rm removes an in_use, unmounted volume while the sandbox exists (needed to drop a volume from the kit without removing the sandbox).

volume-changes gains 4b (sbx volume rm on vol-b, not in the kit, while the sandbox exists and runs; without --force, then with) and 5b (sbx volume rm without --force on vol-a, mounted in the running sandbox). Not yet run.

Second volume-changes run (2026-12-16): sbx volume rm refuses a volume while its sandbox exists, even with --force and even when not mounted: 'volume ... is in use: remove sandbox "..." before removing its retained storage'. Without --force it wants a TTY confirmation ('stdin is not a terminal ... use --force'). 5b reached only that prompt; by 4b, a mounted one is refused too. Size change refused at create again. Design consequences: dropping or resizing a volume happens inside a recreate, between sbx rm and sbx create (the only moment the volume is not in use): remove the sandbox, sbx volume rm --force the dropped or resized volume (its data is lost; say so), create. And Recreate must check the kit's volumes (path and size, mode) against sbx volume ls --sandbox before sbx rm, and stop when a retained volume differs, unless the operator chose to remove it.

Add Volume UI (2026-12-16), not yet built on the Mac: KitFileEdit (Core: validated path/size/mode, adding/removing one volume@1 as text with a re-parse that refuses any other change, kitFile picks the project's own kit), KitVolumes.undeclared, ProjectRunner.undeclaredVolumes and apply(.recreate, removingUndeclaredVolumes:) (sbx volume rm between sbx rm and create; a failed removal is logged, the sandbox is still created). App: ProjectVolumesCard shows with an own kit or a volume, pending volumes ('at the next create'), Add Volume... (AddVolumeSheet), Remove from Kit; writing the kit opens the confirmation sheet; Recreate's confirmation offers 'Recreate and Remove N Volumes Not in the Kit'. Tests: KitFileEditTests (12) and KitVolumesTests; 738 + 39 pass, lint clean. AppModel.projectFolders is no longer private (AppModel+Volumes uses it). ACs 2-3 wait for the Mac build and a try.
<!-- SECTION:NOTES:END -->
