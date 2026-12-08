#!/bin/bash
set -euo pipefail

# CODE_SIGN_IDENTITY must identify an installed Developer ID Application certificate.
: "${CODE_SIGN_IDENTITY:?Set CODE_SIGN_IDENTITY to your Developer ID Application signing identity}"
: "${NOTARY_KEYCHAIN_PROFILE:?Set NOTARY_KEYCHAIN_PROFILE to your notarytool keychain profile}"

root="$(cd "$(dirname "$0")/.." && pwd)"
output_dir="${OUTPUT_DIR:-$root/dist}"
scheme="${SCHEME:-FarewellOfCapsDelay}"
configuration="${CONFIGURATION:-Release}"
app_name="${APP_NAME:-FOCD}"
volume_name="${VOLUME_NAME:-$app_name}"

mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
archive="$output_dir/$app_name.xcarchive"
dmg="$output_dir/$app_name.dmg"
if [[ -e "$archive" || -e "$dmg" ]]; then
    echo "Archive or DMG already exists in $output_dir; choose a clean OUTPUT_DIR." >&2
    exit 1
fi

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/focd-distribute.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

xcodebuild archive \
    -project "$root/FarewellOfCapsDelay.xcodeproj" \
    -scheme "$scheme" -configuration "$configuration" \
    -destination 'generic/platform=macOS' \
    -archivePath "$archive" \
    "CODE_SIGN_IDENTITY=$CODE_SIGN_IDENTITY" \
    "PROVISIONING_PROFILE_SPECIFIER=${PROVISIONING_PROFILE_SPECIFIER:-}" \
    ${DEVELOPMENT_TEAM:+"DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM"}

app="$archive/Products/Applications/$app_name.app"
if [[ ! -d "$app" ]]; then
    echo "Archived app not found: $app" >&2
    exit 1
fi
codesign --verify --deep --strict --verbose=2 "$app"
mkdir "$work_dir/contents"
staged_app="$work_dir/contents/$app_name.app"
ditto "$app" "$staged_app"

notarize() {
    local submission="$1"
    local result="$work_dir/notary-result.json"
    xcrun notarytool submit "$submission" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" \
        --wait --output-format json > "$result"
    cat "$result"
    /usr/bin/python3 -c 'import json, sys
with open(sys.argv[1]) as f:
    result = json.load(f)
if result.get("status") != "Accepted":
    sys.exit("Notarization was not accepted; inspect the submission log using its ID.")' "$result"
}

# The notary service accepts ZIP archives, not bare app bundles.
ditto -c -k --keepParent "$staged_app" "$work_dir/app.zip"
notarize "$work_dir/app.zip"
xcrun stapler staple "$staged_app"
xcrun stapler validate "$staged_app"
codesign --verify --deep --strict --verbose=2 "$staged_app"
ln -s /Applications "$work_dir/contents/Applications"
diskutil image create from --volumeName "$volume_name" --format UDZO \
    "$work_dir/contents" "$work_dir/$app_name.dmg"
codesign --force --sign "$CODE_SIGN_IDENTITY" --timestamp "$work_dir/$app_name.dmg"
codesign --verify --verbose=2 "$work_dir/$app_name.dmg"
notarize "$work_dir/$app_name.dmg"
xcrun stapler staple "$work_dir/$app_name.dmg"
xcrun stapler validate "$work_dir/$app_name.dmg"
mv "$work_dir/$app_name.dmg" "$dmg"
printf 'Archive: %s\nDMG: %s\n' "$archive" "$dmg"
