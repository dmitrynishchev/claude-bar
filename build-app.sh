#!/bin/bash
# Собирает ClaudeBar.app: release-бинарь → бандл с Info.plist → ad-hoc подпись.
# Ad-hoc подпись (codesign -s -) обязательна: без неё UNUserNotificationCenter молчит.
set -euo pipefail
cd "$(dirname "$0")"

APP="ClaudeBar.app"
CONTENTS="$APP/Contents"

echo "→ swift build -c release"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/ClaudeBar"

echo "→ сборка бандла $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN" "$CONTENTS/MacOS/ClaudeBar"
cp Resources/Info.plist "$CONTENTS/Info.plist"

# Ресурсный бандл SwiftPM (иконка меню-бара). Кладём в Resources: его находит Bundle.module
# (через Bundle.main.resourceURL) и codesign корректно подписывает вложенный бандл.
BINDIR="$(dirname "$BIN")"
cp -R "$BINDIR"/ClaudeBar_ClaudeBar.bundle "$CONTENTS/Resources/" 2>/dev/null || true

# Иконка приложения (её же показывают уведомления): Resources/AppIcon.png (1024×1024) → .icns.
if [ -f Resources/AppIcon.png ]; then
  echo "→ генерация ClaudeBar.icns"
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z "$s" "$s" Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z "$((s*2))" "$((s*2))" Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/ClaudeBar.icns"
fi

echo "→ ad-hoc codesign"
codesign --force --deep --sign - "$APP"

echo "✓ готово: $APP"
echo "  запуск: open $APP   (или скопируй в /Applications)"
