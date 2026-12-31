#!/bin/sh
# Builds "ApricotPlayer 2 Beta.app" for Apple silicon with everything it
# needs inside (libmpv, FFmpeg, yt-dlp, Node.js and the sound asset), signs it and packs it into a DMG and a zip
# for the updater, in rust/local-dist/macos/<version>. It publishes nothing.
#
# Needs Homebrew's mpv, ffmpeg and dylibbundler; yt-dlp and Node.js are
# downloaded once into rust/.cargo-local/macos and checked by SHA-256.
# Usage: rust/scripts/build_macos_app.sh [--skip-checks] [--stable] [--channel beta]
#        [--notarize-later]
# --stable builds "ApricotPlayer.app", the identity of the published releases
# (as build_stable_release.ps1 on Windows); --channel beta lets it install
# updates from GitHub prereleases.
#
# A stable-identity package is signed with Developer ID and notarized by Apple:
#   MACOS_SIGNING_P12 (base64 PKCS#12) and MACOS_SIGNING_PASSWORD, or
#   MACOS_SIGN_IDENTITY, the name of an identity in the login keychain;
#   MACOS_NOTARY_KEY (text of the .p8 file), MACOS_NOTARY_KEY_ID and
#   MACOS_NOTARY_ISSUER, or MACOS_NOTARY_PROFILE, saved by notarytool.
# Any other package is signed ad hoc when these are missing.
# --notarize-later needs only the certificate; notarize_macos_with_xcode.sh then
# has to finish the package before it may be published.
set -eu
# Only this script needs them, not cargo, the tests and the packaged programs.
export -n MACOS_SIGNING_P12 MACOS_SIGNING_PASSWORD MACOS_NOTARY_KEY \
    MACOS_NOTARY_KEY_ID MACOS_NOTARY_ISSUER

SKIP_CHECKS=false
STABLE=false
NOTARIZE_LATER=false
CHANNEL=local-only
while [ $# -gt 0 ]; do
    case "$1" in
        --skip-checks) SKIP_CHECKS=true ;;
        --stable) STABLE=true ;;
        --notarize-later) NOTARIZE_LATER=true ;;
        --channel) shift; CHANNEL="$1" ;;
        *) echo "Unknown option $1" >&2; exit 2 ;;
    esac
    shift
done

case "$CHANNEL" in
    local-only|beta|stable) ;;
    *) echo "Unknown update channel $CHANNEL" >&2; exit 2 ;;
esac

RUST_ROOT=$(cd "$(dirname "$0")/.." && pwd)
REPO_ROOT=$(dirname "$RUST_ROOT")
cd "$RUST_ROOT"

if [ "$STABLE" = true ]; then
    PRODUCT="ApricotPlayer"
    EXECUTABLE="ApricotPlayer"
    BUNDLE_ID="com.apricotplayer.ApricotPlayer"
    ASSET="ApricotPlayer-macos-arm64"
    DMG_ASSET="ApricotPlayer-macOS-arm64"
    APP_DATA="ApricotPlayer"
else
    PRODUCT="ApricotPlayer 2 Beta"
    EXECUTABLE="ApricotPlayer2Beta"
    BUNDLE_ID="com.apricotplayer.ApricotPlayer2Beta"
    ASSET="ApricotPlayer2Beta-macos-arm64"
    DMG_ASSET="$ASSET"
    APP_DATA="ApricotPlayer2Beta"
fi
FEATURES=""
[ "$CHANNEL" = stable ] && FEATURES="apricot-player/release-stable"
[ "$CHANNEL" = beta ] && FEATURES="apricot-player/release-beta"
[ "$STABLE" = true ] && FEATURES="${FEATURES:+$FEATURES,}apricot-player/stable-identity"
YTDLP_VERSION="2026.08.19"
# The folder build of yt-dlp: the one-file yt-dlp_macos unpacks itself on
# every start, about four seconds per search.
YTDLP_SHA256="07e54b0865303c864006925913bce2604f8ee8cc6f18699bac9c309f9328a6d8"
NODE_VERSION="v24.21.0"
NODE_SHA256="bed7eea5325e1108f32ce5228ddd6a5f0f08a499ee42aa7442aea583702f6057"
BREW_PREFIX=$(brew --prefix)

for tool in "$BREW_PREFIX/lib/libmpv.2.dylib" "$BREW_PREFIX/bin/ffmpeg" "$BREW_PREFIX/bin/dylibbundler"; do
    [ -e "$tool" ] || { echo "Missing $tool; run: brew install mpv ffmpeg dylibbundler" >&2; exit 1; }
