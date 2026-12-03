#!/bin/bash
set -euo pipefail

tag=${GITHUB_REF_NAME:?}
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ && $GITHUB_RUN_NUMBER =~ ^[0-9]+$ ]]
version=${tag#v}
build=$((GITHUB_RUN_NUMBER + 1))
repo=${GITHUB_REPOSITORY:?}
base="https://github.com/$repo/releases"
archive="Acroball-$version.zip"
out="$RUNNER_TEMP/acroball-release"
mkdir -pm 700 "$out" "$out/feed"
umask 077

# A workflow rerun must never replace an archive that an existing feed points to.
latest=$(gh api "repos/$repo/releases" --paginate --jq '.[] | select(.draft == false and .prerelease == false) | .tag_name')
if [[ -n $latest ]]; then
    feed="$base/latest/download/appcast.xml"
    curl -fLsS --retry 3 "$feed" -o "$out/previous.xml"
    python3 - "$out/previous.xml" "$build" <<'PY'
import sys, xml.etree.ElementTree as ET
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
versions = [int(x.text) for x in ET.parse(sys.argv[1]).iter(ns+'version')]
if not versions or max(versions) >= int(sys.argv[2]):
    sys.exit('The published feed requires a higher build number.')
PY
fi

keychain="$out/signing.keychain-db"
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
trap 'security delete-keychain "$keychain" >/dev/null 2>&1 || true' EXIT
security unlock-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
printf '%s' "${DEVELOPER_ID_P12:?}" | base64 -D > "$out/signing.p12"
security import "$out/signing.p12" -k "$keychain" -P "${CERTIFICATE_PASSWORD:?}" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
identity=$(security find-identity -v -p codesigning "$keychain" | awk '/Developer ID Application:/ {print $2; exit}')
[[ -n $identity ]]
printf '%s' "${NOTARY_KEY_P8:?}" > "$out/notary.p8"

xcodebuild -quiet -project Acroball.xcodeproj -scheme Acroball -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath .build/Xcode -onlyUsePackageVersionsFromResolvedFile \
    "CODE_SIGN_IDENTITY=$identity" "CURRENT_PROJECT_VERSION=$build" "MARKETING_VERSION=$version" \
    "ACROBALL_UPDATE_FEED=$base/latest/download/appcast.xml" build
app=".build/Xcode/Build/Products/Release/Acroball.app"
framework="$app/Contents/Frameworks/Sparkle.framework"
# Xcode embeds the prebuilt XPC services. Sign all installer components with the host team.
codesign -d --entitlements :- "$app" > "$out/reader.entitlements"
for component in "$framework/XPCServices/Downloader.xpc" "$framework/XPCServices/Installer.xpc" \
                 "$framework/Autoupdate" "$framework/Updater.app" "$framework"; do
    codesign --force --timestamp --options runtime --sign "$identity" "$component"
done
codesign --force --timestamp --options runtime --entitlements "$out/reader.entitlements" --sign "$identity" "$app"
Tests/check-release.sh "$app"
ditto -c -k --keepParent "$app" "$out/notarize.zip"
xcrun notarytool submit "$out/notarize.zip" --wait --key "$out/notary.p8" \
    --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER_ID:?}"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"
Tests/check-release.sh "$app"
ditto -c -k --keepParent "$app" "$out/feed/$archive"

curl --proto '=https' -fLsS --retry 3 https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz -o "$out/sparkle.tar.xz"
echo "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  $out/sparkle.tar.xz" | shasum -a 256 -c -
tar -xf "$out/sparkle.tar.xz" -C "$out" ./bin ./Sparkle.framework
printf '%s\n' "${SPARKLE_PRIVATE_KEY:?}" | "$out/bin/generate_appcast" --ed-key-file - \
    --download-url-prefix "$base/download/$tag/" "$out/feed"
python3 - "$out/feed/appcast.xml" "$base/download/$tag/$archive" "$build" <<'PY'
import sys, xml.etree.ElementTree as ET
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
item = ET.parse(sys.argv[1]).find('./channel/item')
enc = item.find('enclosure')
assert item.findtext(ns+'version') == sys.argv[3] and enc.get('url') == sys.argv[2] and enc.get(ns+'edSignature')
PY

# Resume an interrupted draft or promotion without overwriting published assets.
if ! gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
    gh release create "$tag" --repo "$repo" --verify-tag --draft --title "Acroball $version" --generate-notes
fi
if [[ $(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft) == true ]]; then
    gh release upload "$tag" "$out/feed/$archive" "$out/feed/appcast.xml" --repo "$repo" --clobber
    gh release edit "$tag" --repo "$repo" --draft=false --latest=false
fi
curl -fLsS --retry 3 "$base/download/$tag/$archive" -o "$out/public.zip"
curl -fLsS --retry 3 "$base/download/$tag/appcast.xml" -o "$out/public.xml"
python3 - "$out/public.zip" "$out/public.xml" "$build" <<'PY'
import sys, os, xml.etree.ElementTree as ET
item = ET.parse(sys.argv[2]).find('./channel/item')
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
assert item.findtext(ns+'version') == sys.argv[3]
assert int(item.find('enclosure').get('length')) == os.path.getsize(sys.argv[1])
PY
gh release edit "$tag" --repo "$repo" --latest
