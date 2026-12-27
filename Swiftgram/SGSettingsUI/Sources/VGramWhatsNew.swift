import Foundation
import UIKit
import Display
import AccountContext
import PresentationDataUtils
import SGStrings
import TelegramPresentationData
import SGSimpleSettings

// MARK: VGRAM — local changelog, available only when the user opens it.
private struct VGWhatsNewEntry {
    let sinceBuild: Int
    let ru: String
    let en: String
}

private let vgWhatsNewEntries: [VGWhatsNewEntry] = [
    VGWhatsNewEntry(sinceBuild: 4108, ru: """
• Вернули подсветку при нажатии во всём меню VGRAM. Кнопки, строки настроек и элементы выбора кратко выделяются цветом текущей темы, не дожидаясь второго тапа. Удержание по-прежнему раскрывает описание.
""", en: """
• Restored touch-down highlights throughout VGRAM settings. Buttons, rows and selection controls briefly highlight using the current theme, without waiting for a second tap. Holding a row still reveals its description.
"""),
    VGWhatsNewEntry(sinceBuild: 4107, ru: """
• Возврат основной иконки VGRAM и отображение выбранного призрака теперь учитывают подтверждённую системную иконку. При обновлении устаревшая иконка восстанавливается при первом активном запуске, если iOS разрешает смену.
• Один тап сразу выполняет действие, удержание раскрывает описание. Избранное — отдельная звезда в описании.
• В «Слушать вместе» сначала показаны плейлисты, ниже песни; выбранный плейлист отправляется целиком в исходном порядке.
• Ссылка на официальный канал называется «Обновления VGRAM».
""", en: """
• Restore the VGRAM default and show the selected icon from the confirmed system choice. Legacy icons are repaired on the first active launch after upgrading if iOS permits the change.
• A single tap acts immediately. Hold to reveal the description; use the separate star to pin that setting.
• Listen Together shows playlists above tracks; invite with the selected playlist in its original order.
• The official channel link is now called VGRAM Updates.
"""),
    VGWhatsNewEntry(sinceBuild: 4106, ru: """
• Все иконки VGRAM заменены: семь новых белых призраков на чёрном фоне. Если раньше был выбран вариант на белом фоне, при обновлении сохраняется персонаж с новым оформлением.
""", en: """
• VGRAM has seven all-new white ghost icons on black backgrounds. If a previous white-background icon was selected, upgrading keeps its character with the new artwork.
"""),
    VGWhatsNewEntry(sinceBuild: 4103, ru: """
• На экране «Домой» по умолчанию теперь белый призрак на чёрном фоне. В коллекции все 14 иконок: семь персонажей, каждый в двух цветах.
• Строки настроек стали компактнее. Один тап выполняет действие или открывает раздел, двойной показывает описание.
• Изменения в «Темах VGRAM» применяются автоматически, без отдельной кнопки.
• «Невидимка» и «Темы» находятся в группе «Чаты», иконки приложения в «Оформлении». Меню запоминает свёрнутые группы.
• В режиме «Спрятать функции мода» можно выбрать, какие элементы оставить видимыми. Остальные настройки не сбрасываются.
• Совместное прослушивание: оба участника должны использовать VGRAM. Виджет сворачивается в перемещаемое компактное окно; завершить сеанс можно из виджета и музыкального плеера.
• Невидимка по расписанию: выбери время, дни недели и нужные функции. Расписание учитывает местное время; можно вернуться к ручному режиму.
• Новости и сборки теперь отслеживаются в официальном Telegram-канале VGRAM; канал можно открыть прямо из меню. Подписка только по желанию.
• Очистка истории поиска музыки теперь в меню фильтров справа от поиска.
• Поиск песен в Apple Music, Яндекс Музыке, Spotify и SoundCloud из меню текста. Сервисы открываются отдельно; текст из них не импортируется.
• Dynamic Island обновляет строку вместе с воспроизведением; если строка недоступна, видно название трека.
""", en: """
• The default Home Screen icon is the white ghost on black. All seven characters are available in both colours, for 14 icons in total.
• Settings rows are more compact. Tap once to open a section or perform its action, double-tap for its description.
• VGRAM theme edits apply automatically, without an Apply button.
• Ghost Mode and Themes now live under Chats, and App Icon under Appearance. Collapsed groups stay collapsed when you return.
• Choose which elements remain visible when mod controls are hidden. Your other preferences are preserved.
• Listen Together requires VGRAM on both devices. Collapse its widget to a draggable compact player, and end the session from the widget or full music player.
• Schedule Ghost Mode by local time and weekdays, choose which existing settings are included, and return to manual mode whenever you want.
• News and builds now come from the official VGRAM Telegram channel. Open it from the menu, and subscribe only if you choose to.
• Clear music search history directly from the filter menu beside Search.
• Open a track in Apple Music, Yandex Music, Spotify or SoundCloud directly from the lyrics menu. These links do not import lyrics.
• Dynamic Island follows playback and falls back to the track title when a current lyric line is unavailable.
"""),
    VGWhatsNewEntry(sinceBuild: 4099, ru: """
• В «Иконке приложения» можно выбрать одну из восьми чёрно-белых иконок VGRAM.
• «Удаления и правки» учитывают беззвучный режим чатов. Уведомления можно настроить отдельно от сохранения.
• Журнал открывается как переписка. В профиле контакта или канала есть переход к удалённым сообщениям.
• В плеере появились кнопки перемешивания и повтора очереди или песни. Тексты и история поиска сохраняются на устройстве.
• В обновлённых настройках открой «Темы» и выбери AMOLED для чёрного фона.
""", en: """
• Choose from eight new black and white VGRAM app icons.
• Edit and deletion alerts respect muted chats. You can change this separately from journal storage.
• Open the journal as a conversation or view deleted messages from a contact or channel profile.
• Shuffle, repeat the queue or repeat one song in the player. Lyrics and search history stay on this device.
• Select AMOLED in the redesigned theme settings for a black background.
"""),
    VGWhatsNewEntry(sinceBuild: 4097, ru: """
• Открой «…» в плеере, чтобы добавить песню в существующий или новый плейлист.
• В плейлисте нажми «Добавить песни». Выбери треки в медиатеке или через поиск и нажми «Готово».
• В плавающем плеере видны обложка, имя и аватарка второго слушателя. При подключении появится подтверждение.
• «Слушать вместе» теперь есть на главном экране музыки, в списке плейлистов и в меню песни.
""", en: """
• Open the player’s More menu to add the current song to a new or existing playlist.
• Tap Add songs inside a playlist, pick tracks from your library or search, then tap Done.
• The floating player shows album art, the other listener’s name and avatar, and a confirmation when they join.
• Start Listen together from Music, Playlists or the current song’s menu.
"""),
    VGWhatsNewEntry(sinceBuild: 4095, ru: """
• Открой плейлист и нажми «Слушать вместе». Выбери контакт, чтобы пригласить его без ссылки. Обоим нужна обновлённая версия VGRAM.
• Плавающий плеер остаётся поверх чатов. В очереди видны аватарки тех, кто добавил песни. Можно поставить трек следующим, добавить плейлист или убрать песню из очереди.
• Состояние свёрнутых групп в настройках сохраняется.
""", en: """
• Choose Listen together inside a playlist and invite a contact. Both listeners need the updated VGRAM.
• Keep the floating player over chats, see who added each song, play next, add playlists or remove songs.
• Settings remember collapsed groups.
"""),
    VGWhatsNewEntry(sinceBuild: 4092, ru: """
• «Музыка» → меню песни → «Играть следующую» или «Слушать вместе».
• Зажми песню или видео в личке или группе и отправь приглашение. Другие участники зажимают его и выбирают «Присоединиться». Пауза и перемотка общие.
• Избранные настройки доступны под поиском. Скорость и наборы цветов открываются на отдельном экране.
""", en: """
• Choose Play next or Listen together from the song menu.
• Hold a track or video in a chat to send an invite. Others can hold the invitation and choose Join. Pause and seek together.
• Find favorite settings below search. Speed and color presets open on their own screen.
"""),
    VGWhatsNewEntry(sinceBuild: 4005, ru: """
• «Спам»: удержи кнопку отправки или стикер — отправка много раз, можно остановить, продолжает в фоне
• Обои темы VGRAM: крупнее шрифт без засечек, фон приглушённее
• Эквалайзер в «Музыке» и для голосовых, с проверкой голоса
• Журнал удалённых: аватарки и удалённые истории (включаются в настройках)
• «Музыка»: избранное и плейлисты больше не пустые, кнопка «Скачать», «Изменить песню» (название, исполнитель, обложка)
• Тексты песен: поиск на русском и латиницей, подгонка времени под пение, заливка слов во всех песнях, распознавание слов на телефоне, если текст не нашёлся
• @all или @все в группе отмечает всех участников
• Включённые переключатели зелёные, стрелка отправки контрастная
• Проверка безопасности: записи звонков и журнал аватарок не уходят в копию iCloud
""", en: """
• Spam: hold the send button or a sticker to send many times, with stop, keeps going in the background
• VGRAM theme wallpapers: bigger sans-serif text, calmer background
• Equalizer in Music and for voice messages, with a voice check
• Deleted log: avatars and deleted stories (turn on in settings)
• Music: favourites and playlists no longer empty, Download, Edit song (title, artist, cover)
• Lyrics: search in Cyrillic and Latin, timing fitted to the singing, word fill in every song, on-phone recognition when no lyrics are found
• @all in a group mentions every member
• Switches are green when on, the send arrow has contrast
• Security pass: call recordings and the avatar log stay out of iCloud backups
"""),
    VGWhatsNewEntry(sinceBuild: 4022, ru: vgWhatsNew4022ru, en: vgWhatsNew4022en),
    VGWhatsNewEntry(sinceBuild: 4035, ru: """
• Экспорт сообщений картинкой: твои сообщения теперь в своём пузыре, а не прозрачные
""", en: """
• Messages as a picture: your own messages now have their bubble instead of being see-through
"""),
    VGWhatsNewEntry(sinceBuild: 4036, ru: """
• Экспорт чата за период: в «Экспортировать чат» → «Период» выбери «Сегодня», «Вчера», последние 7 или 30 дней или свой период с датой и временем «с … по …»
• Экспорт в PDF: выделенные сообщения — «PDF-файлом, как в чате» (с пузырями и обоями, по страницам), чат целиком — «PDF-файлом» текстом
""", en: """
• Chat export for a period: Export chat → Period → Today, Yesterday, the last 7 or 30 days, or your own from … to … with date and time
• Export to PDF: picked messages as a PDF like in the chat (bubbles and wallpaper, in pages), the whole chat as a text PDF
"""),
    VGWhatsNewEntry(sinceBuild: 4038, ru: """
• Экспорт чата как в чате: «Как в чате — PDF» или «Как в чате — скриншоты», в качестве экрана, с пузырями и обоями
• «Удалить за период» в меню чата (⋯): сегодня, вчера, 7 или 30 дней или свой период
• «Спам» больше не останавливается после 5 сообщений
• Если включено «Спрятать следы мода», VGRAM открывается из скрытых настроек Telegram (10 нажатий на «Настройки»), там же переключатель показа VGRAM
• Призрак: чат читается, когда ты ставишь реакцию или отвечаешь
• «Удалить бесследно» и для чужих сообщений, сразу под «Удалить»
• Кружки по умолчанию не повторяются, повтор включается переключателем
• Скрытый текст (спойлер) можно выбрать стилем текста по умолчанию
• После выхода из настроек мода подсказка перезапустить VGRAM
• Клавиатура закрывается при выходе из чата
• Поле ввода — обычного размера, даже при крупном шрифте чата
• Обои с надписью VGRAM только на темах VGRAM, классические темы Telegram не меняются
• Удалённая история в чате отмечается цитатой
• Смена иконки: повторная попытка и текст ошибки от iOS, если не вышло
• Из меню удержания вкладки «Чаты» убрано «Настроить папки», из меню сообщения — «Send Logs»
""", en: """
• Chat export that looks like the chat: As in the chat — PDF, or As in the chat — screenshots, at screen quality with bubbles and wallpaper
• Delete for a period in the chat menu (⋯): today, yesterday, 7 or 30 days or your own period
• Spam no longer stops after 5 messages
• With Hide mod traces on, VGRAM opens from Telegram's hidden settings (tap Settings 10 times), with a switch to show VGRAM
• Ghost: the chat is read when you react or reply
• Delete without a trace for other people's messages too, right under Delete
• Round videos don't loop by default, a switch turns looping on
• Hidden text (spoiler) as the default text style
• A restart hint after leaving the mod settings
• The keyboard closes when you leave a chat
• The input field keeps the normal size even with large chat text
• The VGRAM lettered wallpaper only on VGRAM themes, Telegram's classic themes stay unchanged
• A deleted story in the chat is marked as a quote
• Changing the icon: a second try and the iOS error text if it fails
• Edit folders removed from the Chats tab hold menu, Send Logs from the message menu
"""),
    VGWhatsNewEntry(sinceBuild: 4039, ru: """
• «Напоминания» как в iOS: умные списки «Сегодня», «Запланировано», «Все», «С флажком», «Выполнено», свои списки с цветом, дата и время, флажок, приоритет, заметки к напоминанию
• Новые «Заметки» как в iOS: папки, закреп, поиск, чек-листы, первая строка — заголовок; «В заметки» в меню сообщения
• «Заметки», «Напоминания», «Spotify» и «Новости» можно добавить в нижнюю панель или убрать, порядок вкладок меняется (настройки VGRAM → «Вкладки»)
• «Спрятать следы мода» в настройках: прячет кнопку призрака, вкладку «Музыка», пункты мода в меню чатов, сообщений и профиля — вид как в обычном Telegram
• Призрак: новый пункт «↳ и при реакции» под «Читать чат при ответе»
• Текст песни заполняется по словам, в паузах — «•••»
• Экспорт в PDF: пузыри читаются как в чате — свои и чужие с нормальным контрастом, с цитатой ответа
• Журнал удалённых: только чаты текущего аккаунта, разделы «Личные», «Группы», «Каналы», «Секретные чаты», выбор нескольких сообщений для удаления, выбор чатов проведением пальцем по галочкам вниз
• Удалённые сообщения в журнале не стираются очисткой кэша
• «Экспорт чата» в профиле собеседника
• Музыка: в горизонтальном положении плейлисты листаются вниз; «Выбрать» в списке песен — несколько песен сразу в плейлист, скачать или убрать
• Кружки и голосовые без повтора: доиграл — остановился и закрылся, следующее само не включается (повтор кружков — переключателем)
• Длинные кружки без лимита в минуту: записывай с паузами, смотри всю запись, при отправке она делится на кружки по минуте и уходит вся
• Поле ввода больше не прыгает при входе в чат
• Клавиатура убирается, когда открываешь выбор фото и файлов, листаешь фото или листаешь чат пальцем
• Время прочтения сообщения — с секундами (в меню сообщения, если собеседник не скрыл время прочтения)
""", en: """
• Reminders like on iOS: smart lists Today, Scheduled, All, Flagged, Completed, your own coloured lists, date and time, flag, priority and notes
• New Notes like on iOS: folders, pinning, search, checklists, the first line is the title; To notes in the message menu
• Notes, Reminders, Spotify and News can be added to the bottom bar or removed, and the tab order can be changed (VGRAM settings → Tabs)
• Hide mod traces in settings: hides the ghost button, the Music tab and the mod items in chat, message and profile menus so it looks like plain Telegram
• Ghost: a new "↳ and on a reaction" item under Read the chat on reply
• Song lyrics fill word by word, with "•••" in the pauses
• Export to PDF: bubbles are readable like in the chat, your own and incoming, with the reply quote
• Deleted log: only the current account's chats, sections Private, Groups, Channels, Secret chats, pick several messages to delete, pick chats by dragging down over the checkmarks
• Deleted messages in the log survive clearing the cache
• Export chat in the other person's profile
• Music: in landscape the playlists scroll down; Select in the song list adds several songs to a playlist, downloads or removes them
• Round videos and voice messages don't replay: when one ends it stops and closes, the next one doesn't start by itself (looping rounds is a switch)
• Long round videos without the one-minute limit: record with pauses, review the whole recording, and on Send it is split into one-minute rounds and all of them go
• The input field no longer jumps when you open a chat
• The keyboard goes away when you open the photo and file picker, scroll the photos or scroll the chat with your finger
• The read time of a message shows seconds (in the message menu, unless the other person hides read times)
"""),
    VGWhatsNewEntry(sinceBuild: 4043, ru: """
• «Изменить локально»: скрыть сообщение (вернуть — ⋯ чата → «Показать скрытые»), добавить ниже сообщение от себя или от собеседника, сделать любое сообщение звонком (пропущенный, отклонённый, с длительностью, видеозвонок)
• «Изменить локально» работает в альбомах: «Заменить весь альбом» — выбери сразу несколько фото и видео
• Замена на кружок становится кружком (раньше оставалась видео с подписью), кружок из галереи можно двигать
• «Импорт чата» в ⋯ чата и профиля: удалённые сообщения из выгрузки встают на свои места
• Если выгнали или забанили в канале или группе, чат и всё загруженное остаются; удалённый собеседником секретный чат тоже остаётся (при включённом сохранении удалённого)
• Чат открывается обычным сдвигом, а не карточкой, которая секунду растёт вместе с полем ввода
• Кружки больше не крутятся заново: с выключенным «Повторять кружок» кружок в чате не играет сам по кругу, а после прослушивания останавливается
• Призрак: «записывает голосовое» и «записывает кружок» не отправляются
• Призрак: «Не отмечать прочитанным» больше не отдельный переключатель — включается и выключается вместе с режимом призрака
• Музыка: «Поделиться плейлистом» — название и все песни в выбранный чат
• «Спрятать следы мода» — только в настройках, кнопки ≡ больше нет, при включении показывается, как вернуть мод (10 нажатий на «Настройки»); вкладка «Новости» тоже прячется
• Напоминания и Заметки: не залезают под часы и Dynamic Island, отступы как в iOS, на языке Telegram
• Метки «Удалённая история» / «Истёкшая история» на языке Telegram
""", en: """
• Edit locally: hide a message (bring it back: chat ⋯ → Show hidden), add a message below from you or from them, turn any message into a call (missed, declined, with a length, video call)
• Edit locally works in albums: Replace the whole album lets you pick several photos and videos at once
• Replacing with a round makes a round (it used to stay a video with a caption), a round from the gallery can be moved
• Import chat in the chat and profile ⋯: deleted messages from an export go back into their places
• Kicked or banned from a channel or group, the chat and what was loaded stay; a secret chat the other person deleted stays too (with keeping deleted messages on)
• A chat opens with the usual slide, not as a card that keeps growing with the input field for a second
• Rounds no longer start over: with Repeat round off a round in the chat doesn't loop by itself and stops after you've played it
• Ghost: "recording a voice message" and "recording a round" are not sent
• Ghost: Don't mark as read is no longer a separate switch, it goes on and off with ghost mode
• Music: Share the playlist sends its name and all its songs to the chosen chat
• Hide mod traces is only in settings, no ≡ button, turning it on shows how to bring the mod back (tap Settings 10 times); the News tab is hidden too
• Reminders and Notes stay clear of the clock and the Dynamic Island, margins like on iOS, in Telegram's language
• The Deleted story / Expired story marks are in Telegram's language
"""),
    VGWhatsNewEntry(sinceBuild: 4048, ru: """
• Кружок, который посмотрел со звуком, больше не начинается заново: доиграл — остановился и закрылся (если «Повторять кружок» выключен)
""", en: """
• A round video you watched with sound no longer starts again: it plays to the end, stops and closes (with «Repeat round» off)
"""),
    VGWhatsNewEntry(sinceBuild: 4050, ru: """
• Субтитры к видео: в меню ⋯ видео «Субтитры» — речь распознаётся прямо на телефоне; «Субтитры с переводом» — сразу на языке Telegram
• Чужую историю можно показать своим фото или видео: ⋯ истории → «Заменить своим фото или видео» (видно только тебе), вернуть — «Вернуть историю»
• Музыка: совместный плейлист — ⋯ плейлиста → «Сделать совместным с чатом»: в плейлисте все песни из чата, добавленная песня уходит в чат
• Музыка: песня, найденная поиском, сохраняется в чате музыкального бота, а не в «Избранном»
• «Деньги» (GRAM): исправлен доступ кошелька к ключам в установке через Sideloadly — из-за него «Пополнить» и «Отправить» не работали
• Профиль в «Настройках» с подарками в стеклянных шарах, как в «Моём профиле»
• Плеер в горизонтали: кнопка караоке больше не наезжает на «⋯»
• Журнал удалённых: раздел «Сообщества»
• Пузыри подарков в шапке профиля рисуются реже — меньше нагрузка и нагрев
""", en: """
• Video subtitles: ⋯ on a video → Subtitles, recognised on the phone; Translated subtitles come in Telegram's language
• Someone's story can show your own photo or video: ⋯ on the story → Replace with my photo or video (only you see it), Restore story brings it back
• Music: joint playlist, ⋯ on a playlist → Make it joint with a chat: the playlist has every song from that chat, a song you add is sent there
• Music: a song found by search is kept in the music bot's chat, not in Saved Messages
• Wallet (GRAM): fixed the wallet's access to its keys in a Sideloadly install, which kept Add funds and Send from working
• The profile in Settings shows gifts in glass bubbles, like My Profile
• Landscape player: the karaoke button no longer covers the ⋯ button
• Deleted messages log: a Communities section
• The gift bubbles in the profile header redraw less often: less load and heat
"""),
    VGWhatsNewEntry(sinceBuild: 4070, ru: """
• Новый плеер с обложкой и винилом. Текст, очередь, караоке, вывод звука и вибрация собраны на одной панели.
• Подсветка слов учитывает время окончания вокала, паузы и скорость воспроизведения. Текст можно сдвигать с шагом 0,1 с.
• Исправлена загрузка текстов для разных записей с одинаковым названием и исполнителем.
""", en: """
• New record sleeve player with lyrics, queue, karaoke, audio output and haptics in one tray.
• Word highlights follow vocal end times, pauses and playback speed. Adjust timing in 0.1 second steps.
• Different recordings with the same title and artist now load their own lyrics.
"""),
    VGWhatsNewEntry(sinceBuild: 4069, ru: """
• Скрывать просмотр обычных и закреплённых историй можно прямо на главном экране VGRAM. Ответы и реакции видны автору.
• В начале меню теперь приватность и оформление. Темы открываются одним нажатием.
• В поиске появились быстрые переходы к настройкам. Исправили восстановление скрытого просмотра после сброса.
""", en: """
• Hide views of regular and pinned stories from the VGRAM home screen. Replies and reactions are still visible to the author.
• Privacy and appearance come first. Open themes with one tap.
• Jump to settings from search suggestions. Fixed restoring hidden story views after a reset.
"""),
    VGWhatsNewEntry(sinceBuild: 4068, ru: """
• Кнопка отправки больше не перекрашивается под тему VGRAM: она синяя, как в Telegram, со стрелкой белого цвета, в светлой и тёмной теме
• Поле ввода снова целиком как в Telegram 13.5, при любом размере текста
""", en: """
• The send button no longer takes the VGRAM theme's colour: it is Telegram's blue with a white arrow, in light and dark mode
• The input field is entirely Telegram 13.5's own again, at any text size
"""),
    VGWhatsNewEntry(sinceBuild: 4067, ru: """
• Поле ввода с увеличенным размером текста в чате больше не выше обычного: текст в поле обычного размера iOS, как в Telegram со стандартным размером, и кнопка отправки стоит по центру поля
• Исправление слова, подчёркнутого красным, и подсказки клавиатуры снова вставляются: поле больше не перезаписывается при каждой букве
""", en: """
• With a larger chat text size the input field is no longer taller than usual: its text keeps the standard iOS size, as in Telegram at the standard size, and the send button sits in the middle of the field
• Corrections of a word underlined in red and keyboard predictions go in again: the field is no longer rewritten at every letter
"""),
    VGWhatsNewEntry(sinceBuild: 4063, ru: """
• Поле ввода целиком оригинальное, из Telegram 13.5: само поле, кнопка отправки, кнопки записи голосового и кружка, скрепка и все значки. Все правки поля из прошлых сборок убраны
• Напоминания и Заметки: содержимое начинается под панелью с кнопками, а нижняя панель с «Напоминание» и новой заметкой стоит над нижними вкладками, а не под ними
• Кнопка «+» вверху: в Напоминаниях — новое напоминание, в Заметках — новая заметка
• Текст песен: слова слушают два «уха». Первое распознаёт, какие слова поются, второе слышит сам звук голоса: где слово начинается и где голос затихает. Слово подсвечивается с момента, когда его начинают петь, держится, пока его тянут, и замирает на вдохе. Песни, у которых слова уже были подогнаны, подгоняются заново при следующем открытии текста
• Чат с ботом: если бот удалил своё сообщение с кнопками, его клавиатура больше не застревает на экране
• Клавиатура всегда убирается нажатием или прокруткой чата: и обычная, и клавиатура бота с кнопками, которая выскакивала сразу после ответа бота и не убиралась (вернуть её — кнопка клавиатуры в поле ввода)
""", en: """
• The input field is entirely Telegram 13.5's own: the field, the send button, the voice and round message buttons, the paperclip and every icon. All earlier changes to the field are gone
• Reminders and Notes: the content starts under the bar with the buttons, and the bottom bar with New Reminder and new note sits above the tabs, not under them
• A + button at the top: a new reminder in Reminders, a new note in Notes
• Lyrics: two ears listen to the words. One hears which words are sung, the other hears the voice itself: where a word starts and where the voice falls away. A word lights up when it starts being sung, stays lit while it is held and stops at a breath. Songs whose words were fitted before are fitted again the next time their lyrics open
• Bot chats: when a bot deletes its message with buttons, its keyboard no longer gets stuck on the screen
• The keyboard always goes away with a tap or a scroll of the chat: the regular one and a bot's button keyboard that came up as soon as the bot answered and would not go away (the keyboard button in the field brings it back)
"""),
    VGWhatsNewEntry(sinceBuild: 4058, ru: """
• Напоминания и Заметки: большой заголовок опущен ниже, с отступом под панелью, как в iOS
• Клавиатура убирается, когда выходишь из чата свайпом сразу после отправки
• Удаление выбранных сообщений: вместо одного «Удалить» три кнопки — «Удалить у себя», «Удалить у обоих» (в группе «у всех») и «Удалить бесследно»
• Удалённый чат остаётся у тебя: если удалить чат свайпом (у себя или у обоих), Telegram удалит его, а на телефоне переписка останется целиком, каждое сообщение со значком «удалено». Удалить такой чат насовсем — удалить его ещё раз. Работает, когда включено сохранение удалённых сообщений
• Текст песен: подсветка больше не убегает вперёд на долгих нотах и передышках. Слова, которые телефон расслышал в песне, подсвечиваются ровно пока их поют, а в паузе подсветка стоит. Песня слушается частями, поэтому подсветка по словам появляется уже через несколько секунд после открытия текста. Где слова не расслышаны, подсветка растягивается до следующей строки, а не бежит в быстром темпе
""", en: """
• Reminders and Notes: the big title sits lower, with space under the bar, like iOS
• The keyboard goes away when you swipe out of a chat right after sending
• Deleting selected messages: three buttons instead of one, Delete for me, Delete for both (for everyone in a group) and Delete without a trace
• A deleted chat stays with you: delete a chat by swiping (for you or for both) and Telegram deletes it, but the whole conversation stays on the phone with every message marked deleted. Delete it again to remove it for good. Works when keeping deleted messages is on
• Lyrics: the highlight no longer runs ahead on held notes and breaths. Words the phone heard in the song stay lit exactly while they are sung, and the highlight waits through pauses. The song is heard in parts, so word timing starts a few seconds after the lyrics open. Where words weren't heard, the highlight stretches to the next line instead of racing ahead
"""),
    VGWhatsNewEntry(sinceBuild: 4055, ru: """
• Напоминания и Заметки: панель с «Назад» и «Изменить» теперь под часами и батареей на любом iPhone (с Dynamic Island и без), большой заголовок стоит над содержимым с отступом, первая строка и карточки больше не обрезаются; при прокрутке заголовок переезжает в панель, как в iOS
• Список напоминаний по умолчанию называется «Напоминания» (раньше было «Reminders»)
• Субтитры к видео сами определяют язык речи; перевод — отдельной кнопкой «Перевести субтитры…» в меню ⋯ видео, когда субтитры уже включены
• Если телефон не может распознать речь сам, субтитры распознаются через сервер Apple; если выключена Диктовка, субтитры подскажут, где её включить
• Поле ввода снова как в обычном Telegram: убраны правки поля из прошлых сборок
• Текст песен: подсветка идёт по словам, как их поют. Телефон слушает песню и для каждого слова берёт, когда его начинают и когда заканчивают петь; протяжное слово подсвечивается до конца, пока его тянут, и подсветка не убегает вперёд. Нужно один раз дать песне прослушаться (это делается само при первом открытии текста)
""", en: """
• Reminders and Notes: the bar with Back and Edit now sits below the clock and battery on every iPhone (with or without the Dynamic Island), the big title sits above the content with a margin, and the first row and cards are no longer cut off; when you scroll, the title moves into the bar like in iOS
• The default reminders list is now named in your language
• Video subtitles find the spoken language by themselves; translating is a separate Translate subtitles… item in the video's ⋯ menu once subtitles are on
• If the phone can't recognise the speech itself, Apple's server is used; if Dictation is off, the subtitles say where to turn it on
• The input field is the same as in regular Telegram again: the field changes from earlier builds are gone
• Lyrics: the highlight follows the words as they are sung. The phone listens to the song and takes when each word starts and ends; a held word stays lit while it is held and the highlight no longer runs ahead. The song is listened to once, by itself, the first time its lyrics open
"""),
    VGWhatsNewEntry(sinceBuild: 4051, ru: """
• Текст песен: бэк-вокал (то, что в скобках) — маленькой строкой под строкой, как в Apple Music
• Текст песен: «Перевести текст на…» в меню ⋯ плеера — выбираешь язык, перевод мелко под каждой строкой
• В меню ≡ на экране чатов снова есть кнопка «Спрятать мод»: прячется всё — ≡, призрак, вкладки, пункты мода в меню сообщений и сохранённые удалённые сообщения; вернуть — 10 нажатий на «Настройки»
• Музыка: «Поделиться ссылкой» — плейлист уходит одним сообщением-ссылкой; у друга с VGRAM по нажатию плейлист добавляется в его Музыку (песни находятся через музыкального бота)
• Перевод голосовых и кружков: удержи сообщение → «Перевести голосовое» → выбери язык (сначала расшифруй его кнопкой «→А»)
• Субтитры к видео не ждут, пока видео догрузится в плеере: видео сразу загружается целиком, первые строки появляются через несколько секунд и дальше дополняются; «Субтитры с переводом…» — с выбором языка
• Текст песен: долгие высокие ноты светятся неоном в цвет обложки
• Фон плеера медленно переливается цветами обложки
• Нажатие на чат больше не зависает на затемнении: если чат долго готовится, он всё равно открывается
• Автозамена и подсказки клавиатуры снова вставляются в поле ввода: поле больше не перезаписывается при каждой букве
""", en: """
• Lyrics: backing vocals (the parts in brackets) go in a small line under the line, like Apple Music
• Lyrics: Translate the lyrics into… in the player's ⋯ menu: pick a language, a small translation goes under each line
• The ≡ menu on the chats screen has Hide the mod again: it hides everything (≡, ghost, tabs, the mod's message menu items and kept deleted messages); tap Settings 10 times to bring it back
• Music: Share a link sends the playlist as one link message; a friend with VGRAM taps it and the playlist is added to their Music (songs are found with the music bot)
• Voice and round messages can be translated: hold the message → Translate the voice message → pick a language (transcribe it with →A first)
• Video subtitles don't wait for the player: the video loads in full at once, the first lines show within seconds and the rest follow; Translated subtitles… lets you pick the language
• Lyrics: long high notes glow neon in the cover's colour
• The player's background slowly shimmers in the cover's colours
• A tap on a chat no longer gets stuck on a dimmed row: if the chat takes long to get ready, it opens anyway
• Keyboard autocorrections and predictions go into the input field again: the field is no longer rewritten at every letter
"""),
]

