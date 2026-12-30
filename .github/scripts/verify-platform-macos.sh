#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

fail() { printf 'macOS candidate: %s\n' "$*" >&2; exit 1; }

dmg= arch= bundle_id= version= build_number= channel=pre
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] && [ -n "$2" ] || fail "missing value for $1"
  case "$1" in
    --dmg) dmg=$2 ;;
    --arch) arch=$2 ;;
    --bundle-id) bundle_id=$2 ;;
    --version) version=$2 ;;
    --build-number) build_number=$2 ;;
    --channel) channel=$2 ;;
    *) fail "unknown argument $1" ;;
  esac
  shift 2
done
case "$arch" in
  arm64) slice=arm64; asset_target=macos_arm64 ;;
  amd64) slice=x86_64; asset_target=macos_x64 ;;
  *) fail 'expected --arch arm64 or amd64' ;;
esac
case "$channel" in
  pre)
    [ "$bundle_id" = dev.aerove.concord.preview ] || fail 'expected the preview bundle identifier'
    app_name='AEROVE Concord Preview'
    display_name='AEROVE Preview'
    ;;
  stable)
    [ "$bundle_id" = dev.aerove.concord ] || fail 'expected the stable bundle identifier'
    app_name='AEROVE Concord'
    display_name='AEROVE'
    ;;
  *) fail 'expected --channel pre or stable' ;;
esac
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail 'expected a numeric macOS version'
[[ "$build_number" =~ ^[0-9]+$ ]] || fail 'expected a numeric build number'
[ "$(uname -s)" = Darwin ] || fail 'this check requires macOS'
[ -n "$dmg" ] && [ -f "$dmg" ] && [ -s "$dmg" ] || fail "DMG is missing: $dmg"
dmg=$(cd "$(dirname "$dmg")" && printf '%s/%s\n' "$(pwd -P)" "$(basename "$dmg")")

