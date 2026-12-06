---
id: PAD-160
title: Mac terminal tabs show a useful title and appear in the sidebar
status: Done
assignee: []
created_date: '2026-12-06 13:23'
updated_date: '2026-12-06 14:08'
labels:
  - ui
dependencies: []
priority: medium
ordinal: 172000
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Tabs of kind .mac (the operator's login shell on the Mac, in the project folder; TerminalTabs.Kind.mac, App/TerminalViews.swift) are all titled just "mac" and are filtered out of the sidebar agents list (`sidebarAgents`: `bars.filter { $0.kind != .mac }`). With several Mac tabs open they cannot be told apart, and they cannot be reached from the sidebar.

Options to decide between:
1. Title: use the program's terminal title like session tabs do (`terminalTitle`, e.g. the running command or cwd), falling back to "mac"; number duplicates (mac, mac 2).
2. Sidebar: list Mac tabs under the project as plain rows (no agent state, no left-agent logic, a Mac-colored marker as the tab bar uses), selecting one calls `select(tab:)`. Keep them out of `LeftAgents` and `onOpened` (they are not agent sessions).
3. Or keep them out of the sidebar but show them on Info's running processes card.
Recommended: 1 and 2.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 A Mac tab's title reflects its terminal title, with a fallback and distinct names for several tabs,A Mac tab appears in the project's sidebar rows and selecting it shows the tab,Mac tabs never count as agents (no agent state or LeftAgents entry),A test covers the sidebar row building with Mac tabs
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Follow-up: a Mac tab starts titled by its project folder's name (set when opened); the program's own title replaces it.

Sandbox shells: same folder title and a plain sidebar row when no agent runs in them.

Titles: program title, else 'kind · directory' (TerminalTabs.directoryTitle), set from the start folder and from OSC 7 (hostCurrentDirectoryUpdate, not on replay). Not done: bell, foreground-process, PROMPT_COMMAND injection. PaddockShellUI (AppKit) is not compiled on Linux: build on the Mac.

Names carry no kind word: the tab's icon (laptop, terminal) says it, in the tab bar and the sidebar row. Directory title is 'dir' or 'dir N'.

Bell (TerminalViewDelegate.bell, the beep kept) and exit (session .exited) marks on the tab bar and on plain shell rows; cleared by looking at the tab / Run Again.

The bell still beeps (NSSound.beep), as before.

The bell pulses for 2 s at each ring (BellMark; rings are counted per tab).
<!-- SECTION:NOTES:END -->

## Final Summary

<!-- SECTION:FINAL_SUMMARY:BEGIN -->
Mac tabs get a plain sidebar row (SidebarAgents.Tab.isMac, Place.macTab) in tab-bar order, with a laptop mark and no state. Title is the program's terminal title, else the tab's own numbered name (mac, mac 2); a shell that sets no OSC title still shows 'mac' (the shell is started without rc injection, not changed). Test macTabsGetPlainRowsThatOpenTheTab. Doc UI updated.
<!-- SECTION:FINAL_SUMMARY:END -->
