#!/bin/bash
# Compile and run BMDropCore unit tests directly with swiftc.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd) || exit 1
BUILD_DIR="${SCRIPT_DIR}/.build_native"
SDK_PATH=$(xcrun --show-sdk-path)
TARGET_TRIPLE="$(uname -m)-apple-macosx14.0"

mkdir -p "${BUILD_DIR}"

echo "🔨 Compilation de BMDropCore..."
swiftc \
    -parse-as-library \
    -whole-module-optimization \
    -emit-module \
    -emit-module-path "${BUILD_DIR}/BMDropCore.swiftmodule" \
    -emit-object \
    -module-name BMDropCore \
    -target "${TARGET_TRIPLE}" \
    -sdk "${SDK_PATH}" \
    "${SCRIPT_DIR}/Sources/BMDropCore/"*.swift \
    -o "${BUILD_DIR}/BMDropCore.o"

echo "🧪 Compilation et exécution de BMDropCoreTests..."
swiftc \
    -parse-as-library \
    -target "${TARGET_TRIPLE}" \
    -sdk "${SDK_PATH}" \
    -I "${BUILD_DIR}" \
    -lsqlite3 \
    -framework Foundation \
    -framework ImageIO \
    -framework UniformTypeIdentifiers \
    -framework Network \
    "${SCRIPT_DIR}/Tests/BMDropCoreTests/BMDropCoreTests.swift" \
    "${BUILD_DIR}/BMDropCore.o" \
    -o "${BUILD_DIR}/BMDropCoreTests"

"${BUILD_DIR}/BMDropCoreTests"
