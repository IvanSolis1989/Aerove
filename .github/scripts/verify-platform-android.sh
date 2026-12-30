#!/usr/bin/env bash
set +x
set -euo pipefail
umask 077

if [[ $# != 2 || "$2" != /* ]]; then
  echo 'Usage: verify-platform-android.sh <full-source-sha> <absolute-empty-output-dir>' >&2
  exit 2
fi

source_sha=$1
output=$2
channel=${ANDROID_BUILD_CHANNEL:-pre}
production_pin=ae9d3354775c57485842246eeaeba65d24f5918f85ef0e68885c8e4db952f6d6
last_distributed=
minimum_release_version=
signing_variables=(
  AEROVE_CONCORD_KEYSTORE_BASE64 AEROVE_CONCORD_STORE_PASSWORD
  AEROVE_CONCORD_KEY_ALIAS AEROVE_CONCORD_KEY_PASSWORD
)
case "$channel" in
  pre)
    unset AEROVE_CONCORD_KEYSTORE "${signing_variables[@]}"
    version=${CANDIDATE_VERSION:?CANDIDATE_VERSION is required}
    file_version=${CANDIDATE_FILE_VERSION:?CANDIDATE_FILE_VERSION is required}
    tag=${CANDIDATE_TAG:?CANDIDATE_TAG is required}
    if [[ ! "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+-pre\.[0-9]+)\+([1-9][0-9]*)$ ]]; then
      echo 'The Android candidate needs a prerelease name and a numeric build number.' >&2
      exit 2
    fi
    build_name=${BASH_REMATCH[1]}
    build_number=${BASH_REMATCH[2]}
    if [[ "$file_version" != "$build_name.$build_number" || "$tag" != "concord-v$version" ]]; then
      echo 'The Android candidate name, tag, and version disagree.' >&2
      exit 2
    fi
    ;;
  preview|stable)
    if [[ "${GITHUB_ACTIONS:-}" != true || "${GITHUB_REPOSITORY:-}" != IvanSolis1989/Aerove ||
          "${GITHUB_REF:-}" != refs/heads/main || "${GITHUB_SHA:-}" != "$source_sha" ||
          "${GITHUB_EVENT_NAME:-}" != workflow_dispatch ]]; then
      echo 'Android distribution signing is restricted to a manual run on the official main branch.' >&2
      exit 2
    fi
    if [[ "$channel" == stable ]]; then
      version=${ANDROID_STABLE_VERSION:?ANDROID_STABLE_VERSION is required}
      tag=${ANDROID_STABLE_TAG:?ANDROID_STABLE_TAG is required}
      if [[ "$version" != 0.2.1+2026123006 || "$tag" != concord-v0.2.1 ]]; then
        echo 'The Android stable version or tag does not match its authorization.' >&2
        exit 2
      fi
      file_version=${version%+*}
    else
      version=${ANDROID_PREVIEW_VERSION:?ANDROID_PREVIEW_VERSION is required}
      tag=${ANDROID_PREVIEW_TAG:?ANDROID_PREVIEW_TAG is required}
      if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+-pre\.[0-9]+\+[1-9][0-9]{0,9}$ ||
            "$tag" != "concord-v$version" ]]; then
        echo 'The trusted Android preview version and tag must name the same prerelease.' >&2
        exit 2
      fi
      file_version=${version/+/.}
      minimum_release_version=${ANDROID_MINIMUM_RELEASE_VERSION:?A verified stable version is required for Android previews}
      (
        unset AEROVE_CONCORD_KEYSTORE AEROVE_CONCORD_CANDIDATE_KEYSTORE "${signing_variables[@]}"
        python3 .github/scripts/verify-platform-android.py --check-preview-baseline \
          "${version%+*}" "$minimum_release_version"
      )
    fi
    build_name=${version%+*}
    build_number=${version##*+}
    last_distributed=${ANDROID_LAST_DISTRIBUTED_VERSION_CODE:?A verified published Android versionCode is required}
    if [[ ! "$last_distributed" =~ ^[1-9][0-9]{0,9}$ ]] ||
       (( last_distributed < 2026122902 || build_number <= last_distributed || build_number > 2147483647 )); then
      echo 'The Android versionCode must increase across the signed preview and stable releases.' >&2
      exit 2
    fi
    if [[ "${ANDROID_PRODUCTION_CERT_SHA256:-}" != "$production_pin" ]]; then
      echo 'The Android distribution signer pin does not match the authorized certificate.' >&2
      exit 2
    fi
    for variable in "${signing_variables[@]}"; do
      if [[ -z "${!variable:-}" ]]; then
        echo 'The Android production signing environment is incomplete.' >&2
        exit 2
      fi
      export -n "$variable"
    done
    unset AEROVE_CONCORD_KEYSTORE AEROVE_CONCORD_CANDIDATE_KEYSTORE
    ;;
  *)
    echo 'The Android build channel must be pre, preview or stable.' >&2
    exit 2
    ;;
