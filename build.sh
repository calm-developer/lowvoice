#!/bin/bash
# Needs: Apple silicon, macOS 14+, Xcode Command Line Tools, cmake (brew install cmake)
#   ./build.sh           build/release/<App>.app
#   ./build.sh try       build/try/<App>.app  시험판. 번들 id가 달라 공개판의 권한과 설정을 건드리지 않는다
#   ./build.sh render    docs/images 의 그림과 앱 아이콘을 다시 그린다
#   ./build.sh test-mic  마이크를 켜서 녹음이 끊기지 않는지 본다. 소리는 저장하지 않는다
#   ./build.sh test-model 모델 고르기와 저장 시험. 두 모델이 다 있으면 번갈아 열어 본다
#   ./build.sh test      글 손질(말버릇, 바꿀 말) 시험
set -euo pipefail
cd "$(dirname "$0")"
source ./app.config
MODE=${1:-release}
[ "$MODE" = try ] && APP_BUNDLE_ID="$APP_BUNDLE_ID.try" APP_NAME_KO="$APP_NAME_KO 시험판" APP_NAME_EN="$APP_NAME_EN Try"
DIR=${BUILD_DIR:-build/$MODE}   # 다른 폴더에 만들어 보려면 BUILD_DIR=build/rc ./build.sh
APP="$DIR/$APP_SLUG.app"
SRC=vendor/transcribe.cpp
OUT=build/engine-release
ENGINE_COMMIT=fcdf11ce393741db1bf7a84c9d3b6d74c6684866   # 엔진 버전 고정

case "$MODE" in release|try|render|test|test-mic|test-model) ;; *) echo "모르는 옵션: $MODE"; exit 1 ;; esac

if [ "$MODE" = test ]; then
  mkdir -p build
  swiftc -swift-version 5 Sources/TextRules.swift Sources/UpdateCheck.swift Tests/main.swift -o build/test
  exec build/test
fi

# 켜져 있는 앱을 덮어쓰면 권한이 풀리고 앱이 죽을 수 있다.
if pgrep -f "$APP/Contents/MacOS/" > /dev/null; then
  echo "$APP 이 켜져 있어요. 먼저 종료하세요."; exit 1
fi

if [ ! -d "$SRC/.git" ]; then
  git init -q "$SRC"
  git -C "$SRC" remote add origin https://github.com/handy-computer/transcribe.cpp
fi
if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null)" != "$ENGINE_COMMIT" ]; then
  git -C "$SRC" fetch --depth 1 origin "$ENGINE_COMMIT"
  git -C "$SRC" checkout -q "$ENGINE_COMMIT"
fi

mkdir -p build
MAP="-ffile-prefix-map=$PWD=."   # 실행 파일에 빌드한 컴퓨터의 폴더 이름이 남지 않게
cmake -S "$SRC" -B "$OUT" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_C_FLAGS="$MAP" -DCMAKE_CXX_FLAGS="$MAP" -DCMAKE_OBJC_FLAGS="$MAP" -DCMAKE_ASM_FLAGS="$MAP" \
  -DTRANSCRIBE_BUILD_TESTS=OFF -DTRANSCRIBE_BUILD_EXAMPLES=OFF -DTRANSCRIBE_METAL=ON > build/cmake.log
cmake --build "$OUT" -j4 >> build/cmake.log

compile() {  # compile 결과파일 소스...
  local out=$1; shift
  swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 -file-prefix-map "$PWD=." \
    -import-objc-header Sources/Bridge.h -Xcc -I"$SRC/include" "$@" \
    "$OUT/src/libtranscribe.a" "$OUT/ggml/src/libggml.a" "$OUT/ggml/src/libggml-cpu.a" \
    "$OUT/ggml/src/ggml-metal/libggml-metal.a" "$OUT/ggml/src/libggml-base.a" \
    -lc++ -framework Accelerate -framework Metal -framework MetalKit -o "$out"
}

make_plist() {  # 앱 이름과 번들 id는 app.config 에서 온다
  cp Info.plist "$1"
  local pair
  for pair in "CFBundleIdentifier=$APP_BUNDLE_ID" "CFBundleName=$APP_NAME_EN" "CFBundleDisplayName=$APP_NAME_EN" \
    "CFBundleExecutable=$APP_SLUG" "CFBundleShortVersionString=$APP_VERSION" "CFBundleVersion=$APP_VERSION" \
    "AppNameKo=$APP_NAME_KO" "AppNameEn=$APP_NAME_EN" "AppRepo=$APP_REPO"; do
    plutil -replace "${pair%%=*}" -string "${pair#*=}" "$1"
  done
}

if [ "$MODE" = render ]; then
  R=build/render/Render.app/Contents
  mkdir -p "$R/MacOS" docs/images
  make_plist "$R/Info.plist"
  plutil -replace CFBundleIdentifier -string "$APP_BUNDLE_ID.render" "$R/Info.plist"
  cp Tools/render.swift build/render/main.swift
  compile "$R/MacOS/$APP_SLUG" $(ls Sources/*.swift | grep -v main.swift) build/render/main.swift
  "$R/MacOS/$APP_SLUG" docs/images
  exit
fi

if [ "$MODE" = test-mic ]; then
  compile build/test-mic $(ls Sources/*.swift | grep -v main.swift) Tests/mic/main.swift
  exec build/test-mic
fi

if [ "$MODE" = test-model ]; then
  compile build/test-model $(ls Sources/*.swift | grep -v main.swift) Tests/model/main.swift
  exec build/test-model
fi

# 새로 만들어 다 된 뒤에 바꿔 놓는다
NEW="$DIR/.new.app"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources/ko.lproj" "$NEW/Contents/Resources/en.lproj"
make_plist "$NEW/Contents/Info.plist"
R="$NEW/Contents/Resources"
printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n"NSMicrophoneUsageDescription" = "%s";\n' "$APP_NAME_KO" "$APP_NAME_KO" \
  "속삭임을 이 Mac 안에서 글로 바꾸는 데만 씁니다. 저장하거나 보내지 않습니다." > "$R/ko.lproj/InfoPlist.strings"
printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n' "$APP_NAME_EN" "$APP_NAME_EN" > "$R/en.lproj/InfoPlist.strings"
cp public/THIRD_PARTY.txt LICENSE "$R/"
SET=build/icon.iconset
mkdir -p "$SET"
for n in 16 32 128 256 512; do
  sips -z $n $n docs/images/icon.png --out "$SET/icon_${n}x$n.png" > /dev/null
  sips -z $((n * 2)) $((n * 2)) docs/images/icon.png --out "$SET/icon_${n}x$n@2x.png" > /dev/null
done
iconutil -c icns "$SET" -o "$R/AppIcon.icns"
compile "$NEW/Contents/MacOS/$APP_SLUG" Sources/*.swift
strip -S "$NEW/Contents/MacOS/$APP_SLUG"
codesign --force --sign - "$NEW"
if [ -d "$APP" ]; then rm -r "$APP"; fi
mv "$NEW" "$APP"
echo "완성: $PWD/$APP"
