#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Klasör Eylemim"
ASCII_APP_NAME="KlasorEylemim.app"
BUNDLE_ID="com.sezgintoptas.klasoreylemim"
VERSION="${VERSION:-1.0.1.3}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
INSTALLER_DIR="$BUILD_DIR/installer"
DMG_STAGING="$INSTALLER_DIR/dmg_root"
PAYLOAD_ROOT="$INSTALLER_DIR/payload_root"
SCRIPTS_DIR="$INSTALLER_DIR/scripts"
COMPONENT_PKG="$INSTALLER_DIR/KlasorEylemim-component.pkg"
DIST_XML="$INSTALLER_DIR/distribution.xml"
FINAL_PKG="$DMG_STAGING/KlasorEylemim-Kurulum.pkg"
DMG_NAME="KlasorEylemim-${VERSION}-arm64.dmg"
DMG_PATH="$BUILD_DIR/${DMG_NAME}"
STAGE_SUBPATH="private/tmp/KlasorEylemimInstall"

if [ ! -d "$APP_BUNDLE" ]; then
  echo "Uygulama paketi bulunamadı, önce derleniyor..."
  VERSION="$VERSION" "$ROOT_DIR/scripts/build.sh"
fi

rm -rf "$INSTALLER_DIR" "$DMG_PATH" "${DMG_PATH}.sha256"
mkdir -p "$DMG_STAGING" "$PAYLOAD_ROOT/$STAGE_SUBPATH" "$SCRIPTS_DIR"

# Stage under ASCII filename to avoid macOS pkgbuild/mkbom Unicode bug with Turkish characters
ditto "$APP_BUNDLE" "$PAYLOAD_ROOT/$STAGE_SUBPATH/$ASCII_APP_NAME"

cat > "$SCRIPTS_DIR/postinstall" <<'SCRIPT'
#!/bin/sh
set -e
STAGE_DIR="/private/tmp/KlasorEylemimInstall"
SRC="$STAGE_DIR/KlasorEylemim.app"
DEST="/Applications/Klasör Eylemim.app"

if [ -d "$SRC" ]; then
  rm -rf "$DEST"
  ditto "$SRC" "$DEST"
  CONSOLE_USER=$(stat -f "%Su" /dev/console 2>/dev/null || echo "")
  if [ -n "$CONSOLE_USER" ] && [ "$CONSOLE_USER" != "root" ]; then
    chown -R "$CONSOLE_USER:admin" "$DEST" 2>/dev/null || true
  fi
  chmod -R a+rX "$DEST"
  xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
  rm -rf "$STAGE_DIR"
fi
exit 0
SCRIPT
chmod 755 "$SCRIPTS_DIR/postinstall"

# Build non-relocatable component package
COMPONENT_PLIST="$INSTALLER_DIR/components.plist"
pkgbuild --analyze --root "$PAYLOAD_ROOT" "$COMPONENT_PLIST"
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$COMPONENT_PLIST" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Add :0:BundleIsRelocatable bool false" "$COMPONENT_PLIST"

pkgbuild \
  --root "$PAYLOAD_ROOT" \
  --component-plist "$COMPONENT_PLIST" \
  --scripts "$SCRIPTS_DIR" \
  --install-location "/" \
  --identifier "$BUNDLE_ID" \
  --version "$VERSION" \
  "$COMPONENT_PKG"

cat > "$DIST_XML" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>${APP_NAME}</title>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_localSystem="true" enable_anywhere="false" enable_currentUserHome="false"/>
  <welcome file="welcome.html"/>
  <conclusion file="conclusion.html"/>
  <choices-outline>
    <line choice="default">
      <line choice="${BUNDLE_ID}"/>
    </line>
  </choices-outline>
  <choice id="default"/>
  <choice id="${BUNDLE_ID}" visible="false">
    <pkg-ref id="${BUNDLE_ID}"/>
  </choice>
  <pkg-ref id="${BUNDLE_ID}" version="${VERSION}" onConclusion="none">KlasorEylemim-component.pkg</pkg-ref>
</installer-gui-script>
EOF

cat > "$INSTALLER_DIR/welcome.html" <<EOF
<!DOCTYPE html>
<html lang="tr">
<head><meta charset="utf-8"><style>body{font-family:-apple-system,sans-serif;font-size:13px;line-height:1.5;}</style></head>
<body>
<h2>${APP_NAME} Kurulumu</h2>
<p>Bu kurulum sihirbazı ${APP_NAME} (${VERSION}) uygulamasını doğrudan <strong>Uygulamalar</strong> klasörüne yükler. Sürükle bırak işlemi gerekmez.</p>
</body>
</html>
EOF

cat > "$INSTALLER_DIR/conclusion.html" <<EOF
<!DOCTYPE html>
<html lang="tr">
<head><meta charset="utf-8"><style>body{font-family:-apple-system,sans-serif;font-size:13px;line-height:1.5;}</style></head>
<body>
<h2>Kurulum Tamamlandı</h2>
<p>${APP_NAME} uygulaması <strong>Uygulamalar</strong> klasörüne başarıyla yüklendi. Uygulamayı Uygulamalar klasöründen açabilirsin.</p>
</body>
</html>
EOF

productbuild \
  --distribution "$DIST_XML" \
  --resources "$INSTALLER_DIR" \
  --package-path "$INSTALLER_DIR" \
  "$FINAL_PKG"

# Wrap installer package inside a clean DMG
hdiutil create \
  -volname "KlasorEylemim" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

(cd "$BUILD_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")
rm -rf "$INSTALLER_DIR"

echo "Kurulum DMG hazır: $DMG_PATH"
