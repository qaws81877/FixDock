# Layout fix verification

- Applies when you change any of these in `Sources/FixDock`: `TypingTap.swift`,
  `TypingSupport.swift`, `LayoutFixSupport.swift`, `LayoutFixService.swift`,
  `SelectedTextReader.swift`, `InputSwitch*.swift`, `OwnKeyEvent.swift`,
  `KeyTapHealth.swift`. Also when a report says letters vanish or only the
  last letter stays. It does not apply to other tools.
- Most layout fix bugs happen between the key events FixDock sends and the app
  that receives them. Pure logic tests have passed while such bugs shipped. So
  there are three layers, and a pass in one never replaces the next.

## Layer 1: unit tests (always)

- Run `swift test --parallel`. Pass means exit 0 and zero failures. A skipped
  test is not a pass.
- Read the suite that matches your change and check that it holds the case
  your change alters. If it doesn't, add one.
  - Rules and word lists: `LayoutFixRulesTests`, `LayoutFixCorpusTests`,
    `LayoutFixGapTests`, `LayoutFixThreeKeyTests`. Add a corpus line.
  - Plan steps and erase checks: `LayoutFixPlanTests`, `LayoutFixDiagnosticsTests`.
  - Typing gate and fast switch hand-off: `TypingGateStreamTests`,
    `InputSwitchHandOffTests`. Cover both orders of a notification arriving
    before and after the end of a plan.
  - Tap lifetime and health: `KeyTapHealthTests`, `TypingLiveSourceTests`.
- Unit tests pin the events `TypingTap` builds (`OutputEvent.posted`), not
  how the receiving app takes them. They can't see the receiving app, input
  method timing, or Accessibility delays. Never report a Mac behaviour as
  working from them alone.

## Layer 2: local harness (required for input path changes)

- Required when you touch how keys or strings are sent: `TypingTap`, the
  output events, the plain and mid-word runs, `SelectedTextReader`, wait
  times, or the hand-off. A rules-only change needs only the short suite.
- The harness is `Tools/layoutfix-harness`. Follow its README for one-time
  setup, starting the two probe windows, and the Accessibility and Input
  Monitoring grants. Rebuilding the driver changes its signature, so grant
  again.
- Commands, from the harness directory:
  - e1 (text posted, no FixDock running):
    `driver/build/layoutfix-harness preflight --suite e1`, then
    `driver/build/layoutfix-harness run --suite e1 --evidence evidence`.
  - e2 (US key codes, developer build running, installed app not):
    `driver/build/layoutfix-harness preflight --suite e2`, then
    `driver/build/layoutfix-harness run --suite e2 --evidence evidence --switch-key F19`.
  - short (e2 with 3 repeats at 80 ms):
    `driver/build/layoutfix-harness run --suite short --evidence evidence --switch-key F19`.
  - v3 (e2 plus `pro` on 2-Set and `qldnlxkr` on ABC, each ended with Space
    and with Return): `driver/build/layoutfix-harness run --suite v3 --evidence evidence --switch-key F19`.
    `--words pro,qldnlxkr` keeps only those words, for long repeats.
  - The shipped build before a fix: add `--target public` with the
    installed app running and the developer build stopped.
  - `selftest` posts nothing. Run it after editing the harness itself.
- Stop on a failed preflight. Without `--switch-key`, a wrong input source
  stops the run and names the source to set.
- PASS: every text the probe page wrote equals the expected string, and
  repeated cases pass 20/20. A contenteditable field shows a trailing space
  as U+00A0; the driver counts it as a space. 19/20 is a FAIL. Accessibility values are
  recorded, never judged.
- Exit 0 means all finished cases passed, 1 means a finished case failed. An
  abort (exit 3 or 4) is neither pass nor fail. Report it as aborted and
  ask again before rerunning.
- Report the suite, case count, failures, aborts and the evidence folder.
  If you couldn't run it, say so and hand layer 3 to the owner.

## Layer 3: owner checks

- Hand over only what the harness can't reach, as one numbered list. Each
  item says what to type and what must appear. Example items:
  1. In a commercial chat app's message box, empty, type `dkssud` and Space.
     `안녕 ` must appear. Do it once fast and once slowly.
  2. Same box, type `gksrmfdlqslek` and Space. `한글입니다 ` must appear.
  3. On the 2-Set layout, type `cary` and Space. `cary ` must stay as typed.
  4. On a real keyboard, switch with Caps Lock and repeat items 1 and 2.
- Record which items passed and which weren't reported.

## Test discipline

- No time-based tests. Gate tests take `now` as an argument. Follow that.
- Break the fix briefly and watch the new assertion fail, then restore it.
  An assertion you never saw fail proves nothing.
- Fix a reported bug by adding its corpus line first and seeing it fail.
- Never pin wording or log text. Corpus lines hold only words and keys, no
  real conversations, company names or private paths.

## When a report says "works sometimes"

- Decide which path the word took before anything else. Fix while typing
  re-sends keys. The word-end fix injects a string. A receiving app treats
  the two very differently, and one word that flips between them looks like
  an intermittent bug.
