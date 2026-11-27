#!/bin/zsh
# Builds RightSideDock.app (menu-bar-less accessory app) from the single main.swift.
#   ./build.sh            -> build ./RightSideDock and ./RightSideDock.app
#   ./build.sh --install  -> also copy to ~/Applications and launch it
# Extra swiftc flags can be passed via SWIFTC_FLAGS.
set -euo pipefail
cd "${0:A:h}"

APP=RightSideDock.app
VERSION=0.4.0
BUNDLE_ID=com.rightsidedock.app

swiftc -O ${=SWIFTC_FLAGS:-} main.swift -o RightSideDock
./RightSideDock --self-test

if [[ ! -f AppIcon.icns || tools/make_icon.swift -nt AppIcon.icns ]]; then
    swiftc ${=SWIFTC_FLAGS:-} tools/make_icon.swift -o /tmp/rsd_make_icon
    /tmp/rsd_make_icon AppIcon.icns
    rm -f /tmp/rsd_make_icon
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp RightSideDock "$APP/Contents/MacOS/RightSideDock"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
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

# Ad-hoc signature so macOS accepts it as a login item.
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
    killall RightSideDock 2>/dev/null || true
    mkdir -p ~/Applications
    rm -rf ~/Applications/"$APP"
    cp -R "$APP" ~/Applications/
    open ~/Applications/"$APP"
    echo "Installed and launched ~/Applications/$APP"
fi
