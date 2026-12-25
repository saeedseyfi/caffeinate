#!/bin/zsh
# Builds build.noindex/Caffeinate.app (universal: Apple Silicon + Intel, macOS 13+).
#   ./build.sh             build + run tests (tests are skipped without Xcode)
#   ./build.sh --install   also replace /Applications/Caffeinate.app and launch it
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE_ID=local.caffeinate.menubar
VERSION=$(<VERSION)
BUILD_NUMBER=$(date +%Y%m%d%H%M)
APP=build.noindex/Caffeinate.app   # .noindex: Spotlight skips it, so only /Applications shows up

mkdir -p build.noindex
# XCTest ships with Xcode, not with the Command Line Tools.
if xcrun --find xctest >/dev/null 2>&1; then
  swift test --quiet
else
  echo "warning: skipping unit tests (they need Xcode; only Command Line Tools found)" >&2
fi

# Build each architecture separately and join them: a single multi-arch `swift build` needs Xcode.
# Separate scratch paths let the two builds run side by side.
ARCHS=(arm64 x86_64)
PIDS=()
for ARCH in $ARCHS; do
  swift build -c release --arch $ARCH --scratch-path .build/$ARCH &
  PIDS+=($!)
done
for PID in $PIDS; do wait $PID; done
BINS=()
for ARCH in $ARCHS; do
  BINS+=("$(swift build -c release --arch $ARCH --scratch-path .build/$ARCH --show-bin-path)/Caffeinate")
done

if [[ ! -f build.noindex/AppIcon.icns ]]; then
  swift Tools/make_icon.swift build.noindex/AppIcon.iconset
  iconutil -c icns build.noindex/AppIcon.iconset -o build.noindex/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create $BINS -output "$APP/Contents/MacOS/Caffeinate"
cp build.noindex/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Caffeinate</string>
  <key>CFBundleDisplayName</key><string>Caffeinate</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Caffeinate</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHumanReadableCopyright</key><string>Personal build</string>
</dict></plist>
EOF
# Ad-hoc signature with hardened runtime. For sharing, use a Developer ID + notarytool instead.
codesign --force --options runtime --sign - "$APP"
# Building/signing can register this copy with Launch Services; unregister so Spotlight shows only /Applications.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$APP" 2>/dev/null || true
echo "Built $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/Caffeinate"))"

if [[ " $* " == *" --install "* ]]; then   # --install also opens it (--open accepted, same thing)
  Tools/relaunch.sh
fi
