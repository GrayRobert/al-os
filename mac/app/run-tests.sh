#!/bin/sh
# Compiles and runs the native reader security tests against the isolated fixture server.
# Usage: sh mac/app/run-tests.sh BASE1 BASE2 LOGFILE
# The two /etc/hosts entries must already exist (the CI step adds them).
set -eu
cd "$(dirname "$0")/../.."; REPO=$(pwd)
BASE1=$1; BASE2=$2; LOG=$3
BIN=$(mktemp -d /tmp/reader-tests.XXXXXX)/run-tests
echo "compiling reader tests..."
swiftc -D FIXTURE_READER -O -target arm64-apple-macosx13.0 -o "$BIN" \
  mac/app/tests/main.swift mac/app/Reader.swift mac/app/ReaderView.swift \
  -framework Cocoa -framework WebKit
CONTENT_RULES="$REPO/mac/content-rules.json" "$BIN" "$BASE1" "$BASE2" "$LOG"
