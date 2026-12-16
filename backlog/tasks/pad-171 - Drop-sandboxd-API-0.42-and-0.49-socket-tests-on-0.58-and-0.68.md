---
id: PAD-171
title: 'Drop sandboxd API 0.42 and 0.49: socket tests on 0.58 and 0.68'
status: Done
assignee:
  - '@claude'
created_date: '2026-12-16 20:41'
updated_date: '2026-12-16 21:42'
labels: []
dependencies: []
references:
  - PAD-169
type: chore
ordinal: 183000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Paddock requires sbx 0.56 (PAD-168), whose sandboxd API is past 0.58, so API 0.42 (sbx 0.49) and 0.49 (sbx 0.51) can no longer answer. SandboxdReads accepts only 0.58 and 0.68 (PAD-169); the socket tests run on those captures, and the sandboxd/ (0.42) and sandboxd/0.49 fixtures go. The events-stream tests (network log from events, activity timeline) need live events after the replay: the 0.68 capture of 2026-12-16 has only the replay (sbx events started after the last log read and nothing happened meanwhile), so they keep 0.42's stream until a new capture: mise run capture:socket proxy --swap with a sandbox created and started, and agent traffic, while sbx events runs; then mise run capture:fixtures --only sandboxd/0.68.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 SandboxdReads.supportedAPIVersions is 0.58 and 0.68; 0.42 and 0.49 are refused as unsupported
- [x] #2 Socket tests (SandboxdTests, FallbackSbxReads, approvals, UnixSocketTransport) use the 0.58 and 0.68 fixtures; sandboxd/0.49 and every 0.42 fixture except the events stream are gone
- [x] #3 fixtures.py writes the events stream for every API version
- [x] #4 The events-stream tests use a capture from API 0.68 or later, and the last 0.42 fixtures are gone
- [x] #5 mise run test and lint pass; doc SbxService names the versions
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-16: supportedAPIVersions 0.58 and 0.68. SandboxdFixture defaults to 0.68 (latest); every socket test runs on 0.58 and 0.68 or the latest; 0.42 and 0.49 health answers are refused in a test. sandboxd/0.49 and the 0.42 answers are gone; left in sandboxd/: events.ndjson, events-more.ndjson, policy-network-log-later.json, cli-policy-log.json, used only by LiveActivityTests (SandboxdFixture.eventsFolder). fixtures.py writes the events stream for every API and cuts it after sync when sbx events started after the last log read (the 0.68 capture: replay only, no live events). Open: AC 4, needs a capture with live events.

capture:socket proxy --scenario (socket.py) drives the events capture: during sbx events it creates and starts paddock-capture-events (shell, a folder in .tmp/capture-projects), curls api.github.com twice and example.org once, reads sbx policy log, then stops the stream and removes the sandbox. Not run yet: run mise run capture:socket proxy --swap --scenario --no-tui, then mise run capture:fixtures --only sandboxd/0.68.

2026-12-16: capture:socket proxy --swap --scenario --no-tui ran on the Mac (sbx 0.57): 200, 200, 403, sandbox removed. sandboxd/0.68's events stream has, after sync, the sandbox created, started, its ports, api.github.com allowed twice, and a blocked host; the log read after them is policy-network-log-later. LiveActivityTests run on it; the last 0.42 fixtures are gone.

a9f639f committed tools/tasks/capture/__pycache__/socket.cpython-314.pyc by mistake; removed from git, and .gitignore now ignores __pycache__/ and *.pyc.
<!-- SECTION:NOTES:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
SandboxdReads accepts only sandboxd APIs 0.58 and 0.68 (sbx 0.55 and 0.57); 0.42 and 0.49 are refused, and their fixtures are gone. Every socket test, the events-stream ones included, runs on the 0.58 and 0.68 captures. capture:socket proxy --scenario makes the events capture repeatable (a throwaway sandbox created, started, and online while sbx events runs), and fixtures.py writes and splits the stream for every API version. Tests and lint pass.
<!-- SECTION:FINAL_SUMMARY:END -->
