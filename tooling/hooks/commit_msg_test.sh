#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
message="$(mktemp)"
trap 'rm -f -- "$message"' EXIT
printf 'chore(workspace): 收敛 AEROVE 工程入口\n' >"$message"
(cd "$root" && bash tooling/hooks/commit_msg.sh "$message")

bash "$root/apps/aerove-concord/tool/hooks/commit_msg_test.sh"
