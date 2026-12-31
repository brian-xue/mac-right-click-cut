#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Use an independent build so the Finder sample is never consumed by tests.
work=$(mktemp -d "${TMPDIR:-/tmp}/right-click-cut-tests.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -p build/ModuleCache
cp -R App Extension Shared build.sh "$work/"
RCC_MODULE_CACHE="$PWD/build/ModuleCache" SIGN_IDENTITY=- bash "$work/build.sh"
xcrun swiftc -swift-version 6 -warnings-as-errors -module-cache-path build/ModuleCache \
    Shared/MoveRequest.swift App/FileMover.swift App/VolumeTransfer.swift App/MoveSession.swift Tests/MoveTests.swift -o "$work/MoveTests"
cd "$work"
./MoveTests
