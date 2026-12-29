#!/usr/bin/env bash
set -Eeuo pipefail

serial=$1
evidence=$2
[[ $serial == emulator-5554 && -d $evidence ]]
package=dev.aerove.concord.dev
work=$(mktemp -d "$RUNNER_TEMP/aerove-visual-lifecycle.XXXXXX")
mkfifo "$work/events"

adb -s "$serial" logcat -v brief -s flutter:I </dev/null > "$work/events" &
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
original_pid=
marker_pattern='^I/flutter[[:space:]]*\([[:space:]]*([1-9][0-9]*)\):[[:space:]]+(AEROVE_VISUAL_PERF_[A-Z_]+)[[:space:]]+([1-9][0-9]*)$'

verify_pid() {
  local reported=$1 actual
  actual=$(adb -s "$serial" shell -n pidof -s "$package" | tr -d '\r')
  if ! [[ $actual =~ ^[1-9][0-9]*$ && $reported == "$actual" ]]; then
    printf 'Android PID mismatch at %s: Dart=%s, adb=%s\n' "$checkpoint" "$reported" "$actual" >&2
    return 1
  fi
  if [[ -z $original_pid ]]; then
    original_pid=$actual
  fi
  if [[ $actual != "$original_pid" ]]; then
    printf 'Android process restarted at %s: original=%s, current=%s\n' "$checkpoint" "$original_pid" "$actual" >&2
    return 1
  fi
}

record_checkpoint() {
  checkpoint=$1
  printf 'lifecycle-checkpoint %s pid=%s\n' "$checkpoint" "$original_pid"
}

send_home() {
  adb -s "$serial" shell -n input keyevent KEYCODE_HOME
}

send_resume() {
  local activity
  activity=$(adb -s "$serial" shell -n cmd package resolve-activity --brief \
    -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$package" | tr -d '\r' | tail -n 1)
  [[ $activity == "$package/"* ]]
  adb -s "$serial" shell -n am start -a android.intent.action.MAIN \
    -c android.intent.category.LAUNCHER -f 0x10200000 -n "$activity"
}

while IFS= read -r event; do
  event=${event%$'\r'}
  [[ $event == *AEROVE_VISUAL_PERF_* ]] || continue
  if ! [[ $event =~ $marker_pattern ]]; then
    printf 'Invalid Android lifecycle log entry: %s\n' "$event" >&2
    exit 1
  fi
  log_pid=${BASH_REMATCH[1]}
  marker=${BASH_REMATCH[2]}
  reported_pid=${BASH_REMATCH[3]}
  if [[ $log_pid != "$reported_pid" ]]; then
    printf 'Android lifecycle log PID %s differs from Dart PID %s\n' "$log_pid" "$reported_pid" >&2
    exit 1
  fi
  verify_pid "$reported_pid"
  case "$checkpoint:$marker" in
    waiting:AEROVE_VISUAL_PERF_SYNC_HOME)
      send_home
      record_checkpoint synchronization-home
      ;;
    synchronization-home:AEROVE_VISUAL_PERF_SYNC_RESUME)
      send_resume
      record_checkpoint synchronization-paused
      ;;
    synchronization-paused:AEROVE_VISUAL_PERF_SYNC_RESUMED)
      record_checkpoint synchronization-resumed
      ;;
    synchronization-resumed:AEROVE_VISUAL_PERF_HOME)
      send_home
      record_checkpoint measurement-home
      ;;
    measurement-home:AEROVE_VISUAL_PERF_RESUME)
      send_resume
      record_checkpoint measurement-paused
      ;;
    measurement-paused:AEROVE_VISUAL_PERF_RESUMED)
      record_checkpoint measurement-resumed
      printf 'native-lifecycle-completed\n'
      exit 0
      ;;
    *)
      printf 'Unexpected Android lifecycle marker %s at %s\n' "$marker" "$checkpoint" >&2
      exit 1
      ;;
  esac
done < "$work/events"

printf 'Android lifecycle markers ended at %s\n' "$checkpoint" >&2
exit 1
