#!/usr/bin/env bash
set -euo pipefail

: "${APPLE_P12:?Secret APPLE_P12_BASE64 requis}"
: "${APPLE_P12_PASSWORD:?Secret APPLE_P12_PASSWORD requis}"
: "${APPLE_PROFILE:?Secret APPLE_PROFILE_BASE64 requis}"
: "${TEAM_ID:?Variable APPLE_TEAM_ID requise}"
: "${BUNDLE_ID:?Variable APPLE_BUNDLE_ID requise}"

temp="$(mktemp -d)"
keychain="$temp/signing.keychain-db"
profile_path=""
cleanup() {
  if [[ -n "$profile_path" ]]; then rm -f "$profile_path"; fi
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -rf "$temp"
}
trap cleanup EXIT

printf '%s' "$APPLE_P12" | base64 -D > "$temp/distribution.p12"
printf '%s' "$APPLE_PROFILE" | base64 -D > "$temp/AdHoc.mobileprovision"
security cms -D -i "$temp/AdHoc.mobileprovision" > "$temp/profile.plist"
profile_uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$temp/profile.plist")"
profile_app="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$temp/profile.plist")"
[[ "$profile_app" == "$TEAM_ID.$BUNDLE_ID" ]] || {
  echo 'Le profil doit correspondre à APPLE_TEAM_ID et APPLE_BUNDLE_ID.' >&2
  exit 1
}
/usr/libexec/PlistBuddy -c 'Print :ProvisionedDevices:0' "$temp/profile.plist" >/dev/null

password="$(openssl rand -hex 24)"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$temp/distribution.p12" -P "$APPLE_P12_PASSWORD" -A -t cert -f pkcs12 -k "$keychain"
security set-key-partition-list -S apple-tool:,apple: -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
store="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$store"
profile_path="$store/$profile_uuid.mobileprovision"
cp "$temp/AdHoc.mobileprovision" "$profile_path"

xcodebuild -project Portefeuille.xcodeproj -scheme Portefeuille -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$temp/Portefeuille.xcarchive" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
  PROVISIONING_PROFILE_SPECIFIER="$profile_uuid" archive

cat > "$temp/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>release-testing</string>
<key>signingStyle</key><string>manual</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>provisioningProfiles</key><dict><key>$BUNDLE_ID</key><string>$profile_uuid</string></dict>
</dict></plist>
PLIST

xcodebuild -exportArchive -archivePath "$temp/Portefeuille.xcarchive" \
  -exportPath export -exportOptionsPlist "$temp/export.plist"