func vgPresentWhatsNew(context: AccountContext, delay: Double = 0.0, text explicitText: String? = nil) {
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    // From the VGRAM menu: what the newest release of this build brought
    var text = explicitText ?? ""
    if text.isEmpty, let current = Int(build), let newest = vgWhatsNewEntries.filter({ $0.sinceBuild <= current }).max(by: { $0.sinceBuild < $1.sinceBuild }) {
        text = (lang == "ru" ? newest.ru : newest.en).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if text.isEmpty {
        return
    }
    let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    let title = (lang == "ru" ? "Что нового в VGRAM " : "What's new in VGRAM ") + version + " (" + build + ")"
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        // A compact card that scrolls, with an OK button always in view (the old alert grew past the screen).
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })
        guard var host = keyWindow?.rootViewController else {
            return
        }
        while let presented = host.presentedViewController {
            host = presented
        }
        let card = VGWhatsNewCardController(title: title, text: text, okTitle: presentationData.strings.Common_OK, theme: presentationData.theme)
        host.present(card, animated: true)
    }
}

private final class VGWhatsNewCardController: UIViewController {
    private let titleText: String
    private let bodyText: String
    private let okTitle: String
    private let theme: PresentationTheme

    init(title: String, text: String, okTitle: String, theme: PresentationTheme) {
        self.titleText = title
        self.bodyText = text
        self.okTitle = okTitle
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.black.withAlphaComponent(0.4)

        let card = UIView()
        card.backgroundColor = self.theme.actionSheet.opaqueItemBackgroundColor
        card.layer.cornerRadius = 22.0
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(card)

        let titleLabel = UILabel()
        titleLabel.text = self.titleText
        titleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        titleLabel.textColor = self.theme.actionSheet.primaryTextColor
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(titleLabel)

        let textView = UITextView()
        textView.text = self.bodyText
        textView.font = UIFont.systemFont(ofSize: 15.0)
        textView.textColor = self.theme.actionSheet.primaryTextColor
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.showsVerticalScrollIndicator = true
        textView.textContainerInset = UIEdgeInsets(top: 4.0, left: 12.0, bottom: 8.0, right: 12.0)
        textView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(textView)

        let separator = UIView()
        separator.backgroundColor = self.theme.actionSheet.opaqueItemSeparatorColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(separator)

        let button = VGSettingsPressButton(frame: .zero)
        button.pressBackgroundColor = self.theme.actionSheet.itemHighlightedBackgroundColor
        button.setTitle(self.okTitle, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        button.setTitleColor(self.theme.actionSheet.controlAccentColor, for: .normal)
        button.addTarget(self, action: #selector(self.okPressed), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(button)

        let height = textView.heightAnchor.constraint(equalToConstant: 2000.0)
        height.priority = .defaultLow
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: self.view.centerYAnchor),
            card.widthAnchor.constraint(equalTo: self.view.widthAnchor, multiplier: 0.84),
            card.heightAnchor.constraint(lessThanOrEqualTo: self.view.heightAnchor, multiplier: 0.55),
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 18.0),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16.0),
            titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16.0),
            textView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8.0),
            textView.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            height,
            separator.topAnchor.constraint(equalTo: textView.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
            button.topAnchor.constraint(equalTo: separator.bottomAnchor),
            button.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            button.heightAnchor.constraint(equalToConstant: 50.0),
            button.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
    }

    @objc private func okPressed() {
        self.dismiss(animated: true)
    }
}

