#!/bin/zsh
# Run from Finder or this directory. Leave the existing app and its data in place.
set -eu
cd "${0:A:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p .build
if [[ ! -s Signing.xcconfig ]]; then
    team=$(defaults export com.apple.dt.Xcode - | /usr/bin/python3 -c '
import sys, plistlib
data=plistlib.loads(sys.stdin.buffer.read()).get("IDEProvisioningTeamByIdentifier", {})
teams={t["teamID"] for entries in data.values() for t in entries if not t.get("isFreeProvisioningTeam", True)}
if len(teams)==1: print(teams.pop())')
    if [[ -z "$team" ]]; then
        echo 'V Xcodu izberi račun in ekipo za podpis. Potrebna je ena plačljiva ekipa ali lokalna datoteka Signing.xcconfig.'
        exit 1
    fi
    echo "DEVELOPMENT_TEAM = $team" > Signing.xcconfig
fi
devices=$(mktemp "$PWD/.build/iphone.XXXXXX")
trap 'rm -f "$devices"' EXIT
xcrun devicectl list devices --json-output "$devices" >/dev/null
phone=$(/usr/bin/python3 - "$devices" <<'PY'
import sys,json
phones=[x for x in json.load(open(sys.argv[1]))["result"]["devices"] if x.get("hardwareProperties",{}).get("reality")=="physical" and x.get("hardwareProperties",{}).get("deviceType")=="iPhone" and x.get("connectionProperties",{}).get("pairingState")=="paired" and x.get("connectionProperties",{}).get("transportType") in ("wired","localNetwork")]
if len(phones)!=1:
    sys.exit("Poveži en iPhone, ga odkleni in potrdi zaupanje računalniku. V Xcodu preveri povezavo v Devices and Simulators.")
print(phones[0]["hardwareProperties"]["udid"])
PY
)
echo 'Pripravljam ApricotPlayer za iPhone.'
xcodebuild -quiet -project ApricotPlayer.xcodeproj -scheme ApricotPlayer -configuration Debug \
    -destination "id=$phone" -derivedDataPath .build -allowProvisioningUpdates \
    -allowProvisioningDeviceRegistration -jobs 2 build
app=.build/Build/Products/Debug-iphoneos/ApricotPlayer.app
codesign --verify --strict "$app"
xcrun devicectl device install app --device "$phone" "$app"
echo 'ApricotPlayer je nameščen. Odpri ga na iPhonu.'
