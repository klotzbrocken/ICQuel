#!/bin/zsh
# Builds ICQuel.app (native macOS, no Xcode project needed). Usage: ./build.sh
set -e
cd "$(dirname "$0")"
# Stage outside synced folders. macOS adds Finder metadata to bundles in
# iCloud Drive, which can invalidate signing while a build is in progress.
DEST=${APP_OUT:-ICQuel.app}
[[ $DEST = *.app && ! -L "$DEST" ]] || { echo "APP_OUT must be an .app path" >&2; exit 1; }
source ./update.conf; source ./VERSION
BUNDLE_ID=local.icquel.app
if [[ -n "$DEBUG_BUILD" ]]; then BUNDLE_ID=local.icquel.debug; fi
BUILD_DIR=$(mktemp -d)
trap 'rm -rf -- "$BUILD_DIR"' EXIT
APP="$BUILD_DIR/ICQuel.app"
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
ARCHS=(arm64 x86_64)
OPT=-O
if [[ -n "$DEBUG_BUILD" ]]; then ARCHS=($(uname -m)); OPT=-Onone; fi
for ARCH in $ARCHS; do
    swiftc $OPT -I Sources/CArchive -swift-version 5 ${DEBUG_BUILD:+-DDEBUG} -target $ARCH-apple-macos13.0 Sources/*.swift -o "$BUILD_DIR/icquel-$ARCH" -framework SwiftUI -framework AppKit -framework Contacts -framework PhotosUI -Xlinker -weak_framework -Xlinker FoundationModels \
        -F Vendor/Sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks
done
lipo -create "$BUILD_DIR"/icquel-* -output $APP/Contents/MacOS/ICQuel
mkdir -p $APP/Contents/Frameworks && ditto --noextattr --norsrc Vendor/Sparkle/Sparkle.framework $APP/Contents/Frameworks/Sparkle.framework
cp -R assets-own/img $APP/Contents/Resources/img
cp -R assets-own/sounds $APP/Contents/Resources/sounds
cp Vendor/Sparkle/LICENSE $APP/Contents/Resources/Sparkle-LICENSE.txt   # MIT licence of the bundled Sparkle framework
# WhatsApp helper: Node + Baileys bundled into one file (Node itself is downloaded by the app on demand, see Sources/WhatsApp.swift)
WAOUT="$BUILD_DIR/wa"
if NO_NODE=1 tools/build_wa_bridge.sh "$WAOUT" >/dev/null 2>&1; then mkdir -p $APP/Contents/Resources/wa && cp "$WAOUT/bridge.js" $APP/Contents/Resources/wa/bridge.js
elif [[ ${ICQ_REQUIRE_WA:-0} == 1 ]]; then
    echo "The required WhatsApp helper could not be built." >&2
    exit 1
else echo "warning: WhatsApp helper not built (needs npm and a network connection once)" >&2; fi
cp assets-own/icon.png $APP/Contents/Resources/icon.png   # shown as the Dock icon (large, cut out)
# app icon (own artwork, tools/gen_assets.py)
/usr/bin/python3 - "$BUILD_DIR" <<'E'
from PIL import Image
import os,sys
iconset = os.path.join(sys.argv[1], 'icquel.iconset')
os.makedirs(iconset)
im=Image.open('assets-own/icon.png').convert('RGBA')
for b in (16,32,128,256,512):
    for k in (1,2):
        im.resize((b*k,b*k),Image.LANCZOS).save(f'{iconset}/icon_{b}x{b}'+('@2x' if k==2 else '')+'.png')
E
iconutil -c icns "$BUILD_DIR/icquel.iconset" -o $APP/Contents/Resources/AppIcon.icns
cat > $APP/Contents/Info.plist <<'E'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ICQuel</string>
<key>CFBundleDisplayName</key><string>ICQuel</string>
<key>CFBundleIdentifier</key><string>__ID__</string>
<key>CFBundleExecutable</key><string>ICQuel</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>__SHORT__</string>
<key>GiphyKey</key><string>__GIPHY__</string>
<key>CFBundleVersion</key><string>__BUILD__</string>
<key>SUFeedURL</key><string>https://github.com/__REPO__/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>__KEY__</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSContactsUsageDescription</key><string>Used only by the optional Messages bridge to show the names of your iMessage contacts.</string>
<key>NSAppleEventsUsageDescription</key><string>Used to send messages through Messages (optional bridge) and to create items in Reminders and Notes when you choose New Reminder or New ToDo.</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>ICQuel status</string><key>CFBundleURLSchemes</key><array><string>icquel</string></array></dict></array>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
E
sed -i '' "s|__ID__|$BUNDLE_ID|; s|__SHORT__|$SHORT|; s|__BUILD__|$BUILD|; s|__REPO__|$GITHUB_REPO|; s|__KEY__|$SU_PUBLIC_KEY|; s|__GIPHY__|$(cat giphy.key 2>/dev/null)|" $APP/Contents/Info.plist
if [[ -n "$SIGN_ID" ]]; then   # Developer ID + hardened runtime (needed for notarisation; privacy grants then survive updates)
    F=$APP/Contents/Frameworks/Sparkle.framework/Versions/B
    for x in $F/XPCServices/*.xpc $F/Autoupdate $F/Updater.app; do [[ -e $x ]] && codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$x"; done
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" $APP/Contents/Frameworks/Sparkle.framework
    codesign --force --options runtime --timestamp --entitlements ICQuel.entitlements --sign "$SIGN_ID" $APP
else
    codesign --force --deep --sign - $APP/Contents/Frameworks/Sparkle.framework
    # stable designated requirement: macOS privacy grants (Full Disk Access, Automation) survive rebuilds
    codesign --force --sign - --requirements '=designated => identifier "'$BUNDLE_ID'"' $APP
fi
codesign --verify --deep --strict "$APP"
if [[ -e "$DEST" ]]; then
    case "$(plutil -extract CFBundleIdentifier raw -o - "$DEST/Contents/Info.plist" 2>/dev/null)" in
        local.icquel.app|local.icquel.debug) rm -rf -- "$DEST" ;;
        *) echo "Refusing to overwrite an unrelated app at $DEST" >&2; exit 1 ;;
    esac
fi
mkdir -p "${DEST:h}"
ditto --norsrc --noextattr "$APP" "$DEST"
echo "built $DEST"
