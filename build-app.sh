#!/bin/zsh
# Compila e empacota o Lumen.app (o identificador continua o antigo para manter a sessão e as definições)
#   ./build-app.sh          → build.noindex/Lumen.app       (release, sem código de teste)
#   ./build-app.sh --tests  → build.noindex/LumenTests.app  (debug, com LUMEN_TESTS e as variáveis TL_TEST_*)
set -e
cd "$(dirname "$0")"
VERSION=3.1     # versão que aparece na app e que o aviso de atualizações compara com o GitHub
BUILD=4
if [ "$1" = "--tests" ]; then CONF=debug; APP=build.noindex/LumenTests.app
else CONF=release; APP=build.noindex/Lumen.app; fi
swift build -c $CONF
mkdir -p build.noindex
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/$CONF/TubeLimpo "$APP/Contents/MacOS/Lumen"

if [ ! -f build.noindex/AppIcon.icns ] || [ tools/icon.swift -nt build.noindex/AppIcon.icns ]; then
  swift tools/icon.swift build.noindex/icon-1024.png
  ICONSET=build.noindex/AppIcon.iconset; mkdir -p $ICONSET
  for s in 16 32 128 256 512; do
    sips -z $s $s build.noindex/icon-1024.png --out $ICONSET/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) build.noindex/icon-1024.png --out $ICONSET/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns $ICONSET -o build.noindex/AppIcon.icns
fi
cp build.noindex/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Lumen</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-PT</string>
  <key>CFBundleLocalizations</key><array><string>pt-PT</string><string>pt</string></array>
  <key>CFBundleAllowMixedLocalizations</key><true/>
  <key>CFBundleDisplayName</key><string>Lumen</string>
  <key>CFBundleIdentifier</key><string>local.tubelimpo.mac</string>
  <key>CFBundleExecutable</key><string>Lumen</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSLocalNetworkUsageDescription</key><string>O Lumen procura na tua rede televisões com a app do YouTube, para poderes ver lá os vídeos.</string>
  <key>NSBonjourServices</key><array><string>_airplay._tcp</string></array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP" 2>/dev/null
echo "Pronto: $APP"

# ./build-app.sh --dmg → também cria build.noindex/Lumen-$VERSION.dmg (arrastar para Aplicações)
if [ "$1" = "--dmg" ] || [ "$2" = "--dmg" ]; then
  STAGE=build.noindex/dmg-stage
  rm -rf "$STAGE" "build.noindex/Lumen-$VERSION.dmg"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Aplicações"
  hdiutil create -volname "Lumen $VERSION" -srcfolder "$STAGE" -ov -format UDZO "build.noindex/Lumen-$VERSION.dmg" >/dev/null
  rm -rf "$STAGE"
  echo "DMG: build.noindex/Lumen-$VERSION.dmg"
fi
