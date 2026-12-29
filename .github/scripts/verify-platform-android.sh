#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ $# != 2 || "$2" != /* ]]; then
  echo 'Usage: verify-platform-android.sh <full-source-sha> <absolute-empty-output-dir>' >&2
  exit 2
fi

source_sha=$1
output=$2
version=${CANDIDATE_VERSION:?CANDIDATE_VERSION is required}
file_version=${CANDIDATE_FILE_VERSION:?CANDIDATE_FILE_VERSION is required}
tag=${CANDIDATE_TAG:?CANDIDATE_TAG is required}
android_home=${ANDROID_HOME:?ANDROID_HOME is required}
ndk_home=${ANDROID_NDK_HOME:?ANDROID_NDK_HOME is required}
app=apps/aerove-concord
tools="$android_home/build-tools/37.0.0"
readelf="$ndk_home/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf"
apk_dir="$app/build/app/outputs/flutter-apk"

if [[ ! "$source_sha" =~ ^[0-9a-f]{40}$ || "$(git rev-parse HEAD)" != "$source_sha" ]]; then
  echo 'The candidate must build the checked-out source SHA.' >&2
  exit 2
fi

if [[ ! "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+-pre\.[0-9]+)\+([1-9][0-9]*)$ ]]; then
  echo 'The Android candidate needs a prerelease name and a numeric build number.' >&2
  exit 2
fi
build_name=${BASH_REMATCH[1]}
build_number=${BASH_REMATCH[2]}
if [[ "$file_version" != "$build_name.$build_number" || "$tag" != "concord-v$version" ]] ||
   ! git show "$source_sha:$app/pubspec.yaml" | grep -Fx "version: $version" >/dev/null; then
  echo 'The Android candidate name, tag, and source version disagree.' >&2
  exit 2
fi

core_sha=$(git rev-parse "$source_sha:$app/concord")
source_is_clean() {
  [[ "$(git rev-parse HEAD)" == "$source_sha" ]] &&
    [[ "$(git -C "$app/concord" rev-parse HEAD)" == "$core_sha" ]] &&
    git diff --exit-code --ignore-submodules=none HEAD -- "$app" &&
    git -C "$app/concord" diff --exit-code HEAD --
}
source_is_clean
test -x "$tools/aapt"
test -x "$tools/apksigner"
test -x "$readelf"
for abi in arm64-v8a armeabi-v7a x86_64; do
  if [[ -e "$apk_dir/app-$abi-release.apk" ]]; then
    echo "The isolated checkout already contains an APK for $abi." >&2
    exit 2
  fi
done
mkdir -p -- "$output"
if [[ -n "$(find "$output" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
  echo 'The Android output directory already contains files.' >&2
  exit 2
fi

scratch=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/aerove-android.XXXXXX")
trap 'rm -f -- "$scratch/candidate.keystore" "$scratch/candidate.der"; rmdir -- "$scratch"' EXIT
keytool -genkeypair -keystore "$scratch/candidate.keystore" -storepass android -keypass android \
  -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 365 -dname 'CN=AEROVE Android Candidate'
keytool -exportcert -keystore "$scratch/candidate.keystore" -storepass android -alias androiddebugkey \
  -file "$scratch/candidate.der"

build_status=0
(
  cd "$app"
  unset AEROVE_CONCORD_KEYSTORE AEROVE_CONCORD_STORE_PASSWORD AEROVE_CONCORD_KEY_ALIAS AEROVE_CONCORD_KEY_PASSWORD
  export AEROVE_CONCORD_CANDIDATE_KEYSTORE="$scratch/candidate.keystore"
  export GRADLE_OPTS="${GRADLE_OPTS:+$GRADLE_OPTS }-Dorg.gradle.project.force-version-code-ignoring-abi=true"
  flutter build apk --release --split-per-abi --target-platform android-arm64,android-arm,android-x64 \
    --dart-define=APP_ENV=pre --build-name "$build_name" --build-number "$build_number"
) || build_status=$?

source_status=0
source_is_clean || source_status=$?

python3 .github/scripts/verify-platform-android.py "$source_sha" "$core_sha" "$apk_dir" "$output" \
  "$build_name" "$build_number" "$file_version" "$scratch/candidate.der" "$tools" "$readelf" \
  "$build_status" "$source_status"