done

VERSION=$(cargo metadata --no-deps --format-version 1 | python3 -c '
import json, sys
print(next(p["version"] for p in json.load(sys.stdin)["packages"] if p["name"] == "apricot-player"))')
COMMIT=$(git rev-parse HEAD)
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then DIRTY=true; else DIRTY=false; fi
if [ "$STABLE" = true ] && [ "$DIRTY" = true ]; then
    echo "Commit the changes first; a release is built from a clean tree" >&2
    exit 1
fi

SIGNED=false
[ -z "${MACOS_SIGN_IDENTITY:-}" ] || SIGNED=true
[ -z "${MACOS_SIGNING_P12:-}" ] || [ -z "${MACOS_SIGNING_PASSWORD:-}" ] || SIGNED=true
NOTARIZED=false
[ -z "${MACOS_NOTARY_PROFILE:-}" ] || NOTARIZED=true
[ -z "${MACOS_NOTARY_KEY:-}" ] || [ -z "${MACOS_NOTARY_KEY_ID:-}" ] ||
    [ -z "${MACOS_NOTARY_ISSUER:-}" ] || NOTARIZED=true
if [ "$STABLE" = true ] && { [ "$SIGNED" != true ] ||
    { [ "$NOTARIZED" != true ] && [ "$NOTARIZE_LATER" != true ]; }; }; then
    echo "A release needs the Developer ID certificate and the notarization key" >&2
    exit 1
fi

if [ "$SKIP_CHECKS" != true ]; then
    cargo test --workspace --locked --quiet
    cargo clippy --workspace --all-targets --locked --quiet -- -D warnings
fi
if [ -n "$FEATURES" ]; then
    cargo build --release --locked -p apricot-player --features "$FEATURES"
else
    cargo build --release --locked -p apricot-player
fi

# Downloads, checked by SHA-256 and kept for the next build.
CACHE="$RUST_ROOT/.cargo-local/macos"
mkdir -p "$CACHE"
fetch() { # url file sha256
    if [ ! -f "$CACHE/$2" ] || [ "$(shasum -a 256 "$CACHE/$2" | cut -d' ' -f1)" != "$3" ]; then
        curl -fL --retry 3 -o "$CACHE/$2.part" "$1"
        [ "$(shasum -a 256 "$CACHE/$2.part" | cut -d' ' -f1)" = "$3" ] || {
            echo "SHA-256 of $2 does not match" >&2; rm -f "$CACHE/$2.part"; exit 1; }
        mv "$CACHE/$2.part" "$CACHE/$2"
    fi
}
fetch "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/yt-dlp_macos.zip" \
    "yt-dlp_macos-$YTDLP_VERSION.zip" "$YTDLP_SHA256"
NODE_ARCHIVE="node-$NODE_VERSION-darwin-arm64.tar.gz"
fetch "https://nodejs.org/dist/$NODE_VERSION/$NODE_ARCHIVE" "$NODE_ARCHIVE" "$NODE_SHA256"

OUTPUT="$RUST_ROOT/local-dist/macos/$VERSION"
# Finder/File Provider can restore FinderInfo on bundles under Documents while
# codesign is running. Assemble and sign outside the source/output directory.
STAGING=$(mktemp -d /private/tmp/apricot-macos.XXXXXX)
trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/$PRODUCT.app"
rm -rf "$OUTPUT"
mkdir -p "$OUTPUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
MACOS="$APP/Contents/MacOS"

cp target/release/apricot-player "$MACOS/$EXECUTABLE"
# The updater of earlier versions expects `components`, here empty.
mkdir -p "$MACOS/components" "$MACOS/mpv" "$MACOS/ffmpeg" "$MACOS/node" \
    "$APP/Contents/Resources/assets"
# yt-dlp carries data files, so it lives in Resources (see the comment
# below); the application looks for it there.
ditto -x -k "$CACHE/yt-dlp_macos-$YTDLP_VERSION.zip" "$APP/Contents/Resources/yt-dlp_macos"
# A second copy of the Python that yt-dlp loads from _internal/Python. The ZIP
# lost the links of the framework, so Apple rejects its signature.
rm -rf "$APP/Contents/Resources/yt-dlp_macos/_internal/Python.framework"
tar -xzf "$CACHE/$NODE_ARCHIVE" -C "$STAGING" "node-$NODE_VERSION-darwin-arm64/bin/node"
mv "$STAGING/node-$NODE_VERSION-darwin-arm64/bin/node" "$MACOS/node/node"
rm -rf "$STAGING/node-$NODE_VERSION-darwin-arm64"
# Data lives in Resources: codesign accepts only code in Contents/MacOS.
cp "$REPO_ROOT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
cp "$REPO_ROOT/assets/default_reached.wav" "$APP/Contents/Resources/assets/"
cp "$BREW_PREFIX/lib/libmpv.2.dylib" "$MACOS/mpv/libmpv.2.dylib"
cp "$BREW_PREFIX/bin/ffmpeg" "$MACOS/ffmpeg/ffmpeg"
chmod u+w "$MACOS/mpv/"* "$MACOS/ffmpeg/ffmpeg"
chmod +x "$MACOS/node/node"

# Every Homebrew library goes into mpv/; libmpv and ffmpeg find them
# relative to themselves, so the application runs without Homebrew.
dylibbundler -of -cd -b \
    -x "$MACOS/mpv/libmpv.2.dylib" -x "$MACOS/ffmpeg/ffmpeg" \
    -d "$MACOS/mpv/" -p "@loader_path/../mpv/" >/dev/null 2>&1
install_name_tool -id "@loader_path/../mpv/libmpv.2.dylib" "$MACOS/mpv/libmpv.2.dylib" 2>/dev/null
# dyld refuses a binary that lists the same run path twice.
for binary in "$MACOS/mpv/"* "$MACOS/ffmpeg/ffmpeg"; do
    otool -l "$binary" | awk '/LC_RPATH/ { getline; getline; print $2 }' | sort | uniq -d |
        while read -r duplicate; do
            while [ "$(otool -l "$binary" | grep -c " path $duplicate ")" -gt 1 ]; do
                install_name_tool -delete_rpath "$duplicate" "$binary" 2>/dev/null
            done
        done
done
if otool -L "$MACOS/mpv/"* "$MACOS/ffmpeg/ffmpeg" | grep -q "$BREW_PREFIX"; then
    echo "A bundled library still points into Homebrew" >&2
    exit 1
fi

sed -e "s/@VERSION@/$VERSION/g" -e "s/@EXECUTABLE@/$EXECUTABLE/g" \
    -e "s/@BUNDLE_ID@/$BUNDLE_ID/g" -e "s/@PRODUCT@/$PRODUCT/g" \
    "$RUST_ROOT/packaging/macos/Info.plist" > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

cat > "$APP/Contents/Resources/build-info.json" <<EOF
{
  "schema_version": 1,
  "application_id": "$BUNDLE_ID",
  "product_name": "$PRODUCT",
  "executable_name": "$EXECUTABLE",
  "version": "$VERSION",
  "commit": "$COMMIT",
  "dirty": $DIRTY,
  "built_at_utc": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "rust": "$(rustc --version)",
  "data_schema_version": 1,
  "update_channel": "$CHANNEL",
  "app_data_directory": "~/Library/Application Support/$APP_DATA",
  "bundled_components": {
    "libmpv": "mpv/libmpv.2.dylib",
    "yt_dlp": "../Resources/yt-dlp_macos/yt-dlp_macos",
    "yt_dlp_version": "$YTDLP_VERSION",
    "ffmpeg": "ffmpeg/ffmpeg",
    "node": "node/node",
    "node_version": "$NODE_VERSION"
  }
}
EOF

# The package's OS floor must include its bundled dependencies, which may have
# been built for a newer macOS than our Rust executable or plist template.
python3 - "$APP" <<'PY'
import json
import pathlib
import plistlib
import re
import subprocess
import sys

app = pathlib.Path(sys.argv[1])
plist_path = app / "Contents/Info.plist"
plist = plistlib.loads(plist_path.read_bytes())
versions = [plist["LSMinimumSystemVersion"]]
magic = {bytes.fromhex(value) for value in
         ("feedface", "cefaedfe", "feedfacf", "cffaedfe",
          "cafebabe", "bebafeca", "cafebabf", "bfbafeca")}
for path in app.rglob("*"):
    if not path.is_file() or path.is_symlink():
        continue
    with path.open("rb") as stream:
        if stream.read(4) not in magic:
            continue
    commands = subprocess.check_output(["otool", "-l", str(path)], text=True)
    for block in re.split(r"Load command \d+", commands):
        if "cmd LC_BUILD_VERSION" in block:
            versions.extend(re.findall(r"\bminos\s+([\d.]+)", block))
        elif "cmd LC_VERSION_MIN_MACOSX" in block:
            versions.extend(re.findall(r"\bversion\s+([\d.]+)", block))
minimum = max(versions, key=lambda value: tuple(map(int, value.split("."))))
plist["LSMinimumSystemVersion"] = minimum
plist_path.write_bytes(plistlib.dumps(plist))
info_path = app / "Contents/Resources/build-info.json"
info = json.loads(info_path.read_text())
info["macos_minimum_version"] = minimum
info_path.write_text(json.dumps(info, indent=2) + "\n")
print(f"MACOS_MINIMUM_VERSION={minimum}")
PY

# Signature: the bundle and every program and library inside it, also those of
# yt-dlp in Resources, with the hardened runtime. The designated requirement of
# Developer ID names the team, so it stays the same from one version to the
# next and the Keychain keeps the user's "Always Allow" after an update.
# Archive-provided Finder metadata is not permitted by codesign.
xattr -cr "$APP"
SIGN_DIR=$(mktemp -d /private/tmp/apricot-sign.XXXXXX)
SIGN_IDENTITY="${MACOS_SIGN_IDENTITY:-}"
SIGN_KEYCHAIN=""
SEARCH_LIST=""
clean_up() {
    rm -f "$SIGN_DIR/notary.p8" "$SIGN_DIR/signing.p12"
    [ -z "$SEARCH_LIST" ] || eval "security list-keychains -d user -s $SEARCH_LIST" || true
    [ -z "$SIGN_KEYCHAIN" ] || security delete-keychain "$SIGN_KEYCHAIN" 2>/dev/null || true
    rm -rf "$STAGING" "$SIGN_DIR"
}
trap clean_up EXIT
trap 'exit 1' HUP INT TERM
if [ -n "${MACOS_SIGNING_P12:-}" ] && [ -n "${MACOS_SIGNING_PASSWORD:-}" ]; then
    # The keychain stays outside the staging folder, which becomes the DMG.
    SIGN_KEYCHAIN="$SIGN_DIR/signing.keychain-db"
    KEYCHAIN_PASSWORD=$(openssl rand -hex 16)
    # codesign finds the identity only in a keychain on the search list; the
    # previous list, with its quoted paths, comes back when the script ends.
    SEARCH_LIST=$(security list-keychains -d user)
    SEARCH_LIST=$(printf '%s' "$SEARCH_LIST" | tr '\n' ' ')
    security create-keychain -p "$KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN"
    eval "security list-keychains -d user -s \"\$SIGN_KEYCHAIN\" $SEARCH_LIST"
    security set-keychain-settings "$SIGN_KEYCHAIN"
    security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN"
    printf '%s' "$MACOS_SIGNING_P12" | base64 -D > "$SIGN_DIR/signing.p12"
    security import "$SIGN_DIR/signing.p12" -k "$SIGN_KEYCHAIN" \
        -P "$MACOS_SIGNING_PASSWORD" -T /usr/bin/codesign
    rm -f "$SIGN_DIR/signing.p12"
    security set-key-partition-list -S apple-tool:,apple: -s \
        -k "$KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN" >/dev/null || {
        echo "Could not allow codesign to use the signing key" >&2; exit 1; }
    SIGN_IDENTITY=$(security find-identity -v -p codesigning "$SIGN_KEYCHAIN" |
        awk '/Developer ID Application/ { print $2; exit }')
    [ -n "$SIGN_IDENTITY" ] || { echo "No valid Developer ID certificate was imported" >&2; exit 1; }
fi

# Programs and libraries, by their Mach-O or universal binary header.
find "$APP/Contents" -type f ! -path "$MACOS/$EXECUTABLE" | while read -r file; do
    case "$(head -c 4 "$file" | xxd -p)" in
        cffaedfe|cafebabe|cafebabf) printf '%s\0' "$file" ;;
    esac
