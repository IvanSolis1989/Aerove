#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
exec bash "$root/apps/aerove-concord/tool/hooks/commit_msg.sh" "$@"
