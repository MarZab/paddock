---
id: PAD-161
title: 'CI and test speed: cache SwiftPM builds, stop tests waiting on real timers'
status: In Progress
assignee: []
created_date: '2026-12-06 14:43'
updated_date: '2026-12-06 15:25'
labels: []
dependencies: []
priority: medium
ordinal: 173000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
CI took ~6-8 min: 238 s compiling dependencies on every run (only mise's tools were cached), and one test waited 15 s on a real recheck timer. Cache Packages/*/.build (macOS) and ~/.cache/paddock-build (Linux); SandboxdReads takes its two durations (internal init) so the test uses milliseconds. Remaining: watcher tests run node for a fixed 2 s each (VoiceKit, AgentStatusKit ~12 s together); PaddockCore and PaddockShell tests run one after the other.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 CI caches the SwiftPM build on both jobs
- [x] #2 No test waits on a real 10-15 s timer
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Watcher tests stop the watcher once the expected output has arrived (until/grace in the two run helpers); tests that expect no output keep the 2 s limit. Compile: the cost is AsyncHTTPClient with NIO, NIOSSL and HTTP/2 (BoringSSL), used only by ModelGateway, LlmmanAPI, KitUpdates and SandboxdTransport; replacing it with URLSession is the one big lever left.

CodeQL: .github/workflows/codeql.yml (advanced setup, Swift, build-mode none) replaces GitHub's default setup, whose autobuild found nothing to build and compiled all dependencies under the tracer (10+ min). The operator turns the default setup off in the repo settings.

CodeQL: Swift has no build-mode none (CodeQL 2.27.6 refuses it), so codeql.yml uses manual: swift build of PaddockCore on ci.yml's restored SwiftPM cache.

Actions on Node 24 (read from each action.yml): checkout v5, cache v5, upload-artifact v6, mise-action v4; codeql-action v4 already was.

CodeQL job took 15+ min: the dependencies were compiled under the tracer. codeql.yml now builds them before init, then touches PaddockCore's sources and rebuilds only those under the tracer; it saves the SwiftPM cache itself (same key as ci.yml).
<!-- SECTION:NOTES:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
CI caches the SwiftPM build (macOS .build, Linux ~/.cache/paddock-build); SandboxdReads takes its durations for tests. Local test run 15.4 s to 7.5 s. CI effect to be read from the next run's log.
<!-- SECTION:FINAL_SUMMARY:END -->
