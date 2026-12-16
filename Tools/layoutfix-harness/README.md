# Layout fix harness

Local probe for the Korean and English layout fix. It types into two throwaway windows and checks that the text those windows recorded equals the expected string.

It stays on this Mac. Accessibility and Input Monitoring are granted per machine, and a hosted runner cannot grant them.

## One-time setup

From this directory (Electron and Slate are fetched from the npm registry at the versions `web/package-lock.json` pins):

    (cd web && npm ci)
    sh appkit/build.sh
    sh driver/build.sh
    cd web && bun build src/app.jsx --outfile bundle.js --target browser --format iife

Grant Accessibility and Input Monitoring to the terminal and to `driver/build/layoutfix-harness`. A rebuild changes that binary's signature, so grant them again after `driver/build.sh`.

## Start the probes

Use one state directory for both. The path must not contain spaces.

    mkdir -p state
    web/node_modules/.bin/electron web/main.js --state-dir "$PWD/state"
    open -n appkit/build/LayoutFixProbe.app --args --state-dir "$PWD/state"

The web window title is LayoutFix Probe (web). The AppKit window title is LayoutFix Probe (AppKit). Each writes its port into the state directory.

## Run

e1 posts text with no FixDock running. Neither the installed app nor the dev build may be running.

    driver/build/layoutfix-harness preflight --suite e1
    driver/build/layoutfix-harness run --suite e1 --evidence evidence

e2 types US key codes while the dev build is running and the installed app is not. Pass `--switch-key` when the current input source is not already the one the case needs. F19 is key code 80. Without that flag, a wrong source stops the run and tells you which source to set.

    driver/build/layoutfix-harness preflight --suite e2
    driver/build/layoutfix-harness run --suite e2 --evidence evidence --switch-key F19

short is e2 with 3 repeats and an 80 ms interval:

    driver/build/layoutfix-harness run --suite short --evidence evidence --switch-key F19

v3 is e2 plus two more Space cases (`pro ` on 2-Set Korean, `qldnlxkr ` on ABC), each also run with Return in place of the final Space. Return is key code 36. A contenteditable field records a Return as a new block with no newline in its text, so its Return cases expect the text without the trailing newline; textarea, slate and textview record "\n". `--target public|dev` (default dev) picks the app under test: `public` needs the installed app (io.github.qaws81877.fixdock) running and the dev build stopped, and applies to e2, short and v3.

    driver/build/layoutfix-harness run --suite v3 --evidence evidence --switch-key F19 --target public

`--words pro,qldnlxkr` runs only the cases whose keys, without the end key, are listed, for long repeats of one word.

`selftest` checks the key map, the focus guard, the summary, and argument parsing. It posts nothing and creates no tap.

## PASS

A case passes only when the text the probe wrote equals the expected string. Accessibility values are recorded and never judged. e1 repeats each case 5 times by default. e2 repeats 20 times, and those repeats pass only at 20/20. short repeats 3 times. Exit 0 means every finished case passed. Exit 1 means at least one finished case failed. An abort, exit 3 or 4, is neither a pass nor a fail.

## Safety

Before every key batch the frontmost app must be the probe, and the focused element must belong to that probe and carry the expected field id. Otherwise nothing is posted, `aborted.txt` is written, and the process exits 3.

A listen-only session tap runs for the whole run. A key down whose marker is neither the harness marker nor a FixDock marker, or any mouse down, means the owner touched the Mac. The run exits 4.

The input source is never selected by API. It changes only when `--switch-key` is posted. The run then waits up to 1 second and reads the source again. If it is still wrong, the run aborts.

Events are posted at the HID tap, so a session tap can see them. They carry a harness marker distinct from FixDock's markers.

## Cleanup

Quit both probe windows, then confirm they are gone:

    pgrep -lf LayoutFixProbe
    pgrep -lf layoutfix-harness/web/main.js
