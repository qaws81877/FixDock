# Privacy

FixDock has no account, no analytics, no telemetry and no crash reporter. Its tools work on this Mac and send nothing anywhere.

FixDock uses the network for three things: checking its own GitHub releases for a newer version (and downloading it when you choose to install it), sending feedback when you press Send, and, while the barcode scanner receiver is on, accepting connections on your local network from a compatible iPhone scanner app you paired with this Mac.

Link previews in clipboard history are a further use. They are off until you turn them on, and then fetch the title and icon of the https links you copy (see the section below).

## What the typing tools read

Text snippets and the Korean/English auto-fix watch the keys you type in other apps, which is what the Accessibility permission is for. They hold the word being typed in memory to decide whether it is a snippet trigger or a word typed on the wrong layout, and forget it at the next space, click or app switch. Nothing typed is sent anywhere, and nothing is read while macOS has secure input on (password fields). The auto-fix judges with two word lists bundled in the app. The only typed words written to disk are the auto-fix's own two kinds, kept in `LayoutFix.json` in FixDock's container on this Mac with owner-only permissions: words you add to its word lists, and a word you undid with ⌘Z three times, which it then learns to leave alone. Fewer undos are counted in memory and forgotten when FixDock quits. Both can be removed on the auto-fix settings page, and a settings export carries the added words only.

Export Snippets writes your snippets, their text included, to a file you pick. Import Snippets first saves a copy of the snippets you have in `SettingsBackups` in FixDock's container, readable only by your account.

The snippet library, if you turn it on, keeps its folders and texts in `SnippetLibrary.json` in FixDock's container on this Mac, readable only by your account. It is not part of Export Snippets, a settings backup or a preset, and it is never sent anywhere.

## Text in clipboard history images

"Read text in images" (Settings › Clipboard history) is off until you turn it on, and turning it on first shows a sheet that says what it reads, keeps and sends; only its Turn On button switches it on, and FixDock keeps the time you confirmed. While it is on:

- **What is read.** The pictures in your clipboard history, the ones already there and each new one, one at a time in the background, with macOS text recognition on this Mac.
- **What is kept.** The text found in each picture (at most 10,000 characters), in `ClipboardHistory.json` in FixDock's container on this Mac with owner-only permissions, beside that picture's entry, so the history search finds the picture and the detail can copy the text. It goes when the picture goes, and turning the option off deletes all of it.
- **What is sent.** Nothing. The text never goes into feedback or the diagnostics log, and a settings backup or preset carries neither the text nor the switch or its consent, so importing one never turns it on.

## Screenshots added to clipboard history

"Add new screenshots" (Settings › Clipboard history) is off until you turn it on, and turning it on first shows a sheet that says what it reads, keeps and sends; only its Turn On button switches it on, and FixDock keeps the time you confirmed. Cancel leaves it off. While it is on and clipboard history records:

