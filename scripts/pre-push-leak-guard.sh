#!/bin/bash
# Installed as .git/hooks/pre-push; bypass a false positive with `git push --no-verify`.
set -euo pipefail
PATTERNS="$(dirname "$(readlink -f "$0")")/leak-patterns.txt"
ZERO=0000000000000000000000000000000000000000
EMPTY_TREE=$(git hash-object -t tree /dev/null)
status=0
while read -r _ local_sha _ remote_sha; do
  [ "$local_sha" = "$ZERO" ] && continue
  base=$remote_sha
  if [ "$base" = "$ZERO" ] || ! git cat-file -e "$base" 2>/dev/null; then
    base=$EMPTY_TREE
  fi
  hits=$(git diff "$base" "$local_sha" | grep -E '^\+[^+]' | grep -nE -f "$PATTERNS" || true)
  if [ -n "$hits" ]; then
    echo "pre-push: possible internal data in pushed changes:" >&2
    echo "$hits" >&2
    status=1
  fi
done
exit $status
