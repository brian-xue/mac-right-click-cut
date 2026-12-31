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
plutil -lint "$app/Contents/Info.plist" "$extension/Contents/Info.plist" Extension/Preview.entitlements

flags=(-target "$(uname -m)-apple-macosx14.0" -module-cache-path build/ModuleCache)
xcrun swiftc "${flags[@]}" -application-extension -parse-as-library \
    -Xlinker -e -Xlinker _NSExtensionMain -framework FinderSync \
    Extension/FinderMenus.swift -o "$extension/Contents/MacOS/FinderMenus"
xcrun swiftc "${flags[@]}" -swift-version 6 -framework FinderSync App/main.swift -o "$app/Contents/MacOS/RightClickCut"

codesign --force --sign "${SIGN_IDENTITY:--}" --entitlements Extension/Preview.entitlements "$extension"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
