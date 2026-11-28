#!/bin/zsh
# Builds RightSideDock and RightSideDock.app from Sources/*.swift.
#   ./build.sh            -> compile, run self-tests, and build ./RightSideDock.app
#   ./build.sh --install  -> also copy RightSideDock.app to ~/Applications and launch it
#   ./build.sh --release  -> also package RightSideDock-v<VERSION>-macos.zip for sharing
# Extra swiftc flags can be passed via SWIFTC_FLAGS.
set -euo pipefail
cd "${0:A:h}"

APP=RightSideDock.app
VERSION="$(tr -d '[:space:]' < VERSION)"
BUNDLE_ID=com.rightsidedock.app

# Always build native arm64 on Apple Silicon, even if invoked from a Rosetta-translated terminal.
HOST_ARCH="$(uname -m)"
if [[ "$HOST_ARCH" == "x86_64" && "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" == "1" ]]; then
    HOST_ARCH="arm64"
    ARCH_FLAGS=(-target arm64-apple-macosx13.0)
else
    ARCH_FLAGS=()
fi

swiftc -O "${ARCH_FLAGS[@]}" ${=SWIFTC_FLAGS:-} Sources/*.swift -o RightSideDock
./RightSideDock --self-test

if [[ ! -f AppIcon.icns || tools/make_icon.swift -nt AppIcon.icns ]]; then
    swiftc ${=SWIFTC_FLAGS:-} tools/make_icon.swift -o /tmp/rsd_make_icon
    /tmp/rsd_make_icon AppIcon.icns
    rm -f /tmp/rsd_make_icon
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/zh-Hans.lproj" "$APP/Contents/Resources/zh_CN.lproj" "$APP/Contents/Resources/en.lproj"
cp RightSideDock "$APP/Contents/MacOS/RightSideDock"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [[ -d Resources ]]; then
    cp -R Resources/. "$APP/Contents/Resources/"
fi
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>zh_CN</string>
        <string>zh-Hans</string>
        <string>en</string>
    </array>
    <key>CFBundleExecutable</key><string>RightSideDock</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleName</key><string>RightSideDock</string>
    <key>CFBundleDisplayName</key><string>RightSideDock</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

# Ad-hoc signature so macOS accepts it as a login item and bundle integrity stays valid.
codesign --force --sign - "$APP"
echo "Built $PWD/$APP (v${VERSION})"

if [[ "${1:-}" == "--install" ]]; then
    killall RightSideDock 2>/dev/null || true
    mkdir -p ~/Applications
    rm -rf ~/Applications/"$APP"
    cp -R "$APP" ~/Applications/
    open ~/Applications/"$APP"
    echo "Installed and launched ~/Applications/$APP"
elif [[ "${1:-}" == "--release" ]]; then
    ARCHIVE="RightSideDock-v${VERSION}-macos-${HOST_ARCH}.zip"
    rm -f "$ARCHIVE"
    ditto -c -k --norsrc --keepParent "$APP" "$ARCHIVE"
    echo "Packaged release archive: $PWD/$ARCHIVE"
fi
