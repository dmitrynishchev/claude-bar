#!/usr/bin/env bash
# Готовит релиз с автообновлением: проставляет версию, собирает .app+DMG, подписывает DMG
# ключом EdDSA из Keychain и генерит appcast.xml, который тянет Sparkle (SUFeedURL).
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:?использование: ./release.sh <version>, напр. ./release.sh 1.1.0}"
TAG="v$VERSION"
REPO="dmitrynishchev/claude-bar"
DL="https://github.com/$REPO/releases/download/$TAG/ClaudeBar.dmg"

echo "→ версия $VERSION в Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" Resources/Info.plist
plutil -replace CFBundleVersion -string "$VERSION" Resources/Info.plist

echo "→ сборка .app + .dmg"
# build-app.sh явно: build-dmg.sh пересобирает .app только если его нет, а после бампа
# версии нужна ГАРАНТИРОВАННО свежая сборка, иначе в DMG уедет старая версия.
./build-app.sh >/dev/null
./build-dmg.sh >/dev/null

echo "→ подпись DMG ключом EdDSA"
SIGN="$(find .build -type f -name sign_update -path '*[Ss]parkle*' | head -1)"
SIG_ATTRS="$("$SIGN" ClaudeBar.dmg)"   # → sparkle:edSignature="..." length="..."

echo "→ генерация appcast.xml"
# ponytail: один <item> = текущая версия (без истории и дельт). Sparkle сравнит его с
# версией установленного .app и предложит апдейт, если новее. История/дельты — если понадобятся.
PUBDATE="$(LC_ALL=C date -u +'%a, %d %b %Y %H:%M:%S +0000')"
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>ClaudeBar</title>
    <item>
      <title>Версия $VERSION</title>
      <sparkle:version>$VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <pubDate>$PUBDATE</pubDate>
      <enclosure url="$DL" type="application/octet-stream" $SIG_ATTRS />
    </item>
  </channel>
</rss>
XML

xmllint --noout appcast.xml   # sanity: XML валиден

echo
echo "✓ ClaudeBar.dmg и appcast.xml готовы для $TAG"
echo "Опубликуй (два шага):"
echo "  1) gh release create $TAG ClaudeBar.dmg --title \"ClaudeBar $VERSION\" --notes \"...\""
echo "  2) git add appcast.xml Resources/Info.plist && git commit -m \"Release $VERSION\" && git push"
echo "     appcast.xml обязан лежать в ветке main — именно его тянет SUFeedURL."