// MARK: VGRAM — what the release after 4021 brought (items 268–272 and AyuGram build-223501)
private let vgWhatsNew4022ru = """
• Экспорт сообщений: выдели сообщения → кнопка «Поделиться» → «Картинкой, как скриншот» (сверху аватарка и имя чата, можно сохранить в галерею) или текстом
• Экспорт всего чата: «⋯» в чате → «Экспорт чата» → архив .zip со всей перепиской и фото; открывается здесь же, а через «Поделиться» → Telegram его можно импортировать в чат
• Новый профиль Telegram 13.5 с пунктами мода: в «⋯» «Открыть в окне», «Локальное имя», для групп и каналов «Закреплённые», «Недавние действия», «Администраторы»; в карточке ID, DC, даты создания и регистрации, взаимный контакт. Классический профиль включается в VGRAM → Профиль
• Spotify: VGRAM → Spotify — что играет в Spotify, с обложкой, управлением, лайком и текстом песни
• Плеер: порядок и повтор в «…», удержание «вперёд»/«назад» перематывает, значок Lossless для FLAC, «Поделиться» песней
• Тексты песен ищутся по названию и исполнителю, которые ты задал в «Изменить песню»; текст в другой письменности (например, китайский для русской песни) больше не подставляется, а внизу текста подсказка, что делать, если текст не тот
• Тексты песен находятся и для ускоренных и замедленных версий (sped up, slowed, nightcore), с подгонкой по темпу, и по первому из нескольких исполнителей
• Любой текст песни (найденный или твой) теперь сам листается и подсвечивает строку, которая поётся: время берётся по голосу, а если голос не разобрать, строки раскладываются по длине песни
• «Спам» отправляет намного быстрее (по несколько сообщений в очереди сразу), а «Стоп» и ✕ срабатывают сразу и забирают то, что ещё не ушло
• Если человек заблокировал тебя или скрыл истории, те его истории, что ты уже смотрел, остаются в чате с ним и в журнале удалённых (VGRAM → Сохранять удалённое → «Сохранять истории, если заблокировали», включено)
• «Спам» теперь и фото, видео, кружками, гифками и голосовыми: зажми любое сообщение в чате → «Спам» (уходит копией без «Переслано»); у гифок «Спам» есть и в меню гифки на клавиатуре
• Режим стримера скрывает ещё и юзернеймы и ID: твои (в Настройках и твоём профиле) и чужие (VGRAM → Приватность → «Скрывать юзернеймы и ID»)
• С квадратными аватарками свечение тоже квадратное со скруглёнными углами, по форме аватарки
• В меню «три полоски» есть «Изменить»: показывай, убирай и переставляй пункты меню
• Режим призрака — отдельная кнопка справа от историй: нажатие включает и выключает его, удержание открывает все его настройки (и отложенную отправку)
• Плотность стекла интерфейса: VGRAM → Оформление
• Обои темы VGRAM темнее, сообщения лучше читаются
• Защита от нагрева: если в фоне телефон долго занят или горячий, фоновая работа ставится на паузу до открытия VGRAM; когда телефон тёплый, анимации идут с меньшей частотой кадров
• «Что нового» теперь показывает только то, что появилось с прошлой установленной сборки
• Поиск по настройкам: найденный пункт подсвечивается ровно по своей строке; в меню VGRAM остался один поиск — лупа справа сверху
"""

