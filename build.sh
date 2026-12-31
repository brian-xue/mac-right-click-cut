#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="build/Right Click Cut.app"
extension="$app/Contents/PlugIns/FinderMenus.appex"
mkdir -p "$app/Contents/MacOS" "$extension/Contents/MacOS"

cp App/Info.plist "$app/Contents/Info.plist"
cp Extension/Info.plist "$extension/Contents/Info.plist"
# The sample follows the same folder approval and move flow as any other file.
demo=$(mktemp -d "build/Move Test.XXXXXXXX")
mkdir -m 700 "$demo/Destination" "$demo/Batch" "$demo/Batch/Photos" "$demo/Name Conflicts"
printf 'Right Click Cut sample for %s\n' "${demo##*/}" > "$demo/Move Me.txt"
printf 'Batch sample\n' > "$demo/Batch/Notes.txt"
printf 'Unicode sample\n' > "$demo/Batch/Résumé ☕.txt"
printf 'Hidden sample\n' > "$demo/Batch/Photos/.hidden"
printf 'Existing file. Keep this text.\n' > "$demo/Name Conflicts/Notes.txt"
plutil -insert DemoFolder -string "${demo##*/}" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" "$extension/Contents/Info.plist" Extension/Preview.entitlements

flags=(-target "$(uname -m)-apple-macosx14.0" -module-cache-path "${RCC_MODULE_CACHE:-build/ModuleCache}")
xcrun swiftc "${flags[@]}" -application-extension -parse-as-library \
    -Xlinker -e -Xlinker _NSExtensionMain -framework FinderSync \
    Shared/MoveRequest.swift Extension/FinderMenus.swift -o "$extension/Contents/MacOS/FinderMenus"
xcrun swiftc "${flags[@]}" -swift-version 6 -framework FinderSync \
    Shared/MoveRequest.swift App/FileMover.swift App/VolumeTransfer.swift App/MoveSession.swift App/main.swift -o "$app/Contents/MacOS/RightClickCut"

codesign --force --sign "${SIGN_IDENTITY:--}" --entitlements Extension/Preview.entitlements "$extension"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
printf 'Move test folder: %s\n' "$demo"