esac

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

if ! git show "$source_sha:$app/pubspec.yaml" | grep -Fx "version: $version" >/dev/null; then
  echo 'The Android build version does not match the fixed source.' >&2
  exit 2
fi

core_sha=$(git rev-parse "$source_sha:$app/concord")
core_dir="$app/concord"
ca_path=assets/ca-certificates.crt
ca_sha=$(git show "$source_sha:.github/workflows/aerove-concord.yaml" |
  sed -n 's/^  CA_BUNDLE_SHA256: \([0-9a-f]\{64\}\)$/\1/p')
if [[ ! "$ca_sha" =~ ^[0-9a-f]{64}$ || "${CA_BUNDLE_SHA256:-$ca_sha}" != "$ca_sha" ]]; then
  echo 'Android CA bundle pin disagrees with the fixed release workflow.' >&2
  exit 2
fi
locale_pathspec=":(glob)$app/lib/l10n/l10n*.dart"
locale_exclude=":(exclude,glob)$app/lib/l10n/l10n*.dart"

no_untracked() {
  local paths
  paths=$(git "$@") || return
  if [[ -n "$paths" ]]; then
    printf 'Unexpected untracked build inputs:\n%s\n' "$paths" >&2
    return 1
  fi
}

verify_sources() {
  local phase=$1 submodules ca_mode
  local -a app_paths=("$app" .github/scripts/verify-platform-android.sh .github/scripts/verify-platform-android.py)
  local -a working_paths=("${app_paths[@]}")
  if [[ "$phase" == after ]]; then
    working_paths+=("$locale_exclude")
  fi

  [[ "$(git rev-parse HEAD)" == "$source_sha" ]] &&
    [[ "$(git -C "$core_dir" rev-parse HEAD)" == "$core_sha" ]] || return 1
  git diff --cached --exit-code --ignore-submodules=dirty HEAD -- "${app_paths[@]}" || return
  git diff --exit-code --ignore-submodules=dirty HEAD -- "${working_paths[@]}" || return
  no_untracked ls-files --others --exclude-standard -- "${app_paths[@]}" || return

  submodules=$(git submodule status --recursive -- "$core_dir") || return
  if [[ -z "$submodules" ]] || grep -q '^[^ ]' <<< "$submodules"; then
    printf 'The pinned Concord submodules are not all checked out:\n%s\n' "$submodules" >&2
    return 1
  fi
  git -C "$core_dir" ls-files --error-unmatch -- "$ca_path" >/dev/null || return
  if [[ ! -f "$core_dir/$ca_path" || -L "$core_dir/$ca_path" ]] ||
     ! printf '%s  %s\n' "$ca_sha" "$core_dir/$ca_path" | sha256sum --status -c -; then
    echo 'Concord CA bundle does not match the fixed source pin.' >&2
    return 1
  fi
  ca_mode=$(git -C "$core_dir" diff --summary HEAD -- "$ca_path") || return
  if [[ -n "$ca_mode" ]]; then
    printf 'Unexpected change to the CA bundle file mode:\n%s\n' "$ca_mode" >&2
    return 1
  fi
  git submodule foreach --quiet --recursive '
    case "$displaypath" in
      apps/aerove-concord/concord) set -- . ":(exclude,literal)assets/ca-certificates.crt" ;;
      apps/aerove-concord/concord/*) set -- . ;;
      *) exit 0 ;;
    esac
    git diff --cached --exit-code --ignore-submodules=dirty HEAD -- &&
    git diff --exit-code --ignore-submodules=dirty HEAD -- "$@" &&
    untracked=$(git ls-files --others --exclude-standard) &&
    if [ -n "$untracked" ]; then
      printf "Unexpected untracked inputs in %s:\n%s\n" "$displaypath" "$untracked" >&2
      exit 1
    fi
  ' || return
}

locale_snapshot() {
  local summary
  summary=$(git diff --summary HEAD -- "$locale_pathspec") || return
  if [[ -n "$summary" ]]; then
    printf 'Unexpected localization file mode change:\n%s\n' "$summary" >&2
    return 1
  fi
  git ls-files -z -- "$locale_pathspec" |
    while IFS= read -r -d '' file; do
      [[ -f "$file" && ! -L "$file" ]] && sha256sum -- "$file" || return 1
    done
}

verify_generated_sources() {
  local status=0 before after
  local registrant="$app/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java"
  verify_sources after || return
  git diff --exit-code --no-renames --diff-filter=ACDRTUXB HEAD -- "$locale_pathspec" || return
  git diff --quiet HEAD -- "$locale_pathspec" || status=$?
  if [[ "$status" == 1 ]]; then
    before=$(locale_snapshot) || return
    (cd "$app" && flutter gen-l10n) || return
    after=$(locale_snapshot) || return
    if [[ "$before" != "$after" ]]; then
      echo 'Android localization output did not match the pinned generator.' >&2
      return 1
    fi
    verify_sources after || return
  elif [[ "$status" != 0 ]]; then
    return "$status"
  fi
  if [[ ! -s "$registrant" || -L "$registrant" ]] || grep -Fq integration_test "$registrant"; then
    echo 'The release registrant is missing, is a symlink, or contains integration_test.' >&2
    return 1
  fi
}
verify_sources before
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
certificate="$scratch/signer.der"
trap 'rm -f -- "$scratch/candidate.keystore" "$scratch/release.p12" "$certificate"; rmdir -- "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
app_env=pre
if [[ "$channel" == stable ]]; then app_env=stable; fi
defines=("--dart-define=APP_ENV=$app_env")
if [[ "$channel" != pre ]]; then
  key_path="$scratch/release.p12"
  if [[ -e "$app/android/app/aerove-concord-release.jks" ]] ||
     ! printf '%s' "$AEROVE_CONCORD_KEYSTORE_BASE64" | base64 --decode > "$key_path" 2>/dev/null ||
     [[ ! -s "$key_path" || "$(stat -c '%a' "$key_path")" != 600 ]]; then
    echo 'Could not prepare the authorized Android production keystore.' >&2
    exit 1
  fi
  unset AEROVE_CONCORD_KEYSTORE_BASE64
  if ! AEROVE_CONCORD_STORE_PASSWORD="$AEROVE_CONCORD_STORE_PASSWORD" \
    keytool -exportcert -storetype PKCS12 -keystore "$key_path" \
      -storepass:env AEROVE_CONCORD_STORE_PASSWORD -alias "$AEROVE_CONCORD_KEY_ALIAS" \
      -file "$certificate" >/dev/null 2>&1 ||
    ! printf '%s  %s\n' "$production_pin" "$certificate" | sha256sum --status -c -; then
    echo 'The Android production keystore alias does not match the authorized signer.' >&2
    exit 1
  fi
  defines+=("--dart-define=RELEASE_TAG=$tag")
else
  keytool -genkeypair -keystore "$scratch/candidate.keystore" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 365 -dname 'CN=AEROVE Android Candidate'
  keytool -exportcert -keystore "$scratch/candidate.keystore" -storepass android -alias androiddebugkey \
    -file "$certificate"
fi

build_status=0
(
  cd "$app" || exit
  if [[ "$channel" != pre ]]; then
    export AEROVE_CONCORD_KEYSTORE="$key_path"
    export AEROVE_CONCORD_STORE_PASSWORD AEROVE_CONCORD_KEY_ALIAS AEROVE_CONCORD_KEY_PASSWORD
    export GRADLE_OPTS="${GRADLE_OPTS:+$GRADLE_OPTS }-Dorg.gradle.daemon=false"
  else
    export AEROVE_CONCORD_CANDIDATE_KEYSTORE="$scratch/candidate.keystore"
  fi
  export GRADLE_OPTS="${GRADLE_OPTS:+$GRADLE_OPTS }-Dorg.gradle.project.force-version-code-ignoring-abi=true"
  flutter build apk --release --split-per-abi --target-platform android-arm64,android-arm,android-x64 \
    "${defines[@]}" --build-name "$build_name" --build-number "$build_number"
) || build_status=$?
unset "${signing_variables[@]}"
rm -f -- "$scratch/release.p12"

source_status=0
verify_generated_sources || source_status=$?

python3 .github/scripts/verify-platform-android.py "$source_sha" "$core_sha" "$apk_dir" "$output" \
  "$build_name" "$build_number" "$file_version" "$certificate" "$tools" "$readelf" \
  "$build_status" "$source_status" "$channel" "$tag" "$last_distributed" "$minimum_release_version"
