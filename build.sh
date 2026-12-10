#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint
# Copyright (C) 2026 FixDock contributors
#
# Builds FixDock, assembles the .app bundle, and signs it: ad-hoc, or with
# FIXDOCK_CODESIGN_IDENTITY using the hardened runtime and a secure timestamp
# so the result can be notarized (Tools/notarize.sh).
# Adapted from vorssaint-utils build.sh. The fan helper, Now Playing adapter,
# the upstream update feed, and the upstream signing identity are not used;
# FixDock checks its own GitHub releases (PRIVACY.md).
#
#   ./build.sh            -> build/stage/FixDock.app
#   ./build.sh --install  -> /Applications/FixDock.app
#   ./build.sh --dev      -> build/stage.noindex/FixDock (Developer).app
#
# Requires Xcode Command Line Tools: xcode-select --install
# Set FIXDOCK_CODESIGN_IDENTITY to sign with your own identity instead of ad-hoc.
#
# Update test builds only (never released; Tools/notarize.sh refuses them):
#   FIXDOCK_VERSION=1.0.1        sets CFBundleShortVersionString
#   FIXDOCK_LOCAL_FEED=<folder>  reads updates from a folder that
#                                Tools/make-local-feed.sh wrote, not from GitHub
# This script cannot run on Linux.

# zsh only: under bash the array code below stops partway and the old bundle stays.
[ -n "${ZSH_VERSION:-}" ] || exec /bin/zsh "$0" "$@"

set -euo pipefail
cd "$(dirname "$0")"

STAGE_TMP=""
cleanup() {
    [[ -n "$STAGE_TMP" ]] && rm -rf "$STAGE_TMP"
    return 0
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

DEV=0
INSTALL=0
TYPECHECK=0
for arg in "$@"; do
    case "$arg" in
        --dev) DEV=1 ;;
        --typecheck) TYPECHECK=1 ;;
        --install) INSTALL=1 ;;
        -h|--help)
            cat <<'EOF'
FixDock build (macOS 14+, Apple Silicon, Xcode Command Line Tools)

  ./build.sh            Build build/stage/FixDock.app
  ./build.sh --install  Install into /Applications and open nothing
  ./build.sh --dev      Developer bundle that can sit beside the release app
  ./build.sh --typecheck  Typecheck every source with these flags; fails on any warning

Then: open build/stage/FixDock.app
EOF
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg (try --help)" >&2
            exit 1
            ;;
    esac
done

if (( DEV )); then
    APP_NAME="FixDock (Developer)"
    EXECUTABLE="FixDockDeveloper"
    APP_BUNDLE_ID="io.github.qaws81877.fixdock.dev"
    OPTIMIZATION=(-Onone)
    # Developer-only code (the scanner receiver's typing check) exists only here.
    DEV_FLAGS=(-D FIXDOCK_DEVELOPER)
else
    APP_NAME="FixDock"
    EXECUTABLE="FixDock"
    APP_BUNDLE_ID="io.github.qaws81877.fixdock"
    OPTIMIZATION=(-O)
    DEV_FLAGS=()
fi

if ! xcrun --show-sdk-path >/dev/null 2>&1; then
    echo "Xcode Command Line Tools are required. Run: xcode-select --install" >&2
    exit 1
fi

# Prefer the macOS 26 SDK when the Command Line Tools have it. The 27 SDK
# turns SwiftUI property wrappers into macros the Command Line Tools cannot
# load yet. Kept from the upstream build.
PINNED_SDK_MAJOR=26
PINNED_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX${PINNED_SDK_MAJOR}.sdk"
if [[ -d "$PINNED_SDK" ]]; then
    # A DEVELOPER_DIR naming a newer Xcode breaks SwiftUI macros against this SDK.
    unset DEVELOPER_DIR
    SDK="$PINNED_SDK"
else
    SDK="$(xcrun --show-sdk-path)"
fi
SDK_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :Version' "$SDK/SDKSettings.plist" 2>/dev/null || echo unknown)"
echo "▸ macOS SDK $SDK_VERSION: $SDK"
# CI sets FIXDOCK_REQUIRE_PINNED_SDK so a runner without a macOS 26 SDK fails
# instead of quietly building against another one.
if [[ -n "${FIXDOCK_REQUIRE_PINNED_SDK:-}" && "${SDK_VERSION%%.*}" != "$PINNED_SDK_MAJOR" ]]; then
    echo "✗ macOS SDK $SDK_VERSION, but build.sh expects $PINNED_SDK_MAJOR" >&2
    exit 1
fi
SDK_COMPAT_FLAGS=()
if [[ "$SDK" == "$PINNED_SDK" ]]; then
    SDK_COMPAT_FLAGS=(-Xfrontend -interface-compiler-version -Xfrontend 6.3.2)
fi

