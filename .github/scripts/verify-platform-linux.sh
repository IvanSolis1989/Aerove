#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ $# -ge 5 && $# -le 7 ]] ||
  fail "usage: $0 DIST ARCH VERSION SOURCE_SHA deb|rpm|appimage [pre|stable [BUILD_NUMBER]]"
dist=$(realpath -- "$1")
arch=$2
version=$3
source=$4
format=$5
channel=${6:-pre}
[[ $source =~ ^[0-9a-f]{40}$ ]] || fail "invalid candidate source SHA"

case $channel in
  pre)
    [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+-pre\.[0-9]+\.[0-9]+$ ]] ||
      fail "expected a prerelease filename version with a build number"
    name=aerove-concord-preview
    app_id=dev.aerove.concord.preview
    build_number=${version##*.}
    [[ $# -lt 7 || $7 == "$build_number" ]] || fail "prerelease build number does not match version"
    build_version="${version%.*}+$build_number"
    mime='x-scheme-handler/aerove-concord-preview;'
    other_name=aerove-concord
    ;;
  stable)
    [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "expected a stable release version"
    [[ $# -eq 7 && $7 =~ ^[0-9]+$ ]] || fail "stable needs a numeric build number"
    build_number=$7
    build_version="$version+$build_number"
    name=aerove-concord
    app_id=dev.aerove.concord
    mime='x-scheme-handler/clash;x-scheme-handler/clashmeta;x-scheme-handler/flclash;'
    other_name=aerove-concord-preview
    ;;
  *) fail "unsupported release channel $channel" ;;
esac

case $arch in
  amd64) machine='Advanced Micro Devices X86-64'; rpm_arch=x86_64; runtime_size=944632 ;;
  arm64) machine='AArch64'; rpm_arch=aarch64; runtime_size=936456 ;;
  *) fail "unsupported Linux architecture $arch" ;;
esac
case $format in
  deb|rpm) extension=$format ;;
  appimage) extension=AppImage ;;
  *) fail "unsupported Linux format $format" ;;
esac

unit="$name-helper.service"
native_version="${build_version/-pre./~pre.}"
asset_name="AEROVE-Concord-$version-linux-$arch.$extension"
artifact="$dist/$asset_name"
checksums="AEROVE-Concord-$version-SHA256SUMS"
[[ -f $artifact && ! -L $artifact ]] || fail "missing package $asset_name"