done > "$SIGN_DIR/code"
# Apple's timestamp and ticket servers sometimes do not answer the first time.
retry() {
    for wait in 2 5 10; do
        if "$@"; then return 0; fi
        sleep "$wait"
    done
    "$@"
}
if [ -n "$SIGN_IDENTITY" ]; then
    echo "Signing with Developer ID"
    export SIGN_IDENTITY SIGN_KEYCHAIN
    export HELPER_ENTITLEMENTS="$RUST_ROOT/packaging/macos/Helper.entitlements"
    xargs -0 -P 8 -n 1 "$RUST_ROOT/scripts/sign_macos_code.sh" < "$SIGN_DIR/code"
    retry codesign --force --options runtime --timestamp ${SIGN_KEYCHAIN:+--keychain "$SIGN_KEYCHAIN"} \
        --entitlements "$RUST_ROOT/packaging/macos/ApricotPlayer.entitlements" \
        --sign "$SIGN_IDENTITY" "$APP"
else
    # Homebrew's libraries lose their signature when their paths change.
    find "$MACOS" -type f \( -name "*.dylib" -o -perm -u+x \) ! -path "$MACOS/$EXECUTABLE" \
        -exec codesign --force --sign - {} +
    codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"
codesign -d -r- "$APP" 2>&1 | grep designated

