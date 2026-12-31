#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="build/Right Click Cut.app"
extension="$app/Contents/PlugIns/FinderMenus.appex"
mkdir -p "$app/Contents/MacOS" "$extension/Contents/MacOS" "build/Menu Test/Destination"
for sample in "Cut Demo.txt" "Second Item.txt"; do
    if [[ ! -e "build/Menu Test/$sample" ]]; then
        printf 'Right Click Cut preview sample.\n' > "build/Menu Test/$sample"
    fi
done

cp App/Info.plist "$app/Contents/Info.plist"
cp Extension/Info.plist "$extension/Contents/Info.plist"
# A fresh fixture per build. Never adopt an existing user file as a demo.
demo=$(mktemp -d "build/Move Test.XXXXXXXX")
mkdir -m 700 "$demo/Destination"
printf 'Right Click Cut sample for %s\n' "${demo##*/}" > "$demo/Move Me.txt"
for plist in "$app/Contents/Info.plist" "$extension/Contents/Info.plist"; do
    plutil -insert DemoFolder -string "${demo##*/}" "$plist"
done
plutil -insert DemoRootID -string "$(stat -f '%d:%i' "$demo")" "$app/Contents/Info.plist"
plutil -insert DemoTargetID -string "$(stat -f '%d:%i' "$demo/Destination")" "$app/Contents/Info.plist"
plutil -insert DemoFileID -string "$(stat -f '%d:%i' "$demo/Move Me.txt")" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" "$extension/Contents/Info.plist" Extension/Preview.entitlements

flags=(-target "$(uname -m)-apple-macosx14.0" -module-cache-path "${RCC_MODULE_CACHE:-build/ModuleCache}")
xcrun swiftc "${flags[@]}" -application-extension -parse-as-library \
    -Xlinker -e -Xlinker _NSExtensionMain -framework FinderSync \
    Shared/MoveDemo.swift Extension/FinderMenus.swift -o "$extension/Contents/MacOS/FinderMenus"
xcrun swiftc "${flags[@]}" -swift-version 6 -framework FinderSync \
    Shared/MoveDemo.swift App/SampleMover.swift App/main.swift -o "$app/Contents/MacOS/RightClickCut"

codesign --force --sign "${SIGN_IDENTITY:--}" --entitlements Extension/Preview.entitlements "$extension"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
printf 'Move test folder: %s\n' "$demo"