entry=$(jq -ce --arg name "$asset_name" --arg arch "$arch" \
  --arg version "$version" --arg source "$source" --arg sums "$checksums" --arg channel "$channel" '
  select(.checksums == $sums) |
  [.artifacts[] | select(.name == $name)] |
  select(length == 1) | .[0] |
  select(.arch == $arch and .os == "linux" and .channel == $channel and
    .version == $version and .commit == $source and .form == null)
' "$dist/manifest.json") || fail "manifest does not bind this Linux package"
expected_sha=$(jq -er '.sha256 | select(test("^[0-9a-f]{64}$"))' <<< "$entry")
expected_size=$(jq -er '.size | select(type == "number" and . > 0)' <<< "$entry")
[[ $(stat -c %s -- "$artifact") == "$expected_size" ]] || fail "package size differs from manifest"
actual_sha=$(sha256sum -- "$artifact")
[[ ${actual_sha%% *} == "$expected_sha" ]] || fail "package SHA-256 differs from manifest"
grep -Fxq "$expected_sha  $asset_name" "$dist/$checksums" ||
  fail "checksum list does not attest $asset_name"

verify_elf() {
  local path=$1 elf
  [[ -s $path && ! -L $path ]] || fail "missing file $path"
  elf=$(readelf -h "$path")
  grep -Eq 'Class:[[:space:]]+ELF64$' <<< "$elf" || fail "not ELF64: $path"
  grep -Eq "Machine:[[:space:]]+$machine$" <<< "$elf" ||
    fail "unexpected ELF architecture: $path"
}

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
expanded="$scratch/payload"
mkdir "$expanded"

case $format in
  deb)
    [[ $(dpkg-deb --field "$artifact" Package) == "$name" ]] || fail "wrong Debian package"
    [[ $(dpkg-deb --field "$artifact" Architecture) == "$arch" ]] || fail "wrong Debian architecture"
    [[ $(dpkg-deb --field "$artifact" Version) == "$native_version" ]] || fail "wrong Debian version"
    dpkg-deb --extract "$artifact" "$expanded"
    dpkg-deb --control "$artifact" "$scratch/control"
    sh -n "$scratch/control/postinst"
    sh -n "$scratch/control/postrm"
    grep -Fq "/opt/$name/$name /usr/bin/$name" "$scratch/control/postinst" ||
      fail "Debian launcher does not match $channel identity"
    grep -Fq 'remove|purge' "$scratch/control/postrm" ||
      fail "Debian removal does not distinguish upgrades"
    uninstall=$(cat "$scratch/control/postrm")
    [[ ! -e "$expanded/opt/$other_name" ]] || fail "Debian package owns the other channel's app directory"
    bundle="$expanded/opt/$name"
    desktop="$expanded/usr/share/applications/$app_id.desktop"
    ;;
  rpm)
    rpm_meta=$(rpm -qp --nosignature --queryformat '%{NAME} %{VERSION} %{RELEASE} %{ARCH}' "$artifact")
    read -r rpm_name rpm_version rpm_release actual_arch <<< "$rpm_meta"
    [[ $rpm_name == "$name" && $actual_arch == "$rpm_arch" ]] ||
      fail "wrong RPM package or architecture"
    [[ $rpm_version == "$native_version" && ( $rpm_release == "$build_number" || $rpm_release == "$build_number".* ) ]] ||
      fail "wrong RPM version or build number"
    # Jammy's cpio can fail while restoring the RPM's launcher symlink.
    # libarchive extracts the RPM directly and retains its installed target.
    bsdtar -x -f "$artifact" -C "$expanded" --no-same-owner
    uninstall=$(rpm -qp --nosignature --scripts "$artifact")
    [[ $(readlink -- "$expanded/usr/bin/$name") == "/usr/share/$name/$name" ]] ||
      fail "RPM launcher does not match $channel identity"
    [[ ! -e "$expanded/usr/share/$other_name" ]] || fail "RPM owns the other channel's app directory"
    [[ -s "$expanded/usr/share/pixmaps/$name.png" ]] || fail "RPM desktop icon is missing"
    bundle="$expanded/usr/share/$name"
    desktop="$expanded/usr/share/applications/$app_id.desktop"
    ;;
  appimage)
    [[ -x $artifact ]] || fail "AppImage needs execute permission"
    verify_elf "$artifact"
    # The pinned type-2 runtime precedes the SquashFS. Extract it without
    # running AppRun, the UI, the core or the helper.
    marker=$(od -An -j "$runtime_size" -N 4 -tx1 "$artifact" | tr -d '[:space:]')
    [[ $marker == 68737173 ]] || fail "unexpected AppImage runtime or SquashFS offset"
    bundle="$scratch/AppDir"
    unsquashfs -no-progress -offset "$runtime_size" -d "$bundle" "$artifact" >/dev/null
    desktop="$bundle/$app_id.desktop"
    [[ -x "$bundle/AppRun" ]] || fail "missing AppRun"
    grep -Fxq "exec ./$name \"\$@\"" "$bundle/AppRun" || fail "wrong AppRun executable"
    grep -Fxq "X-AEROVE-Build-Version=$build_version" "$desktop" ||
      fail "wrong AppImage version"
    repo=$(cd "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
    cmp "$repo/apps/aerove-concord/linux/packaging/appimage/runtime-LICENSE" \
      "$bundle/usr/share/licenses/appimage-runtime/LICENSE" ||
      fail "upstream runtime license not retained"
    ;;
esac

if [[ $format != appimage ]]; then
  grep -Fq "/etc/systemd/system/$unit" <<< "$uninstall" ||
    fail "package does not clean up its $channel unit"
  if grep -Fq "$other_name-helper.service" <<< "$uninstall"; then
    fail "package uninstaller can affect the other channel's helper"
  fi
fi

grep -Fxq "StartupWMClass=$app_id" "$desktop" || fail "wrong GTK desktop ID"
grep -Fxq "Exec=$name %U" "$desktop" || fail "wrong desktop executable"
grep -Fxq "MimeType=$mime" "$desktop" ||
  fail "desktop entry has incorrect $channel URLs"

core="$bundle/FlClashCore"
helper="$bundle/AEROVEConcordHelperService"
for executable in "$bundle/$name" "$core" "$helper"; do
  [[ -x $executable ]] || fail "missing executable $executable"
done
[[ ! -e "$bundle/$other_name" ]] || fail "bundle includes the other channel's executable"
for elf in "$bundle/$name" "$core" "$helper" "$bundle/libconcord_tsnet.so" \
  "$bundle/lib/libflutter_linux_gtk.so" "$bundle/lib/libapp.so"; do
  verify_elf "$elf"
done
[[ -s "$bundle/data/icudtl.dat" && -d "$bundle/data/flutter_assets" ]] ||
  fail "Flutter data is missing"
[[ -z $(find "$bundle" \( -type f -o -type d \) -perm /022 -print -quit) ]] ||
  fail "Linux bundle can be modified by users other than its owner"

core_record=$(jq -er '.coreSha256 | select(test("^[0-9a-f]{64}$"))' "$bundle/manifest.json")
core_hash=$(sha256sum -- "$core")
[[ ${core_hash%% *} == "$core_record" ]] || fail "packaged core does not match its setup manifest"
grep -aFq "$core_record" "$helper" || fail "Helper is paired to a different core"
grep -aFq "/etc/systemd/system/$unit" "$helper" || fail "Helper has an incorrect $channel unit"
grep -aFq "/run/$name/helper.sock" "$helper" || fail "Helper has an incorrect $channel socket"
grep -aFq "$app_id" "$bundle/$name" || fail "GTK runner has an incorrect $channel application ID"
if [[ $channel == stable ]] && grep -aFq 'dev.aerove.concord.preview' "$bundle/$name"; then
  fail "GTK runner contains the preview application ID"
fi
printf '%s\n' "$artifact"
