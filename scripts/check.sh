#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

./scripts/lint-repo.sh
swift test --package-path Packages/PadrawKit

LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
CHECK_DERIVED="$(mktemp -d "${TMPDIR:-/tmp}/padraw-check-derived.XXXXXX")"

cleanup_check_derived() {
    if [ -x "$LSREG" ]; then
        for app in "$CHECK_DERIVED"/Build/Products/*/Padraw.app; do
            [ -e "$app" ] || continue
            "$LSREG" -u "$app" >/dev/null 2>&1 || true
        done
        if [ -d "/Applications/Padraw.app" ]; then
            "$LSREG" -f -R -trusted "/Applications/Padraw.app" >/dev/null 2>&1 || true
        fi
    fi
    rm -rf "$CHECK_DERIVED"
}
trap cleanup_check_derived EXIT

xcodebuild -quiet \
    -project 'Padraw.xcodeproj' \
    -scheme PadrawMac \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$CHECK_DERIVED" \
    build

if [ -x "./verification/formal/session-lifecycle/run-tlc.sh" ] && [ -f "$HOME/.cache/padraw-tla/tla2tools-1.7.4.jar" ]; then
    ./verification/formal/session-lifecycle/run-tlc.sh >/dev/null
fi
