# Verification

Gates: the three commands in `CLAUDE.md`. `swift build` is incremental and
can compile nothing, so it is not a gate; `./build.sh --typecheck` is.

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
- `build/verify/` is scratch: the verify-fixdock `cleanup.sh` deletes it.
  Keep reusable helpers (harnesses, the signed event driver) in
  `build/verify-tools/`.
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

Proof:

- Logic with risk (deletion, compression, parsing) is shown with a small
  harness compiled from the source files themselves, on scratch data.
  `xcrun swiftc -swift-version 5 -o <out> <Sources files> <stubs>.swift <dir>/main.swift`.
  Stub
  `AppFeature`, `Permissions` or `DefaultsKey` instead of pulling in the app.
- A Korean/English layout fix change (rules, thresholds or word lists in
  `Core/LayoutFixSupport.swift`) is proven by every
  `docs/harness/layout-fix/*/run.sh <sources root>` and the `mutations-*.sh`
  next to them, read for 3.4 on as well as the word end: a list's words
  also feed the while-typing prefix rules, and a name's start changed
  correct Korean mid-word (밈처럼 → `alacjfja`) while the word end stayed
  clean. Put each case a review finds into a harness and see it fail on the
  old build before fixing. The harnesses live only in the main checkout's
  `docs/`; for a worktree pass its `Sources/FixDock` as the root.
  For a timing bug, a harness that reproduces the symptom does not prove
  the cause: confirm it with a diagnostic build on the installed app before
  fixing (a reproduced, gate-green fix in P5 was the wrong cause). Live
  key checks go through `hid.sh check <pid> <expected> <keys>` (verify-fixdock),
  which types the keys as a burst, at 73 ms and at 300 ms a key, each from a
  cleared field, and fails if any pace differs: P5 hid at 50 and 115 ms a
  key, Spotlight `ㅋ1` (2026-11-24) hid as a burst.
- Self-update has three harnesses, all on scratch data: the pure policy
  (`Core/UpdatePolicy.swift` alone); the verifier and transport on the real
  release zip, tampered zips and a local feed (`Tools/make-local-feed.sh`,
  a build with the local-feed compile flag); and the helper protocol on
  developer bundles copied to scratch (swap, rollback, guards, sweep
  protection, plain relaunch). Ad-hoc bundles reach only the guards: every
  swap, rollback and eviction case needs a Developer ID-signed old bundle
  and a notarized, stapled newer one. A real update of the owner's app
  needs the owner's click.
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
  state from `CGWindowListCopyWindowInfo` (bounds, onscreen) by pid; clicks
  and hovers stay owner checks.
- The agent shell has an empty `LANG`, so `pbcopy` puts an empty string on
  the clipboard for non-ASCII text. Use `LANG=en_US.UTF-8 pbcopy` and check
  with `pbpaste` before judging a clipboard tool.
- A `CGEvent` posted from the agent shell is dropped (it is not trusted for
  Accessibility), so a global shortcut never fires from it. Shortcut presses
  stay owner checks.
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