- **What is read.** The folder macOS saves screenshots in (the Screenshot app's Options choice, the Desktop unless you changed it) is watched. Each new file that macOS marks as a screenshot, saved after you turned the option on, is read once. macOS may ask once whether FixDock can read that folder; Settings shows whether it is watched, cannot be read or is outside your home folder and not watched.
- **What is kept.** The picture, as a clipboard history item like a copied picture, in FixDock's container on this Mac. It follows the same retention and image space limits, and goes to the temporary history while that is on. A picture already in the history is not added twice. Files that were in the folder before, and files macOS doesn't mark as screenshots, are not added.
- **What is sent.** Nothing. The pictures never go into feedback, the diagnostics log or a settings backup, and a backup or preset carries neither the switch nor its consent, so importing one never turns it on.
- **What is never done.** FixDock never moves, renames, changes or deletes the files, and writes no attributes on them.

## Formatting of text in clipboard history

"Keep formatting of copied text" (Settings › Clipboard history) is off until you turn it on, and turning it on first shows a sheet that says what it reads, keeps and sends; only its Turn On button switches it on, and FixDock keeps the time you confirmed. Cancel leaves it off. While it is on and clipboard history records:

- **What is read.** When you copy text, the RTF and HTML that the app put on the clipboard beside the plain text.
- **What is kept.** That RTF and HTML, with the text item, in `ClipboardHistory.json` in FixDock's container on this Mac with owner-only permissions, at most 1 MB per item (RTF first, HTML if it fits; larger formatting is not kept). It is kept only when the item is the plain text as copied, not when a link or a cleaned link was recorded instead. It is never searched, since search reads the text only. Editing the text in the editor drops its formatting. Turning the option off keeps no formatting from new copies; formatting already kept stays with its item and is deleted when the item is deleted (delete, retention, Clear, or ending temporary history). An older FixDock ignores the new optional key and still reads the file.
- **What is sent.** Nothing. The formatting never goes into feedback, the diagnostics log or a settings backup, and a backup or preset carries neither the switch nor its consent, so importing one never turns it on.

## Editing selected text

"Edit selected text with a shortcut" (Settings › Clipboard history) is off until you turn it on, and turning it on first shows a sheet that says what it reads, keeps and sends; only its Turn On button switches it on, and FixDock keeps the time you confirmed. Cancel leaves it off. It has no shortcut until you record one. While it is on:

- **What is read.** When you press its shortcut, the text selected in the app in front, through the Accessibility permission. Nothing is read at any other time, and FixDock never copies the selection to read it.
- **What is kept.** Nothing. The text is held in the editor window until you close it. Paste puts your edit in place of the selection through the clipboard and then puts back what the clipboard held; clipboard history does not record that paste. Copy puts your edit on the clipboard, where clipboard history records it like any copy while it is on.
- **What is sent.** Nothing. The selected text never goes into feedback, the diagnostics log or a settings backup, and a backup or preset carries neither the switch nor its consent, so importing one never turns it on.

## Recent files from folders in clipboard history

"Show recent files from folders" (Settings › Clipboard history) is off until you turn it on, and turning it on first shows a sheet that says what it reads, keeps and sends; only its Turn On button switches it on, and FixDock keeps the time you confirmed. Cancel leaves it off. While it is on:

- **What is read.** Only the list of files (names, sizes, dates) directly in a folder you added, each time you choose its chip. Only folders on the Mac's internal disk can be added. File contents are never read. While the option is off, FixDock does not read the folder list or the bookmarks at all. If macOS refuses access to a folder, the window says so and offers a button that opens System Settings › Privacy & Security › Files and Folders.
- **What is kept.** The list of folders you added, as macOS security-scoped bookmarks, in a file in FixDock's Application Support folder on this Mac, not in preferences. A file you paste enters the clipboard history like any copied file, as its location.
- **What is sent.** Nothing. Folder and file names never go into feedback, the diagnostics log or a settings backup.
- **What is never done.** FixDock never opens, moves, renames, changes or deletes the files.

## Link previews in clipboard history

"Show link previews" (Settings › Clipboard history) is off until you turn it on, and turning it on first shows a sheet that says what it reads, keeps and sends; only its Turn On button switches it on, and FixDock keeps the time you confirmed. Cancel leaves it off. While it is on and clipboard history records:

- **What is requested.** For each secure web link (https) that you copy, that page, once, from its own website. FixDock reads only the start of the page (up to the end of its head, at most 256 KB) to find its title (the page's `og:title`, else its `<title>`) and its icon. Then at most one more request for the icon, only on the same website (the icon the page names, else `/favicon.ico`); an icon on another website is not fetched. Up to 3 redirects, each of which must again be https to a public address. Everything has to finish within 5 seconds. Each link is fetched once: a link that fails or holds nothing is not tried again, and copying the same link again does not fetch it again.
- **What the website sees.** What it would see if you opened the link in a browser: your IP address, the time and the address you copied, with the header `User-Agent: FixDock`. No cookies are sent or kept, and nothing is cached.
- **What is never fetched.** http links and other schemes, an address with a user name or password in it, links to this Mac (localhost) or to your local network (private and link-local addresses, `.local` names, names without a dot, names whose addresses are private), links copied from apps that clipboard history does not record, and copies clipboard history skips as sensitive. While the option is off, or clipboard history is off, FixDock makes no connection for it at all.
- **What is kept.** The title (one line, at most 300 characters) and a small icon (a PNG of at most 64 pixels, at most 64 KB), beside the link's item in `ClipboardHistory.json` in FixDock's container on this Mac with owner-only permissions. They are never searched, since search reads the text only. The page itself is not kept. Editing the text drops them. Turning the option off stops fetching at once; titles and icons already fetched stay with their items and are deleted when the item is deleted (delete, retention, Clear, or ending temporary history). An older FixDock ignores the new optional key and still reads the file. The title and icon are shown in the clipboard history list (the title before the address, the icon in place of the source app's icon) and in the detail.
- **What is sent.** Nothing elsewhere. The titles, icons and pages never go into feedback, the diagnostics log or a settings backup, and a backup or preset carries neither the switch nor its consent, so importing one never turns it on.

## Quick cycle paste

"Quick cycle paste" (Settings › Clipboard history) is off until you turn it on, and turning it on first shows a sheet that says what it reads, keeps and sends; only its Turn On button switches it on, and FixDock keeps the time you confirmed. Cancel leaves it off. While it is on:

- **What is read.** Only while the clipboard history shortcut is held, that shortcut's own key going down, repeating and coming up and the modifier keys coming up, through the Accessibility permission. Other keys are never recorded, and FixDock adds no event tap. When the switch is off nothing is watched at all.
- **What is kept.** Nothing.
- **What is sent.** Nothing. Nothing goes into feedback, the diagnostics log or a settings backup, and a backup or preset carries neither the switch nor its consent, so importing one never turns it on.

## The update check

- **What is requested.** `https://api.github.com/repos/qaws81877/FixDock/releases/latest`, GitHub's public description of FixDock's newest release. Nothing about you or this Mac is in the request.
- **What GitHub sees.** What any web request shows: your IP address, the time, and the header `User-Agent: FixDock`. The version you run is not sent. There are no cookies and nothing is cached.
- **How often.** About once an hour, 6 seconds after launch, and when you open the menu bar panel if the last check is older than 15 minutes. "Check now" in Settings › About checks at once.
- **Turning it off.** Settings › About › "Check for updates automatically". With it off, FixDock connects only when you press "Check now" or choose "Check for Updates…".

## Downloading and installing

Nothing is downloaded until you click "Download and install". Then FixDock downloads `FixDock-<version>.zip` from the release on GitHub (the link redirects to GitHub's file host). Before anything is replaced, the app checks that the file has the size and SHA-256 that GitHub lists, that it holds only `FixDock.app`, that it is the version offered, and that it is signed by FixDock's developer and notarized by Apple. The new copy then replaces the old one in place and FixDock restarts. If the new version does not start, the old one is put back. The download is kept in FixDock's own folder in `~/Library/Application Support` and removed afterwards.

## Feedback

Nothing is sent until you press **Send** in Settings › General › Feedback. Then FixDock posts the text shown in the sheet to `https://fixdock-feedback.answlals1236.workers.dev`, a small relay run by FixDock's developer on Cloudflare, which forwards it to the developer's Discord.

- **Bug.** Your note plus the report shown under "What will be sent": app and macOS versions, Mac model, language, which tools are on, Accessibility state, the barcode scanner receiver's state and counts (on or off, paused, how many devices are paired and connected), and recent keyboard monitor events. No typed text, no snippet contents, no clipboard, no scanned value or device name.
- **Features & Ideas.** Your text, plus versions, Mac model and language only when "Include technical info" is checked.
- **What Cloudflare and Discord see.** Your IP address reaches Cloudflare, which uses it only to limit how often one address can send. The relay does not pass it on or store it; Discord receives only the text above.
- **Copy instead.** "Copy" puts the same text on the clipboard and sends nothing.

## The barcode scanner receiver

While the receiver is on, FixDock listens on your local network and announces itself with Bonjour (`_fixdock-scan._tcp`) so the scanner app you paired can find it. It also takes connections over Apple's peer-to-peer Wi-Fi, so an iPhone nearby can reach it when the two are not on the same Wi-Fi network, for example on a network that keeps its devices apart; those connections need the same paired key. When the receiver is off or the tool is removed, nothing listens. macOS asks for the local network permission the first time it listens.

- **What others on the network see.** The name `FixDock-` with four random digits, never your computer's name, plus the protocol version and the first eight characters of a random id the receiver made for itself.
- **Who can connect.** Only a device paired with this Mac. Each connection has to complete a TLS 1.2 handshake with that device's own pre-shared key; any other connection is closed before FixDock reads anything from it.
- **Pairing.** Connect a device shows a QR code holding a one-time secret that opens one connection within 120 seconds; the secret never goes over the network. FixDock and the scanner app then agree on a long-term key by an X25519 exchange, both show a four-digit check code, and the device is kept only after you click Allow.
- **Where the keys are.** Each paired device's key is kept in your login Keychain with the device's name and the time it was paired. FixDock never writes a key to a file, a setting or a log. Removing a device deletes its key and ends its connection.
- **What comes in.** Scanned values from the paired device: letters, digits and a few symbols, at most 128 characters each, typed into the field you are typing in, and only while an app you chose for it is in front. They go nowhere else. The diagnostics log keeps message types, results, value lengths and connection events, never a value.
- **What goes back.** The device is told whether each value was typed and, when it was, the name of the app it went into, and whether the receiver is ready, paused or waiting (for example while the screen is locked).
- **What is kept.** So that a value is never typed twice, each scanning session's progress is kept in FixDock's container on this Mac with owner-only permissions: ids, numbers and times, never a value. Removing a device deletes its sessions too.
- **The received log.** Unless you turn it off in the receiver's settings, the newest 500 records are kept in a file of their own in FixDock's container, readable only by your account: the time, the device's name, the scanned values, how each went (typed, duplicate, waiting, refused or to check) and the app a value was typed into. Clear Log deletes that file. The log never goes into feedback, the diagnostics log or a settings backup.

## Copies that never check

The developer build ("FixDock (Developer)"), ad-hoc and self-built copies, and copies signed by anyone else make no network request at all, except the link previews of clipboard history when you turn them on. A release copy outside `/Applications`, or one you cannot change, still checks and shows a new version, but its button opens the release page instead of installing.
