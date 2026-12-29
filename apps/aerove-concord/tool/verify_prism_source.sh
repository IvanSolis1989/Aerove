#!/usr/bin/env bash
set -euo pipefail

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != '--allow-worktree-changes' ) ]]; then
  printf 'Usage: %s [--allow-worktree-changes]\n' "$0" >&2
  exit 2
fi

repository=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
prism=apps/aerove-concord/plugins/prism_ui
baseline_commit=a33480c991eea44fdced382ff3f028698bd9816d
baseline_tree=0604662df3aafe14c936eccffc1255addbf4f6c9
upstream_tree=6a675e7b20a3c94cef3f456fcc92a234e3b50186
baseline_comment_adjustment=lib/list_leading_space.dart

fail() { printf 'Prism UI: %s\n' "$1" >&2; exit 1; }

if ! git -C "$repository" merge-base --is-ancestor "$baseline_commit" HEAD; then
  fail "import commit $baseline_commit is not in the source history; a full checkout is required"
fi
if ! imported_tree=$(git -C "$repository" rev-parse --verify "$baseline_commit:$prism") ||
  [[ "$imported_tree" != "$baseline_tree" ]]; then
  fail "import commit $baseline_commit must contain baseline tree $baseline_tree"
fi

if ! source_tree=$(git -C "$repository" rev-parse --verify "HEAD:$prism") ||
  [[ "$(git -C "$repository" cat-file -t "$source_tree")" != tree ]]; then
  fail 'the current source must track Prism UI as a directory'
fi
if [[ ! -f "$repository/$prism/pubspec.yaml" || ! -f "$repository/$prism/lib/prism_ui.dart" ||
  -e "$repository/$prism/.git" || -L "$repository/$prism/.git" ]]; then
  fail 'the tracked Prism UI package must exist in the checkout with no nested repository'
fi

entries=$(git -C "$repository" ls-tree -r "$source_tree")
if grep -q '^160000 ' <<< "$entries"; then
  fail 'the Prism UI package must not contain Git submodules'
fi

if [[ "${1:-}" != '--allow-worktree-changes' ]]; then
  status=$(git -C "$repository" status --porcelain --untracked-files=all -- "$prism")
  if [[ -n "$status" ]]; then
    printf '%s\n' "$status" >&2
    fail "checkout differs from committed Prism UI tree $source_tree"
  fi
fi

printf 'PRISM_UPSTREAM_TREE=%s\nPRISM_BASELINE_COMMENT_ADJUSTMENT=%s\n' "$upstream_tree" "$baseline_comment_adjustment"
printf 'PRISM_BASELINE_COMMIT=%s\nPRISM_BASELINE_TREE=%s\nPRISM_SOURCE_TREE=%s\n' \
  "$baseline_commit" "$baseline_tree" "$source_tree"
