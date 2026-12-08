#!/bin/sh
set -eu

# Run TLC (and optionally pstack's /statechart) against Padraw's SketchSession TLA+ model.
# Uses a pinned tla2tools.jar v1.7.4 (SHA-256 verified) cached in ~/.cache/padraw-tla.

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SPEC_FILE="${SPEC_FILE:-$SCRIPT_DIR/SketchSession.tla}"
CFG_FILE="${CFG_FILE:-$SCRIPT_DIR/SketchSession.cfg}"

CACHE_DIR="${PADRAW_TLA_CACHE_DIR:-$HOME/.cache/padraw-tla}"
TLA_VERSION="1.7.4"
TLA_SHA256="936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"
TLA_URL="https://github.com/tlaplus/tlaplus/releases/download/v${TLA_VERSION}/tla2tools.jar"
TLA_JAR="${TLA2TOOLS:-$CACHE_DIR/tla2tools-${TLA_VERSION}.jar}"

find_java() {
    if [ -n "${JAVA:-}" ] && [ -x "$JAVA" ]; then
        echo "$JAVA"
        return 0
    fi
    for candidate in \
        "/opt/homebrew/opt/openjdk/bin/java" \
        "/opt/homebrew/opt/openjdk@21/bin/java" \
        "/opt/homebrew/opt/openjdk@17/bin/java" \
        "/usr/local/opt/openjdk/bin/java"
    do
        if [ -x "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    if command -v java >/dev/null 2>&1 && java -version >/dev/null 2>&1; then
        command -v java
        return 0
    fi
    echo "error: no working Java runtime found (install with: brew install openjdk)" >&2
    return 1
}

ensure_tla_jar() {
    if [ ! -f "$TLA_JAR" ]; then
        mkdir -p "$(dirname -- "$TLA_JAR")"
        echo "Downloading tla2tools.jar v${TLA_VERSION}..." >&2
        curl -fsSL -o "$TLA_JAR" "$TLA_URL"
    fi
    actual_sha="$(shasum -a 256 "$TLA_JAR" | awk '{print $1}')"
    if [ "$actual_sha" != "$TLA_SHA256" ]; then
        echo "error: tla2tools.jar checksum mismatch (got $actual_sha, expected $TLA_SHA256)" >&2
        return 1
    fi
}

JAVA_BIN="$(find_java)"
ensure_tla_jar

if [ "${1:-}" = "--print-env" ]; then
    printf 'JAVA=%s\nTLA2TOOLS=%s\n' "$JAVA_BIN" "$TLA_JAR"
    exit 0
fi

META_DIR="$(mktemp -d "${TMPDIR:-/tmp}/padraw-tlc-XXXXXX")"
trap 'rm -rf "$META_DIR"' EXIT

exec "$JAVA_BIN" -XX:+UseParallelGC \
    -cp "$TLA_JAR" \
    tlc2.TLC \
    -workers 1 \
    -fp 0 \
    -metadir "$META_DIR" \
    -config "$CFG_FILE" \
    "$SPEC_FILE" "$@"
