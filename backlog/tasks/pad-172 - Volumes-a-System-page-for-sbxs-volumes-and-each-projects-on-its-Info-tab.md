---
id: PAD-172
title: 'Volumes: a System page for sbx''s volumes, and each project''s on its Info tab'
status: In Progress
assignee:
  - '@claude'
created_date: '2026-12-16 20:43'
updated_date: '2026-12-16 21:37'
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
- [x] #1 Help and JSON output of sbx volume ls (empty and with a volume from a trial kit), sbx volume rm, and sbx df's volumes are captured on the Mac, sanitized, with decode tests
- [ ] #2 System > Volumes lists every volume with its sandbox name, project, size, and in-use state, and removes the selected ones after a confirmation (never one in use)
- [ ] #3 A project's Info tab shows the volumes of its sandbox name; removing the project or its sandbox offers to remove them too
- [ ] #4 doc UI describes both; the Claude sessions question is decided and noted in PAD-127
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
mise run capture:cli volumes (cli.sh phase_volumes): a probe kit with volume@1 (/home/agent/paddock-probe-data, 64Mi, 0700) on a throwaway shell sandbox; sbx volume ls (JSON and table) and sbx df --verbose --json before, running, stopped, after sbx rm, after a recreate with the same name (is the marker back?), before and after sbx volume rm; sbx ls and sbx inspect while running. sbx volume rm takes the table's first column as a guess (help captured beside it), with --force as a second try; the phase warns when a volume is left. Not run yet. fixtures.py does not sanitize these files yet: that comes with the parser.

First run of capture:cli volumes (2026-12-16, sbx 0.57): sbx create with the probe kit (volume@1 with size 64Mi and mode 0700, agent shell) failed: 'error: failed to run sandbox container', nothing more; no volume made. Help: sbx volume ls [--json|--format json|yaml] [-q] [--sandbox NAME]; sbx volume rm NAME... [-f] [--json] (NAME as ls lists it, the sandbox removed first, stopped ones too); sbx volume inspect NAME [--json] (help says inspecting named volumes needs --cloud); a kit volume's size defaults to 512 MiB, takes host space as written, never removed automatically. sbx volume ls was empty ('No retained local volumes found'), while sbx df --verbose lists other volumes: <sandbox>-docker per sandbox (links 1) and sandbox-volume-<hash> ones, one with links 0: decide whether the page shows df's volumes too. The phase now saves sbx daemon logs on a failed create, retries with a path-only kit (as the 0.51 probe that worked), and removes with sbx volume rm --force $(sbx volume ls -q --sandbox NAME).

Second run of capture:cli volumes (2026-12-16, sbx 0.57), raw output in .tmp/captures/volumes-*:
- size: 64Mi fails the create: daemon log 'agent configurator: invalid volume size ... invalid suffix: mi' (the kit schema allows Mi: an sbx bug; any size Paddock writes must avoid it). The path-only kit worked; default capacity 488M in df -h (the help's 512 MiB).
- sbx volume ls --json: [{name: sandbox-volume-<64 hex>, sandbox_name, path, size ("" when the kit gives none), mode (""), in_use, mounted}]; the same while running and stopped (in_use and mounted true), false after sbx rm. No byte size: that is in sbx df --verbose --json volumes [{name, size, links}] by the same name (links 1 while a sandbox has it, 0 after sbx rm).
- A sandbox created again with the same name and kit got the same volume and its data back.
- sbx volume rm --force --json NAME: [{action: removed, resource: volume, name}]. sbx volume inspect is cloud-only ('volume commands require --cloud').
- sbx inspect and sbx ls do not name the volume.
- sbx df also lists volumes that sbx volume ls does not: <sandbox>-docker (one per sandbox) and a sandbox-volume-<hash> with links 0 from before; the page may show those as other volumes, read-only.
AC 1: captured; fixtures and decode tests come with the parser (next step).

Third run (2026-12-16): the probe kit with size "67108864" (bytes) and mode "0700" was created without the fallback. sbx volume ls --json then gives size "67108864" and mode "0700" as the kit wrote them (strings), the table the same; the folder is drwx------; the data came back after a recreate; sbx volume rm --force --json removed it and the list was empty. A size Paddock writes into a kit is in bytes, never Mi.

Fixtures and model (2026-12-16): fixtures.py writes sbx/volume-ls.json (running, size and mode), volume-ls-removed.json, volume-ls-empty.json, volume-rm.json, volume-df.json (sbx df after sbx rm, cleaned as df.json; a -docker volume of a sandbox gone since becomes folder-N-docker); run with --only sbx/volume. SbxVolume (Codable, capacity in bytes from size), SbxDiskUsage.size(ofVolume:), SbxService.volumes(sandbox:) and removeVolumes(_:) (names checked against a fresh sbx volume ls: not listed or in use is refused before sbx is asked; SbxVolumeError). Tests in VolumesTests. doc SbxService has a Volumes row. Next: the System > Volumes page and the Info card (App, built on the Mac).

Page and card (2026-12-16), not yet built on the Mac: VolumeUsage (Core: VolumeRow with df size and project, OtherVolume for df's other volumes; tests in VolumesTests), ProjectRunner.volumeRows/removeVolumes, AppModel+Volumes (readVolumes, removeVolumes, removeLeftOverVolumes, showVolumes), App/VolumesViews.swift (VolumesView on System > Volumes after Templates; ProjectVolumesCard on Info after Folders, only with a volume), and the remove confirmation offers '<step> and Its Volumes' (tearDown(removingVolumes:)). AppModel.swift went past swiftlint's 2000 lines: the Templates functions moved to AppModel+Templates.swift, and templates, diskUsage, lastError lost private(set) so the AppModel+ files can set them. ACs 2-3 wait for the Mac build and a try; AC 4 waits for the Claude sessions decision (PAD-127).

One table (2026-12-16, the operator's choice: keep the page, no section at the bottom): VolumeRow has a kind (kit, sandbox Docker, other); VolumeUsage.rows joins sbx volume ls, sbx df, and sbx ls (a -docker volume names a sandbox sbx lists, dots as dashes). The capture shows sbx rm removes the -docker volume with the sandbox and a recreate makes a new one. Info's card shows the Docker volume too; the remove confirmations count kit volumes only. Two sandbox-volume-<hash> entries in sbx df that sbx volume ls does not list are unidentified (shown as Other).

From PAD-173's capture: a kit volume whose path the kit no longer declares stays in_use true with mounted false while the sandbox exists; the Volumes page shows it as 'not in the kit' (VolumeRow.isDetached), not as kept for its sandbox. Fixture sbx/volume-ls-detached.json.
<!-- SECTION:NOTES:END -->
