#!/bin/bash
# build.sh 로 만든 앱을 나눠 줄 dmg와 zip으로 싼다. 서명, 공증, 올리기는 하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."
source ./app.config
APP="${BUILD_DIR:-build/release}/$APP_SLUG.app"
OUT=${DIST_DIR:-build/dist}
NAME="$APP_SLUG-$APP_VERSION-arm64"
[ -d "$APP" ] || { echo "먼저 ./build.sh 를 돌리세요."; exit 1; }
[ "$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")" = "$APP_VERSION" ] || { echo "앱 버전이 app.config 와 달라요. 다시 빌드하세요."; exit 1; }
codesign --verify --strict "$APP"
STAGE=$(mktemp -d)
trap 'rm -r "$STAGE"' EXIT
mkdir -p "$OUT"
ditto "$APP" "$STAGE/$APP_SLUG.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -ov -volname "$APP_NAME_EN" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$OUT/$NAME.dmg"
ditto -c -k --norsrc --keepParent "$APP" "$OUT/$NAME.zip"
(cd "$OUT" && shasum -a 256 "$NAME.dmg" "$NAME.zip" | tee "$NAME.sha256")
ls -lh "$OUT" | awk 'NR > 1 {print $5, $9}'
