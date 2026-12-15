# Changelog

## Unreleased

- Clipboard history: a new window layout. Under the search field a chip row switches between all of the history and pinned items. Each row shows the app it was copied from and how long ago (5m, 3h, 2d). The detail on the right ends in a line with that app, the time and the character count (a picture's size, a file's kind and size), with the rest in its help tag. The … button opens the actions (⌘K) and the expand button gives the detail the whole width. Every key works as before. (#168)
- Screenshots: text mode in the capture overlay. Press T, then drag over text (or click a window, or press Return for the display): the text is read on this Mac and only the text goes to the clipboard and clipboard history, with a short preview of what was copied, or a notice when there is none. A line that mixes Korean and English keeps both. Nothing is saved or pinned. T and scrolling capture (S) turn each other off. (#152)
- Clipboard history: a delete can be undone. After ⌘Delete or Delete in the actions, a line at the bottom of the window says what went and offers Undo; ⌘Z does the same, one delete at a time, and brings pictures back with their image. Undo lasts while the window is open and is gone once it closes or FixDock quits; only then are the deleted pictures removed from disk. When the pinned items are full, an undo that would bring a pin back says so and stays available. (#169)
- Clipboard history: drag an item from the list into another app. Text goes in as text, a picture as an image (in Finder, a new file named after the time it was copied, never replacing one already there), a file as itself; the app you drop on copies it, and the original file stays where it was. Dragging selects nothing, pastes nothing, and leaves the clipboard and the history as they were. (#170)
- Clipboard history: pick several items with Shift-↑/↓ or ⌘-click. Return pastes their text as one, in the order you picked them, joined by a blank line, a new line or a separator you type, with an option to trim spaces at the start and end of each line (Settings › Clipboard history). Images and files are pasted one after another. Text picked together with an image or a file is not pasted or copied: the window says why and nothing changes. ⌘Return copies the picks, ⌥P pins or unpins them, and ⌘Delete deletes them in one step that ⌘Z brings back. Picks stay picked while a search hides them; a line beside the chips counts them and how many the list does not show, and Esc or its × lets them go. (#171)
- Text snippets: Korean date variables, written in Korean whatever the Mac's language: `{{date-ko}}` (2026년 12월 15일), `{{weekday-ko}}` (화요일), and a format after a colon such as `{{date-ko:M월 d일 (E)}}` (12월 15일 (화)). The existing variables work as before. (#158)
- Text snippets: `{{cursor}}` in a snippet's text marks where the cursor goes once the text is in. The space, Tab or Return typed after the trigger is then left out. (#158)
- Text snippets: Export Snippets… and Import Snippets… on the Text snippets page carry the snippets alone in one file, for another Mac or a colleague, without the rest of the settings. An import adds only the snippets that are not already here and changes none of yours; one whose trigger you already use comes in turned off, and a copy of your snippets is saved first. (#158)

## 1.3.0

- New tool, barcode scanner receiver: a compatible iPhone scanner app you connect to this Mac sends what it scans, and FixDock types it into the field you are typing in, as text whatever the input source, with Tab between values and Return after the last (both can be changed or turned off). Installing it opens nothing; turn it on in Settings › Barcode scanner receiver. While it is on, this Mac listens on the local network for the devices you connected, over TLS 1.2 with a key only those devices hold, kept in your login Keychain. Connect a Device shows a QR code that works once within two minutes, then a four-digit code to compare before you allow it. It types only into the apps you choose (none until you add one, or all apps if you pick that), never while the screen is locked, secure input is on or a modifier key is held, and never the same scan twice, even after a restart. The panel row shows what it is doing (Off, No device connected, Connected, Paused, Needs Accessibility) and pauses it: devices stay connected and keep their scans until you resume. The menu bar icon's tooltip has the same line, and the feedback report gains one line with its state and counts, never a value or a device name.
- Barcode scanner receiver: a received log on its Settings page, the newest 500 records with their values, how each went and the app it went into, kept on this Mac with owner-only permissions; turn it off or clear it there. It never goes into feedback or a settings backup.
- Barcode scanner receiver: with "Chosen apps only", a value for an app not on the list brings up a small panel that leaves the keyboard where it is: Always adds the app, Just This Time allows it until receiving is turned off, Don't Allow stops asking until receiving is turned on again. The device keeps the value until then.
- Barcode scanner receiver: choose to type both values, the serial number only or the part number only, and to put `'` before a value made only of digits so a spreadsheet keeps its leading zeros (off by default).
- Settings backup: a full backup no longer carries this Mac's barcode scanner receiver id and network name, so a Mac that imports it keeps its own and a paired iPhone never finds two receivers with one name. Older backup files that hold them import without them.
- What's new: after an update, a "What's new in FixDock" window opens once and lists the changes since the version it last showed. A first install shows nothing, and Settings › Update log keeps every release. (#146)
- Cleaner: "Unfinished downloads" no longer removes a download that an app still has open, checked when it scans and again right before each removal, and it matches only `.download`, `.crdownload` and `.part`. Before, a download still in progress could be removed once it was a day old, and a file of your own ending in `.partial` was removed too. (#124)
- Korean/English auto-fix (beta) works in Spotlight's panel, including the first word typed after ⌘Space, and an app you exclude is judged by where the keys go. (#115, #140, #150)
- Korean/English auto-fix: before it types a fix it checks that the erase took, that nothing is still being composed, that the app did not change and that secure input is off, so a fix no longer lands in the wrong place. The first word after a click or an app change is read from its start instead of being joined to the text before it. (#131, #139)
- Korean/English auto-fix: a word no list holds that reads as a plausible word in the layout it was typed in is left as typed. ⌘Z right after a fix puts the typed word back also when the text before it ends like the word. (#132, #149)
- Korean/English auto-fix: its Settings page shows On This Mac, how many words it changed in the last 14 days and how many of those you undid with ⌘Z. Only the counts are kept, on this Mac, and Reset Counts starts them again from zero. (#141)
- Settings backup: Export Preset… saves a file with the setup only, to hand to a colleague. (#142)
- Screenshots: a scrolling capture that stops at its size or time limit says so, and Esc cancels it. (#137)
- Screen recorder: zooms that touch hand over without zooming out between them, a window recording that has to record all Mac sound says so, and the missing-microphone message shows before the countdown. (#126, #147, #148)
- The fast switch and cleaning mode report on their pages when macOS keeps keys from them, secure input included. (#138)
- Text snippets: a Korean trigger in Spotlight is selected back and replaced instead of erased key by key, and `ㅋ1` no longer leaves a stray ㅋ. (#112, #114)
- URL cleaner: removing a tracker next to an empty pair no longer leaves a stray `?` or `&`. (#120)
- Strings: English says "1 item", "1 snippet" and "1 photo" for one, and the Korean AirDrop notification uses 으로 after the zip name. (#122, #125)

## 1.2.0

- Korean/English auto-fix is marked Beta, an experimental feature: a badge in the feature hub, "(Beta)" in its Settings page title, and one line on that page. The README says so too.
- Korean/English auto-fix: an undo with ⌘Z is now counted in memory, and only a word undone three times, and so learned, is written to `LayoutFix.json`. Before, every undone word was written from the first undo, and entries undone once or twice never showed on the Settings page. On its first launch this version removes those entries; a file it cannot read whole is left untouched. PRIVACY.md, the README and the page's caption now say what is stored: the words you add and the learned words, on this Mac only.
- New tool, Korean/English auto-fix: a word typed on the wrong layout (dkssud for 안녕, ㅗ디ㅣㅐ for hello) is erased and typed in the right one when you press Space, Tab or Return after it. It judges on this Mac with two bundled word lists (adapted from FrequencyWords, CC BY-SA 4.0, credited in NOTICE). Words with digits, addresses, all-capital words and words edited after an arrow key or a shortcut are left alone, apart from a Korean particle or ending typed onto them (see below). It rests while macOS secure input is on (password fields), while another layout fixer runs, and in the apps you exclude. Two-key words typed on the English layout are left alone, since `rm` and `cp` are as likely as 그 and 체, unless a Korean word comes right before them (see below). With the fast Korean/English switch installed, the input source moves to the language of the fix.
- Korean/English auto-fix: a name no word list holds, typed on the Korean layout (herdr, supabase), is now fixed too when its keys read clearly as English rather than Korean typing. It judges only words of five keys or more. Korean with a slip or a chat tail (안녕ㅎ, 웃겨ㅋㅋ), shorthand (ㅇㄷ, ㅇㄷ야) and faces (ㅠ개ㅠㅠ) are left as typed.
- Korean/English auto-fix: about 300 developer names FixDock chose (AI models and tools, command-line tools, editors and apps, languages and services, for example terraform, vercel, ghostty, anthropic) now count as English words, so they are fixed when typed on the Korean layout and left alone when typed right.
- Korean/English auto-fix: an English word with a Korean particle or ending typed straight after it, in one layout, is split: `stagingdp` and ㄴㅅㅁ햐ㅜㅎ에 both become staging에, `deploygkfrpdy` becomes deploy할게요, and capitals, version names and names work too (API에서, v2에, mp3에, Github에). Another short code with a digit, such as a1 or x2, stays as typed. The English part stays English and the particle or ending becomes Korean. The particles and endings come from a list FixDock wrote; a word that only ends like one (cargo, bendy) is left alone.
- Korean/English auto-fix, with "fix while typing" on: the Korean ending changes as you type it, before the Space: `deploygkfrpdy` typed on the English layout shows deploy할게요, and the input source moves to Korean at `gk`. ⌘Z puts the whole word back in English letters (`deploygk`).
- Korean/English auto-fix: right after a Korean word, a two-key word typed on the English layout that is a common Korean word and no English one (dl, rj) becomes Korean (이, 거). Commands such as rm, cp, db and gh stay.
- Korean/English auto-fix: inside a Korean sentence, 가, 나, 요 and 야 typed straight after a short English word are split too (`pushrk` becomes push가, `codedy` code요). With "fix while typing" on, 가, 나 and 요 change as you type them; 야 waits for the Space, unless the English word itself was typed on the Korean layout and fixed as you typed it. After an English word, or at the start of a line, these stay as typed when typed on the English layout; typed on the Korean layout they are split there too (ㅔㅕ노가 becomes push가).
- Korean/English auto-fix: a short English word of three or four letters typed on the Korean layout with a Korean particle is split too (ㅔㅕ노에 becomes push에, ㅠㅎ에 bug에, and node가 after a Korean word). With "fix while typing" on, four-letter words and short commands such as npm and css change as you type them. A Korean word typed with a slip is never split (힘을 with ㅇ typed twice stays as typed).
- Korean/English auto-fix: a two-key word left as typed is fixed once the next word turns out to be Korean, so `dl dkssud` becomes 이 안녕 even with nothing before it. Only the word right before, only when nothing (a click, an arrow key, a Backspace) came between, and commands such as rm and cd stay. ⌘Z puts both words back.
- Korean/English auto-fix, with "fix while typing" on: typing fast right after a word changed while you type it no longer loses the Korean ending (`stagingdp` typed quickly on the Korean layout becomes staging에). macOS still marks the next keys with the old layout for a moment; FixDock now reads them in the layout it just switched to, until you switch the layout yourself.
- Korean/English auto-fix, with "fix while typing" on: a key no longer goes missing right after the fix changes the input source in the middle of a word (`pushrk` came out pushㅏ and `Tkdlqjrj` 싸ㅣ버거 about one time in three when typed by hand). The word's keys now go out 40 ms after the switch.
- Korean/English auto-fix: an all-capital abbreviation typed on the Korean layout with Shift held (ㅖㄲ, ㅁㅖㅑ) becomes PR, API, and the layout stays Korean for the next word (`PR dhffuwnj` on the Korean layout gives PR 올려줘). Korean typed with Shift stays: whole syllables (싸), one key repeated (ㅖㅖ, ㅃㅃ) and double-consonant shorthand (ㄲㅆ, ㅃㅇ). ㅇㄷ now counts as chat shorthand and is no longer changed to `de`.
- Korean/English auto-fix: short Korean typed on the English layout by mistake is fixed too. Consonant shorthand such as `de` becomes ㅇㄷ (de is in the English list but loses to chat), one double-consonant key repeated with Shift becomes that jamo (`QQ` ㅃㅃ, `TT` ㅆㅆ, `PP` ㅖㅖ), and Shift on a double consonant with a vowel becomes the syllable (`Tk` 싸, `Qk` 빠) unless an English word or command spells it (To stays). The layout moves to Korean. Commands such as rm, cd, db and gh stay; `de facto` typed on the English layout now starts with ㅇㄷ.
- Korean/English auto-fix, with "fix while typing" on: an English word typed on the Korean layout can now change at its third key instead of its fourth (ㄴㅅㅁ becomes `sta` on the way to stay, ㅛㅐㅕ `you`, ㅎㄷㅅ `get`), when a common English word starts with those keys and their Korean reading opens with a jamo on its own, which Korean typed on purpose does not. Chat shorthand and faces (ㅎㄷㄷ, ㅇㅁㅇ, ㅠㅁㅇ), readings that open with a syllable (쇓 for `the`, 새ㅐㅐ) and keys one slip away from a Korean word (ㅈㅁㅅ for 점심, ㅗ디 for 되) still wait for the fourth key or the Space.
- Text snippets now run on a typing tap shared with the auto-fix. Keys typed while an expansion or a multi-line paste is under way are held and arrive after it, in order; before, they could land in front of a paste.
- Korean/English auto-fix: two word lists of your own on its Settings page, "always fix" and "never change", up to 200 words. A word typed on the other layout that is in "always fix" becomes its text at the word end (from its third key with "fix while typing" on, for words of four keys or more); a word in "never change" is left as typed. A fix undone with ⌘Z is learned into "never change", marked as learned and removable. The lists are stored in `LayoutFix.json` (version 2; version 1 is upgraded) and a settings export carries the added words. A shortcut, Control-Option-Command-K by default and recordable, turns the auto-fix on and off while the tool is installed and shows a short notice. (#109)

## 1.1.1

- FixDock now describes itself as a small set of menu bar tools for people who use a Mac in Korean (README and the onboarding welcome). The onboarding text names both network uses, the update check and feedback.
- URL cleaner: Naver's ad click token (`NaPm`), its search ad tracking fields (`n_media`, `n_query`, `n_rank`, `n_ad_group`, `n_ad`, `n_keyword_id`, `n_keyword`) and the NT fields (`nt_source`, `nt_medium`, `nt_detail`, `nt_keyword`) are removed on every site. Each can be switched off in Settings › URL cleaner.
- Media: zipping files whose names are not plain ASCII (Hangul, accents) no longer fails. The check after zipping read the names with `zipinfo`, which prints such names as question marks, so the archive never matched and the job reported an error. Names are now read with `bsdtar` in a UTF-8 locale, and are stored precomposed (NFC) so Hangul names are not split into jamo on Windows.
- Clipboard history: the actions (⌘K and the right-click menu) gain "Paste with Korean/English Keys Swapped" for text typed on the wrong layout, up to 2,000 characters: `dkssud` pastes as 안녕, `ㅗ디ㅣㅐ` as hello. The history keeps the text as it was copied.
- Installing several tools at once (Install all, onboarding) asks for one missing permission, the first in tool order, instead of opening System Settings once per tool. Features › Permissions lists the rest.
- Importing settings no longer opens a permission request just before the restart.
- Features › Permissions stops re-reading permissions when the Settings window closes.
- Permission texts name the fast Korean/English switch and the screen recorder.

## 1.1.0

- Self-update: `UpdatePolicy.attemptIsFinished` keeps an attempt folder the helper left without a report for `movedAsideLifetime`, the same rule as `restoreFailed` and `evictionFailed`. Before, a helper that died after moving the installed copy aside (or after the forward swap) and before writing its report let the next sweep delete the previous copy, leaving no working FixDock. Found with a TLA+ model; not reproduced on a real device. A report-less attempt now stays on disk for up to 30 days. (#79)
- Cleanup with no behaviour change: dead code removed, comments moved back onto their declarations or corrected, `build.sh` records `FixDockSourceRevision` when run by a relative path, and the README, CONTRIBUTING and SECURITY text about the build and the network uses matches the code and `PRIVACY.md`. (#80)

## 1.0.9

- Quit protection: the ⌘Q notice no longer gets stuck invisible. FixDock reused one panel for the whole run, and when the system's show fade was cut short by the key-up, the window server kept the panel at alpha 0 while AppKit believed it was 1, so later shows changed nothing. The system fade is off, each show resets the panel's level, alpha and size (and recreates a panel the window server has dropped), and 0.25 s after a show FixDock checks the window server and, if the notice is not on screen, shows it again in a new panel, once per show. Hidden panels are dropped after a display change, wake or session return. Each recovery is written to `diagnostics.log`. Short-tap timing is unchanged.
- Text snippets: Hangul triggers (such as ㅋ1) expand again while the Korean 2-Set source is on; 1.0.8 compared only by key position and missed them. Latin triggers are matched by key position and Hangul triggers by the jamo typed, the longest trigger wins, and the characters to delete are counted with the 2-Set composition rules.

## 1.0.8

- Video compression: the resolution levels (high, medium, low) now encode once with a bitrate cap that is also at most 80% of the source's, so phone videos get smaller at every level. Before, the fixed presets re-encoded at a set rate and an iPhone HEVC clip could come out as large as the original or larger. The target size can be typed as well as stepped; a typed value is clamped to 1...512 MB and text that is not a number reverts to the saved size.
- Text snippets: Latin triggers expand while the Korean 2-Set input source is on. Keys are matched by position, and the characters the Korean input method composed are counted by the 2-Set composition rules before they are deleted.
- Quit protection: the first 20 times the ⌘Q notice is shown each run, FixDock records in `diagnostics.log` whether it reached the screen (front app, macOS version, window number, visibility, occlusion, window server state, frame, screen), right after it is shown and 0.25 s later.
- Settings opens tall enough to show the whole sidebar, down to App › Advanced, capped at the screen's height.

## 1.0.7

- Settings has a native toolbar. The sidebar toggle and Back/Forward sit in one capsule right of the window buttons, followed by the current page's name, which is also the window title. Command-[ and Command-] go back and forward, Control-Command-S shows or hides the sidebar. History records page changes only, not the Features tab, drops pages whose tool was removed, and starts empty each time the window opens.
- A search field at the top of the Settings sidebar finds pages and the labels on them (card titles, toggles, section names, tools and permissions), in the app's language and in English. Results replace the sidebar while you type; choosing one opens its page. The labels come from a typed index in `Sources/FixDock/UI/SettingsSearch.swift`, which every page and tool must fill.

## 1.0.6

- Opened from a disk image (or from a copy macOS runs from a temporary location), FixDock offers to move itself into `/Applications` before it starts anything, and reopens from there. A copy already in `/Applications` is moved to the Trash first, never deleted, and put back if the move fails; a newer installed copy is opened instead. Only a copy signed with the release's Developer ID offers this. The new copy must be notarized and carry the same signature, checked before the move and again in `/Applications`, before it is opened. On an account that cannot write to `/Applications`, FixDock says so and keeps running from the image.
- `Tools/make-dmg.sh` packs the notarized app into a drag-to-install disk image beside an Applications shortcut, then signs, notarizes and staples the image.
- Permission guide: when a tool needs Device Control and Data Access (Accessibility), Screen & System Audio Recording or Full Disk Access, FixDock opens that System Settings pane and shows a card beside the window; dragging the running app's icon from the card into the list adds it. The list area is highlighted when the window is found, and the highlight never blocks clicks or drops. Permission names follow the running macOS in Settings, the panel, onboarding and the guide.
- Settings: Permissions is a tab under Settings › Features. A card above the tool list shows the installed count on a bar, with Install all and Remove all on its right. A collapsible App category at the bottom of the sidebar holds Shortcut, About, Update log and Advanced.
- Settings › Update log shows each release's changes in English or Korean from `Sources/FixDock/Core/Changelog.swift`; `Tools/check-shell.py` fails while its first entry is not the `Info.plist` version.
- Settings › Advanced: export the app's settings to an XML property list and import one back. Import checks the file, asks first, writes a safety copy of the current settings to `SettingsBackups/` in FixDock's Application Support folder, writes only portable keys (tool availability through `FeatureRuntime`) and restarts. Remove all permissions runs `tccutil reset All` on FixDock's own bundle id after a confirmation and restarts.
- Releases attach `FixDock-<version>.dmg` beside the zip; the updater still reads only the zip.

## 1.0.5

- New tool, clipboard history (restored from upstream): Command-Shift-V opens a two-pane window centred on the screen under the pointer. On the left, a search field, a type menu (all types, image, text, link, colour, file, email) and the history grouped Pinned, Today, Yesterday, This week, Earlier; on the right, a preview and details (source app, kind, dimensions, size, path, characters, words, when it was copied). Return pastes into the app you were in, Command-Return copies, ⌘K opens the actions (paste, copy, pin, show in Finder, delete), ⌘P opens the type menu, Option-P pins, Command-Delete removes, Escape closes; a click selects, a double click pastes. Without Accessibility, Return copies and says so.
- Text, pictures and files are recorded. Pictures are kept in FixDock's Application Support folder (pictures over 50 MB or 64 megapixels are skipped); files are kept as their location, the first 32 of a copy, and temporary files are skipped. Text with a picture beside it (a spreadsheet selection) is kept as text. The screenshot tool's copies (picture, QR, recognised text, picked colour) and the recorder's GIF copy are recorded too. Settings › Clipboard history can turn pictures and files off.
- Pinned items stay; the rest is kept for 1, 7, 30 (default) or 90 days or forever, at most 1,000, and pictures up to 250 MB, 1 GB (default), 5 GB or without a limit, oldest first. Copies marked secret or transient by their app and copies made in excluded apps are not recorded; while the URL cleaner is on, links are kept cleaned. The history is `ClipboardHistory.json` beside a `ClipboardHistoryImages` folder; FixDock removes a stored picture only after the history no longer lists it and has been saved. A history file FixDock cannot read is left untouched and recording stops until you deal with it. Another app holding Command-Shift-V receives the key too.

## 1.0.4

- Screenshot pins: every capture now stays on screen as a pin where it was taken, at its own size (shrunk when larger than about half the screen). The corner preview card is gone. Drag to move, drag an edge to resize. A floating bar under the selected pin has Save (and Save As), Copy, Share, Extract Text, Edit, QR when a code was found, a handle to drag the image into other apps, Settings (opacity, shortcuts, Close All) and Close; the right-click menu has the same items. While a pin is selected: ⌘S save, ⇧⌘S Save As, ⌘C copy, ⌘E edit, ⌘T extract text, ⌘W or Esc close. A new capture hides the previous pin; closing the top one brings back the one under it (up to 20). Editing hides the pin and brings it back with the edit. "Show preview" is now "Pin the capture on screen" (on by default), and "Save as a PNG file" is off by default.
- A window captured on a second display is pinned on that display, not the main one.
- Capture sounds: a short focus beep when a drag starts and a shutter when a window, area or whole screen is captured. They follow the system alert volume and sound effects output, and can be turned off in Settings › Screen capture (on by default). The sounds are CC0 clips from Freesound, credited in NOTICE.
- Snap to lines: while you drag a capture area, its corners snap to horizontal and vertical lines within a few points, such as window edges and table rules. Turn it off in Settings › Screen capture (on by default).
- Feedback moved to Settings › General › Feedback, with Bug and Features & Ideas tabs. Send posts the report to the FixDock developer through a small relay; Copy still keeps it on this Mac. Nothing is sent until you press Send. What is sent and who sees it is in PRIVACY.md.

## 1.0.3

- Quit protection and text snippets now say why they hear no keys. While another app holds secure input (a password field, a sign-in window, Terminal's Secure Keyboard Entry), macOS hides typing from both, so ⌘Q passes straight through and snippets do not expand; their Settings pages now show this with the app macOS names. A keyboard monitor macOS refuses to start is shown and retried every few seconds. Both are written to the log (category `keyTaps`).
- Settings › About › Feedback… copies a note together with a diagnostics report (versions, which tools are on, keyboard monitor state and recent events). Nothing is sent; paste it wherever you want. The events are kept in `diagnostics.log` in FixDock's Application Support folder and never include typed text or snippet contents.
- New tool, fast Korean/English switch (adapted from gksdud, MIT): Caps Lock switches the input source on press, without a wrong first letter. FixDock maps Caps Lock to F19 and points "Select the previous input source" at it while the tool is on, and puts both back when you turn it off, quit or uninstall (also after a crash, at the next launch or from `Tools/uninstall.sh`).
- Fast switch: hold the key for half a second to switch to English and turn Caps Lock on or off (on by default).
- Screenshot preview: Copy and Save confirm with a short "Copied!" or "Saved!" at the bottom centre of the screen. Copy now copies again even after the automatic copy and keeps the preview open, so you can still save or edit.
- Screenshot editor: resting the pointer on a tool in the left rail shows its name and key.

## 1.0.2

- Scrolling capture: frames now come from a live stream at up to 60 a second instead of a screenshot every 120 ms, so fast scrolling no longer skips frames. After a skipped frame the capture carries on instead of skipping every later frame, scrolling back up never adds rows twice, and returning to where it stopped leaves no hole.
- Scrolling capture: a sidebar or other fixed panel inside the area no longer breaks matching or repeats down the image; below the first screen it is filled with its background colour. The frame and bar around the area never show up in the picture, and long captures use far less memory.
- Screenshot loupe: Z steps off, regular and large (Shift-Z steps back); large shows 21 × 21 pixels with grid lines. The overlay opens with the loupe on, and a setting can start it off. A cross marks the centre pixel, and thin blue lines through the pointer replace the cursor while the overlay is up.
- Colour copy (C) and the loupe label use the format chosen in Settings › Screen capture: HEX, HEX without #, `rgb()` or `hsl()`.

## 1.0.1

- Updates: FixDock checks its own GitHub releases (about hourly, and when the panel opens) and can download, verify, install and restart into a new version from Settings › About, the panel banner or "Check for Updates…". A version that does not start is rolled back. Only the notarized release in /Applications installs in place; developer and self-built copies never check. Turn it off in Settings › About; what is sent is in PRIVACY.md.
- The update window shows release notes with their headings and lists, and Korean update text writes versions one way.
- Install with Homebrew: `brew install --cask qaws81877/tap/fixdock`.

## 1.0.0

First public release. All nine tools are in; install the ones you want from Settings › Features.

- Quit and close protection: Command-Q and Command-W wait for a confirmation.
- Cleaning mode: the keyboard is locked until Escape is pressed five times.
- Text snippets: a typed trigger expands into saved text.
- Media: images and videos compressed beside the originals, one zip or separate files.
- AirDrop auto-zip: photos received by AirDrop are compressed and zipped, the originals go to the Trash.
- Cleaner: caches, logs, leftovers and backups reviewed by category and removed after a confirmation.
- Screenshot: capture overlay (Control-Option-Command-4), full screen (Control-Option-Command-3), last region, loupe, colour picker, scrolling capture, preview with pin, QR and text copy, and an editor.
- Screen recorder: region, window or display with countdown, pause, microphone and system audio, pointer and typing tracks, a preview, and an editor with trim, zoom, overlays and MP4 or GIF export.
- README and onboarding describe the tools and the permission each one uses.
- Signed with a Developer ID, the hardened runtime and a secure timestamp, and notarized.

## 0.2.0

- URL cleaner. Copied links lose tracking parameters on this Mac. The rules and the manual cleaner are in Settings and in the menu bar panel.

## 0.1.0

First FixDock shell.

- Forked from vorssaint-utils `1cdbd59b1c7dccd036ec1713b2ea048334990d06`.
- Menu bar app, settings, feature catalog, onboarding, permission guide, global shortcut.
- Feature modules are not included. See NOTICE for the full modification list.

The upstream changelog describes vorssaint-utils, not FixDock. It is in the git history of the import merge (`7336fd329db673743444ce169c1373097be9765a`), not in this file.
