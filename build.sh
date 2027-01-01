#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clangcache"
swift build --scratch-path .build/pack -debug-info-format none -c release --disable-sandbox
bin=$(swift build --scratch-path .build/pack -debug-info-format none -c release --show-bin-path --disable-sandbox)
bundle="${ECR_OUTPUT_DIR:-$PWD}/Engine Control Room.app"
app="$bundle/Contents"
mkdir -p "$app/Library/LaunchDaemons"
mkdir -p "$app/MacOS" "$app/Resources"
cp Resources/ECR.icns "$app/Resources/ECR.icns"
cp Resources/Info.plist "$app/Info.plist"
cp "$bin/ECR" "$app/MacOS/ECR"
clang -Wall -Wextra -Wno-unused-parameter -O2 -mmacosx-version-min=26.0 -fobjc-arc -I Sources/MacStats/include -framework Foundation -framework IOKit -framework Security Helper/Service.m -o "$app/MacOS/ECRBoost"
identity=${ECR_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development:/ && !found {print $2; found=1}')}
if [[ -z "$identity" ]]; then
  echo "Set ECR_SIGN_IDENTITY to an Apple signing identity for the fan service." >&2
  exit 1
fi
timestamp=--timestamp=none
if [[ ${ECR_DISTRIBUTION:-0} == 1 ]]; then
  timestamp=--timestamp
fi
framework="$app/Frameworks/Sparkle.framework"
mkdir -p "$app/Frameworks"
ditto "$bin/Sparkle.framework" "$framework"
cp .build/pack/artifacts/*/Sparkle/LICENSE "$app/Resources/Sparkle-LICENSE.txt"
for target in "$framework"/XPCServices/*.xpc "$framework/Autoupdate" "$framework/Updater.app" "$framework"; do
  codesign --force --options runtime "$timestamp" --sign "$identity" "$target"
done
# Namespace the final helper signature and registration by the actual signer.
helper="$app/MacOS/ECRBoost"
codesign --force --options runtime --timestamp=none --sign "$identity" "$helper"
service=$(codesign -dv --verbose=4 "$helper" 2>&1 | python3 Scripts/fan_service.py "$app")
team=$(plutil -extract ECRSigningTeam raw "$app/Info.plist")
codesign --force --options runtime "$timestamp" --identifier "$service" --sign "$identity" "$helper"
codesign --force --options runtime "$timestamp" --sign "$identity" "$bundle"
for target in "$bundle" "$app/MacOS/ECRBoost"; do
  codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$target"
done
echo "$bundle"
