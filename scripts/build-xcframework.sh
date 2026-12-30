#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.blood/bin:$PATH"

BUILD_DIR="$ROOT/build/xcframework"
OUT_XCF="$ROOT/Frameworks/BloodCore.xcframework"
INCLUDE_IOS="${1:-}"

rm -rf "$BUILD_DIR" "$OUT_XCF"
mkdir -p "$BUILD_DIR/macos-arm64/include" "$ROOT/Frameworks"

echo "==> Building blood_core for macos-arm64 (release)..."
(
  cd "$ROOT/blood_core"
  blood build blood_core \
    --emit staticlib \
    --emit-header "$BUILD_DIR/macos-arm64/include/blood_core.h" \
    --target macos-arm64 \
    -o "$BUILD_DIR/macos-arm64/libblood_core.a"
)

cat > "$BUILD_DIR/macos-arm64/include/module.modulemap" <<'EOF'
module BloodCoreC {
    header "blood_core.h"
    export *
}
EOF

XCF_ARGS=(
  -library "$BUILD_DIR/macos-arm64/libblood_core.a"
  -headers "$BUILD_DIR/macos-arm64/include"
)

if [[ "$INCLUDE_IOS" == "--with-ios" ]]; then
  for target in ios-arm64 ios-sim-arm64; do
    echo "==> Building blood_core for $target (release)..."
    mkdir -p "$BUILD_DIR/$target/include"
    (
      cd "$ROOT/blood_core"
      blood build blood_core \
        --emit staticlib \
        --emit-header "$BUILD_DIR/$target/include/blood_core.h" \
        --target "$target" \
        -o "$BUILD_DIR/$target/libblood_core.a"
    )
    cp "$BUILD_DIR/macos-arm64/include/module.modulemap" "$BUILD_DIR/$target/include/module.modulemap"
    XCF_ARGS+=(
      -library "$BUILD_DIR/$target/libblood_core.a"
      -headers "$BUILD_DIR/$target/include"
    )
  done
fi

echo "==> Creating BloodCore.xcframework..."
xcodebuild -create-xcframework "${XCF_ARGS[@]}" -output "$OUT_XCF"
echo "==> Done: $OUT_XCF"
