#!/usr/bin/env bash
set -Eeuo pipefail

serial=$1
evidence=$2
[[ $serial == emulator-5554 && -d $evidence ]]
package=dev.aerove.concord.dev
work=$(mktemp -d "$RUNNER_TEMP/aerove-visual-lifecycle.XXXXXX")
mkfifo "$work/events"

adb -s "$serial" logcat -v raw -s flutter:I </dev/null > "$work/events" &
logcat_pid=$!
cleanup() {
  kill "$logcat_pid" 2>/dev/null || true
  wait "$logcat_pid" 2>/dev/null || true
  rm -f -- "$work/events"
  rmdir -- "$work"
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

checkpoint=waiting
while IFS= read -r event; do
  event=${event%$'\r'}
  case "$event" in
    AEROVE_VISUAL_PERF_HOME)
      test "$checkpoint" = waiting
      original_pid=$(adb -s "$serial" shell -n pidof -s "$package" | tr -d '\r')
      [[ $original_pid =~ ^[0-9]+$ ]]
      adb -s "$serial" shell -n input keyevent KEYCODE_HOME
      printf 'HOME sent to %s for PID %s\n' "$serial" "$original_pid"
      checkpoint=sent-home
      ;;
    AEROVE_VISUAL_PERF_RESUME)
      test "$checkpoint" = sent-home
      activity=$(adb -s "$serial" shell -n cmd package resolve-activity --brief \
        -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$package" | tr -d '\r' | tail -n 1)
      [[ $activity == "$package/"* ]]
      adb -s "$serial" shell -n am start -a android.intent.action.MAIN \
        -c android.intent.category.LAUNCHER -f 0x10200000 -n "$activity"
      checkpoint=sent-resume
      ;;
    AEROVE_VISUAL_PERF_RESUMED)
      test "$checkpoint" = sent-resume
      test "$(adb -s "$serial" shell -n pidof -s "$package" | tr -d '\r')" = "$original_pid"
      printf 'Same PID %s resumed\n' "$original_pid"
      printf 'native-lifecycle-completed\n'
      exit 0
      ;;
  esac
done < "$work/events"

printf 'Android lifecycle markers ended at %s\n' "$checkpoint" >&2
exit 1