# The packaged application must start its smoke check and find its tools.
"$MACOS/$EXECUTABLE" --qualification-smoke
"$MACOS/$EXECUTABLE" --qualification-ytdlp
"$MACOS/$EXECUTABLE" --qualification-playback
"$MACOS/ffmpeg/ffmpeg" -hide_banner -version >/dev/null
"$MACOS/node/node" -e 'process.exit(0)'
# The check above may use a newer yt-dlp from the user's profile.
"$APP/Contents/Resources/yt-dlp_macos/yt-dlp_macos" --version >/dev/null

# Apple checks the file and the ticket is attached to it, so the first launch
# is not blocked, also without a connection.
notarize() { # file to send, file that gets the ticket
    if [ -n "${MACOS_NOTARY_PROFILE:-}" ]; then
        set -- "$1" "$2" --keychain-profile "$MACOS_NOTARY_PROFILE"
    else
        (umask 077; printf '%s\n' "$MACOS_NOTARY_KEY" > "$SIGN_DIR/notary.p8")
        set -- "$1" "$2" --key "$SIGN_DIR/notary.p8" --key-id "$MACOS_NOTARY_KEY_ID" \
            --issuer "$MACOS_NOTARY_ISSUER"
    fi
    sent=$1; ticket=$2; shift 2
    # In the background, because the shell handles a cancelled build only
    # during its own wait.
    xcrun notarytool submit "$sent" "$@" --wait --timeout 30m --output-format json \
        > "$SIGN_DIR/notary.json" &
    wait $! || true
    cat "$SIGN_DIR/notary.json"
    if ! grep -q '"status" *: *"Accepted"' "$SIGN_DIR/notary.json"; then
        id=$(sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p' "$SIGN_DIR/notary.json" | head -1)
        [ -z "$id" ] || xcrun notarytool log "$id" "$@" >&2 || true
        echo "Apple did not notarize $(basename "$sent")" >&2
        exit 1
    fi
    retry xcrun stapler staple "$ticket"
}
if [ -n "$SIGN_IDENTITY" ] && [ "$NOTARIZED" = true ]; then
    ditto -c -k --keepParent "$APP" "$SIGN_DIR/$ASSET.zip"
    notarize "$SIGN_DIR/$ASSET.zip" "$APP"
    rm -f "$SIGN_DIR/$ASSET.zip"
    codesign --verify --deep --strict "$APP"
    spctl --assess --type execute --verbose=2 "$APP"
fi

ditto -c -k --keepParent "$APP" "$OUTPUT/$ASSET.zip"
unzip -l "$OUTPUT/$ASSET.zip" | grep "Contents/MacOS/components/" >/dev/null || {
    echo "The ZIP lost the components folder that earlier versions check" >&2; exit 1; }
ln -s /Applications "$STAGING/Applications"
hdiutil create -quiet -volname "$PRODUCT" -srcfolder "$STAGING" -ov -format UDZO \
    "$OUTPUT/$DMG_ASSET.dmg"
rm "$STAGING/Applications"
if [ -n "$SIGN_IDENTITY" ]; then
    retry codesign --force --timestamp ${SIGN_KEYCHAIN:+--keychain "$SIGN_KEYCHAIN"} \
        --sign "$SIGN_IDENTITY" "$OUTPUT/$DMG_ASSET.dmg"
    if [ "$NOTARIZED" = true ]; then
        notarize "$OUTPUT/$DMG_ASSET.dmg" "$OUTPUT/$DMG_ASSET.dmg"
        spctl --assess --type open --context context:primary-signature --verbose=2 \
            "$OUTPUT/$DMG_ASSET.dmg"
    fi
fi
mv "$APP" "$OUTPUT/"
rmdir "$STAGING"
(cd "$OUTPUT" && shasum -a 256 "$DMG_ASSET.dmg" "$ASSET.zip" > SHA256SUMS.txt)
# Only the two newest builds stay in local-dist/macos (AGENTS.md, Prostor na disku).
ls -1dt "$RUST_ROOT/local-dist/macos"/*/ 2>/dev/null | tail -n +3 | while read -r old; do
    rm -rf "$old"
done
echo "MACOS_APP_READY=$OUTPUT"