work=$(mktemp -d "${TMPDIR:-/tmp}/aerove-dmg.XXXXXX")
mount="$work/image"
mounted=0
cleanup() {
  local status=$?
  if [ "$mounted" -eq 1 ] && ! hdiutil detach "$mount"; then
    printf 'macOS candidate: cannot detach %s\n' "$mount" >&2
    exit 1
  fi
  rm -rf "$work"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir "$mount"
hdiutil verify "$dmg" >/dev/null
hdiutil attach "$dmg" -nobrowse -readonly -noautoopen -mountpoint "$mount" >/dev/null
mounted=1

shopt -s nullglob
apps=("$mount"/*.app)
[ "${#apps[@]}" -eq 1 ] || fail 'DMG must contain exactly one app'
app=${apps[0]}
[ "${app##*/}" = "$app_name.app" ] && [ -d "$app" ] && [ ! -L "$app" ] \
  || fail "DMG must contain the $channel app bundle"
[ -L "$mount/Applications" ] && [ "$(readlink "$mount/Applications")" = /Applications ] \
  || fail 'DMG is missing its Applications link'

contents="$app/Contents"
plist="$contents/Info.plist"
plist_value() { plutil -extract "$1" raw -o - "$2"; }
expect_plist() {
  local value
  value=$(plist_value "$1" "$3")
  [ "$value" = "$2" ] || fail "$1 is $value, expected $2 in $3"
}
plutil -lint "$plist" >/dev/null
expect_plist CFBundleIdentifier "$bundle_id" "$plist"
expect_plist CFBundleDisplayName "$display_name" "$plist"
expect_plist CFBundleExecutable "$app_name" "$plist"
expect_plist CFBundleShortVersionString "$version" "$plist"
expect_plist CFBundleVersion "$build_number" "$plist"
expect_plist CFBundleURLTypes 1 "$plist"
if [ "$channel" = pre ]; then
  expect_plist CFBundleURLTypes.0.CFBundleURLName "$bundle_id" "$plist"
  expect_plist CFBundleURLTypes.0.CFBundleURLSchemes 1 "$plist"
  expect_plist CFBundleURLTypes.0.CFBundleURLSchemes.0 aerove-concord-preview "$plist"
  if [ "$arch" = amd64 ]; then expect_plist FLTEnableImpeller false "$plist"; fi
else
  expect_plist CFBundleURLTypes.0.CFBundleURLName '' "$plist"
  expect_plist CFBundleURLTypes.0.CFBundleURLSchemes 3 "$plist"
  expect_plist CFBundleURLTypes.0.CFBundleURLSchemes.0 clash "$plist"
  expect_plist CFBundleURLTypes.0.CFBundleURLSchemes.1 clashmeta "$plist"
  expect_plist CFBundleURLTypes.0.CFBundleURLSchemes.2 flclash "$plist"
fi

runner="$contents/MacOS/$app_name"
core="$contents/MacOS/FlClashCore"
tsnet="$contents/MacOS/libconcord_tsnet.dylib"
frameworks="$contents/Frameworks"
assets="$frameworks/App.framework/Resources/flutter_assets"
expect_slice() {
  local actual
  [ -s "$1" ] || fail "missing binary: $1"
  actual=$(lipo -archs "$1")
  [ "$actual" = "$slice" ] || fail "$1 has slices $actual, expected $slice"
}

[ -x "$runner" ] && [ -x "$core" ] || fail 'the runner and Core must be executable'
expect_slice "$runner"
expect_slice "$core"
expect_slice "$tsnet"
expect_slice "$frameworks/App.framework/App"
expect_slice "$frameworks/FlutterMacOS.framework/FlutterMacOS"
otool -P "$core" | tr -d '\000' | sed -n '/^[[:space:]]*<[?]xml/,/<\/plist>/p' > "$work/core.plist"
expect_plist CFBundleIdentifier "$bundle_id.core" "$work/core.plist"
tsnet_hash=$(shasum -a 256 "$tsnet" | awk '{print $1}')
grep -aFq "$tsnet_hash" "$core" || fail 'the bundled Core does not pin the bundled tsnet dylib'

[ -s "$contents/Resources/AppIcon.icns" ] || [ -s "$contents/Resources/Assets.car" ] \
  || fail 'the bundle has no app icon resource'
for asset in AssetManifest.bin NativeAssetsManifest.json NOTICES.Z \
  assets/images/icon.png assets/fonts/JetBrainsMono-Regular.ttf assets/fonts/Twemoji.Mozilla.ttf \
  assets/data/smart-config-kit-concord.js assets/data/smart-config-kit-concord.source.json \
  shaders/flag_globe.frag packages/prism_ui/shaders/liquid_glass.frag \
  packages/prism_ui/shaders/foreground_ink.frag; do
  [ -s "$assets/$asset" ] || fail "the bundle is missing $asset"
done

native=$(python3 - "$assets/NativeAssetsManifest.json" "$asset_target" "$frameworks" <<'PY'
from pathlib import Path
import json
import re
import sys

manifest, target, frameworks = sys.argv[1:]
assets = json.loads(Path(manifest).read_text())["native-assets"]
if set(assets) != {target}:
    raise SystemExit(f"native asset targets {list(assets)} do not match {target}")
kind, location = assets[target]["package:native/src/rust/frb_generated.io.dart"]
match = re.fullmatch(r"@rpath/([\w.-]+)\.framework/\1", location, re.ASCII)
if kind != "absolute" or not match:
    raise SystemExit(f"the Rust runtime has an unexpected bundle path: {location}")
print(Path(frameworks) / location.removeprefix("@rpath/"))
PY
)
expect_slice "$native"

find "$contents" -type f -print0 > "$work/bundle-files"
while IFS= read -r -d '' binary; do
  case "$(file -b "$binary")" in
    *Mach-O*)
      actual=$(lipo -archs "$binary")
      case " $actual " in
        *" $slice "*) ;;
        *) fail "embedded binary $binary cannot load on $slice ($actual)" ;;
      esac
      ;;
  esac
done < "$work/bundle-files"

expect_adhoc() {
  local details
  details=$(codesign --display --verbose=2 "$1" 2>&1)
  grep -qx 'Signature=adhoc' <<< "$details" || fail "expected ad-hoc signing for $1"
  if grep -q '^Authority=' <<< "$details"; then fail "unexpected signing authority on $1"; fi
}
codesign --verify --deep --strict "$app"
codesign --verify --strict "$core"
expect_adhoc "$app"
expect_adhoc "$core"

printf 'Verified %s (%s, %s %s, ad-hoc); Core %s\n' "${dmg##*/}" "$slice" "$bundle_id" "$version+$build_number" "$bundle_id.core"
shasum -a 256 "$dmg"
