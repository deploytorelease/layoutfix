#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

identity="${LAYOUTFIX_SIGNING_IDENTITY:-}"
notary_profile="${LAYOUTFIX_NOTARY_PROFILE:-}"
development_identity="${LAYOUTFIX_DEVELOPMENT_IDENTITY:-}"

if [[ -n "$development_identity" ]]; then
    if [[ -n "$identity" || -n "$notary_profile" || "$development_identity" != "Apple Development: "* ]]; then
        printf '%s\n' 'Set only LAYOUTFIX_DEVELOPMENT_IDENTITY (Apple Development) for a signed local build.' >&2
        exit 1
    fi
    if ! security find-identity -v -p codesigning | grep -F -- "\"$development_identity\"" >/dev/null; then
        printf '%s\n' 'The Apple Development identity was not found in the keychain.' >&2
        exit 1
    fi
fi

if [[ -n "$identity" || -n "$notary_profile" ]]; then
    if [[ "$identity" != "Developer ID Application: "* || -z "$notary_profile" ]]; then
        printf '%s\n' 'Set both LAYOUTFIX_SIGNING_IDENTITY (Developer ID Application) and LAYOUTFIX_NOTARY_PROFILE to build a notarized release.' >&2
        exit 1
    fi
    if ! security find-identity -v -p codesigning | grep -F -- "\"$identity\"" >/dev/null; then
        printf '%s\n' 'Developer ID Application certificate and private key were not found in the keychain.' >&2
        exit 1
    fi
fi

scratch="$(mktemp -d "${TMPDIR:-/tmp}/layoutfix.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

swift build -c release --scratch-path "$scratch" --arch arm64 --arch x86_64
binary_dir="$(swift build -c release --scratch-path "$scratch" --arch arm64 --arch x86_64 --show-bin-path)"
app="$scratch/SwiftGlobe.app"
output_dir="${LAYOUTFIX_OUTPUT_DIR:-$PWD/dist}"
local_app="$output_dir/SwiftGlobe.app"
archive="$output_dir/SwiftGlobe-macOS-universal.zip"

iconset="$scratch/SwiftGlobe.iconset"
mkdir -p "$iconset" "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Library/LaunchAgents"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" packaging/SwiftGlobe.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" packaging/SwiftGlobe.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil --convert icns --output "$app/Contents/Resources/SwiftGlobe.icns" "$iconset"
install -m 755 "$binary_dir/LayoutFix" "$app/Contents/MacOS/LayoutFix"
cp packaging/Info.plist "$app/Contents/Info.plist"
cp packaging/com.deploytorelease.layoutfix.login.plist "$app/Contents/Library/LaunchAgents/"
install -m 755 packaging/LoginLauncher "$app/Contents/Resources/LoginLauncher"
if [[ -n "$identity" ]]; then
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
elif [[ -n "$development_identity" ]]; then
    codesign --force --timestamp=none --sign "$development_identity" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"

architectures="$(lipo -archs "$app/Contents/MacOS/LayoutFix")"
for architecture in arm64 x86_64; do
    if [[ " $architectures " != *" $architecture "* ]]; then
        printf 'Missing architecture: %s\n' "$architecture" >&2
        exit 1
    fi
done
if [[ -n "$identity" ]]; then
    submission="$scratch/LayoutFix-notary-submission.zip"
    ditto -c -k --keepParent "$app" "$submission"
    xcrun notarytool submit "$submission" --keychain-profile "$notary_profile" --wait --timeout 30m
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    syspolicy_check distribution "$app"
fi

# Package the stapled app, since the submission ZIP itself cannot be stapled.
packaged="$scratch/SwiftGlobe-macOS-universal.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$packaged"
mkdir -p "$output_dir"
ditto "$app" "$local_app"
# File Provider can attach Finder metadata just after ditto finishes.
for attempt in 1 2 3; do
    xattr -d com.apple.FinderInfo "$local_app" 2>/dev/null || true
    if codesign --verify --strict "$local_app" 2>/dev/null; then break; fi
    sleep 0.25
done
codesign --verify --strict "$local_app"
if [[ -n "$identity" ]]; then
    xcrun stapler validate "$local_app"
fi
cp "$packaged" "$archive"
printf 'Architectures: %s\n' "$architectures"
printf 'App: %s\nArchive: %s\n' "$local_app" "$archive"
