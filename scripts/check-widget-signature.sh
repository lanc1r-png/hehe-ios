#!/bin/bash
# Check the actual signed IPA, not the unsigned CI artifact.
set -euo pipefail
if [ "$#" != 1 ]; then echo "Usage: $0 signed.ipa"; exit 2; fi
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unzip -q "$1" -d "$TMP"
APP=$(find "$TMP/Payload" -maxdepth 1 -name '*.app' -print -quit)
EXT=$(find "$APP/PlugIns" -maxdepth 1 -name 'DownloadActivityExtension.appex' -print -quit)
test -d "$APP" && test -d "$EXT"
for BUNDLE in "$APP" "$EXT"; do
  GROUP=$(/usr/libexec/PlistBuddy -c 'Print :YumeAppGroup' "$BUNDLE/Info.plist")
  codesign -d --entitlements :- "$BUNDLE" > "$TMP/entitlements.plist"
  echo "$(basename "$BUNDLE"): $GROUP"
  /usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups' "$TMP/entitlements.plist" | grep -Fx "    $GROUP" >/dev/null || {
    echo "Missing required App Group in actual signature: $GROUP"; exit 1;
  }
  if [ "$BUNDLE" = "$APP" ]; then APP_GROUP=$GROUP; else test "$GROUP" = "$APP_GROUP"; fi
done
echo 'Both signatures declare the same configured group. Device access and provisioning still need verification.'
