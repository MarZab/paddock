---
id: PAD-172
title: 'Volumes: a System page for sbx''s volumes, and each project''s on its Info tab'
status: To Do
assignee: []
created_date: '2026-12-16 20:43'
labels: []
dependencies: []
references:
  - PAD-165
  - PAD-168
type: feature
ordinal: 184000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx 0.56 keeps a kit's block volumes (volume@1) after sbx rm: they belong to the sandbox name, are listed with sbx volume ls and removed with sbx volume rm, and sbx df counts them. So they are storage like templates, and also a project's own. Operator's design (2026-12-16): a page in the sidebar's System section next to Templates, listing every volume (name, sandbox name, the project it belongs to if any, size, whether a sandbox uses it now) with removal after a confirmation; and on a project's Info tab, a card with the volumes of its sandbox's name, which a recreate keeps (removing the project or its sandbox asks whether to remove them too). Fixtures first: mise run capture:cli readonly now records sbx volume's help and ls output (PAD-172 lines in tools/tasks/capture/cli.sh), but an empty list says nothing of the shape: the capture needs a sandbox from a trial kit with volume@1 (in .tmp/capture-projects), its volume listed while it runs, after sbx rm, and after sbx volume rm. Also decide whether Claude's sessions (PAD-127, a host folder today because 0.51 kept no volume across a recreate) should move to a volume.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Help and JSON output of sbx volume ls (empty and with a volume from a trial kit), sbx volume rm, and sbx df's volumes are captured on the Mac, sanitized, with decode tests
- [ ] #2 System > Volumes lists every volume with its sandbox name, project, size, and in-use state, and removes the selected ones after a confirmation (never one in use)
- [ ] #3 A project's Info tab shows the volumes of its sandbox name; removing the project or its sandbox offers to remove them too
- [ ] #4 doc UI describes both; the Claude sessions question is decided and noted in PAD-127
<!-- AC:END -->
