#!/bin/bash
# Builds Mosaic.app (universal: Apple silicon and Intel), signs it, and zips it into dist/.
#
#   scripts/build-app.sh                 sign with team TEAM_ID's Developer ID if the keychain has
#                                        it, else ad-hoc; a Developer ID build is verified against
#                                        TEAM_ID (default 8MJJTJUWLU) and the bundle ID
#   SIGN_IDENTITY=- scripts/build-app.sh force ad-hoc signing (runs only on this Mac)
#   NOTARY_PROFILE=mosaic scripts/build-app.sh
#                                        also notarize and staple; the profile is made once with
#                                        `xcrun notarytool store-credentials mosaic`
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID=${TEAM_ID:-8MJJTJUWLU}
BUNDLE_ID=com.onsi.mosaic
VERSION=$(cat VERSION)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "VERSION must be N.N.N, not '$VERSION'" >&2; exit 1; }
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
DIST=dist
APP="$DIST/Mosaic.app"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning \
    | sed -n "s/.*\"\(Developer ID Application: [^\"]*($TEAM_ID)\)\".*/\1/p" | head -1)
  SIGN_IDENTITY=${SIGN_IDENTITY:--}
fi

echo "==> Testing"
swift test --quiet

echo "==> Building Mosaic $VERSION ($BUILD), universal"
swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Mosaic

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Mosaic"
for resource in AppIcon.icns \
                StatusTemplate.png StatusTemplate@2x.png \
                centerTemplate.png centerTemplate@2x.png \
                maximizeTemplate.png maximizeTemplate@2x.png \
                nextDisplayTemplate.png nextDisplayTemplate@2x.png \
                moveLeftTemplate.png moveLeftTemplate@2x.png \
                moveRightTemplate.png moveRightTemplate@2x.png \
                moveUpTemplate.png moveUpTemplate@2x.png \
                moveDownTemplate.png moveDownTemplate@2x.png \
                stepLeftTemplate.png stepLeftTemplate@2x.png \
                stepRightTemplate.png stepRightTemplate@2x.png \
                stepUpTemplate.png stepUpTemplate@2x.png \
                stepDownTemplate.png stepDownTemplate@2x.png \
                tidyTemplate.png tidyTemplate@2x.png; do
  cp "Packaging/Resources/$resource" "$APP/Contents/Resources/"
done
# The permission guide's screenshots: guide-override-*.png (macOS 27.3+), guide-accessibility-*.png.
for shot in Packaging/Resources/Guide/guide-*.png; do
  [[ -e "$shot" ]] && cp "$shot" "$APP/Contents/Resources/"
done
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Packaging/Info.plist > "$APP/Contents/Info.plist"

echo "==> Signing with: $SIGN_IDENTITY"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  # Apple's Developer ID chain, a Developer ID Application leaf, our team, our bundle ID.
  REQUIREMENT="anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
and certificate leaf[subject.OU] = \"$TEAM_ID\" and identifier \"$BUNDLE_ID\""
  codesign --verify --strict -R="$REQUIREMENT" "$APP"
  echo "==> Signed by team $TEAM_ID"
fi

ZIP="$DIST/Mosaic-$VERSION.zip"
rm -f "$ZIP"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "==> Notarizing"
  ditto -c -k --keepParent "$APP" "$ZIP"
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm -f "$ZIP"
  spctl --assess --type execute --verbose "$APP"
fi
ditto -c -k --keepParent "$APP" "$ZIP"
echo "==> $ZIP"
shasum -a 256 "$ZIP"
