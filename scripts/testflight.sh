#!/bin/bash
set -euo pipefail
umask 077
for key in TEAM_ID DIST_P12_BASE64 DIST_PASSWORD PROFILE_BASE64 ASC_KEY_BASE64 ASC_KEY_ID ASC_ISSUER_ID; do
  if [[ -z "${!key:-}" ]]; then echo "::error::Missing testflight secret $key"; exit 1; fi
done
dir="$(mktemp -d "$RUNNER_TEMP/hljoma.XXXXXX")"
chain="$dir/signing.keychain-db"
password="$(openssl rand -hex 24)"
cleanup() {
  security delete-keychain "$chain" >/dev/null 2>&1 || true
  rm -f "$dir/distribution.p12" "$dir/key.p8" "$dir/profile.mobileprovision" "$dir/profile.plist"
  if [[ -n "${installed:-}" ]]; then rm -f "$installed"; fi
}
trap cleanup EXIT
printf %s "$DIST_P12_BASE64" | base64 -D > "$dir/distribution.p12"
printf %s "$PROFILE_BASE64" | base64 -D > "$dir/profile.mobileprovision"
printf %s "$ASC_KEY_BASE64" | base64 -D > "$dir/key.p8"
security create-keychain -p "$password" "$chain"
security set-keychain-settings -lut 1800 "$chain"
security unlock-keychain -p "$password" "$chain"
security import "$dir/distribution.p12" -k "$chain" -P "$DIST_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$chain" >/dev/null
security list-keychains -d user -s "$chain" "$HOME/Library/Keychains/login.keychain-db"
security cms -D -i "$dir/profile.mobileprovision" > "$dir/profile.plist"
uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$dir/profile.plist")"
bundle=com.danielbjgh.hljoma
app_id="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$dir/profile.plist")"
[[ "$app_id" == *."$bundle" ]] || { echo "::error::Wrong provisioning profile"; exit 1; }
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
installed="$profiles/$uuid.mobileprovision"
cp "$dir/profile.mobileprovision" "$installed"
xcodebuild -project Hljoma.xcodeproj -scheme Hljoma -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$dir/Hljoma.xcarchive" \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
  PROVISIONING_PROFILE_SPECIFIER="$uuid" CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT" archive
cat > "$dir/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>signingStyle</key><string>manual</string>
<key>signingCertificate</key><string>Apple Distribution</string>
<key>manageAppVersionAndBuildNumber</key><false/>
<key>provisioningProfiles</key><dict><key>$bundle</key><string>$uuid</string></dict>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$dir/Hljoma.xcarchive" -exportPath "$dir/export" \
  -exportOptionsPlist "$dir/ExportOptions.plist" -authenticationKeyPath "$dir/key.p8" \
  -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
