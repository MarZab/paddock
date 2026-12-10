---
id: PAD-167
title: 'Network page: check why a host is allowed or blocked (sbx policy check)'
status: In Progress
assignee:
  - '@claude'
created_date: '2026-12-06 17:17'
updated_date: '2026-12-06 17:21'
labels: []
dependencies:
  - PAD-164
type: feature
ordinal: 179000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
The Network page shows rules and what the log saw, but not what sbx would decide for a host nothing tried yet, or which of many rules lets a host through. `sbx policy check network [--sandbox N] TARGET --json` asks the daemon's own authorizer (read-only) and since sbx 0.54 names the rule that allowed it. Captured 2026-12-06 with sbx 0.55.0: allowed `{allowed:true, context:"global"|"sandbox:N", rule:"default-ai-services", target, resource_value, action, resource_type, type, governance:{active}}` with exit 0; denied adds `deny_kind:"implicit"` and `reason:"No matching allow rule (default deny)"`, has no `rule`, and exits 1 with the JSON on stdout. A URL is taken as its host and port; a host without a port gets :443. Not captured: a host an explicit deny rule blocks. The operator types the target, and it goes into argv: it is no secret, but it may not look like a flag.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 On the Network page the operator types a host, for every sandbox or one, and sees allowed or blocked, the rule that allowed it or sbx's reason, and the context
- [x] #2 A denied check (exit 1 with a report) is an answer, not an error; an sbx error without a report shows as the error
- [x] #3 A target that is empty, has whitespace, or starts with a dash never reaches sbx
- [x] #4 Fixtures of an allowed, a denied, and a sandbox check are sanitized and decoded in tests
- [x] #5 Backlog doc UI and the changelog describe it
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-06: model, service, PolicyCheckTarget, tests, popover (App/CheckHostPopover.swift, a new file: mise run generate), doc and changelog. Tests and lint pass in the sandbox; the app was not built there. Left for the Mac: build and try Check Host on the Network page (AC 1). A host an explicit deny blocks is not captured: its deny_kind and whether it names a rule are unknown, the popover then shows sbx reason.
<!-- SECTION:NOTES:END -->