TEST_VERSION="${FIXDOCK_VERSION:-}"
if [[ -n "$TEST_VERSION" && ! "$TEST_VERSION" =~ '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' ]]; then
    echo "FIXDOCK_VERSION must be X.Y.Z, got $TEST_VERSION" >&2
    exit 1
fi
LOCAL_FEED=""
LOCAL_FEED_FLAGS=()
if [[ -n "${FIXDOCK_LOCAL_FEED:-}" ]]; then
    if [[ ! -f "$FIXDOCK_LOCAL_FEED/latest.json" ]]; then
        echo "FIXDOCK_LOCAL_FEED must name a folder with latest.json (Tools/make-local-feed.sh)" >&2
        exit 1
    fi
    LOCAL_FEED="$(cd "$FIXDOCK_LOCAL_FEED" && pwd -P)"
    if [[ ! "$LOCAL_FEED" =~ '^[A-Za-z0-9._/-]+$' ]]; then
        echo "FIXDOCK_LOCAL_FEED path may contain only letters, digits, . _ / -" >&2
        exit 1
    fi
    LOCAL_FEED_FLAGS=(-D FIXDOCK_LOCAL_FEED)
    echo "▸ TEST BUILD: updates come from $LOCAL_FEED, not GitHub. Never release this bundle."
fi

APP_SOURCES=()
while IFS= read -r file; do
    APP_SOURCES+=("$file")
