#!/bin/bash
# Build native macOS BMDrop.app bundle + BMDropShare.appex Share Extension directly with swiftc.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd) || exit 1
APP_NAME="BMDrop"
BUNDLE_ID="fr.lehuen.bmdrop"
SHARE_NAME="BMDropShare"
SHARE_BUNDLE_ID="${BUNDLE_ID}.share"

# Parse CLI flags (--install, --release)
DO_INSTALL=false
DO_RELEASE=false
for arg in "$@"; do
    case "$arg" in
        --install) DO_INSTALL=true ;;
        --release) DO_RELEASE=true ;;
        -h|--help)
            echo "Usage: $0 [--install] [--release]"
            echo "  --install   Install build/${APP_NAME}.app into /Applications"
            echo "  --release   Create build/${APP_NAME}-<version>-<arch>.zip archive"
            exit 0
            ;;
        *)
            echo "Option inconnue : $arg" >&2
            exit 1
            ;;
    esac
done

# Resolve marketing version from VERSION file and build number from Git commit count
if [ -f "${SCRIPT_DIR}/VERSION" ]; then
    APP_VERSION=$(tr -d '[:space:]' < "${SCRIPT_DIR}/VERSION")
else
    APP_VERSION="0.0.0"
fi
BUILD_NUMBER=$(git -C "${SCRIPT_DIR}" rev-list --count HEAD 2>/dev/null || echo "1")

BUILD_DIR="${SCRIPT_DIR}/.build_native"
RELEASE_DIR="${SCRIPT_DIR}/build"
APP_BUNDLE="${RELEASE_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
PLUGINS_DIR="${CONTENTS_DIR}/PlugIns"
SHARE_APPEX="${PLUGINS_DIR}/${SHARE_NAME}.appex"
SHARE_CONTENTS="${SHARE_APPEX}/Contents"
SHARE_MACOS="${SHARE_CONTENTS}/MacOS"

SDK_PATH=$(xcrun --show-sdk-path)
ARCH=$(uname -m)
TARGET_TRIPLE="${ARCH}-apple-macosx14.0"

mkdir -p "${BUILD_DIR}" "${RELEASE_DIR}"
echo "🚀 Build ${APP_NAME} v${APP_VERSION} (build ${BUILD_NUMBER}, ${ARCH})"

echo "🔨 1/4 Compilation du module BMDropCore..."
swiftc \
    -O \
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

echo "🔨 2/4 Compilation de l'application native ${APP_NAME}..."
swiftc \
    -O \
    -parse-as-library \
    -target "${TARGET_TRIPLE}" \
    -sdk "${SDK_PATH}" \
    -I "${BUILD_DIR}" \
    -lsqlite3 \
    -framework AppKit \
    -framework SwiftUI \
    -framework Foundation \
    -framework UniformTypeIdentifiers \
    -framework ImageIO \
    -framework WebKit \
    -framework Network \
    "${SCRIPT_DIR}/Sources/BMDropApp/"*.swift \
    "${BUILD_DIR}/BMDropCore.o" \
    -o "${BUILD_DIR}/${APP_NAME}"

echo "🎨 3/4 Génération de l'icône AppIcon.icns..."
ASSETS_DIR="${SCRIPT_DIR}/Resources"
mkdir -p "${ASSETS_DIR}"
if [ ! -f "${ASSETS_DIR}/AppIcon.icns" ]; then
    PNG_1024="${ASSETS_DIR}/AppIcon_1024.png"
    ICONSET_DIR="${ASSETS_DIR}/AppIcon.iconset"
    swift "${SCRIPT_DIR}/scripts/generate_icon.swift" "${PNG_1024}"
    rm -rf "${ICONSET_DIR}"
    mkdir -p "${ICONSET_DIR}"
    for sz in 16 32 128 256 512; do
        sips -z "${sz}" "${sz}" "${PNG_1024}" --out "${ICONSET_DIR}/icon_${sz}x${sz}.png" >/dev/null
        double=$((sz * 2))
        sips -z "${double}" "${double}" "${PNG_1024}" --out "${ICONSET_DIR}/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "${ICONSET_DIR}" -o "${ASSETS_DIR}/AppIcon.icns"
    rm -rf "${ICONSET_DIR}"
fi

echo "📦 Assemblage du bundle ${APP_NAME}.app..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${SHARE_MACOS}"

