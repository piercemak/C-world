#!/bin/bash
set -euo pipefail

# A standalone Catalyst test release. No Apple account, provisioning, or notarization.
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
UPDATE_CONFIG="${CWORLD_UPDATE_CONFIG:-$REPO_ROOT/ios/LocalMac/updates.json}"
node -e 'const c=require(process.argv[1]); if(!/^\d+\.\d+\.\d+$/.test(c.version)||!Number.isSafeInteger(c.build)||c.build<2||!c.feedURL.startsWith("https://")||Buffer.from(c.publicKey,"base64").length!==32)throw Error("Invalid updater configuration");' "$UPDATE_CONFIG"
VERSION="$(node -p 'require(process.argv[1]).version' "$UPDATE_CONFIG")"
BUILD="$(node -p 'require(process.argv[1]).build' "$UPDATE_CONFIG")"
FEED_URL="$(node -p 'require(process.argv[1]).feedURL' "$UPDATE_CONFIG")"
PUBLIC_KEY="$(node -p 'require(process.argv[1]).publicKey' "$UPDATE_CONFIG")"
SPARKLE_ROOT="$(bash "$SCRIPT_DIR/prepare-sparkle.sh")"
OUTPUT_ROOT="${1:-$REPO_ROOT/dist/catalyst}"
mkdir -p "$OUTPUT_ROOT"
OUTPUT_ROOT="$(cd "$OUTPUT_ROOT" && pwd)"
BUILD_ROOT="$(mktemp -d /private/tmp/cworld-local-release.XXXXXX)"
STAGING="$BUILD_ROOT/disk"
APP_NAME="SeedSpace"
project="$REPO_ROOT"
architectures=(arm64 x86_64)
extra_settings=()
minimum=14.0
bundle=com.cearaworld.cworld.mac.local
entitlements="$REPO_ROOT/CWorldIOS/CWorldMacLocal.entitlements"
readme="$REPO_ROOT/ios/LOCAL-MAC-TEST.md"
if [[ "${CWORLD_MAC_EDITION:-}" == cearaworld ]]; then
    APP_NAME=CearaWorld
    bundle=com.cearaworld.catalyst.personal
    FEED_URL="${FEED_URL%/*}/cearaworld.xml"
    extra_settings=(ASSETCATALOG_COMPILER_APPICON_NAME=CearaWorldIcon)
    readme="$REPO_ROOT/ios/LocalMac/CearaWorld-install.txt"
    sed "s/com.cearaworld.cworld.mac.local/$bundle/g" "$entitlements" > "$BUILD_ROOT/cearaworld.entitlements"
    entitlements="$BUILD_ROOT/cearaworld.entitlements"
elif [[ -n "${CWORLD_MONTEREY_PROJECT:-}" ]]; then
    project="$CWORLD_MONTEREY_PROJECT"
    APP_NAME="SeedSpace Monterey"
    architectures=(x86_64)
    extra_settings=(IPHONEOS_DEPLOYMENT_TARGET=15.0 MACOSX_DEPLOYMENT_TARGET=12.0)
    minimum=12.0
    bundle=com.cearaworld.seedspace.monterey
    FEED_URL="${FEED_URL%/*}/monterey.xml"
    readme="$REPO_ROOT/compatibility/monterey/README.md"
    sed "s/com.cearaworld.cworld.mac.local/$bundle/g" "$entitlements" > "$BUILD_ROOT/monterey.entitlements"
    entitlements="$BUILD_ROOT/monterey.entitlements"
fi
APP="$STAGING/$APP_NAME.app"
DMG="$OUTPUT_ROOT/${APP_NAME// /-}-$VERSION-$BUILD-$(date +%Y%m%d-%H%M%S).dmg"
LOG="$BUILD_ROOT/build.log"
printf 'Build workspace: %s\nBuild log: %s\n' "$BUILD_ROOT" "$LOG"

if ! xcodebuild \
    -project "$project/CWorldIOS/CWorldIOS.xcodeproj" \
    -scheme CWorldIOS -configuration Release \
    -destination 'generic/platform=macOS,variant=Mac Catalyst' \
    -derivedDataPath "$BUILD_ROOT/DerivedData" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= \
    CODE_SIGN_ENTITLEMENTS= \
    "ARCHS=${architectures[*]}" ${extra_settings[@]+"${extra_settings[@]}"} ONLY_ACTIVE_ARCH=NO \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) CWORLD_LOCAL_DISTRIBUTION' \
    "PRODUCT_BUNDLE_IDENTIFIER=$bundle" \
    "MARKETING_VERSION=$VERSION" "CURRENT_PROJECT_VERSION=$BUILD" \
    build > "$LOG" 2>&1; then
    tail -n 80 "$LOG"
    exit 1
fi

