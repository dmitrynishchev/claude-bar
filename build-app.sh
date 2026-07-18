#!/bin/bash
# Собирает ClaudeBar.app: release-бинарь → бандл с Info.plist → ad-hoc подпись.
# Ad-hoc подпись (codesign -s -) обязательна: без неё UNUserNotificationCenter молчит.
set -euo pipefail
cd "$(dirname "$0")"

APP="ClaudeBar.app"
CONTENTS="$APP/Contents"

# Универсальный бинарь (Apple Silicon + Intel), чтобы .app работал на любых маках.
ARCHS="--arch arm64 --arch x86_64"
# rpath, чтобы бинарь нашёл встроенный Sparkle.framework в Contents/Frameworks.
RPATH="-Xlinker -rpath -Xlinker @executable_path/../Frameworks"
echo "→ swift build -c release (universal: arm64 + x86_64)"
swift build -c release $ARCHS $RPATH
BIN="$(swift build -c release $ARCHS --show-bin-path)/ClaudeBar"

echo "→ сборка бандла $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN" "$CONTENTS/MacOS/ClaudeBar"
cp Resources/Info.plist "$CONTENTS/Info.plist"

# Ресурсный бандл SwiftPM (иконка меню-бара). Кладём в Resources: его находит Bundle.module
# (через Bundle.main.resourceURL) и codesign корректно подписывает вложенный бандл.
BINDIR="$(dirname "$BIN")"
cp -R "$BINDIR"/ClaudeBar_ClaudeBar.bundle "$CONTENTS/Resources/" 2>/dev/null || true

# Sparkle.framework (автообновления). ditto сохраняет симлинки Versions/ и уже-готовую
# ad-hoc подпись фреймворка и его XPC — их пересобирать нельзя.
echo "→ встраивание Sparkle.framework"
FW="$(find .build -type d -name Sparkle.framework -path '*macos-arm64_x86_64*' | head -1)"
mkdir -p "$CONTENTS/Frameworks"
ditto "$FW" "$CONTENTS/Frameworks/Sparkle.framework"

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

# БЕЗ --deep: Sparkle.framework и его XPC уже корректно ad-hoc подписаны, --deep пересобрал
# бы их подписи и снёс entitlements XPC (ломает обновление). Подпись бандла запечатывает
# вложенный фреймворк по ссылке. Плюс без -o runtime — иначе Library Validation не даёт
# грузить ad-hoc фреймворк без Team ID.
echo "→ ad-hoc codesign (без --deep)"
codesign --force --sign - "$APP"

echo "✓ готово: $APP"
echo "  запуск: open $APP   (или скопируй в /Applications)"
