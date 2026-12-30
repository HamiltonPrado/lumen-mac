#!/bin/zsh
# Compila e empacota o Lumen.app (o identificador continua o antigo para manter a sessão e as definições)
#   ./build-app.sh          → build.noindex/Lumen.app       (release, sem código de teste)
#   ./build-app.sh --tests  → build.noindex/LumenTests.app  (debug, com LUMEN_TESTS e as variáveis TL_TEST_*)
set -e
cd "$(dirname "$0")"
VERSION=${LUMEN_VERSION:-3.9.12}     # versão que aparece na app e que o aviso de atualizações compara com o GitHub (no GitHub vem da tag)
BUILD=${LUMEN_BUILD:-27}
if [ "$1" = "--tests" ]; then CONF=debug; APP=build.noindex/LumenTests.app
else CONF=release; APP=build.noindex/Lumen.app; fi
# a app normal é universal (Apple Silicon e Intel); a de testes só para este Mac, que é mais rápido
if [ $CONF = release ]; then ARCHS=(--arch arm64 --arch x86_64); else ARCHS=(); fi
swift build -c $CONF $ARCHS
BIN="$(swift build -c $CONF $ARCHS --show-bin-path)/TubeLimpo"
mkdir -p build.noindex
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Lumen"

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
# traduções (português é a língua base; inglês, espanhol e francês em Localization/*.lproj)
cp -R Localization/*.lproj "$APP/Contents/Resources/"
# notas desta versão, para o cartão "Novidades" depois de atualizar
[ -f "release-notes/v$VERSION.md" ] && cp "release-notes/v$VERSION.md" "$APP/Contents/Resources/ReleaseNotes.md"
mkdir -p "$APP/Contents/Resources/pt-PT.lproj"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Lumen</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-PT</string>
  <key>CFBundleLocalizations</key><array><string>pt-PT</string><string>pt</string><string>en</string><string>es</string><string>fr</string></array>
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
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>Lumen</string>
    <key>CFBundleURLSchemes</key><array><string>lumen</string></array>
  </dict></array>
  <key>NSBonjourServices</key><array><string>_airplay._tcp</string><string>_googlecast._tcp</string></array>
</dict></plist>
PLIST
# runtime reforçado: o macOS não deixa outros programas injetarem código no Lumen nem ligarem-se a ele
# o iCloud (pasta Documentos) põe marcas nos ficheiros e a assinatura recusa-as: tirá-las só da app compilada
xattr -cr "$APP"
codesign --force --deep --options runtime --sign - "$APP"
echo "Pronto: $APP"

# ./build-app.sh --dmg → também cria build.noindex/Lumen-$VERSION.dmg com uma janela arranjada:
# fundo com seta (tools/dmg-background.swift), Lumen à esquerda e Aplicações à direita, ícone próprio.
if [ "$1" = "--dmg" ] || [ "$2" = "--dmg" ]; then
  DMG="build.noindex/Lumen-$VERSION.dmg"
  TMP=build.noindex/dmg-rw.dmg
  STAGE=build.noindex/dmg-stage
  VOL="Lumen $VERSION"
  rm -rf "$STAGE" "$DMG" "$TMP"
  mkdir -p "$STAGE/.background"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Aplicações"
  swift tools/dmg-background.swift "$STAGE/.background/bg1.png" 1
  swift tools/dmg-background.swift "$STAGE/.background/bg2.png" 2
  tiffutil -cathidpicheck "$STAGE/.background/bg1.png" "$STAGE/.background/bg2.png" -out "$STAGE/.background/fundo.tiff" >/dev/null
  rm "$STAGE/.background/bg1.png" "$STAGE/.background/bg2.png"
  cp build.noindex/AppIcon.icns "$STAGE/.VolumeIcon.icns"

  # imagem gravável para arranjar a janela no Finder; depois comprime-se
  [ -d "/Volumes/$VOL" ] && hdiutil detach "/Volumes/$VOL" -force >/dev/null 2>&1 || true
  hdiutil create -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$TMP" >/dev/null
  hdiutil attach "$TMP" -readwrite -noverify -noautoopen >/dev/null
  SetFile -a C "/Volumes/$VOL" 2>/dev/null || true          # usar o .VolumeIcon.icns
  # o Finder às vezes ainda não "vê" o disco: tenta até 3 vezes
  arrange() { osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOL"
    open
    delay 2   -- o Finder precisa de um momento para "ver" o conteúdo do disco
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 860, 568}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    -- a pasta escondida do fundo às vezes demora a aparecer ao Finder: tenta durante uns segundos
    set done to false
    repeat with k from 1 to 20
      try
        set background picture of opts to file ".background:fundo.tiff"
        set done to true
      on error
        try
          set background picture of opts to (file "fundo.tiff" of folder ".background" of disk "$VOL")
          set done to true
        end try
      end try
      if done then exit repeat
      delay 1
    end repeat
    if not done then error "fundo do instalador não encontrado"
    set position of item "Lumen.app" of container window to {165, 180}
    set position of item "Aplicações" of container window to {495, 180}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
  }
  for i in 1 2 3; do arrange && break; echo "  (o Finder não respondeu, nova tentativa $i)"; sleep 3; done
  sync
  hdiutil detach "/Volumes/$VOL" >/dev/null
  hdiutil convert "$TMP" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
  rm -rf "$STAGE" "$TMP"
  echo "DMG: $DMG"
fi
