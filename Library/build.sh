#!/bin/bash
# Builds the library that talks to the iPhone, from its source and our few changes to it.
#   Library/build.sh ios     for the app. Needs a Mac with Xcode and Rust.
#   Library/build.sh linux   for Tests/Device. Needs Rust.
set -euo pipefail
cd "$(dirname "$0")/.."

# The version StikDebug ships too, so it has been used on many iPhones.
COMMIT=d32c8189c51c2789496b0768039419c3705498c3
SOURCE=build/idevice

if [ "$(git -C $SOURCE rev-parse HEAD 2>/dev/null)" != "$COMMIT" ]; then
  rm -rf $SOURCE
  git init -q $SOURCE
  git -C $SOURCE fetch -q --depth 1 https://github.com/jkcoxson/idevice $COMMIT
  git -C $SOURCE checkout -q FETCH_HEAD
fi
git -C $SOURCE checkout -q -- .
git -C $SOURCE apply ../../Library/pocketknife.patch

case "${1:-}" in
ios)
  rustup target add aarch64-apple-ios
  export IPHONEOS_DEPLOYMENT_TARGET=17.4 CARGO_PROFILE_RELEASE_STRIP=debuginfo
  (cd $SOURCE/ffi && cargo build --release --locked --target aarch64-apple-ios)
  cp $SOURCE/target/aarch64-apple-ios/release/libidevice_ffi.a Pocketknife/idevice/
  ;;
linux)
  (cd Tests/FakePhone && cargo build --release)
  ;;
*)
  sed -n 2,5p "$0"
  exit 1
  ;;
esac
# The header is written while building, with other spaces on a Mac. Ours has to say the same.
trim() { sed 's/[[:space:]]*$//' "$1"; }
diff <(trim $SOURCE/ffi/idevice.h) <(trim Pocketknife/idevice/idevice.h) | head -40
