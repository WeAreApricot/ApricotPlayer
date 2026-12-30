#!/bin/sh
# Signs one program or library inside the application bundle with the hardened
# runtime and a secure timestamp, both required for notarization. The file is
# signed outside the bundle: codesign refuses the Python inside yt-dlp in its
# place, because that folder only looks like a framework.
# Usage: sign_macos_code.sh <file>   with SIGN_IDENTITY and HELPER_ENTITLEMENTS,
# and SIGN_KEYCHAIN when the identity is in its own keychain
set -eu
FILE=$1
WORK=$(mktemp -d /private/tmp/apricot-code.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
COPY="$WORK/$(basename "$FILE")"
cp -p "$FILE" "$COPY"
chmod u+w "$COPY"
set -- --force --options runtime --timestamp --sign "$SIGN_IDENTITY"
[ -z "${SIGN_KEYCHAIN:-}" ] || set -- "$@" --keychain "$SIGN_KEYCHAIN"
case "$FILE" in
    # V8 and libffi make code while they run.
    */node/node | */yt-dlp_macos/yt-dlp_macos) set -- "$@" --entitlements "$HELPER_ENTITLEMENTS" ;;
esac
# Apple's timestamp server sometimes does not answer the first time.
for wait in 2 5 10 0; do
    if codesign "$@" "$COPY" 2>"$WORK/error"; then
        # A new file, because macOS remembers the signature of the old one.
        mv -f "$COPY" "$FILE"
        exit 0
    fi
    sleep "$wait"
done
echo "Could not sign $FILE: $(cat "$WORK/error")" >&2
exit 1
