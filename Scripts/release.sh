#!/bin/zsh
# Only run on a disposable GitHub-hosted Mac.
set -euo pipefail
umask 077
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]] || exit 1
cd "$(dirname "$0")/.."
work=$(mktemp -d "$RUNNER_TEMP/ecr.XXXXXXXX")
image="$RUNNER_TEMP/$DMG"
keychain="$work/signing.keychain-db"
cleanup() {
  if [[ -f "$keychain" ]]; then
    security delete-keychain "$keychain" || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

case "$1" in
  sign)
    : "${APPLE_CERTIFICATE_PASSWORD:?Missing certificate password}"
    printf %s "${APPLE_CERTIFICATE_BASE64:?Missing certificate}" | base64 -D > "$work/signing.p12"
    password=$APPLE_CERTIFICATE_PASSWORD
    unset APPLE_CERTIFICATE_BASE64 APPLE_CERTIFICATE_PASSWORD
    random=$(openssl rand -hex 32)
    security create-keychain -p "$random" "$keychain"
    security set-keychain-settings -lut 3600 "$keychain"
    security unlock-keychain -p "$random" "$keychain"
    security import "$work/signing.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign
    rm "$work/signing.p12"
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$random" "$keychain" >/dev/null
    unset password random
    security list-keychains -d user -s "$keychain"
    identity=$(security find-identity -v -p codesigning "$keychain" |
      awk '/"Developer ID Application:/ {print $2}')
    if [[ ! "$identity" =~ '^[A-Fa-f0-9]{40}$' ]]; then
      echo "Expected exactly one valid Developer ID Application identity" >&2
      exit 1
    fi
    umask 022
    stage="$work/payload"
    ECR_OUTPUT_DIR="$stage" ECR_SIGN_IDENTITY="$identity" ECR_DISTRIBUTION=1 ./build.sh
    app="$stage/Engine Control Room.app"
    python3 QA/check_minimum_macos.py "$app"
    plutil -extract ECRSigningTeam raw "$app/Contents/Info.plist" > "$RUNNER_TEMP/team.txt"
    ln -s /Applications "$stage/Applications"
    hdiutil create -volname "Engine Control Room" -srcfolder "$stage" -format UDZO "$image"
    codesign --sign "$identity" --timestamp --identifier local.zlatych.ECR.dmg "$image"
    ;;
  notarize)
    printf %s "${APPLE_API_KEY_BASE64:?Missing API key}" | base64 -D > "$work/key.p8"
    unset APPLE_API_KEY_BASE64
    xcrun notarytool submit "$image" --key "$work/key.p8" \
      --key-id "${APPLE_API_KEY_ID:?Missing key ID}" --issuer "${APPLE_API_ISSUER_ID:?Missing issuer}" \
      --wait --timeout 40m --output-format json > "$work/result.json"
    plutil -extract id raw "$work/result.json"
    plutil -extract status raw "$work/result.json"
    [[ $(plutil -extract status raw "$work/result.json") == Accepted ]] || exit 1
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    codesign --verify --strict "$image"
    spctl --assess --type open --context context:primary-signature "$image"
    cd "$RUNNER_TEMP"
    shasum -a 256 "$DMG" > SHA256SUMS.txt
    ;;
  *) exit 2 ;;
esac