private let vgWhatsNew4022en = """
• Export messages: select messages → Share → As a picture, like a screenshot (with the chat's avatar and name on top, can be saved to Photos) or as text
• Export a whole chat: «⋯» in a chat → Export chat → a .zip with the whole history and photos; it opens right here, and through Share → Telegram it can be imported into a chat
• Telegram 13.5's new profile with the mod's items: Open in window, Local name, and for groups and channels Pinned, Recent actions, Administrators in «⋯»; ID, DC, creation and registration dates, mutual contact in the card. The classic profile is in VGRAM → Profile
• Spotify: VGRAM → Spotify shows what Spotify plays, with cover, controls, a heart and lyrics
• Player: order and repeat in «…», holding next or previous skips through the song, a Lossless badge for FLAC, share a song
• Lyrics are looked up by the title and artist you set in Edit the song; lyrics in another script (say, Chinese for a Russian song) are no longer taken, and a hint under the lyrics says what to do when they are wrong
• Lyrics are found for sped-up and slowed versions too (sped up, slowed, nightcore), re-timed to the tempo, and by the first of several artists
• Interface glass density: VGRAM → Appearance
• Darker VGRAM theme wallpaper, messages read better
• Heat guard: when the phone stays busy or hot in the background, background work pauses until VGRAM is opened; when the phone is warm, animations run at a lower frame rate
• What's new now shows only what came since the build installed before
• Settings search: the found setting lights up exactly on its row; the VGRAM menu keeps one search, the magnifier at the top right
• Any lyrics (found or your own) now scroll by themselves and light up the sung line: times come from the singing, or, when it can't be heard, the lines are spread over the song
• Spam sends much faster (several messages queued at once), and Stop and ✕ work at once, taking back what hasn't gone yet
• If someone blocks you or hides their stories, the ones you already watched stay in your chat with them and in the deleted log (VGRAM → Keep deleted → Keep stories if blocked, on)
• Spam now works with photos, videos, round videos, GIFs and voice messages: long-press any message in a chat → Spam (sent as a copy, without Forwarded); GIFs also have Spam in the keyboard's GIF menu
• Streamer mode also hides usernames and IDs: yours (in Settings and your profile) and other people's (VGRAM → Privacy → Hide usernames and IDs)
• With square avatars the glow is a rounded square too, following the avatar's shape
• The «three lines» menu has Edit: show, hide and reorder its items
• Ghost mode has its own button right of the stories one: tap turns it on or off, hold opens all its settings (delayed sending too)
"""
