#!/bin/sh
# Builds the vendored TinyASR source into the xcframework that parrot/Package.swift links.
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
source_dir="$repo_root/vendor/tinyasr"
target_dir="$repo_root/parrot/.build/tinyasr"
framework="$repo_root/parrot/Frameworks/CTinyASR.xcframework"

if ! command -v cargo >/dev/null 2>&1; then
    echo "Rust is required to build TinyASR. Install it from https://rustup.rs" >&2
    exit 1
fi

MACOSX_DEPLOYMENT_TARGET=14.0 \
CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$repo_root=." \
    cargo build --release --locked --features c-api \
    --target aarch64-apple-darwin \
    --manifest-path "$source_dir/Cargo.toml" \
    --target-dir "$target_dir"

library="$target_dir/aarch64-apple-darwin/release/libtinyasr.a"
if cmp -s "$library" "$framework/macos-arm64/libtinyasr.a" &&
    cmp -s "$source_dir/include/tinyasr.h" "$framework/macos-arm64/Headers/tinyasr.h"; then
    exit 0
fi

rm -rf "$framework"
mkdir -p "$framework/macos-arm64/Headers"
cp "$source_dir/include/tinyasr.h" "$framework/macos-arm64/Headers/"
cat > "$framework/macos-arm64/Headers/module.modulemap" <<'EOF'
module CTinyASR {
    header "tinyasr.h"
    export *
}
EOF
cat > "$framework/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>AvailableLibraries</key>
    <array>
        <dict>
            <key>HeadersPath</key>
            <string>Headers</string>
            <key>LibraryIdentifier</key>
            <string>macos-arm64</string>
            <key>LibraryPath</key>
            <string>libtinyasr.a</string>
            <key>SupportedArchitectures</key>
            <array>
                <string>arm64</string>
            </array>
            <key>SupportedPlatform</key>
            <string>macos</string>
        </dict>
    </array>
    <key>CFBundlePackageType</key>
    <string>XFWK</string>
    <key>XCFrameworkFormatVersion</key>
    <string>1.0</string>
</dict>
</plist>
EOF

# Copied last: the check above treats a matching library as a complete framework.
cp "$library" "$framework/macos-arm64/libtinyasr.a"
