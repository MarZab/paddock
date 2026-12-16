# Changelog

One line per change, newest first, grouped by the day of the version (yymmdd, as in the app's yymmdd.N). Details are in the ticket (`backlog task view PAD-N`).

## Unreleased

- PAD-173 Info's Volumes card adds a volume to the project's own kit, takes one out, and Recreate can remove the ones no longer in the kit.
- PAD-174 Recreate stops before removing the sandbox when a kit asks for a kept volume in another size, which sbx would refuse.
- PAD-172 System > Volumes and a Volumes card on Info list sbx's volumes and remove kit volumes left by removed sandboxes.
- PAD-169 Reads go through sandboxd's socket again with sbx 0.57 (API 0.68).
- PAD-168 Paddock needs sbx 0.56 or newer.
- PAD-167 Network has Check Host: whether sbx allows a host, and by which rule.
- PAD-163 A stopped sandbox's ports are listed as inactive; ports go through sbx port (sbx 0.54 and later).
- PAD-166 Diagnose sbx in the System menu lists sbx's own checks of its installation (sbx diagnose).
- PAD-165 Templates shows what sbx takes on disk and removes its unused images after a list of them (sbx 0.55).
- PAD-162 Reads go through sandboxd's socket again with sbx 0.55 (API 0.58).
- PAD-160 Shells, in the sandbox and on this Mac, have a row in the sidebar, named by their program, else by their directory.
- PAD-160 A tab shows a bell when its program rang it out of view, and how its session ended.
- PAD-155 Info's Kits card shows each kit's built, asked-for, and latest version; the kit picker offers newer Docker Hub builds.
- PAD-155 Edit Kits adds, turns on and off, and upgrades a project's own sbxenv.yaml kits; they win over Paddock's kits of the same image.
- PAD-155 The mise kit is no longer offered; projects that chose it get sbx's latest mise.
- PAD-155 The playwright kit is 1.65.2-0 and the node kit Node 26.14.0 LTS.
- PAD-154 System > Processes shows the project of each sbx command.
- PAD-153 Quitting while agents run asks first.
- PAD-153 Info shows the sandbox's processes, and a process can be stopped.
- PAD-153 Info lists the sandbox's running agents, including ones left running or in another Paddock, to take over or stop; closing an agent tab stops its agent.
- PAD-152 Interactive tabs draw A2UI with CopilotKit's full catalog (charts, maps, media through the sandbox); links open in the sandbox.
- PAD-139 A Mac port you type when publishing may be outside ports.publishRange.
- PAD-148 New projects keep Claude's sessions and get sbxenv.yaml and a kit, unless turned off.
- PAD-147 Paddock's small base kit (tabs, wait, the sandbox guide) is a kit of its own, on by default; the browser kit is only the browser, and Playwright MCP is its own kit.

## 261122

- PAD-145 Projects can be put in groups in Info, and each group folds from its title in the sidebar.
- PAD-144 There is no New Window: Paddock is one window.
- PAD-143 The Playwright tab keeps its page when another tab shows, and no longer disappears on its own.
- PAD-142 The browser kit's Playwright MCP browser keeps its logins and loads Chromium extensions.
- PAD-141 Claude Code in a sandbox with the browser kit gets Playwright MCP, and its pages show in the Playwright tab.
- PAD-139 Publishing a port can set the port on the Mac too.
- PAD-137 A project with its own .azure, .ssh or Library folder can be created after a confirmation.
- PAD-136 An extra folder can be made writable again; it no longer reports a false ~/Library/Logs error.

## 261107

- PAD-134 A create no longer reports an error because sbx lists its own sbx-kit-builder sandbox.
- PAD-133 After a recreate, the Claude sessions and sbxenv.yaml items no longer stay.
- PAD-132 A project's title bar has Recreate whenever there is a sandbox.
- PAD-131 A project's Info is a page of cards that wrap with the window.
- PAD-130 Claude's sessions can be kept on this Mac for projects with an sbxenv.yaml too.
- PAD-127 Claude's sessions can be kept on this Mac across recreates, and cleared in Info.
- PAD-125 An extra folder may be inside ~/Library/Logs, always read-only, with a warning.
- PAD-124 Extra folders take a pasted or typed path, checked as you type, or a dropped folder.
- PAD-123 Network counts Paddock's suggestions, and the rules table sorts by any column.
- PAD-122 The sidebar's Log shows a red dot when an error arrived since it was last opened.
- PAD-121 Paddock captures diagnostics of itself when it hangs, or on demand (System menu).
- PAD-120 The microphone follows the tab in front; another tab no longer holds it.
- PAD-119 Verbose Log (System menu) says what became of each voice message.
- PAD-118 The speech model download shows its progress and starts listening when done.

## 261106

- PAD-33 Project cards and the toolbar name waiting approval requests in their tooltip.
- PAD-104 The version (yymmdd.N, from git) shows next to the status button.
- PAD-103 Recreate items say what changed, and are gone when nothing did.
- PAD-100 Reads go through sandboxd's socket again with sbx 0.51 (API 0.49).
- PAD-101 A closed voice popup keeps its agent silent; a say no longer opens it.
- PAD-97 The log stays quiet while the Mac sleeps; repeated read errors are logged once.
