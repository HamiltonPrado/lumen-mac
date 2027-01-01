#!/bin/zsh
# Assina e publica uma versão que o GitHub compilou e deixou em rascunho:  ./tools/publish-release.sh v3.9.17
# A chave está no Porta-chaves deste Mac (tools/sign-update.swift). Sem a assinatura, o Lumen não oferece a atualização.
set -e
cd "$(dirname "$0")/.."
TAG=$1 REPO=HamiltonPrado/lumen-mac DMG="Lumen-${1#v}.dmg"
[[ "$TAG" =~ '^v[0-9]+(\.[0-9]+)+$' ]] || { echo "Uso: $0 vX.Y"; exit 1; }
# a tag no GitHub tem de ser a deste Mac: se alguém a mudou lá, não se assina
[ "$(git rev-parse "$TAG^{commit}")" = "$(gh api "repos/$REPO/commits/$TAG" --jq .sha)" ] || { echo "A tag $TAG no GitHub não é a deste Mac."; exit 1; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/lumen-sign.XXXXXX")
gh release download "$TAG" -R $REPO -p "$DMG" -D "$WORK"
mkdir "$WORK/disco"
hdiutil attach "$WORK/$DMG" -nobrowse -noautoopen -readonly -mountpoint "$WORK/disco" >/dev/null
trap 'hdiutil detach "$WORK/disco" -force >/dev/null 2>&1' EXIT
APP="$WORK/disco/Lumen.app"
codesign --verify --deep --strict "$APP"
[ "$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")" = "${TAG#v}" ] || { echo "O DMG não é a versão ${TAG#v}."; exit 1; }
swift tools/sign-update.swift assinar "$WORK/$DMG"
gh release upload "$TAG" "$WORK/$DMG.sig" -R $REPO --clobber
gh release edit "$TAG" -R $REPO --draft=false --latest >/dev/null
echo "Publicada: $TAG (assinada)"
