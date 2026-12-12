#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
src=mac/Onboarding
out="${BUILD_DIR:-build/Onboarding}"
mkdir -p "$out"
flags=(-target "$(uname -m)-apple-macosx26.0" -swift-version 6)
extra=(-D ONBOARDING)
bundle="Atlas Preview"
identifier="studio.rabituza.AtlasOnboarding"
if [[ "${1:-}" = --proof ]]; then
    extra=(-D PROOF "$src/Tests/Proof.swift")
    bundle="Atlas Proof"
    identifier="$identifier.proof"
fi
app="$out/$bundle.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
compile() { xcrun --sdk macosx swiftc "${flags[@]}" "$@"; }
if [[ ! -s "$out/stamps.mp4" || ! -s "$out/stamps.png" || "$src/Artwork/MakeClip.swift" -nt "$out/stamps.mp4" ]]; then
    compile "$src/Artwork/MakeClip.swift" -o "$out/MakeClip"
    "$out/MakeClip" "$out"
fi
art="$src/Artwork"
if [[ ! -s "$out/MakeStudies" || "$art/MakeStudies.swift" -nt "$out/MakeStudies" || "$art/EditorialStudies.swift" -nt "$out/MakeStudies" || "$art/InterfaceStudies.swift" -nt "$out/MakeStudies" ]]; then
    compile -parse-as-library "$art"/{MakeStudies,EditorialStudies,InterfaceStudies}.swift -o "$out/MakeStudies"
fi
"$out/MakeStudies" "$art/Photos" "$out"
if [[ ! -s "$out/AppIcon.icns" || "$src/Artwork/MakeIcon.swift" -nt "$out/AppIcon.icns" || "$src/Artwork.swift" -nt "$out/AppIcon.icns" || "$out/MakeStudies" -nt "$out/AppIcon.icns" ]]; then
    compile -parse-as-library "$src/Artwork.swift" "$src/Artwork/MakeIcon.swift" -o "$out/MakeIcon"
    "$out/MakeIcon" "$out/AppIcon.iconset"
    iconutil -c icns "$out/AppIcon.iconset" -o "$out/AppIcon.icns"
fi
cp "$out"/stamps.{png,mp4} "$out/AppIcon.icns" "$resources/"
for id in type dial object cover letters layout grid phone wave; do
    cp "$out/study-$id.jpg" "$out/study-$id-small.jpg" "$resources/"
done
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AtlasPreview</string>
<key>CFBundleName</key><string>$bundle</string>
<key>CFBundleDisplayName</key><string>$bundle</string>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundleShortVersionString</key><string>0.4.0</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleDevelopmentRegion</key><string>pl</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
compile -parse-as-library "$src"/*.swift "${extra[@]}" -o "$app/Contents/MacOS/AtlasPreview"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
realpath "$app"
