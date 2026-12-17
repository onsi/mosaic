#!/bin/bash
# Sets VERSION and commits it, ready for scripts/release.sh.
#
#   scripts/bump-version.sh patch|minor|major   next version after the one in VERSION
#   scripts/bump-version.sh 2.1.0               exactly this version
set -euo pipefail
cd "$(dirname "$0")/.."

CURRENT=$(cat VERSION)
[[ "$CURRENT" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || { echo "VERSION is not N.N.N: '$CURRENT'" >&2; exit 1; }
MAJOR=${BASH_REMATCH[1]} MINOR=${BASH_REMATCH[2]} PATCH=${BASH_REMATCH[3]}

case "${1:-}" in
  patch) NEXT="$MAJOR.$MINOR.$((PATCH + 1))" ;;
  minor) NEXT="$MAJOR.$((MINOR + 1)).0" ;;
  major) NEXT="$((MAJOR + 1)).0.0" ;;
  [0-9]*.[0-9]*.[0-9]*)
    [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "not N.N.N: '$1'" >&2; exit 1; }
    NEXT=$1 ;;
  *) echo "usage: scripts/bump-version.sh patch|minor|major|N.N.N" >&2; exit 1 ;;
esac

[[ "$NEXT" != "$CURRENT" ]] || { echo "VERSION is already $NEXT" >&2; exit 1; }
[[ "$(printf '%s\n%s\n' "$CURRENT" "$NEXT" | sort -V | tail -1)" == "$NEXT" ]] \
  || { echo "$NEXT is older than $CURRENT" >&2; exit 1; }

echo "$NEXT" > VERSION
git add VERSION
git commit -q -m "Mosaic $NEXT" -- VERSION
echo "VERSION: $CURRENT -> $NEXT (committed; push, then run scripts/release.sh)"
