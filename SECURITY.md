# Security

FixDock is an unofficial fork. Report problems on this repository's issue tracker.

FixDock sends no analytics and has no crash reporter. Its network uses are in [PRIVACY.md](PRIVACY.md): feedback, sent only when you press Send; the update check, which reads FixDock's own GitHub releases and, when you choose to install, downloads the release zip, which must match GitHub's SHA-256 and be signed by FixDock's developer and notarized by Apple before it replaces the app; and the barcode scanner receiver, which listens only while it is on, on the local network and over Apple's peer-to-peer Wi-Fi to devices nearby, and lets in only devices paired with this Mac. Its connections use TLS 1.2 with one pre-shared key per device and a single cipher suite (TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256), with session resumption off; a connection negotiated on any other suite is closed before anything is read from it, and after more than ten failed handshakes in a minute it takes no new connections for a minute. Anything else that talks to the network must say so in NOTICE and PRIVACY.md before it ships.

Known limit: the updater's checks do not protect against malware that already runs under your account. The helper that swaps in an update runs as you, so another process of yours can pause it right after it checked the downloaded copy, replace that copy, and kill it right after the swap, before the installed copy is checked again. Its own bytes then stay in /Applications. No user-space fix for this exists.

Do not report FixDock issues to the vorssaint-utils maintainers. Their security contact does not cover this fork.
