# Свой сервер уведомлений VadoGram (Cloudflare, бесплатно)

Это свой сервер Bark плюс приёмник пушей Telegram для VadoGram. С ним уведомления идут так: Telegram → твой сервер в Cloudflare → Apple → приложение Bark на iPhone. Чужих серверов в цепочке нет. Сервер хранит привязку ключа Bark к твоему iPhone и два дня держит зашифрованные копии сообщений из уведомлений: если сообщение удалят, пока VGram закрыт, VGram заберёт копию в «Удалённые и изменённые». Открыть копии может только твой VGram. Логи выключены.

Можно развернуть и без кнопки: добавь в репозиторий секреты `CLOUDFLARE_API_TOKEN` и `CLOUDFLARE_ACCOUNT_ID` и запусти в GitHub **Actions → Deploy VGram notification server → Run workflow**. Адрес сервера появится в итогах запуска.

Код: `main.js` — это [Bark-Worker](https://github.com/cwxiaos/bark-worker) (GPL-3.0) и маршрут `/vadogram/` для пушей Telegram. Терминал не нужен.

## 1. Развернуть сервер

Нужен бесплатный аккаунт Cloudflare (https://dash.cloudflare.com/sign-up) и аккаунт GitHub.

1. Открой кнопку развёртывания:
   https://deploy.workers.cloudflare.com/?url=https://github.com/vadrop/VGRAM/tree/dev/bark/server
2. Войди в Cloudflare и подключи GitHub, когда попросит.
3. Имя проекта оставь `vadogram-bark`, база данных `vadogram-bark` создастся сама. Нажми **Create and deploy**.
4. Через минуту появится адрес вида `https://vadogram-bark.ИМЯ.workers.dev`. Это адрес твоего сервера, скопируй его.
5. Проверь: открой адрес в браузере. Если видишь ответ сервера, а не ошибку, всё работает.

Если кнопка не сработала, можно вручную через панель Cloudflare:
1. **Storage & Databases → D1 → Create** → имя `vadogram-bark`.
2. **Workers & Pages → Create → Start with Hello World** → имя `vadogram-bark` → **Deploy**.
3. **Edit code**: удали всё и вставь содержимое `main.js` из этой папки (на GitHub открой файл → **Raw** → выдели всё и скопируй) → **Deploy**.
4. В воркере **Settings → Bindings → Add → D1 database**: имя переменной `database`, база `vadogram-bark` → **Deploy**.

## 2. Подключить Bark на iPhone

1. Поставь **Bark** из App Store: https://apps.apple.com/app/id1403753865 и разреши уведомления.
2. В Bark открой список серверов (значок облака вверху) → **+** → вставь адрес своего сервера (`https://vadogram-bark.ИМЯ.workers.dev`).
3. Bark зарегистрируется на твоём сервере и покажет адрес с новым ключом. Скопируй его.

Если `workers.dev` не открывается из твоей сети, включи VPN на время шага 2: дальше Telegram сам ходит к серверу.

## 3. Вписать в VadoGram

1. **Настройки → Swiftgram → VadoGram → Уведомления через Bark**.
2. **«Сервер»**: адрес твоего сервера.
3. **«Ключ Bark»**: адрес, который скопировал в Bark (VadoGram сам найдёт ключ).
4. Включи **«Уведомления через Bark»**, нажми **«Проверить уведомление»**.

## Для других пользователей VadoGram

Твой сервер подходит и другим: они вписывают в VadoGram адрес твоего сервера и свой обычный ключ из Bark. Их уведомления пойдут через твой сервер и общий сервер Bark (`api.day.app`). Советуй им включить «Скрывать текст сообщений», если не хотят, чтобы текст проходил через эти серверы.

Когда все свои устройства подключены, можно запретить регистрацию новых устройств на своём сервере: в воркере **Settings → Variables** поставь `ALLOW_NEW_DEVICE` = `false`. Пуши другим пользователям через `api.day.app` это не отключит.
