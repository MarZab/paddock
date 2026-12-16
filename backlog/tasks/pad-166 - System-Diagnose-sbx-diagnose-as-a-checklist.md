---
id: PAD-166
title: 'System > Diagnose: sbx diagnose as a checklist'
status: In Progress
assignee:
  - '@claude'
created_date: '2026-12-06 17:09'
updated_date: '2026-12-16 21:28'
labels: []
dependencies:
  - PAD-164
type: feature
ordinal: 178000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
sbx 0.54 gave `sbx diagnose --format json` a stable `id` per check. It checks what Paddock does not: virtualization, sbx's storage folders and their permissions, free disk space on the state volume, the daemon socket, Docker sign-in, the global network policy preset, the TLS trust store. When a sandbox will not start, the operator runs it in a terminal today. Captured 2026-12-06 with sbx 0.55.0: `{version:"1.1", checks:[{id, name, status (pass, warn, fail, skip), message, detail, hint}], summary:{pass, warn, fail, skip}}`, exit 0 with a warning; the exit code with a failed check is not captured, so the output is read whatever the exit code. Paddock only reads: no `--upload`.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 A System page lists every check of sbx diagnose with its status, message, detail and hint, failed and warned ones first, and can run it again
- [ ] #2 A report sbx prints with a nonzero exit code is still shown; an sbx error without a report is shown as the error
- [x] #3 The fixture of sbx diagnose is sanitized and decoded in tests; an unknown status does not fail the report
- [x] #4 Backlog doc UI and the changelog describe the page
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-06: model, service, tests, page (App/DiagnoseView.swift, a new file: mise run generate before the build), doc and changelog written; tests and lint pass in the sandbox. The app was not built there. Left for the Mac: build, open System > Diagnose, and check AC 1 and 2.

Diagnose moved out of the sidebar into the System menu (Diagnose sbx, next to Processes; AppModel.showDiagnose), the operator's choice (2026-12-16): the page is unchanged and opens in the main window.
<!-- SECTION:NOTES:END -->
