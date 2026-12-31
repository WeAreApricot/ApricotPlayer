#!/bin/sh
# Finishes a macOS release that was signed but not notarized (the workflow
# input notarize_later, or build_macos_app.sh --notarize-later): Apple checks
# the application and the DMG through the account signed in to Xcode, and both
# get their ticket. No App Store Connect key is needed. It publishes nothing.
#
# Xcode notarizes only an application from an archive and signs it again, which
# the yt-dlp folder does not survive. The package therefore travels inside a
# small carrier application. Apple opens it, checks everything in it and issues
# a ticket for each program, so our own signature stays as it is.
# Usage: rust/scripts/notarize_macos_with_xcode.sh <signed .zip> <output folder>
set -eu
[ $# -eq 2 ] || { echo "Usage: $0 <signed .zip> <output folder>" >&2; exit 2; }
SOURCE=$1
OUTPUT=$2
TEAM=GJ35PYM3SX
PRODUCT=ApricotPlayer
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
IDENTITY=$(security find-identity -v -p codesigning |
    awk '/Developer ID Application/ { print $2; exit }')
[ -n "$IDENTITY" ] || { echo "No Developer ID certificate in the keychain" >&2; exit 1; }

WORK=$(mktemp -d /private/tmp/apricot-notarize.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
trap 'exit 1' HUP INT TERM

cat > "$WORK/options.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM</string>
<key>signingStyle</key><string>manual</string>
<key>signingCertificate</key><string>Developer ID Application</string>
</dict></plist>
EOF

notarize() { # file that Apple checks
    rm -rf "$WORK/carrier.xcarchive" "$WORK/exported"
    carrier="$WORK/carrier.xcarchive/Products/Applications/Carrier.app"
    mkdir -p "$carrier/Contents/MacOS" "$carrier/Contents/Resources"
    echo 'int main(void) { return 0; }' |
        xcrun clang -arch arm64 -x c - -o "$carrier/Contents/MacOS/Carrier"
    python3 - "$WORK/carrier.xcarchive" "$TEAM" <<'PY'
import datetime, pathlib, plistlib, sys
archive, team = pathlib.Path(sys.argv[1]), sys.argv[2]
name = {"CFBundleIdentifier": "com.apricotplayer.NotaryCarrier",
        "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1"}
(archive / "Products/Applications/Carrier.app/Contents/Info.plist").write_bytes(
    plistlib.dumps(name | {"CFBundleExecutable": "Carrier", "CFBundleName": "Carrier",
                           "CFBundlePackageType": "APPL"}))
(archive / "Info.plist").write_bytes(plistlib.dumps({
    "ApplicationProperties": name | {"ApplicationPath": "Applications/Carrier.app",
                                     "Architectures": ["arm64"], "Team": team,
                                     "SigningIdentity": "Developer ID Application"},
    "ArchiveVersion": 2, "Name": "Carrier", "SchemeName": "Carrier",
    "CreationDate": datetime.datetime.now()}))
PY
    cp "$1" "$carrier/Contents/Resources/"
    # codesign refuses the Finder information that hdiutil leaves on a DMG.
    xattr -cr "$carrier"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$carrier"
    echo "Sending $(basename "$1") to Apple"
    xcodebuild -exportArchive -archivePath "$WORK/carrier.xcarchive" \
        -exportOptionsPlist "$WORK/options.plist" -exportPath "$WORK/upload" \
        > "$WORK/upload.log" 2>&1 || { tail -20 "$WORK/upload.log" >&2; exit 1; }
    waited=0
    until xcodebuild -exportNotarizedApp -archivePath "$WORK/carrier.xcarchive" \
        -exportPath "$WORK/exported" > "$WORK/export.log" 2>&1; do
        if ! grep -q "is processing" "$WORK/export.log" || [ "$waited" -ge 1800 ]; then
            grep error "$WORK/export.log" >&2 || true
            find "$WORK/carrier.xcarchive/Submissions" -name notarization-log.json \
                -exec cat {} + >&2 || true
            echo "Apple did not notarize $(basename "$1")" >&2
            exit 1
        fi
        sleep 10
        waited=$((waited + 10))
    done
}

ditto -x -k "$SOURCE" "$WORK/package"
APP="$WORK/package/$PRODUCT.app"
codesign --verify --deep --strict "$APP"
codesign -dv "$APP" 2>&1 | grep -q "TeamIdentifier=$TEAM"

notarize "$SOURCE"
xcrun stapler staple "$APP"
codesign --verify --deep --strict "$APP"
spctl --assess --type execute --verbose=2 "$APP"

mkdir -p "$OUTPUT"
ZIP="$OUTPUT/ApricotPlayer-macos-arm64.zip"
DMG="$OUTPUT/ApricotPlayer-macOS-arm64.dmg"
rm -f "$ZIP" "$DMG"
# Without the ._ files that macOS adds for its own attributes.
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
ln -s /Applications "$WORK/package/Applications"
hdiutil create -quiet -volname "$PRODUCT" -srcfolder "$WORK/package" -ov -format UDZO "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
cp "$APP/Contents/Resources/build-info.json" "$OUTPUT/build-info.json"
(cd "$OUTPUT" && shasum -a 256 "$(basename "$DMG")" "$(basename "$ZIP")" > SHA256SUMS.txt)
echo "MACOS_RELEASE_READY=$OUTPUT"
