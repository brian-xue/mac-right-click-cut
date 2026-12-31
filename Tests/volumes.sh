#!/bin/bash
# Opt-in integration test, using only two freshly created, disposable APFS images.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/rcc-volumes.XXXXXXXX")
mounts=()
cleanup() {
    local mount
    for mount in "${mounts[@]:-}"; do
        [[ -n "$mount" ]] || continue
        diskutil eject "$mount" || { printf 'Could not unmount %s. Images kept in %s\n' "$mount" "$work"; return 1; }
    done
    rm -rf -- "$work"
}
trap cleanup EXIT
mkdir -p build/ModuleCache
xcrun swiftc -swift-version 6 -warnings-as-errors -module-cache-path build/ModuleCache \
    Shared/MoveRequest.swift App/FileMover.swift App/VolumeTransfer.swift App/MoveSession.swift \
    Tests/VolumeTests.swift -o "$work/VolumeTests"
for label in source destination; do
    name="${work##*/}-$label"
    mount="/Volumes/$name"
    [[ ! -e "$mount" ]]
    hdiutil create -quiet -size 128m -type SPARSE -fs APFS -volname "$name" "$work/$label"
    hdiutil attach -quiet -nobrowse -mountpoint "$mount" "$work/$label.sparseimage"
    mounts+=("$mount")
done
"$work/VolumeTests" "${mounts[@]}"
