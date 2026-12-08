#!/bin/sh
set -eu

# Single supported way to build and install a user-testable Padraw.app.
# Installs into /Applications/Padraw.app (NEVER /tmp, which LaunchServices ignores
# with OSStatus -10814 and breaks macOS Screen Recording TCC consent), unregisters
# throwaway build copies, and verifies LaunchServices resolves the bundle ID to
# /Applications/Padraw.app.

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
DEST_APP="/Applications/Padraw.app"
BUNDLE_ID="com.yangyuxuan.padraw"

CONFIG="Release"
RESTART=0
CHECK_ONLY=0

while [ $# -gt 0 ]; do
    case "$1" in
        --configuration)
            CONFIG="${2:?missing value for --configuration}"
            shift 2
            ;;
        --restart)
            RESTART=1
            shift
            ;;
        --check-only)
            CHECK_ONLY=1
            shift
            ;;
        -h|--help)
            cat <<'EOF'
Usage: ./scripts/install-local-app.sh [--configuration Release|Debug] [--restart] [--check-only]

Options:
  --configuration  Xcode build configuration (default: Release)
  --restart        Quit a running /Applications/Padraw.app before replacing and relaunch it
  --check-only     Do not build or overwrite /Applications/Padraw.app; only verify
                   LaunchServices hygiene and bundle resolution
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
    esac
done

verify_launch_services() {
    resolved="$(osascript -e 'use framework "AppKit"
set u to current application'\''s NSWorkspace'\''s sharedWorkspace()'\''s URLForApplicationWithBundleIdentifier:"'"$BUNDLE_ID"'"
if u is missing value then return "NONE"
return (u'\''s |path|()) as text')"
    if [ "$resolved" != "$DEST_APP" ]; then
        echo "ERROR: LaunchServices resolves $BUNDLE_ID to '$resolved' instead of '$DEST_APP'." >&2
        echo "Run './scripts/install-local-app.sh' (or clean stale DerivedData copies with lsregister -u)." >&2
        return 1
    fi
    echo "LaunchServices OK: $BUNDLE_ID -> $resolved"
}

unregister_stale_copies() {
    [ -x "$LSREG" ] || return 0
    for app in \
        "$HOME"/Library/Developer/Xcode/DerivedData/Padraw-*/Build/Products/*/Padraw.app \
        "$REPO_ROOT"/.build/*/Build/Products/*/Padraw.app; do
        [ -e "$app" ] || continue
        "$LSREG" -u "$app" >/dev/null 2>&1 || true
    done
    if [ -d "$DEST_APP" ]; then
        "$LSREG" -f -R -trusted "$DEST_APP" >/dev/null 2>&1 || true
    fi
}

if [ "$CHECK_ONLY" -eq 1 ]; then
    unregister_stale_copies
    verify_launch_services
    exit 0
fi

running_pids="$(pgrep -f '/Padraw.app/Contents/MacOS/Padraw' || true)"
if [ -n "$running_pids" ]; then
    if [ "$RESTART" -ne 1 ]; then
        echo "REFUSED: Padraw is currently running (PID(s): $running_pids)." >&2
        echo "Quit Padraw first or re-run with --restart to replace /Applications/Padraw.app." >&2
        exit 2
    fi
    osascript -e 'tell application id "'"$BUNDLE_ID"'" to quit' >/dev/null 2>&1 || true
    sleep 0.6
    still_running="$(pgrep -f '/Padraw.app/Contents/MacOS/Padraw' || true)"
    if [ -n "$still_running" ]; then
        echo "ERROR: Padraw did not quit cleanly (PID(s): $still_running)." >&2
        exit 1
    fi
fi

BUILD_DERIVED="$(mktemp -d "${TMPDIR:-/tmp}/padraw-install-derived.XXXXXX")"
cleanup_build_derived() {
    if [ -x "$LSREG" ]; then
        for app in "$BUILD_DERIVED"/Build/Products/*/Padraw.app; do
            [ -e "$app" ] || continue
            "$LSREG" -u "$app" >/dev/null 2>&1 || true
        done
    fi
    rm -rf "$BUILD_DERIVED"
}
trap cleanup_build_derived EXIT

ARCH="$(uname -m)"
echo "Building PadrawMac ($CONFIG, $ARCH) in isolated temp DerivedData..."
xcodebuild -quiet \
    -project "$REPO_ROOT/Padraw.xcodeproj" \
    -scheme PadrawMac \
    -configuration "$CONFIG" \
    -destination "platform=macOS,arch=$ARCH" \
    -derivedDataPath "$BUILD_DERIVED" \
    build

BUILT_APP="$BUILD_DERIVED/Build/Products/$CONFIG/Padraw.app"
if [ ! -d "$BUILT_APP" ]; then
    echo "ERROR: expected built app at $BUILT_APP" >&2
    exit 1
fi

STAGING_APP="/Applications/.Padraw.app.staging.$$"
rm -rf "$STAGING_APP"
ditto "$BUILT_APP" "$STAGING_APP"
rm -rf "$DEST_APP"
mv "$STAGING_APP" "$DEST_APP"

unregister_stale_copies
verify_launch_services
echo "Installed $DEST_APP ($CONFIG, commit $(git -C "$REPO_ROOT" rev-parse --short HEAD))."
echo "Note: if macOS Screen Recording TCC rejects an updated ad-hoc build, re-toggle Padraw in System Settings -> Privacy & Security -> Screen & System Audio Recording."

if [ "$RESTART" -eq 1 ]; then
    open -a "$DEST_APP"
fi
