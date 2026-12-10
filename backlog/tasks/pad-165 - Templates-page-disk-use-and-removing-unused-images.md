---
id: PAD-165
title: 'Templates page: disk use and removing unused images'
status: In Progress
assignee:
  - '@claude'
created_date: '2026-12-06 16:59'
updated_date: '2026-12-06 17:02'
labels: []
dependencies:
  - PAD-164
type: feature
ordinal: 177000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx 0.53 added `sbx df` (disk use of images, containers, volumes and the kit registry cache, with what is reclaimable) and 0.55 `sbx template prune` (`--dry-run` lists the unused images; default: untagged and digest-only ones, `--all`: also tagged images and saved templates; images in use stay). On the operator's Mac on 2026-12-06 sbx held 74 images, 59 GB, 42 GB of it reclaimable, while `sbx template ls` (what the Templates page shows) lists only the 21 tagged ones, so the page neither shows the space nor can free it: old digest-only agent images pile up at every sbx update. Captured with sbx 0.55.0: `sbx df --json` and `sbx template prune --dry-run --json` (`{candidates:[{id,name,created_at,updated_at}],removed:[],skipped:[]}`; a candidate has no size, its id is an image id of `sbx df`). Not captured: the output of a prune that removes something, and `--all --dry-run --json`.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 The Templates page shows sbx's disk use: size and reclaimable space of images, containers, volumes and the kit cache
- [ ] #2 Remove Unused lists what sbx would remove (from the dry run, with sizes from sbx df) and removes it only after the operator confirmed
- [ ] #3 The operator chooses between untagged and digest-only images, and all unused images with saved templates
- [ ] #4 An sbx without these commands (0.51) leaves the page as it was, without an error
- [x] #5 Fixtures of sbx df and the prune dry run are sanitized and decoded in tests
- [x] #6 Backlog doc UI (Templates) and the changelog describe it
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. fixtures.py writes sbx/df.json and sbx/template-prune-dry-run.json. 2. Models SbxDiskUsage, SbxTemplatePrune; SbxService.diskUsage, templatePrunePreview. 3. TemplateUsage: prune arguments, UnusedImages (candidates with sizes). ProjectRunner.unusedImages, removeUnusedImages (fresh dry run, then prune --force; output not parsed). 4. TemplatesView: usage line, Remove Unused menu, confirmation. 5. Tests, doc, changelog. The app cannot be built in the sandbox: the operator builds and tries it on the Mac.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Core, tests, page, docs and changelog are written (2026-12-06); mise run test and lint pass in the sandbox. The app was not built: the sandbox has no Xcode. Left for the Mac: build, look at the Templates page (usage line, Remove Unused menu, both confirmations), run one real prune, and with it check AC 1 to 4. A prune that removes something prints output Paddock does not read; capture it (sbx template prune --force --json) if the Log should name what was really removed. AppModel.swift is at 1998 of 2000 lines (PAD-92).
<!-- SECTION:NOTES:END -->