done < <(find Sources/FixDock -name '*.swift' | LC_ALL=C sort)
if (( ${#APP_SOURCES} == 0 )); then
    echo "No Swift sources under Sources/FixDock" >&2
    exit 1
fi

if (( TYPECHECK )); then
    echo "▸ Typechecking ${#APP_SOURCES} files against $(basename "$SDK")…"
    # With the developer flag, so developer-only code is checked too.
    TYPECHECK_OUT="$(swiftc -typecheck -swift-version 5 \
        -target arm64-apple-macosx14.0 -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${LOCAL_FEED_FLAGS[@]}" -D FIXDOCK_DEVELOPER \
        "${APP_SOURCES[@]}" 2>&1)" || { print -r -- "$TYPECHECK_OUT"; exit 1; }
    print -r -- "$TYPECHECK_OUT"
    if [[ "$TYPECHECK_OUT" == *"warning:"* ]]; then
        echo "✗ Typecheck has warnings" >&2
        exit 1
    fi
    echo "✓ Typecheck clean"
    exit 0
fi

mkdir -p build
echo "▸ Compiling ${#APP_SOURCES} files against $(basename "$SDK")…"
swiftc "${OPTIMIZATION[@]}" -swift-version 5 \
    -target arm64-apple-macosx14.0 -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${LOCAL_FEED_FLAGS[@]}" "${DEV_FLAGS[@]}" \
    "${APP_SOURCES[@]}" -o "build/$EXECUTABLE"

echo "▸ Assembling $APP_NAME.app…"
STAGE_TMP="$(mktemp -d "${TMPDIR:-/tmp}/fixdock-stage.XXXXXX")"
STAGE="$STAGE_TMP/$APP_NAME.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp "build/$EXECUTABLE" "$STAGE/Contents/MacOS/$EXECUTABLE"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
cp -R Resources/*.lproj "$STAGE/Contents/Resources/"
cp -R Resources/Icons "$STAGE/Contents/Resources/"
cp -R Resources/Sounds "$STAGE/Contents/Resources/"
cp -R Resources/Lexicon "$STAGE/Contents/Resources/"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"

/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID" "$STAGE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$STAGE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$STAGE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXECUTABLE" "$STAGE/Contents/Info.plist"
if [[ -n "$TEST_VERSION" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $TEST_VERSION" "$STAGE/Contents/Info.plist"
fi
if [[ -n "$LOCAL_FEED" ]]; then
    /usr/libexec/PlistBuddy -c "Add :FixDockLocalFeedFolder string $LOCAL_FEED" "$STAGE/Contents/Info.plist"
fi
# Which source the bundle was built from: the commit, plus "-dirty" when
# app sources differ from it. Every self-built copy shows the same version.
SOURCE_REVISION="$(git -C "$PWD" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git -C "$PWD" status --porcelain -- Sources Resources build.sh 2>/dev/null)" ]]; then
    SOURCE_REVISION="$SOURCE_REVISION-dirty"
fi
/usr/libexec/PlistBuddy -c "Add :FixDockSourceRevision string $SOURCE_REVISION" "$STAGE/Contents/Info.plist"

ICONSET="$STAGE_TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
make_icon() {
    local pixels="$1" name="$2"
    sips -z "$pixels" "$pixels" Resources/AppIcon.png --out "$ICONSET/$name" >/dev/null
}
make_icon 16 icon_16x16.png
make_icon 32 icon_16x16@2x.png
make_icon 32 icon_32x32.png
make_icon 64 icon_32x32@2x.png
make_icon 128 icon_128x128.png
make_icon 256 icon_128x128@2x.png
make_icon 256 icon_256x256.png
make_icon 512 icon_256x256@2x.png
make_icon 512 icon_512x512.png
make_icon 1024 icon_512x512@2x.png
iconutil -c icns "$ICONSET" -o "$STAGE/Contents/Resources/AppIcon.icns"
xattr -cr "$STAGE" 2>/dev/null || true

ENTITLEMENTS="Resources/FixDock.entitlements"
if [[ -n "${FIXDOCK_CODESIGN_IDENTITY:-}" ]]; then
    echo "▸ Signing with $FIXDOCK_CODESIGN_IDENTITY"
    /usr/bin/codesign --force --sign "$FIXDOCK_CODESIGN_IDENTITY" \
        --options runtime --timestamp --entitlements "$ENTITLEMENTS" "$STAGE"
else
    echo "▸ Signing ad-hoc"
    /usr/bin/codesign --force --sign - --entitlements "$ENTITLEMENTS" "$STAGE"
fi
/usr/bin/codesign --verify --deep --strict "$STAGE"

if (( DEV )); then
    DEST_DIR="build/stage.noindex"
else
    DEST_DIR="build/stage"
fi
mkdir -p "$DEST_DIR"
rm -rf "$DEST_DIR/$APP_NAME.app"
ditto --noextattr --noqtn "$STAGE" "$DEST_DIR/$APP_NAME.app"
echo "✓ Bundle ready: $DEST_DIR/$APP_NAME.app"

if (( INSTALL )); then
    echo "▸ Installing into /Applications…"
    if pgrep -x "$EXECUTABLE" >/dev/null 2>&1; then
        pkill -x "$EXECUTABLE" 2>/dev/null || true
        for _ in {1..50}; do
            pgrep -x "$EXECUTABLE" >/dev/null 2>&1 || break
            sleep 0.1
        done
    fi
    # The copy being replaced is moved aside, never deleted, and taken out of
    # LaunchServices: a launch by bundle id (login item, Spotlight) could
    # otherwise land on it (2026-11-16).
    ASIDE=""
    if [[ -e "/Applications/$APP_NAME.app" ]]; then
        OLD_REV="$(/usr/libexec/PlistBuddy -c 'Print :FixDockSourceRevision' \
            "/Applications/$APP_NAME.app/Contents/Info.plist" 2>/dev/null || echo unknown)"
        ASIDE_DIR="$HOME/Library/Application Support/$APP_BUNDLE_ID/PreviousApps"
        ASIDE="$ASIDE_DIR/$APP_NAME-$OLD_REV-$(date +%Y%m%d-%H%M%S).app"
        mkdir -p "$ASIDE_DIR"
        mv "/Applications/$APP_NAME.app" "$ASIDE"
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
            -u "$ASIDE" 2>/dev/null || true
        echo "▸ Previous copy moved to $ASIDE"
    fi
    ditto --noextattr --noqtn "$STAGE" "/Applications/$APP_NAME.app"
    xattr -cr "/Applications/$APP_NAME.app" 2>/dev/null || true
    if [[ -n "${FIXDOCK_CODESIGN_IDENTITY:-}" ]]; then
        /usr/bin/codesign --force --sign "$FIXDOCK_CODESIGN_IDENTITY" \
            --options runtime --timestamp --entitlements "$ENTITLEMENTS" \
            "/Applications/$APP_NAME.app"
    else
        /usr/bin/codesign --force --sign - --entitlements "$ENTITLEMENTS" \
            "/Applications/$APP_NAME.app"
    fi
    /usr/bin/codesign --verify --deep --strict "/Applications/$APP_NAME.app"
    echo "✓ Installed: /Applications/$APP_NAME.app"
    # Every swap gets its line in the main checkout's local docs/PROGRESS.md,
    # also when installed from a worktree (two went unrecorded, 2026-11-15).
    PROGRESS="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
    PROGRESS="${PROGRESS%/.git}/docs/PROGRESS.md"
    if [[ -f "$PROGRESS" ]]; then
        NEW_REV="$(/usr/libexec/PlistBuddy -c 'Print :FixDockSourceRevision' \
            "/Applications/$APP_NAME.app/Contents/Info.plist" 2>/dev/null || echo unknown)"
        printf '\n- %s /Applications/%s.app replaced by build.sh --install from %s: revision %s; previous copy %s.\n' \
            "$(date '+%Y-%m-%d %H:%M')" "$APP_NAME" "$PWD" "$NEW_REV" "${ASIDE:-none}" >> "$PROGRESS"
        echo "▸ Recorded in $PROGRESS"
    fi
fi