cp "${BUILD_DIR}/${APP_NAME}" "${MACOS_DIR}/${APP_NAME}"
cp "${ASSETS_DIR}/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
# Extension navigateur embarquée (installée par BMDrop dans ~/Library/Application Support/BMDrop/browser-extension)
rm -rf "${RESOURCES_DIR}/browser-extension"
cp -R "${SCRIPT_DIR}/browser-extension" "${RESOURCES_DIR}/browser-extension"

cat <<EOF > "${CONTENTS_DIR}/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>${BUNDLE_ID}.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>bmdrop</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "🧩 4/4 Compilation de l'extension de partage macOS (${SHARE_NAME}.appex)..."
swiftc \
    -O \
    -parse-as-library \
    -target "${TARGET_TRIPLE}" \
    -sdk "${SDK_PATH}" \
    -I "${BUILD_DIR}" \
    -Xlinker -e -Xlinker _NSExtensionMain \
    -lsqlite3 \
    -framework AppKit \
    -framework SwiftUI \
    -framework Foundation \
    -framework UniformTypeIdentifiers \
    -framework ImageIO \
    -framework WebKit \
    -framework Network \
    "${SCRIPT_DIR}/Sources/BMDropShare/ShareViewController.swift" \
    "${BUILD_DIR}/BMDropCore.o" \
    -o "${SHARE_MACOS}/${SHARE_NAME}"

cat <<EOF > "${SHARE_CONTENTS}/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>fr</string>
    <key>CFBundleDisplayName</key>
    <string>BMDrop</string>
    <key>CFBundleExecutable</key>
    <string>${SHARE_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${SHARE_BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${SHARE_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>XPC!</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionAttributes</key>
        <dict>
            <key>NSExtensionActivationRule</key>
            <dict>
                <key>NSExtensionActivationSupportsWebURLWithMaxCount</key>
                <integer>1</integer>
                <key>NSExtensionActivationSupportsWebPageWithMaxCount</key>
                <integer>1</integer>
                <key>NSExtensionActivationSupportsText</key>
                <true/>
            </dict>
        </dict>
        <key>NSExtensionPointIdentifier</key>
        <string>com.apple.share-services</string>
        <key>NSExtensionPrincipalClass</key>
        <string>ShareViewController</string>
    </dict>
</dict>
</plist>
EOF

SHARE_ENTITLEMENTS="${BUILD_DIR}/BMDropShare.entitlements"
cat <<EOF > "${SHARE_ENTITLEMENTS}"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key>
    <true/>
    <key>com.apple.security.network.client</key>
    <true/>
</dict>
</plist>
EOF

echo "🔏 Signature ad-hoc du bundle et de l'extension (avec App Sandbox pour Share Extension)..."
codesign --force --sign - --entitlements "${SHARE_ENTITLEMENTS}" "${SHARE_APPEX}"
codesign --force --sign - "${APP_BUNDLE}"

echo "🔌 Enregistrement de l'application et de l'extension dans LaunchServices / PlugInKit..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${APP_BUNDLE}" || true
pluginkit -a "${SHARE_APPEX}" || true
pluginkit -e use -i "${SHARE_BUNDLE_ID}" || true

touch "${APP_BUNDLE}"
echo "✅ ${APP_NAME}.app v${APP_VERSION} (build ${BUILD_NUMBER}) généré : ${APP_BUNDLE}"

if [ "${DO_RELEASE}" = true ]; then
    RELEASE_ZIP="${RELEASE_DIR}/${APP_NAME}-${APP_VERSION}-${ARCH}.zip"
    rm -f "${RELEASE_ZIP}"
    echo "🗜️ Création de l'archive release : ${RELEASE_ZIP}..."
    ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${RELEASE_ZIP}"
    echo "✅ Archive release prête : ${RELEASE_ZIP}"
fi

if [ "${DO_INSTALL}" = true ]; then
    echo "📥 Installation dans /Applications/${APP_NAME}.app..."
    osascript -e 'tell application "BMDrop" to quit' 2>/dev/null || true
    sleep 0.3
    pluginkit -r "${SHARE_APPEX}" 2>/dev/null || true
    rm -rf "/Applications/${APP_NAME}.app"
    cp -R "${APP_BUNDLE}" "/Applications/${APP_NAME}.app"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/${APP_NAME}.app" || true
    pluginkit -a "/Applications/${APP_NAME}.app/Contents/PlugIns/${SHARE_NAME}.appex" || true
    pluginkit -e use -i "${SHARE_BUNDLE_ID}" || true
    echo "✅ Installé dans /Applications/${APP_NAME}.app"
fi