- Read the diagnostics log (read only) for lines like these, in this order:
  1. A line saying the fix gave up on a word, and why.
  2. A line saying the fix stopped partway. A stop for `landing` comes
     after a `landing read` line in counts: the caret and the length of
     the text before it, before the erase and when the check gave up. A
     length that never changed means the erase did not land; anything
     else means the field showed it late or differently.
  3. A hand-off line: the source was asked for and did not arrive, with
     the outcome (timed out, another source, refused).
  4. Mode lines: the tool went between active, resting and off, and why.
  5. Typing tap lines: a running tap stopped and why, a run loop that ended
     with no stop asked, the periodic check restarting the tap or switching
     it on, a run of letter keys read against their stamp, the check
     reading the source again, and 2-Set named for a while with keys still
     laid out in ABC. The first letter after a change also names the layout
     keys were laid out in then. A report of dropped or Latin letters on
     2-Set: look for that layout line around the time.
- Gave-up and stopped lines show the decision, and say whether the word was
  being typed or had ended. Hand-off and mode lines show whether the tool
  could act. Tap lines show whether FixDock was listening at all.
- Debug-level output isn't kept on disk. Stream it only while you reproduce,
  then stop the stream and say so in the report.

## Before a live run

- Ask the owner first if the Mac is in use. Synthetic keys land in whatever
  is frontmost.
- Check that no `swift-build`, `swift-test` or `xcodebuild` is running.
- For a developer build run, quit the installed app, with the owner's OK. Two
  builds would fix each word twice, and the harness preflight fails while both
  run.
- Start the developer build with its claim flags, `-layoutFixDeveloperClaim YES`
  and `-inputSwitchDeveloperClaim YES`, through `open -n "<bundle>" --args ...`.
- The developer build has its own Accessibility grant. Check it is granted
  before the run, or the tap never delivers a key.

## After a live run

- Quit both probe windows and the developer build.
- Confirm with `pgrep -lf LayoutFixProbe` and
  `pgrep -lf layoutfix-harness/web/main.js`. Both must print nothing.
- Start the installed app again if you quit it.

## Running the harness in a macOS VM

- A guest VM keeps synthetic keys off the Mac someone is using. Use a
  throwaway clone of a prepared base image, one VM at a time, and delete it
  afterwards. With Tart: `tart clone <base> <test-vm>`, then
  `tart run --no-graphics --dir=share:<host-dir> <test-vm>`, then
  `ssh admin@$(tart ip <test-vm>)`. The shared folder is
  `/Volumes/My Shared Files/share` in the guest.
- Build the developer bundle on the host (`./build.sh --dev`) and copy it into
  the guest's `~/Applications`. Copy the harness as an archive with its built
  `web/bundle.js`: a shared folder breaks the links in
  `node_modules/.bin`. In the guest run `(cd web && npm ci)`, `sh appkit/build.sh`
  and `sh driver/build.sh`. The host's compiler targets the host's macOS, and
  an older guest refuses the probe built there.
- Anything that needs the login session (the developer build, the probes,
  the driver) runs through `sudo launchctl asuser <uid> sudo -u <user> <cmd>`.
  Start every app with `open`, the web probe too:
  `open -n web/node_modules/electron/dist/Electron.app --args "$PWD/web/main.js" --state-dir "$PWD/state"`.
  Started as a plain child of the SSH shell, Electron answers no
  Accessibility call.
- Grant Accessibility, Input Monitoring and event posting to the developer
  build and to `driver/build/layoutfix-harness` inside the guest only.
- Turn the tools on in the developer build before it starts, with
  `defaults write io.github.qaws81877.fixdock.dev <key> -bool true` for
  `featureAvailable.layoutFix`, `featureAvailable.inputSwitch`,
  `layoutFixDeveloperClaim`, `inputSwitchDeveloperClaim`, `layoutFixEnabled`,
  `layoutFixWhileTyping`, `inputSwitchEnabled` and `onboardingComplete`. The
  diagnostics log must then show the layout fix going active and both taps
  running. The fast switch maps "Select the previous input source" to F19,
  which is the key `--switch-key F19` sends.
- No keyboard is held in a guest, so the Fn flag an F-key event carries stays
  set after the fast switch's F19. Set the Globe key to do nothing
  (`defaults write com.apple.HIToolbox AppleFnUsageType -int 0`), turn the
  dictation shortcut off, and restart the guest. Otherwise a dictation prompt
  or a Quick Note takes the focus and the run aborts.
- Electron builds its Accessibility tree slowly the first time. Focus the
  Slate field and read the focused element once before a run, or the focus
  guard aborts it.
- Close a dialog in the guest through its VNC screen
  (`tart run --vnc-experimental`). Never kill a system agent: process listing
  in the guest hung after one was killed.
- Afterwards `tart stop <test-vm>` and `tart delete <test-vm>`, and check
  `tart list` shows only the base.
- A guest is not the owner's Mac: another macOS version, a virtual keyboard,
  no real chat app. A guest pass narrows layer 3; it does not replace it.
  Match the guest's macOS major version to the report's: how late a field
  shows an erase can differ between versions.
- A lock and unlock in the guest leaves the driver unable to read the
  focused element until the guest restarts. Do lock tests last, or
  restart the guest after them.
