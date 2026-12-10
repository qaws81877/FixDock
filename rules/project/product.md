# Product

Needs the owner first (`check-shell.py` pins most of these, so the pin
changes in the same commit):

- A global shortcut (`HotkeyRole`), a permission (`Info.plist` usage
  key), a network endpoint, or a change to what feedback sends. A change to
  the endpoints also updates the network sentence in README's English and
  Korean introductions. The Discord webhooks live only in the relay's
  Cloudflare secrets.
- The logo. `Resources/AppIcon.png` and `Resources/Icons/fixdock-mark.svg`
  are the sources; there is no generator script by owner choice.
- `NOTICE` keeps the upstream credit and only gains entries.

The Korean/English layout fix (`AppFeature.layoutFix`, design
`docs/typo-switch.md`) is built only from FixDock's own code, Catchtype's
public web pages and what that app does on screen in ordinary use (owner
2026-11-12). Do not open the Catchtype app bundle (binary, resources, plist,
`defaults`, logs) or any document that analyses it, and carry over none of
its names, wording, screen layout, data files or built-in lists. `NOTICE`
states this origin, so it has to stay true.

The barcode scanner receiver (`AppFeature.scannerReceiver`) is approved
(owner 2026-12-10), with the owner-first items it brings: the local network
usage description and Bonjour service keys in `Info.plist`, a third network
use (connections from devices paired with it on the local network), the
matching sentences in `PRIVACY.md`, README and `SECURITY.md`, and Keychain
storage for its pairing keys. Each lands with its `check-shell.py` pin in the
step that needs it. Its protocol test vectors are a byte copy in
`Tools/scanner-link/`, pinned by hash.

Not goals: App Store or sandboxing, an Intel build, repair shop tooling
(hardware diagnostics, intake), and bringing back a removed upstream module
unless the owner asks for that one (owner 2026-11-12).
