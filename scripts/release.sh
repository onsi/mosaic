#!/bin/bash
# Publishes the version in VERSION from the commit master is at, which must be pushed:
#   1. builds, signs (team TEAM_ID only) and notarizes Mosaic.app from a fresh clone of that
#      commit, so nothing untracked or ignored in this checkout can ship;
#   2. tags the commit vVERSION, pushes the tag and checks it landed on that commit;
#   3. uploads dist/Mosaic-VERSION.zip as a GitHub release of that tag (never a new tag);
#   4. pushes the cask to onsi/homebrew-tap, creating that repo the first time.
#
#   NOTARY_PROFILE=mosaic scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

REPO=onsi/mosaic
REPO_URL="git@github.com:$REPO.git"  # the tag goes here explicitly, whatever origin's push URL says
TAP=onsi/homebrew-tap
export TEAM_ID=${TEAM_ID:-8MJJTJUWLU}
VERSION=$(cat VERSION)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "VERSION must be N.N.N, not '$VERSION'" >&2; exit 1; }
TAG="v$VERSION"
fail() { echo "release: $*" >&2; exit 1; }

: "${NOTARY_PROFILE:?set NOTARY_PROFILE (made once with xcrun notarytool store-credentials mosaic)}"
[[ "$(git remote get-url origin)" =~ ^(git@github\.com:|https://github\.com/)$REPO(\.git)?$ ]] \
  || fail "origin is not $REPO"
[[ "$(git branch --show-current)" == master ]] || fail "release from master"
# Uncommitted or untracked files here can't ship: the build is a fresh clone of the commit.
[[ -z "$(git status --porcelain)" ]] || echo "note: local changes are not part of the release"
git fetch -q origin master
SHA=$(git rev-parse HEAD)
[[ "$SHA" == "$(git rev-parse origin/master)" ]] || fail "master is not pushed"
git ls-remote --exit-code --tags "$REPO_URL" "refs/tags/$TAG" >/dev/null && fail "$TAG already exists: bump VERSION"
gh release view "$TAG" -R "$REPO" >/dev/null 2>&1 && fail "$TAG is already released: bump VERSION"
# Each check reads the whole output first: under pipefail, `cmd | grep -q` fails whenever grep
# stops reading early and cmd dies of SIGPIPE, even though grep found the match.
IDENTITIES=$(security find-identity -v -p codesigning)
grep -q "Developer ID Application: .*($TEAM_ID)" <<< "$IDENTITIES" \
  || fail "no Developer ID Application identity for team $TEAM_ID in the keychain"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "==> Building $SHA from a fresh clone"
git clone -q --no-local --no-checkout . "$WORK/src"
git -C "$WORK/src" checkout -q --detach "$SHA"
# build-app.sh signs only with team TEAM_ID's Developer ID and verifies the signature against it.
NOTARY_PROFILE="$NOTARY_PROFILE" "$WORK/src/scripts/build-app.sh"
SIGNATURE=$(codesign -dv "$WORK/src/dist/Mosaic.app" 2>&1)
grep -q "^TeamIdentifier=$TEAM_ID$" <<< "$SIGNATURE" || fail "not signed by team $TEAM_ID"
ZIP="$WORK/src/dist/Mosaic-$VERSION.zip"
SHA256=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)

echo "==> Tagging $SHA as $TAG"
git tag -a "$TAG" -m "Mosaic $VERSION" "$SHA"
git push -q "$REPO_URL" "refs/tags/$TAG"
REMOTE=$(git ls-remote "$REPO_URL" "refs/tags/$TAG^{}" | cut -f1)
[[ "$REMOTE" == "$SHA" ]] || fail "the pushed $TAG points at ${REMOTE:-nothing}, not $SHA"

echo "==> Releasing $TAG"
gh release create "$TAG" "$ZIP" -R "$REPO" --verify-tag --title "Mosaic $VERSION" --generate-notes

echo "==> Updating $TAP"
TAPDIR="$WORK/tap"
if gh repo view "$TAP" >/dev/null 2>&1; then
  gh repo clone "$TAP" "$TAPDIR" -- -q
  BRANCH=$(git -C "$TAPDIR" branch --show-current)
  [[ -n "$BRANCH" ]] || BRANCH=main  # the repo exists but has no commits yet
else
  gh repo create "$TAP" --public --description "Homebrew casks for onsi's apps"
  git init -q -b main "$TAPDIR"
  git -C "$TAPDIR" remote add origin "git@github.com:$TAP.git"
  BRANCH=main
fi
# The tap's contents are not ours to trust: refuse to write through a link.
for path in "$TAPDIR/Casks" "$TAPDIR/Casks/mosaic.rb"; do
  [[ ! -L "$path" ]] || fail "$path is a symlink"
done
[[ ! -e "$TAPDIR/Casks" || -d "$TAPDIR/Casks" ]] || fail "Casks in the tap is not a folder"
[[ ! -e "$TAPDIR/Casks/mosaic.rb" || -f "$TAPDIR/Casks/mosaic.rb" ]] || fail "Casks/mosaic.rb is not a file"
mkdir -p "$TAPDIR/Casks"
sed -e "s/__VERSION__/$VERSION/" -e "s/__SHA256__/$SHA256/" "$WORK/src/Packaging/homebrew/mosaic.rb" > "$WORK/mosaic.rb"
ruby -c "$WORK/mosaic.rb" >/dev/null || fail "the generated cask is not valid Ruby"
grep -q "^  version \"$VERSION\"$" "$WORK/mosaic.rb" && grep -q "^  sha256 \"$SHA256\"$" "$WORK/mosaic.rb" \
  || fail "the generated cask lacks the version or checksum"
cp "$WORK/mosaic.rb" "$TAPDIR/Casks/mosaic.rb"
git -C "$TAPDIR" add Casks/mosaic.rb
git -C "$TAPDIR" commit -q -m "mosaic $VERSION"
git -C "$TAPDIR" push -q origin "HEAD:refs/heads/$BRANCH"

echo "==> Done: brew tap onsi/tap && brew trust onsi/tap && brew install --cask onsi/tap/mosaic"
