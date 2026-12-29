#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
#
# Archives the committed app, signed by the team, and uploads it to App Store Connect for TestFlight.
#
#   Scripts/testflight.sh                  archive and upload
#   Scripts/testflight.sh --archive-only   stop before the upload
#
# The build number is the number of commits, so commit before sending another. The team and the App
# Store Connect API key (Admin role) come from a file outside the repository ($ASC_SETTINGS) that sets
# APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH. The app's record in App Store Connect is
# made once by hand; Apple's API cannot make it.
set -euo pipefail
cd "$(dirname "$0")/.."
# Xcode's export starts whichever rsync is first on the PATH, and Homebrew's refuses its options.
PATH="/usr/bin:$PATH"

fail() { echo "error: $*" >&2; exit 1; }
upload=1
case "${1:-}" in
    "") ;;
    --archive-only) upload=0 ;;
    *) sed -n '6,7p' "$0" | sed 's/^# *//' >&2; exit 2 ;;
esac

settings="${ASC_SETTINGS:-$HOME/.appstoreconnect/devonshirelabs.env}"
[[ -f "$settings" ]] || fail "there is no $settings; this script's header says what goes in it."
# shellcheck disable=SC1090
source "$settings"
for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH; do
    [[ -n "${!name:-}" ]] || fail "$settings does not set $name."
done
[[ -z "$(git status --porcelain)" ]] || fail "commit your changes first: a build is made from committed code."

build="$(git rev-list --count HEAD)"
archive="Artifacts/testflight/Marionette-$build.xcarchive"
rm -rf "$archive"
auth=(-allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

Scripts/build-deps.sh
xcodegen generate --quiet
echo "==> Archiving build $build"
xcodebuild archive -quiet -project Marionette.xcodeproj -scheme Marionette -configuration Release \
    -destination generic/platform=iOS -derivedDataPath DerivedData-testflight -archivePath "$archive" \
    DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CURRENT_PROJECT_VERSION="$build" "${auth[@]}"
if (( ! upload )); then
    echo "Archived at $PWD/$archive. Nothing was uploaded."
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cat >"$work/options.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>upload</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>$APPLE_TEAM_ID</string>
    <key>manageAppVersionAndBuildNumber</key><false/>
    <key>uploadSymbols</key><true/>
</dict>
</plist>
EOF
echo "==> Uploading"
xcodebuild -exportArchive -quiet -archivePath "$archive" -exportPath "$work/export" -exportOptionsPlist "$work/options.plist" "${auth[@]}"
echo "Uploaded build $build. TestFlight offers it once Apple has processed it, usually within half an hour."
