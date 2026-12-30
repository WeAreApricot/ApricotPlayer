#!/bin/sh
# Builds libapricot_vault.a for the platform Xcode is building, as a Run Script
# phase before Compile Sources:
#
#   "$SRCROOT/VaultBridge/build.sh"
#
#   Output file:   $(BUILT_PRODUCTS_DIR)/libapricot_vault.a
#   Input files:   $(SRCROOT)/VaultBridge/build.sh, Cargo.toml, Cargo.lock,
#                  src/*.rs, $(SRCROOT)/../rust/rust-toolchain.toml and the
#                  files src/lib.rs takes from rust/crates/apricot-sync/src
#   App target:    SWIFT_INCLUDE_PATHS = $(inherited) $(SRCROOT)/VaultBridge/include
#                  LIBRARY_SEARCH_PATHS = $(inherited) $(BUILT_PRODUCTS_DIR)
#                  OTHER_LDFLAGS = $(inherited) -lapricot_vault
#                  ENABLE_USER_SCRIPT_SANDBOXING = NO
#                  EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64
#   Test target:   the same SWIFT_INCLUDE_PATHS, nothing to link
#
# By hand: build.sh iphoneos|iphonesimulator <output directory>
set -eu

here=$(cd "$(dirname "$0")" && pwd)
platform=${1:-${PLATFORM_NAME:?Run this from Xcode or name a platform.}}
output=${2:-${BUILT_PRODUCTS_DIR:?Run this from Xcode or name an output directory.}}
mkdir -p "$output"
output=$(cd "$output" && pwd)
work=${TARGET_TEMP_DIR:-$output}/VaultBridge

case $platform in
    iphoneos) target=aarch64-apple-ios ;;
    iphonesimulator) target=aarch64-apple-ios-sim ;;
    *) echo "error: VaultBridge does not support the platform $platform." >&2; exit 1 ;;
esac
for arch in ${ARCHS:-arm64}; do
    if [ "$arch" != arm64 ]; then
        echo "error: VaultBridge supports only arm64, not $arch." >&2
        exit 1
    fi
done

# Xcode's SDKROOT and compiler settings must not reach build scripts, which
# run on the Mac, so cargo starts with a clean environment. Rustup lives in
# CARGO_HOME or, installed with Homebrew, in its own directory.
rust() {
    env -i HOME="$HOME" PATH="${CARGO_HOME:-$HOME/.cargo}/bin:/opt/homebrew/opt/rustup/bin:/usr/local/opt/rustup/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
        CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}" RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}" \
        DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" \
        IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-26.0}" \
        CARGO_TARGET_DIR="$work" "$@"
}

if ! rust which rustup >/dev/null; then
    echo "error: VaultBridge needs rustup, see https://rustup.rs." >&2
    exit 1
fi
# The desktop's rust-toolchain.toml applies only inside its directory.
cd "$here/../../rust"
if ! rust rustc --print target-libdir --target "$target" | { read -r dir && [ -d "$dir" ]; }; then
    echo "error: Run once in the directory rust: rustup target add $target" >&2
    exit 1
fi
# Always optimized: an unoptimized key derivation takes many seconds.
rust cargo build --manifest-path "$here/Cargo.toml" --locked --release --target "$target" -j2
cp "$work/$target/release/libapricot_vault.a" "$output/libapricot_vault.a"
