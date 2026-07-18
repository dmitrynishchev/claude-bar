#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

APP="ClaudeBar.app"
DMG="ClaudeBar.dmg"
VOL="ClaudeBar"

# Собираем .app, если его ещё нет (build-app.sh делает ad-hoc подпись).
[ -d "$APP" ] || ./build-app.sh

echo "→ подготовка содержимого образа"
STAGE="$(mktemp -d)"
# ditto — правильный способ копировать бандл на macOS: сохраняет подпись и метаданные.
ditto "$APP" "$STAGE/$APP"
ln -s /Applications "$STAGE/Applications"   # чтобы перетащить иконку в Программы

echo "→ создание $DMG"
rm -f "$DMG"
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

rm -rf "$STAGE"
echo "✓ готово: $DMG"
echo "  раздавай этот файл — пользователь открывает .dmg и тащит ClaudeBar в Applications"
# ponytail: без кастомного фона и раскладки иконок (нужен flaky AppleScript+Finder). Работает как есть; попросишь — добавлю оформление.
