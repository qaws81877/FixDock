# Verification

- Replace `/Applications/FixDock.app` only through `./build.sh --install`
  (it moves the old copy to PreviousApps, unregisters it and records the
  swap). The notarized release zip is the one exception and needs those
  three steps by hand. A self-built copy never updates itself. Before saying
  what the owner runs, read `FixDockSourceRevision` from the installed
  `Info.plist`. After merging, `git fetch`: if other PRs reached `main` since your build,
  reinstall from the merged `main` so the owner's app is not missing them.
- If another session is working in the main tree, ask the owner before
  reinstalling `/Applications` from your branch, and install from an
  `origin/main` worktree: a branch install drops their uncommitted work.
- The owner's FixDock may have the same tool on (quit protection,
  snippets, shortcuts). A live check then passes because of it; quit it for
  the check (with the owner's OK) or use a trigger only the dev build has.
  The fast switch is stricter: both builds share one `InputSwitch/` lease,
  so while the owner's app has it on the dev build stays inert. The dev
  build also needs `-inputSwitchDeveloperClaim YES`. Test on the installed app.
- An agent shell may not have `FIXDOCK_CODESIGN_IDENTITY`. Pass it on the
  command line, for example `FIXDOCK_CODESIGN_IDENTITY="<SHA-1>" ./build.sh`.
  Do not edit shell profiles. An ad-hoc build resets Accessibility and other
  grants on every rebuild.
- A developer build with AirDrop auto-zip on blocks at launch on the
  Downloads permission prompt. Start scripted dev runs with
  `-airdropAutoZipFolderOverride <scratch dir>`.
- Start the developer bundle with `open -n "<bundle>" --args …`, not its
  executable. Run from a shell, TCC treats the terminal app as responsible,
  so Screen Recording and Accessibility prompts and grants go to it.
- `./build.sh --dev` compiles with `-Onone`, about 100 times slower in
  pixel loops (one scroll match: 590 ms against 6 ms). Measure timing,
  frame rate or skipped frames only on an `-O` build.
- Before a live test, check for `✓ Bundle ready` and the bundle's
  modification time.
- Layout checks of Settings or the panel depend on which tools are
  installed. Read the owner's `featureAvailable.*` keys (read only) and give
  the dev build the same set (`launch.sh --fresh <ids…>`); a short sidebar
  hid the cut-off Advanced row.
- The verify-fixdock `launch.sh` sends the dev build's stdout and stderr to
  `build/verify/app.log`, and `NSLog` then writes there, not to `log show`
  or `log stream`. Read temporary `NSLog` lines from that file
  and remove them before committing.
  A temporary log in the key tap records counts and flags (key count,
  jamo or Latin, outcome), never the typed text, and is built in a
  separate worktree that is not committed.

- The cask's `uninstall quit:` quits a running FixDock, so a
  `brew uninstall` test also stops the owner's app. Reopen it afterwards.
- A test release made with `FIXDOCK_VERSION` and `Tools/notarize.sh` is
  moved out of `build/release/` right away and never uploaded. Left there,
  it blocks notarizing the real version and can be published by mistake.
- To check SwiftUI states as PNGs, render with `NSHostingView` in an
  offscreen key window (`cacheDisplay(in:to:)`). `ImageRenderer` draws
  `ProgressView` as a placeholder and leaves `ScrollView` content blank.
  A view that reads app singletons renders from a harness built from every
  `Sources/FixDock` file except `main.swift`, plus the harness `main.swift`.
- Reproducing secure input: bring the target app to the front first, then
  enable it (a background enabler's hold ends when you switch apps). Judge
  "did it quit" by `lsappinfo` or a changed pid, not `ps`: TextEdit's
  process lingers after ⌘Q.
- Pixel checks in a harness: a `CGContext`'s memory starts at the image's
  top row, and `CGImage.cropping(to:)` counts y from the top too.
- Computer use cannot grant FixDock (it is not listed as an app), so it
  refuses clicks on FixDock windows and any key while FixDock is frontmost;
  `osascript` keystrokes are refused too. With a granted app in
  front, global capture chords and keys to a key pin do arrive. Read window
  state from `CGWindowListCopyWindowInfo` (bounds, onscreen) by pid. Clicks and
  hovers that only Computer use could do stay owner checks; for scripted
  clicks, see the `CGEvent` item below.
- The agent shell has an empty `LANG`, so `pbcopy` puts an empty string on
  the clipboard for non-ASCII text. Use `LANG=en_US.UTF-8 pbcopy` and check
  with `pbpaste` before judging a clipboard tool.
- A key `CGEvent` posted from the agent shell is dropped unless the shell's
  host app holds Accessibility, which varies by session (`hid.sh guard` in
  verify-fixdock fails closed without it). Do not count on a global shortcut
  firing from it: shortcut presses stay owner checks.
  Mouse clicks do arrive: `osascript` `click menu bar item 1
  of menu bar 2` of the dev process opened its panel (the panel is not in
  the AX tree), and a `CGEvent` click at the "Settings…" button opened
  Settings. Try that before handing a click to the owner.
- A click on the desktop wallpaper can trigger macOS "click wallpaper to
  reveal desktop", which slides every window, floating panels included,
  off screen until an app is activated. Do not judge window positions after
  a wallpaper click; deselect by activating another app instead.
- A restore check (quit, crash, uninstall) passes only when the system state
  matches the saved baseline, the tool's own record is gone (for the fast
  switch, `InputSwitch/journal.plist`), and its log ends in `off`. A matching
  baseline alone hid an exit loop that left the journal in `restoring`.
- Behaviour on the Mac (permissions, menu bar, AirDrop, Finder, real files)
  counts as verified only after the owner runs the numbered test list. Say
  plainly when that has not happened yet.