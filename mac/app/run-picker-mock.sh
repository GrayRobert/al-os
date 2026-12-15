#!/bin/sh
# Runs stand-alone generator contract tests; not in production app build inputs.
set -eu
cd "$(dirname "$0")"
T=$(mktemp -d /tmp/al-picker-fixture.XXXXXX)
trap 'rm -rf "$T"' EXIT
swiftc -D FIXTURE_PICKER -o "$T/picker-fixture" mock/main.swift mock/PickerContract.swift
"$T/picker-fixture"
