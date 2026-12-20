#!/usr/bin/env bash
# Build unsigned Minis IPA on a macOS GitHub Actions runner.
# Called from .github/workflows/build-ios-ipa.yml (thin workflow).
# Env: DEPS_CACHE_HIT=true skips native deps build; RUNNER_TEMP for outputs.
set -euo pipefail

RUNNER_TEMP="${RUNNER_TEMP:-$(mktemp -d)}"
export RUNNER_TEMP

echo "== Select Xcode and show versions =="
ls /Applications | grep -i xcode || true
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
sw_vers
arch

echo "== Install build tools =="
for pkg in ninja llvm libarchive pkg-config go; do
  if brew list --versions "$pkg" >/dev/null 2>&1; then
    echo "$pkg already installed"
  else
    brew install "$pkg"
  fi
done
python3 -m pip install --user --break-system-packages meson || python3 -m pip install --user meson
MESON_BIN="$HOME/Library/Python/3.$(python3 -c 'import sys;print(sys.version_info.minor)')/bin"
export PATH="$MESON_BIN:$PATH"
if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$MESON_BIN" >> "$GITHUB_PATH"
fi
go version
ninja --version

echo "== Download Metal Toolchain (best effort) =="
xcodebuild -downloadComponent MetalToolchain || true

if [ "${DEPS_CACHE_HIT:-}" != "true" ]; then
  echo "== Build native deps =="
  ./deps/build_lame.sh
  ./deps/build_ffmpeg.sh
  ./deps/build_ish.sh
  ./deps/prepare_alpine_rootfs.sh
  ./deps/build_rclone_ios.sh
else
  echo "== Native deps cache hit, skipping deps build =="
fi

echo "== Verify deps outputs =="
ls deps/frameworks deps/libs deps/resources
test -d deps/frameworks/FFmpeg.framework
test -d deps/frameworks/Rclone.xcframework

echo "== Prepare config template =="
cp src/ios/Configs/ProviderCustomization.xcconfig.example \
   src/ios/Configs/ProviderCustomization.xcconfig

echo "== Build app (unsigned) =="
set -o pipefail
xcodebuild -project src/ios/Minis.xcodeproj -scheme Minis \
  -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath "$RUNNER_TEMP/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  build 2>&1 | tee "$RUNNER_TEMP/xcodebuild.log" | tail -100

echo "== Package IPA =="
APP=$(find "$RUNNER_TEMP/DerivedData/Build/Products" -maxdepth 2 -name "*.app" | head -1)
echo "App: $APP"
test -n "$APP"
mkdir -p "$RUNNER_TEMP/Payload"
cp -R "$APP" "$RUNNER_TEMP/Payload/"
cd "$RUNNER_TEMP"
zip -qry Minis-unsigned.ipa Payload
ls -lh Minis-unsigned.ipa
