#!/usr/bin/env bash
# Build unsigned Minis IPA on a macOS GitHub Actions runner.
# Called from .github/workflows/build-ios-ipa.yml (thin workflow).
# Env: DEPS_CACHE_HIT=true skips native deps build; RUNNER_TEMP for outputs.
set -uo pipefail

RUNNER_TEMP="${RUNNER_TEMP:-$(mktemp -d)}"
export RUNNER_TEMP
FULL_LOG="$RUNNER_TEMP/build-full.log"

stage() { echo "::notice::STAGE: $1"; echo "== $1 =="; }

main() {
set -e
stage "Select Xcode and show versions"
ls /Applications | grep -i xcode || true
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
sw_vers
arch

stage "Install build tools"
for pkg in ninja llvm lld libarchive pkg-config go; do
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
# rclone-mobile go.mod pins go 1.25.5; newer Go breaks go-json-experiment.
export GOTOOLCHAIN=go1.25.5
go version
ninja --version
# iSH VDSO build invokes clang -fuse-ld=lld; make sure ld.lld is findable.
export PATH="$(brew --prefix lld)/bin:$(brew --prefix llvm)/bin:$PATH"
which ld.lld || ls "$(brew --prefix lld)/bin"

stage "Download Metal Toolchain (best effort)"
xcodebuild -downloadComponent MetalToolchain || true

if [ "${DEPS_CACHE_HIT:-}" != "true" ]; then
  stage "Build lame"
  ./deps/build_lame.sh
  stage "Build ffmpeg"
  ./deps/build_ffmpeg.sh
  stage "Build ish"
  ./deps/build_ish.sh
  stage "Prepare alpine rootfs"
  ./deps/prepare_alpine_rootfs.sh
  stage "Build rclone"
  ./deps/build_rclone_ios.sh
else
  stage "Native deps cache hit, skipping deps build"
fi

stage "Verify deps outputs"
ls deps/frameworks deps/libs deps/resources
test -d deps/frameworks/FFmpeg.framework
test -d deps/frameworks/Rclone.xcframework

stage "Prepare config template"
cp src/ios/Configs/ProviderCustomization.xcconfig.example \
   src/ios/Configs/ProviderCustomization.xcconfig

stage "Build app (unsigned)"
xcodebuild -project src/ios/Minis.xcodeproj -scheme Minis \
  -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath "$RUNNER_TEMP/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  build 2>&1 | tee "$RUNNER_TEMP/xcodebuild.log"

stage "Package IPA"
APP=$(find "$RUNNER_TEMP/DerivedData/Build/Products" -maxdepth 2 -name "*.app" | head -1)
echo "App: $APP"
test -n "$APP"
mkdir -p "$RUNNER_TEMP/Payload"
cp -R "$APP" "$RUNNER_TEMP/Payload/"
# Strip app extensions: their App Group entitlement cannot be granted by
# the self-signing profile and may poison the document picker grant flow.
rm -rf "$RUNNER_TEMP/Payload/"*.app/PlugIns "$RUNNER_TEMP/Payload/"*.app/Extensions
cd "$RUNNER_TEMP"
zip -qry Minis-unsigned.ipa Payload
ls -lh Minis-unsigned.ipa
}

main 2>&1 | tee "$FULL_LOG"
RC=${PIPESTATUS[0]}
# Make sure the failure-log artifact always has the full log.
cp "$FULL_LOG" "$RUNNER_TEMP/xcodebuild.log" 2>/dev/null || true
if [ "$RC" -ne 0 ]; then
  # GitHub caps annotations per step, so pack the useful lines into ONE
  # multiline error annotation (readable via the public annotations API).
  {
    echo "BUILD FAILED rc=$RC"
    grep -inE ": error: |fatal error|BUILD FAILED|The following build commands failed" "$FULL_LOG" | tail -25
    echo "--- tail ---"
    tail -30 "$FULL_LOG"
  } > "$RUNNER_TEMP/err.txt"
  ESC=$(head -c 3500 "$RUNNER_TEMP/err.txt" | sed 's/%/%25/g' | awk '{printf "%s%%0A", $0}')
  echo "::error::$ESC"
fi
exit "$RC"