mkdir -p "$STAGING"
ditto "$BUILD_ROOT/DerivedData/Build/Products/Release-maccatalyst/CWorldIOS.app" "$APP"
if [[ "$APP_NAME" == CearaWorld ]]; then
    test -s "$APP/Contents/Resources/CworldIntro.mp4"
    # Fail before publishing a personal edition with missing Perch resources.
    resources="$APP/Contents/Resources"
    for file in catalog.json posts.json perch/visits.json perch/woodland.webp perch/atlas.json; do
        test -s "$resources/$file" || { echo "Missing Perch resource: $file" >&2; exit 1; }
    done
    for clip in "$REPO_ROOT"/ios/CWorldIOS/Resources/Perch4K/*.mp4; do
        test -s "$resources/Perch4K/${clip##*/}" || { echo "Missing Perch clip: ${clip##*/}" >&2; exit 1; }
    done
    /usr/libexec/PlistBuddy -c 'Add :CWorldCatalystIntro string CworldIntro' "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :CWorldKeychainService string $bundle" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set :NSLocalNetworkUsageDescription CearaWorld connects your iPhone to your Mac for playback control.' "$APP/Contents/Info.plist"
fi
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUFeedURL string $FEED_URL" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $PUBLIC_KEY" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :SUEnableInstallerLauncherService bool true' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :SUVerifyUpdateBeforeExtraction bool true' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :SURequireSignedFeed bool true' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :SUSignedFeedFailureExpirationInterval integer 0' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :SUAutomaticallyUpdate bool false' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :SUEnableAutomaticChecks bool true' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :SUEnableSystemProfiling bool false' "$APP/Contents/Info.plist"

PLUGIN="$APP/Contents/PlugIns/CWorldLocalKeychain.bundle"
mkdir -p "$PLUGIN/Contents/MacOS"
cp "$REPO_ROOT/ios/LocalMac/Info.plist" "$PLUGIN/Contents/Info.plist"
for architecture in "${architectures[@]}"; do
    xcrun swiftc -O -emit-library -target "$architecture-apple-macos$minimum" \
        "$REPO_ROOT/ios/LocalMac/CWorldLocalKeychain.swift" \
        -o "$BUILD_ROOT/keychain-$architecture.dylib" >> "$LOG" 2>&1
done
lipo -create "$BUILD_ROOT"/keychain-*.dylib \
    -output "$PLUGIN/Contents/MacOS/CWorldLocalKeychain"
codesign --force --sign - --timestamp=none "$PLUGIN"

mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE_ROOT/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
UPDATER_PLUGIN="$APP/Contents/PlugIns/CWorldUpdater.bundle"
mkdir -p "$UPDATER_PLUGIN/Contents/MacOS"
cp "$REPO_ROOT/ios/LocalMac/Updater-Info.plist" "$UPDATER_PLUGIN/Contents/Info.plist"
for architecture in "${architectures[@]}"; do
    xcrun swiftc -O -emit-library -target "$architecture-apple-macos$minimum" \
        -F "$SPARKLE_ROOT" -framework Sparkle \
        -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
        "$REPO_ROOT/ios/LocalMac/CWorldUpdater.swift" \
        -o "$BUILD_ROOT/updater-$architecture.dylib" >> "$LOG" 2>&1
done
lipo -create "$BUILD_ROOT"/updater-*.dylib \
    -output "$UPDATER_PLUGIN/Contents/MacOS/CWorldUpdater"
codesign --force --sign - --timestamp=none "$UPDATER_PLUGIN"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for helper in "$SPARKLE/XPCServices/Installer.xpc" "$SPARKLE/XPCServices/Downloader.xpc" "$SPARKLE/Autoupdate" "$SPARKLE/Updater.app"; do
    codesign --force --sign - --timestamp=none --options runtime --preserve-metadata=entitlements "$helper"
done

# Refuse unexpected embedded profiles/extensions: this build must stand alone.
if find "$APP" \( -name '*.provisionprofile' -o -name '*.mobileprovision' -o -name '*.appex' \) -print | /usr/bin/grep -q .; then
    printf 'Unexpected provisioning profile or extension in the Mac build. Inspect %s\n' "$APP" >&2
    exit 1
fi
while IFS= read -r -d '' framework; do
    codesign --force --sign - --timestamp=none "$framework"
done < <(find "$APP/Contents" -depth -type d -name '*.framework' -print0)
codesign --force --sign - --timestamp=none \
    --entitlements "$entitlements" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
lipo -archs "$APP/Contents/MacOS/CWorldIOS"
ln -s /Applications "$STAGING/Applications"
cp "$readme" "$STAGING/READ ME.md"
cp "$SPARKLE_ROOT/LICENSE" "$STAGING/LICENSE-Sparkle.txt"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -format UDZO "$DMG"
hdiutil verify "$DMG"
shasum -a 256 "$DMG"
node -e 'const fs=require("node:fs"); const c=require(process.argv[1]); fs.writeFileSync(process.argv[2]+".json",JSON.stringify({...c,installer:process.argv[2],bundleID:process.argv[3],feedURL:process.argv[4]},null,2)+"\n");' "$UPDATE_CONFIG" "$DMG" "$bundle" "$FEED_URL"
printf '\nInstaller: %s\nApp for local verification: %s\nBuild log: %s\n' "$DMG" "$APP" "$LOG"
