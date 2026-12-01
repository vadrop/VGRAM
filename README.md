# VadoGram

Неофициальный клиент Telegram для iPhone от VADROP.

- Основа: [Swiftgram](https://github.com/Swiftgram/Telegram-iOS) (Telegram iOS 13.2.x).
- Моды (из [Swiftgram Mod](https://github.com/Geko121/swiftgram-mod), перенесены на 13.2): режим призрака, сохранение удалённых сообщений с журналом, история правок, одноразовые медиа без отметки о просмотре, снятие запрета на сохранение, скрытие заблокированных.
- Сервер Swiftgram отключён: приложение общается только с Telegram.
- Ставится рядом с обычным Telegram (bundle id `app.vadrop.vgram`).

Сборка: каждый push в ветку `vadogram` собирает IPA на GitHub Actions и публикует его в Releases.
Настройки модов: **Настройки → Swiftgram**.

Лицензия GPL-2.0, как у Telegram iOS.
