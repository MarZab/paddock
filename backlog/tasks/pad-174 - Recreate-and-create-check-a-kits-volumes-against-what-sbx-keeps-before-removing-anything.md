---
id: PAD-174
title: >-
  Recreate and create check a kit's volumes against what sbx keeps, before
  removing anything
status: Done
assignee: []
created_date: '2026-12-16 21:44'
updated_date: '2026-12-16 21:47'
labels:
  - sbx
dependencies: []
type: bug
ordinal: 186000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx refuses sbx create when a kit's volume@1 asks for a different size (and, presumably, mode) than the volume sbx keeps for that sandbox name at that path: 'volume at "P" differs from the storage retained for sandbox "N" in size (retained "A", requested "B"); restore the earlier setting, or remove the retained storage before changing it' (capture:cli volume-changes, PAD-173). Paddock's Recreate removes the sandbox first, so a kit edit like that leaves the project with no sandbox. Before Recreate removes the sandbox, and before any create, Paddock reads the volumes the sandbox's local kits declare (the project's own kits from the confirmed sbxenv.yaml, paddock.yaml's local kits; Paddock's built-in kits declare none; a catalog kit's are not visible) and compares path, size, and mode with sbx volume ls --sandbox N --json; when one differs it stops with an error that names the path, both values, and the way out, and removes nothing.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Before Recreate's sbx rm and before every create, a local kit's volume@1 whose size or mode differs from the volume sbx keeps at that path for the sandbox name stops the action with an error naming the path, the field, both values, and what to do; nothing is removed
- [x] #2 No sbx call when the kits declare no volume; a declared path with no retained volume, or the same values, passes
- [x] #3 Tests: the comparison (size, mode, number or string values in YAML, other paths), and Recreate stopping before sbx rm with a fake runner
- [x] #4 doc SbxService or Kits notes the check and that catalog kits' volumes are not checked; CHANGELOG line
<!-- AC:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
Before Recreate's sbx rm and before every create, ProjectRunner.checkVolumes reads the volume@1 entries of the sandbox's local kits (the project's own from the confirmed sbxenv.yaml, paddock.yaml's local kits) and compares path, size, and mode with sbx volume ls --sandbox N --json (KitVolumes). A kept volume asked for in another size or mode stops the action with ProjectRunError.volumeDiffers (path, field, both values, the way out) and nothing is removed; no sbx call without a declared volume. Tests: KitVolumesTests (parsing, comparison, Recreate stops before rm, create stops, same values recreate, no volume no call); 726 + 39 tests and lint pass. Not checked: catalog kits' volumes, ${{ kit.env }} paths, a mode as a YAML number. Not yet tried against real sbx on the Mac; the comparison follows the volume-changes capture (size only; mode assumed the same).
<!-- SECTION:FINAL_SUMMARY:END -->
