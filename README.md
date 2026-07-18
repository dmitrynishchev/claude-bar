# ClaudeBar

Приложение в строке меню macOS, которое показывает **реальные лимиты подписки Claude**
(те же цифры, что `/usage` в Claude Code) и активные сессии Claude Code.

## Установка

1. Скачай `ClaudeBar.dmg` из [Releases](../../releases).
2. Открой `.dmg` и перетащи **ClaudeBar** в папку **Applications**.
3. Запусти ClaudeBar из Программ. Приложение живёт в строке меню (без иконки в Dock).

### Первый запуск: «Apple не может проверить приложение»

ClaudeBar подписан ad-hoc (без платного аккаунта разработчика Apple), поэтому при
первом открытии скачанного приложения macOS покажет предупреждение Gatekeeper. Это
нормально — обойти нужно **один раз**:

- **System Settings → Privacy & Security**, пролистай вниз до сообщения про ClaudeBar
  и нажми **«Open Anyway»**. Подтверди — дальше приложение открывается как обычное.

Либо одной командой в Терминале:

```bash
xattr -dr com.apple.quarantine /Applications/ClaudeBar.app
```

## Обновления

Приложение обновляется само через [Sparkle](https://sparkle-project.org): раз в сутки проверяет наличие новой версии в фоне, а вручную — пункт **«Check for updates»** в поповере. Обновления Sparkle ставит без предупреждений — барьер Gatekeeper «Open Anyway» бывает только один раз, при самой первой установке из DMG.

## Сборка из исходников

```bash
./build-app.sh       # собирает ClaudeBar.app (universal, ad-hoc подпись, встроенный Sparkle)
./build-dmg.sh       # упаковывает .app в ClaudeBar.dmg для раздачи
./release.sh 1.1.0   # выпуск: версия + DMG + подпись EdDSA + appcast.xml
```

`build-dmg.sh` сам вызовет `build-app.sh`, если `.app` ещё не собран. После `release.sh`
залей `ClaudeBar.dmg` в GitHub Release с тегом `v1.1.0` и закоммить `appcast.xml` в `main`.
