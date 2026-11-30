# VadoGram

Неофициальный клиент Telegram для iPhone от VADROP.

- Канал: https://t.me/VadoGram
- Связь с разработчиком: https://t.me/vadr0p
- Ставится рядом с обычным Telegram (bundle id `app.vadrop.vadogram`).
- Приложение общается только с серверами Telegram, без сторонних серверов.
- Настройки мода: **Настройки → VadoGram**.

## Сборка

Каждый push в ветку `main` собирает IPA на GitHub Actions (`.github/workflows/build-ipa.yml`)
и публикует его в Releases. Запасной вариант: Codemagic (`codemagic.yaml`).
Для сборки нужны секреты репозитория `TELEGRAM_API_ID` и `TELEGRAM_API_HASH` (свои, с my.telegram.org).

## Основа и авторы

VadoGram построен на открытом коде, спасибо авторам:

- [Telegram iOS](https://github.com/TelegramMessenger/Telegram-iOS) — Telegram FZ-LLC.
- [Swiftgram](https://github.com/Swiftgram/Telegram-iOS) — основа мода.
- [BananaGram](https://github.com/decoder-dev/Telegram-iOS) — decoder-dev.
- [Swiftgram Mod](https://github.com/Geko121/swiftgram-mod) — Geko121.
- AyuGram iOS — mapix; Bark (сервер уведомлений) — cwxiaos/bark-worker.

## Лицензия

GPL-2.0, как у Telegram iOS. Лицензии сторонних компонентов лежат рядом с их кодом.
