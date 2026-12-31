package org.astragram;

import org.telegram.messenger.LocaleController;

/** AstraGram's own texts: Russian (also for Ukrainian and Belarusian) and English for every other language. */
public class AstraStrings {
    public static boolean ru() {
        try {
            String code = LocaleController.getInstance().getCurrentLocale().getLanguage();
            return "ru".equals(code) || "uk".equals(code) || "be".equals(code);
        } catch (Throwable e) {
            return false;
        }
    }

    public static String t(String ru, String en) {
        return ru() ? ru : en;
    }

    public static String title() { return t("AstraGram", "AstraGram"); }
    public static String ghostHeader() { return t("РЕЖИМ ПРИЗРАКА", "GHOST MODE"); }
    public static String ghostMode() { return t("Режим призрака", "Ghost Mode"); }
    public static String ghostFooter() { return t("Включает все переключатели ниже. Быстро включить режим можно кнопкой с призраком над списком чатов.", "Turns on all the switches below. The ghost button above the chat list turns it on and off too."); }
    public static String hideOnline() { return t("Не отправлять «в сети»", "Hide Online Status"); }
    public static String hideRead() { return t("Не отправлять прочтение", "Hide Read Receipts"); }
    public static String hideStories() { return t("Не отмечать просмотр историй", "Hide Story Views"); }
    public static String hideTyping() { return t("Не отправлять «печатает»", "Hide Typing"); }
    public static String hideContents() { return t("Не отмечать голосовые и кружки", "Don't Mark Voice as Played"); }
    public static String markReadAfterSend() { return t("Читать при ответе", "Read When Replying"); }
    public static String markReadAfterSendFooter() { return t("Чат отмечается прочитанным, когда вы в него пишете.", "A chat is marked as read when you write to it."); }
    public static String markReadAfterSendScheduledFooter() { return t("«Читать при ответе» не действует, пока скрыт статус «в сети» и сообщения уходят через отложку: отметка о прочтении показала бы вас в сети.", "Read When Replying has no effect while your online status is hidden and messages are sent via schedule: a read receipt would show you online."); }
    public static String antiDeleteHeader() { return t("ИСТОРИЯ СООБЩЕНИЙ", "MESSAGE HISTORY"); }
    public static String saveDeleted() { return t("Сохранять удалённые сообщения", "Save Deleted Messages"); }
    public static String keepDeletedInChat() { return t("Показывать удалённые в чате", "Keep Deleted in Chat"); }
    public static String saveInChannels() { return t("Сохранять и в каналах", "Also in Channels"); }
    public static String showPreviousText() { return t("Старый текст над изменённым", "Old Text Above Edited"); }
    public static String chatReveal() { return t("Изнанка чата", "Reverse Side of a Chat"); }
    public static String saveEdits() { return t("Сохранять историю правок", "Save Edit History"); }
    public static String keepSelfDestructing() { return t("Не сжигать одноразовые медиа", "Keep View-Once Media"); }
    public static String restoreViewOnce() { return t("Вернуть пропавшие одноразовые", "Restore Lost View-Once Media"); }
    public static String deletedMessages() { return t("Удалённые сообщения", "Deleted Messages"); }
    public static String ghostExceptions() { return t("Исключения", "Exceptions"); }
    public static String ghostSchedule() { return t("По расписанию", "On a Schedule"); }
    public static String ghostScheduleHint() { return t("Режим призрака сам включится в начале этого времени, а в конце вернутся ваши прежние настройки.", "Ghost mode turns on at the start of this time; at the end your previous settings come back."); }
    public static String ghostPlusFooter() { return t("В чатах-исключениях прочтение и «печатает» отправляются как обычно («печатает» — только если «в сети» не скрыто).", "In exception chats, read receipts and typing are sent as usual (typing only while your online status is not hidden)."); }
    public static String onlineAlerts() { return t("Уведомлять, когда в сети", "Notify When Online"); }
    public static String onlineAlertsFooter() { return t("Уведомление, когда выбранный человек появляется в сети. Работает, только если он сам показывает вам своё время: кто его скрыл, о том уведомлений не будет. Пока приложение под код-паролем, имя не показывается.", "A notification when a chosen person comes online. Works only for people who show you their last seen: those who hide it are never reported. While the app is behind the passcode, the name is not shown."); }
    public static String onlineAlertBody() { return t("в сети", "is online"); }
    public static String onlineAlertHiddenBody() { return t("Кто-то из выбранных людей в сети", "Someone you chose is online"); }
    public static String activityStats() { return t("Моя активность", "My Activity"); }
    public static String activityStatsFooter() { return t("Сколько вы были в AstraGram и сколько сообщений отправили за неделю. Считается только на этом устройстве.", "How long you were in AstraGram and how many messages you sent this week. Counted on this device only."); }
    public static String keptMediaLimit() { return t("Место для медиа удалённых", "Space for Deleted Media"); }
    public static String keptMediaLimitHint() { return t("Когда фото и видео удалённых сообщений займут больше, самые старые удаляются.", "When photos and videos of deleted messages take more than this, the oldest are removed."); }
    public static String keptMediaNoLimit() { return t("Без ограничения", "No Limit"); }
    public static String keptMediaNoLimitNote() { return t("Без ограничения ничего не удаляется само: место освобождает только «Очистить сохранённую историю».", "With no limit nothing is removed on its own: only Clear Saved History frees the space."); }
    public static String keptMediaCustom() { return t("Своё значение…", "Custom…"); }
    public static String keptMediaCustomHint() { return t("Сколько гигабайт, целое число от 1 до 1000.", "How many gigabytes, a whole number from 1 to 1000."); }
    public static String storageUsage() { return t("Размер базы", "Database Size"); }
    public static String clearHistory() { return t("Очистить сохранённую историю", "Clear Saved History"); }
    public static String clearHistoryConfirm() { return t("Удалить все сохранённые удалённые сообщения и версии правок?", "Delete all saved deleted messages and edit versions?"); }
    public static String clearDeletedConfirm() { return t("Удалить эти сохранённые удалённые сообщения? Восстановить их будет нельзя.", "Delete these saved deleted messages? They cannot be restored."); }
    public static String clearHistoryDone() { return t("Сохранённая история очищена", "Saved history cleared"); }
    public static String appearanceHeader() { return t("ИНТЕРФЕЙС", "INTERFACE"); }
    public static String deletedMark() { return t("Метка удалённого", "Deleted Mark"); }
    public static String deletedMarkDefault() { return t("стандартная", "default"); }
    public static String deletedMarkCustom() { return t("Своя…", "Custom…"); }
    public static String deletedMarkNone() { return t("Без метки", "No Mark"); }
    public static String deletedMarkHint() { return t("Любой эмодзи или короткий текст, до 24 символов.", "Any emoji or a short text, up to 24 characters."); }
    public static String editedMark() { return t("Метка изменённого", "Edited Mark"); }
    public static String editedMarkPlaceholder() { return t("стандартная", "default"); }
    public static String showSeconds() { return t("Секунды во времени сообщений", "Seconds in Message Time"); }
    public static String showPeerId() { return t("Показывать ID в профиле", "Show ID in Profiles"); }
    public static String hideSponsored() { return t("Скрыть рекламу в каналах", "Hide Sponsored Messages"); }
    public static String hideStoriesInList() { return t("Скрыть истории над чатами", "Hide Stories Above Chats"); }
    public static String confirmSticker() { return t("Подтверждать отправку стикеров", "Confirm Sending Stickers"); }
    public static String confirmStickerQuestion() { return t("Отправить стикер?", "Send this sticker?"); }
    public static String confirmGifQuestion() { return t("Отправить GIF?", "Send this GIF?"); }
    public static String send() { return t("Отправить", "Send"); }
    public static String haptics() { return t("Тактильный отклик", "Haptic Feedback"); }
    public static String appearanceFooter() { return t("Темы, шрифты и иконки — в разделе «Оформление» Telegram.", "Themes, fonts and icons are in Telegram's Appearance settings."); }
    public static String openAppearance() { return t("Оформление и темы", "Appearance and Themes"); }
    public static String filtersHeader() { return t("ФИЛЬТРЫ СООБЩЕНИЙ", "MESSAGE FILTERS"); }
    public static String filters() { return t("Фильтры сообщений", "Message Filters"); }
    public static String filtersEnabled() { return t("Включить фильтры", "Enable filters"); }
    public static String addFilter() { return t("Добавить фильтр", "Add Filter"); }
    public static String filterPlaceholder() { return t("слово или /регулярное выражение/", "word or /regular expression/"); }
    public static String filtersFooter() { return t("Сообщения со словом из списка или подходящие под /регулярное выражение/ скрываются.", "Messages with a listed word or matching a /regular expression/ are hidden."); }
    public static String invalidRegex() { return t("Неверное регулярное выражение", "Invalid regular expression"); }
    public static String translatorHeader() { return t("ПЕРЕВОДЧИК", "TRANSLATOR"); }
    public static String translatorSettings() { return t("Язык и перевод", "Language and Translation"); }
    public static String translatorFooter() { return t("Кнопка «Перевести» в меню сообщения и перевод чатов.", "The Translate button in the message menu and chat translation."); }
    public static String aboutHeader() { return t("О ПРИЛОЖЕНИИ", "ABOUT"); }
    public static String resetSettings() { return t("Сбросить настройки AstraGram", "Reset AstraGram Settings"); }
    public static String resetConfirm() { return t("Все настройки AstraGram вернутся к стандартным. Ключ AI, чаты под замком, отпечаток для настроек и выбор подключения к серверу AstraGram останутся.", "All AstraGram settings return to their defaults. The AI key, locked chats, the fingerprint for these settings and your AstraGram server connection choice stay."); }
    public static String resetDone() { return t("Настройки AstraGram сброшены", "AstraGram settings reset"); }
    public static String noDeletedMessages() { return t("Здесь появятся сообщения, которые были удалены.", "Deleted messages will appear here."); }
    public static String allChats() { return t("Все чаты", "All Chats"); }
    public static String copyText() { return t("Копировать текст", "Copy Text"); }
    public static String saveMedia() { return t("Сохранить медиа", "Save Media"); }
    public static String openInChat() { return t("Показать в чате", "Show in Chat"); }
    public static String removeFromHistory() { return t("Удалить из истории", "Remove from History"); }
    public static String clearChatHistory() { return t("Очистить", "Clear"); }
    public static String deletedAt() { return t("удалено", "deleted"); }
    public static String sentAt() { return t("отправлено", "sent"); }
    public static String you() { return t("Вы", "You"); }
    public static String editHistory() { return t("История правок", "Edit History"); }
    public static String originalVersion() { return t("Исходная версия", "Original"); }
    public static String currentVersion() { return t("Текущая версия", "Current version"); }
    public static String noEditHistory() { return t("Для этого сообщения нет сохранённых версий: правки сохраняются с момента установки AstraGram.", "No saved versions for this message: edits are saved since AstraGram was installed."); }
    public static String messageMenu() { return t("AstraGram", "AstraGram"); }
    public static String messageDetails() { return t("Детали сообщения", "Message Details"); }
    public static String repeatMessage() { return t("Повторить", "Repeat"); }
    public static String copyPlain() { return t("Копировать без форматирования", "Copy Without Formatting"); }
    public static String readUntil() { return t("Прочитать до этого места", "Read Until Here"); }
    public static String hideMessage() { return t("Скрыть сообщение", "Hide Message"); }
    public static String copied() { return t("Скопировано", "Copied"); }
    public static String readUntilDone() { return t("Отмечено прочитанным", "Marked as read"); }
    public static String hiddenDone() { return t("Сообщение скрыто на этом устройстве", "Message hidden on this device"); }
    public static String detailsMessageId() { return t("ID сообщения", "Message ID"); }
    public static String detailsChatId() { return t("ID чата", "Chat ID"); }
    public static String detailsAuthorId() { return t("ID автора", "Author ID"); }
    public static String detailsDate() { return t("Дата", "Date"); }
    public static String detailsEdited() { return t("Изменено", "Edited"); }
    public static String detailsViews() { return t("Просмотры", "Views"); }
    public static String detailsForwards() { return t("Пересылки", "Forwards"); }
    public static String detailsForwardedFrom() { return t("Переслано от", "Forwarded from"); }
    public static String detailsOriginalDate() { return t("Дата оригинала", "Original date"); }
    public static String detailsFile() { return t("Файл", "File"); }
    public static String detailsSize() { return t("Размер", "Size"); }
    public static String detailsPackId() { return t("ID набора", "Pack ID"); }
    public static String detailsPackOwner() { return t("ID автора набора", "Pack author ID"); }
    public static String detailsPack() { return t("Набор", "Pack"); }
    public static String detailsPhoto() { return t("Фото", "Photo"); }
    public static String ghostButtonHint() { return t("", ""); }
    public static String markReadAfterReaction() { return t("Читать при реакции", "Read When Reacting"); }
    public static String sendViaSchedule() { return t("Отправлять через отложку", "Send via Schedule"); }
    public static String sendViaScheduleFooter() { return t("Сообщения уходят как отложенные через 12 секунд — так отправка не показывает вас «в сети». Одноразовые и исчезающие медиа Telegram отложить не даёт: они уходят сразу, и вы можете на мгновение появиться «в сети».", "Messages are sent as scheduled in 12 seconds, so sending doesn't show you online. Telegram does not let view-once and self-destructing media be scheduled: they are sent at once, and you may appear online for a moment."); }
    public static String privacyHeader() { return t("ОГРАНИЧЕНИЯ", "RESTRICTIONS"); }
    public static String removeCopyRestrictions() { return t("Снять запрет копирования", "Remove Copy Restrictions"); }
    public static String allowScreenshots() { return t("Разрешить скриншоты", "Allow Screenshots"); }
    public static String streamerMode() { return t("Режим стримера", "Streamer Mode"); }
    public static String privacyFooter() { return t("Позволяет копировать и сохранять из защищённых чатов и делать скриншоты без уведомления. Режим стримера скрывает приложение на записи экрана.", "Copy and save from protected chats and take screenshots without notice. Streamer Mode hides the app from screen recording."); }
    public static String chatsHeader() { return t("ЧАТЫ", "CHATS"); }
    public static String hideBlocked() { return t("Скрывать сообщения заблокированных", "Hide Messages of Blocked Users"); }
    public static String hideSimilarChannels() { return t("Скрывать похожие каналы", "Hide Similar Channels"); }
    public static String hideFolderCounters() { return t("Скрывать счётчики на папках", "Hide Folder Unread Counters"); }
    public static String foldersAtBottom() { return t("Папки внизу", "Folders at the Bottom"); }
    public static String hideAllChatsFolder() { return t("Скрывать папку «Все чаты»", "Hide the \"All Chats\" Folder"); }
    public static String hideAllChatsFolderFooter() { return t("Если скрыть папку «Все чаты», в списке остаются только чаты из ваших папок. Остальные чаты, в том числе из архива, можно найти через поиск.", "With the \"All Chats\" folder hidden, the list shows only the chats in your folders. Use search to find other chats, archived ones included."); }
    public static String increaseRecentStickers() { return t("До 100 недавних стикеров", "Up to 100 Recent Stickers"); }
    public static String showServiceTime() { return t("Время служебных сообщений", "Service Message Time"); }
    public static String simpleReplies() { return t("Простые ответы и цитаты", "Simple Replies and Quotes"); }
    public static String confirmMessageSend() { return t("Подтверждать отправку сообщений", "Confirm Sending Messages"); }
    public static String unhideMessages() { return t("Показать скрытые сообщения", "Show Hidden Messages"); }
    public static String plugins() { return t("Плагины", "Plugins"); }
    public static String unhideMessagesDone() { return t("Скрытые сообщения снова видны", "Hidden messages are visible again"); }
    public static String pluginsFooter() { return t("Плагины на JavaScript меняют сообщения и добавляют команды. Плагины из магазина проверены. Из файла ставьте только те, которым доверяете.", "JavaScript plugins change messages and add commands. The store's plugins are checked. From a file, install only ones you trust."); }
    public static String pluginsInstall() { return t("Установить из файла", "Install from File"); }
    public static String pluginsInstallFromClipboard() { return t("Установить из буфера обмена", "Install from Clipboard"); }
    public static String pluginsInstalled() { return t("УСТАНОВЛЕННЫЕ", "INSTALLED"); }
    public static String pluginsEmpty() { return t("Плагинов пока нет. Готовые есть в магазине. Свой плагин — это файл .js с описанием в начале.", "No plugins yet. The store has ready ones. A plugin of your own is a .js file with a header."); }
    public static String pluginsDelete() { return t("Удалить", "Delete"); }
    public static String pluginsInvalid() { return t("Не удалось загрузить плагин", "Could not load the plugin"); }
    public static String pluginsNoSource() { return t("Буфер обмена пуст или Android не дал его прочитать. Скопируйте код плагина ещё раз.", "The clipboard is empty or Android did not let AstraGram read it. Copy the plugin's code again."); }
    public static String pluginsNoHeader() { return t("Это не плагин AstraGram: в первых строках нет «// @id …». Пример — в разделе «Как писать плагины».", "This is not an AstraGram plugin: its first lines have no \"// @id …\". See Writing Plugins for an example."); }
    public static String pluginsInstalledDone() { return t("Плагин установлен", "Plugin installed"); }
    public static String pluginsHelp() { return t("Как писать плагины", "Writing Plugins"); }
    public static String burnNow() { return t("Сжечь сейчас", "Burn Now"); }
    public static String burnDone() { return t("Медиа сожжено", "Media burned"); }
    public static String messageShot() { return t("Скриншот сообщения", "Message Shot"); }
    public static String registrationDate() { return t("Регистрация", "Registered"); }
    public static String localPremium() { return t("Локальный Premium", "Local Premium"); }
    public static String showRegistrationDate() { return t("Дата регистрации", "Registration Date"); }
    public static String localPremiumFooter() { return t("Открывает функции Premium и Telegram для бизнеса. Они работают на этом устройстве: другим эмодзи придут обычными, список дел придёт текстом. Приветствие и «нет на месте» уходят, пока AstraGram работает. Если у аккаунта есть настоящий Premium, переключатель ничего не меняет.", "Unlocks Premium features and Telegram Business. They work on this device: others get ordinary emoji and checklists as text. Greeting and away messages are sent while AstraGram is running. If the account has real Premium, the switch changes nothing."); }
    public static String hiddenMenus() { return t("Скрытые меню Telegram", "Hidden Telegram Menus"); }
    public static String hiddenMenuNewProfile() { return t("Новый экран профиля", "New Profile Screen"); }
    public static String hiddenMenuNewSettings() { return t("Новый экран настроек", "New Settings Screen"); }
    public static String hiddenMenuSpringSend() { return t("Пружинная отправка сообщений", "Spring Send Animation"); }
    public static String hiddenMenuKeepChats() { return t("Не закрывать предыдущий чат", "Keep Previous Chat Open"); }
    public static String hiddenMenuClearGlass() { return t("Прозрачное стекло в чате", "Clear Glass in Chats"); }
    public static String hiddenMenuSwitchesFooter() { return t("Эти функции есть в Telegram, но разработчики держат их выключенными, поэтому в них бывают недоделки. Новый экран настроек появится после перезапуска.", "Telegram has these but keeps them off, so some may be unfinished. The new settings screen appears after a restart."); }
    public static String hiddenMenuGestures() { return t("МЕНЮ, КОТОРЫЕ ОТКРЫВАЮТСЯ ЖЕСТОМ", "MENUS OPENED BY A GESTURE"); }
    public static String hiddenMenuDebug() { return t("Меню разработчиков", "Debug Menu"); }
    public static String hiddenMenuDebugFooter() { return t("То же меню, что открывают десять нажатий на вкладку «Настройки». Оно сделано для разработчиков, на английском, и некоторые кнопки удаляют данные.", "The same menu ten taps on the Settings tab open. It is made for developers, and some of its buttons delete data."); }
    public static String apiCredentials() { return t("API ID и Hash", "API ID and Hash"); }
    public static String viewHeader() { return t("ВИД СООБЩЕНИЙ", "MESSAGES"); }
    public static String wideMessages() { return t("Широкие сообщения", "Wide Messages"); }
    public static String channelBadge() { return t("Значок ◆ у постов от каналов", "◆ for Posts as Channel"); }
    public static String checkForUpdates() { return t("Проверять обновления", "Check for Updates"); }
    public static String checkUpdatesNow() { return t("Проверить обновления сейчас", "Check for Updates Now"); }
    public static String notificationsHeader() { return t("УВЕДОМЛЕНИЯ", "NOTIFICATIONS"); }
    public static String backgroundNotifications() { return t("Уведомления без push", "Notifications Without Push"); }
    public static String quietMentionsAndPins() { return t("Тихие упоминания и закрепы", "Quiet Mentions and Pins"); }
    public static String keepAliveInBackground() { return t("Держать соединение в фоне", "Stay Connected in Background"); }
    public static String backgroundNotificationsFooter() { return t("AstraGram не пользуется push-уведомлениями Google. «Держать соединение в фоне» доставляет сообщения сразу, но тратит больше заряда.", "AstraGram does not use Google's push notifications. Staying connected delivers messages at once but uses more battery."); }
    public static String shortcutGhostOn() { return t("Включить режим призрака", "Turn On Ghost Mode"); }
    public static String shortcutGhostOff() { return t("Выключить режим призрака", "Turn Off Ghost Mode"); }
    public static String shortcutStateOn() { return t("Сейчас включён", "Now on"); }
    public static String shortcutStateOff() { return t("Сейчас выключен", "Now off"); }
    public static String shortcutDedsecOn() { return t("DEDSEC: тишина групп и каналов", "DEDSEC: Silence Groups & Channels"); }
    public static String shortcutDedsecOff() { return t("DEDSEC: вернуть звук групп и каналов", "DEDSEC: Unmute Groups & Channels"); }
    public static String shortcutDedsecSubtitleOn() { return t("Группы и каналы молчат", "Groups and channels are silent"); }
    public static String shortcutDedsecSubtitleOff() { return t("Одна кнопка для всех групп и каналов", "One switch for all groups and channels"); }
    public static String ghostToastOn() { return t("Режим призрака включён", "Ghost Mode is on"); }
    public static String ghostToastOff() { return t("Режим призрака выключен", "Ghost Mode is off"); }
    public static String dedsecToastOn() { return t("DEDSEC: группы и каналы без звука и уведомлений", "DEDSEC: groups and channels are silent"); }
    public static String dedsecToastOff() { return t("DEDSEC: уведомления групп и каналов включены", "DEDSEC: group and channel notifications are on"); }
    public static String dedsecHeader() { return t("DEDSEC", "DEDSEC"); }
    public static String dedsecSilence() { return t("Тишина групп и каналов", "Silence Groups and Channels"); }
    public static String dedsecFooter() { return t("Выключает уведомления всех групп и каналов, включая новые. Исключения задаются в профиле чата.", "Mutes all groups and channels, new ones too. Set exceptions in a chat's profile."); }
    public static String listAdd() { return t("Добавить", "Add"); }
    public static String aiHeader() { return t("OPENAI-СОВМЕСТИМЫЙ API", "OPENAI-COMPATIBLE API"); }
    public static String aiKey() { return t("Ключ", "Key"); }
    public static String aiModel() { return t("Модель", "Model"); }
    public static String aiTest() { return t("Проверить подключение", "Test Connection"); }
    public static String aiFooter() { return t("Без ключа работает бесплатный сервис Pollinations (1 запрос в 45 секунд). Со своим ключом ограничений нет. Текст уходит в сервис только по вашему действию.", "Without a key, the free Pollinations service is used (1 request per 45 s). With your own key there are no limits. Text is sent only when you choose an AI action."); }
    public static String bookmarks() { return t("Закладки", "Bookmarks"); }
    public static String bookmarksEmpty() { return t("Закладок больше нет. Сохраняйте сообщения в «Избранное»: долгое нажатие на сообщение → AstraGram → «В Избранное».", "No bookmarks left. Keep messages in Saved Messages: long press a message → AstraGram → Save to Saved Messages."); }
    public static String bookmarksMove() { return t("Перенести в «Избранное»", "Move to Saved Messages"); }
    public static String bookmarksMoveFooter() { return t("Вместо закладок теперь «Избранное» Telegram: оно есть на всех ваших устройствах. Сообщения перешлются туда. Закладки на удалённые сообщения, на чаты с запретом пересылки и на чаты другого аккаунта останутся здесь.", "Telegram's Saved Messages replace bookmarks: they are on all your devices. The messages are forwarded there. Bookmarks of deleted messages, of chats that forbid forwarding and of another account's chats stay here."); }
    public static String bookmarksClear() { return t("Удалить все закладки", "Delete All Bookmarks"); }
    public static String bookmarksClearConfirm() { return t("Удалить все закладки? Сами сообщения останутся в чатах.", "Delete all bookmarks? The messages stay in their chats."); }
    public static String toolsHeader() { return t("ИНСТРУМЕНТЫ", "TOOLS"); }
    public static String aiSettings() { return t("AI", "AI"); }
    public static String templates() { return t("Шаблоны сообщений", "Message Templates"); }
    public static String templatePlaceholder() { return t("имя = текст", "name = text"); }
    public static String templatesFooter() { return t("Шаблон пишется как «имя = текст» (\\n — перенос строки). Отправьте «;имя», и вместо этого уйдёт текст шаблона.", "Write a template as \"name = text\" (\\n is a line break). Send \";name\" and the template text is sent instead."); }
    public static String keywordAlerts() { return t("Уведомления по словам", "Keyword Alerts"); }
    public static String keywordPlaceholder() { return t("слово или фраза", "word or phrase"); }
    public static String keywordAlertsFooter() { return t("Сообщения с этими словами уведомляют, даже если чат без звука (работает вместе с «Уведомления без push»).", "Messages with these words notify even when the chat is muted (works with Notifications without push)."); }
    public static String backupExport() { return t("Экспорт настроек AstraGram", "Export AstraGram Settings"); }
    public static String backupImport() { return t("Импорт настроек AstraGram", "Import AstraGram Settings"); }
    public static String backupDone() { return t("Настройки восстановлены", "Settings restored"); }
    public static String backupInvalid() { return t("Это не резервная копия AstraGram", "This is not an AstraGram backup"); }
    public static String mediaHeader() { return t("ФИЛЬТРЫ МЕДИА", "MEDIA FILTERS"); }
    public static String hideStickers() { return t("Скрывать стикеры других", "Hide Stickers from Others"); }
    public static String hideGifs() { return t("Скрывать GIF других", "Hide GIFs from Others"); }
    public static String aiMenu() { return t("AI", "AI"); }
    public static String aiTranslate() { return t("Перевести", "Translate"); }
    public static String aiSummarize() { return t("Кратко пересказать", "Summarize"); }
    public static String aiExplain() { return t("Объяснить", "Explain"); }
    public static String aiReply() { return t("Предложить ответ", "Suggest a Reply"); }
    public static String aiImprove() { return t("Исправить и улучшить", "Fix and Improve"); }
    public static String aiFormal() { return t("Сделать официальнее", "Make It Formal"); }
    public static String aiFriendly() { return t("Сделать дружелюбнее", "Make It Friendly"); }
    public static String aiChatSummary() { return t("Пересказ чата (100 сообщений)", "Chat Summary (100 messages)"); }
    public static String aiActionPoints() { return t("Главное и задачи из чата", "Key Points and Tasks"); }
    public static String aiTranscribe() { return t("Расшифровать голосовое (AI)", "Transcribe Voice (AI)"); }
    public static String ocr() { return t("Распознать текст на фото", "Recognize Text"); }
    public static String exportChat() { return t("Экспорт чата и статистика", "Export Chat and Statistics"); }
    public static String exportChatTitle() { return t("Статистика чата", "Chat Statistics"); }
    public static String aiNotConfiguredShort() { return t("Сначала добавьте ключ в Настройки → AstraGram → AI", "First add a key in Settings → AstraGram → AI"); }
    public static String aiFree() { return t("Бесплатно", "Free"); }
    public static String lookHeader() { return t("ВИД", "LOOK"); }
    public static String roundProfileButtons() { return t("Круглые кнопки в профиле", "Round Profile Buttons"); }
    public static String profileMusicCapsule() { return t("Музыка капсулой в профиле", "Profile Music as a Capsule"); }
    public static String contactsTab() { return t("Вкладка «Контакты»", "Contacts Tab"); }
    public static String callsTab() { return t("Вкладка «Звонки»", "Calls Tab"); }
    public static String newsTab() { return t("Вкладка «Новости»", "News Tab"); }
    public static String iosLook() { return t("Оформление как на iPhone", "iPhone Look"); }
    public static String iosLookRestart() { return t("Оформление сменится, когда приложение запустится заново.", "The look changes when the app starts again."); }
    public static String monochrome() { return t("Монохромное оформление", "Monochrome Look"); }
    public static String lookFooter() { return t("Монохром оставляет только чёрный, белый и серые. Значок AstraGram виден у тех, у кого он тоже включён. Часть изменений применяется после перезапуска.", "Monochrome keeps only black, white and grays. The AstraGram badge is seen by people who have it on too. Some changes apply after a restart."); }
    public static String restartApp() { return t("Перезапустить AstraGram", "Restart AstraGram"); }
    public static String restartFooter() { return t("AstraGram закроется и пришлёт уведомление, чтобы открыться снова.", "AstraGram closes and sends a notification to reopen it."); }
    public static String restartWithoutNotification() { return t("Уведомления для AstraGram выключены, поэтому напоминание не придёт. Приложение закроется — откройте его снова с экрана «Домой».", "Notifications are off for AstraGram, so no reminder will come. The app will close: open it again from the Home Screen."); }
    public static String restartClose() { return t("Закрыть", "Close"); }
    public static String remotelyOffSuffix() { return t(" (временно недоступно)", " (temporarily unavailable)"); }
    public static String restartNotificationTitle() { return t("AstraGram закрыт", "AstraGram is closed"); }
    public static String restartNotificationText() { return t("Нажмите, чтобы открыть снова.", "Tap to open it again."); }
    public static String glassMaterial() { return t("Материал стекла", "Glass Material"); }
    public static String glassMaterialStandard() { return t("Стандартный", "Standard"); }
    public static String glassMaterialClear() { return t("Прозрачный", "Clear"); }
    public static String glassMaterialMatte() { return t("Матовый", "Matte"); }
    public static String springPresses() { return t("Пружинящие нажатия", "Springy Presses"); }
    public static String showOwnVisualMarks() { return t("Пометка ✎ на своих значениях", "✎ Mark on My Own Values"); }
    public static String showOthersVisualMarks() { return t("Пометка AstraGram ✎ у других людей", "AstraGram ✎ Mark on Other People"); }
    public static String visualGiftNote() { return t("Подарок AstraGram ✎", "An AstraGram gift ✎"); }
    public static String showAstraGiftRibbon() { return t("Надпись AstraGram на подарках", "AstraGram Label on Gifts"); }
    public static String doubleTapAction() { return t("Двойной тап по сообщению", "Double Tap on a Message"); }
    public static String hideShareButton() { return t("Скрыть кнопку «Поделиться» у постов", "Hide Share Button on Posts"); }
    public static String onDeviceTranscription() { return t("Расшифровка на устройстве", "On-Device Transcription"); }
    public static String hideKeyboardOnScroll() { return t("Скрывать клавиатуру при прокрутке", "Hide Keyboard on Scroll"); }
    public static String commaAfterMention() { return t("Запятая после упоминания", "Comma After Mention"); }
    public static String disableMarkdown() { return t("Отправлять **разметку** как есть", "Send **Markdown** as Typed"); }
    public static String hideSendAsPeer() { return t("Скрыть кнопку «Отправить как»", "Hide \u201CSend As\u201D Button"); }
    public static String disableGreetingSticker() { return t("Без приветственного стикера", "No Greeting Sticker"); }
    public static String showPollResultsBeforeVoting() { return t("Результаты опроса до голосования", "Poll Results Before Voting"); }
    public static String stickerSize() { return t("Размер стикеров", "Sticker Size"); }
    public static String hideStickerTime() { return t("Без времени на стикерах", "No Time on Stickers"); }
    public static String filterZalgo() { return t("Фильтр «zalgo»-текста", "Filter \u201CZalgo\u201D Text"); }
    public static String hideReactionsPrivate() { return t("Скрыть реакции в личных чатах", "Hide Reactions in Private Chats"); }
    public static String hideReactionsGroups() { return t("Скрыть реакции в группах", "Hide Reactions in Groups"); }
    public static String hideReactionsChannels() { return t("Скрыть реакции в каналах", "Hide Reactions in Channels"); }
    public static String removeBubbleTail() { return t("Пузыри без «хвостика»", "No Bubble Tails"); }
    public static String exactNumbers() { return t("Точные числа вместо 12K", "Exact Numbers (12,345, Not 12K)"); }
    public static String hideComposeButton() { return t("Скрыть кнопку «Новое сообщение»", "Hide \u201CNew Message\u201D Button"); }
    public static String alwaysSendHD() { return t("Всегда отправлять фото в HD", "Always Send Photos in HD"); }
    public static String hideCameraTile() { return t("Без камеры в меню вложений", "No Camera in Attachment Menu"); }
    public static String videoSeek() { return t("Шаг перемотки видео", "Video Skip Step"); }
    public static String inlineCalculator() { return t("Калькулятор в поле ввода (2+2=)", "Calculator in Message Field (2+2=)"); }
    public static String pauseMediaOnMinimize() { return t("Пауза медиа при сворачивании", "Pause Media When Minimized"); }
    public static String galleryVideoNoteButton() { return t("Кнопка «Кружок» во вложениях", "Video Note Button in Attachments"); }
    public static String showAppStoreRestricted() { return t("Каналы, скрытые на Android", "Channels Hidden on Android"); }
    public static String showObservedActivity() { return t("Последняя активность в шапке чата", "Last Activity in Chat Header"); }
    public static String relativeLastSeen() { return t("«Был(а) 3 ч. назад»", "\u201CLast Seen 3 Hours Ago\u201D"); }
    public static String chatListTitle() { return t("Заголовок списка чатов", "Chat List Title"); }
    public static String chatListTitleDefault() { return t("Чаты", "Chats"); }
    public static String chatListTitleHint() { return t("Пусто — обычный «Чаты». До 32 символов.", "Empty for the usual \u201CChats\u201D. Up to 32 characters."); }
    public static String hideOwnPhone() { return t("Скрыть свой номер в настройках", "Hide My Number in Settings"); }
    public static String showDataCenter() { return t("Показывать DC в профиле", "Show DC in Profiles"); }
    public static String squareAvatars() { return t("Квадратные аватарки (с перезапуска)", "Square Avatars (After Restart)"); }
    public static String confirmVoiceSend() { return t("Подтверждать голосовые и кружки", "Confirm Voice and Round Videos"); }
    public static String voiceEffect() { return t("Изменение голоса", "Voice Changer"); }
    public static String voiceEffectInCalls() { return t("Менять голос в звонках", "Change Voice in Calls"); }
    public static String voiceEffectInRecordings() { return t("Менять в голосовых и кружках", "Change Voice in Recordings"); }
    public static String soundpad() { return t("Саундпад", "Soundpad"); }
    public static String soundpadInCalls() { return t("Саундпад в звонках", "Soundpad in Calls"); }
    public static String soundpadHint() { return t("Нажмите, и звук услышат все в звонке. Свой звук можно удержать, чтобы изменить.", "Tap, and everyone in the call hears it. Hold a sound of your own to change it."); }
    public static String soundpadHintOwn() { return t("Нажмите, и звук услышат все в звонке. Свой звук: удерживайте голосовое в чате → AstraGram → «В саундпад».", "Tap, and everyone in the call hears it. For a sound of your own, hold a voice message in a chat → AstraGram → Add to Soundpad."); }
    public static String soundpadMuted() { return t("Включите микрофон: без него звук никто не услышит.", "Turn your microphone on: nobody hears the sound without it."); }
    public static String soundpadVolume() { return t("Громкость звука", "Sound Volume"); }
    public static String soundpadAdd() { return t("В саундпад", "Add to Soundpad"); }
    public static String soundpadName() { return t("Название звука", "Sound Name"); }
    public static String soundpadNameHint() { return t("Эмодзи в начале станет картинкой кнопки. Берутся первые 10 секунд.", "An emoji at the start becomes the button's picture. The first 10 seconds are used."); }
    public static String soundpadNamePlaceholder() { return t("😂 Название", "😂 Name"); }
    public static String soundpadNameDefault() { return t("🎙 Голосовое", "🎙 Voice"); }
    public static String soundpadSave() { return t("Сохранить", "Save"); }
    public static String soundpadRename() { return t("Переименовать", "Rename"); }
    public static String soundpadDelete() { return t("Удалить", "Delete"); }
    public static String soundpadAdded() { return t("Добавлено. Звук ждёт на кнопке «Саундпад» во время звонка.", "Added. The sound is on the Soundpad button during a call."); }
    public static String soundpadFull() { return t("В саундпаде уже 24 своих звука. Удалите лишний во время звонка.", "The soundpad already has 24 sounds of yours. Delete one during a call."); }
    public static String soundpadFailed() { return t("Не удалось взять звук из этого сообщения", "The sound of this message could not be used"); }
    public static String dimDeletedMessages() { return t("Удалённые — полупрозрачные", "Dim Deleted Messages"); }
    public static String revealSpoilers() { return t("Показывать спойлеры сразу", "Reveal Spoilers"); }
    public static String sendSilentlyByDefault() { return t("Отправлять без звука", "Send Silently by Default"); }
    public static String hidePremiumStatuses() { return t("Скрыть эмодзи-статусы у имён", "Hide Emoji Statuses"); }
    public static String allMessagesFromUser() { return t("Все сообщения участника", "All Messages from Member"); }
    public static String copyPhoto() { return t("Копировать фото", "Copy Photo"); }
    public static String hideAppBadge() { return t("Без цифры на иконке приложения", "No Badge on App Icon"); }
    public static String screenEffects() { return t("Эффекты на экране", "Screen Effects"); }
    public static String keyboardLook() { return t("Клавиатуры", "Keyboards"); }
    public static String saveToSavedMessages() { return t("В Избранное", "Save to Saved Messages"); }
    public static String savedToSavedMessages() { return t("Сохранено в Избранное", "Saved to Saved Messages"); }
    public static String monochromePlainBackground() { return t("Однотонный фон чатов", "Plain Chat Background"); }
    public static String astraBadge() { return t("Значок AstraGram у имени", "AstraGram Badge by My Name"); }
    public static String streaks() { return t("🔥 Огоньки", "🔥 Streaks"); }
    public static String astraBadgeClear() { return t("Убрать метку из имени", "Remove Mark from Name"); }
    public static String astraBadgeCleared() { return t("Метка AstraGram убрана из имени, значок выключен", "The AstraGram mark is removed from your name and the badge is off"); }
    public static String astraBadgeNothing() { return t("В имени нет метки AstraGram, значок выключен", "Your name has no AstraGram mark; the badge is off"); }
    public static String securityHeader() { return t("БЕЗОПАСНОСТЬ", "SECURITY"); }
    public static String securityCheck() { return t("Проверка безопасности", "Security Check"); }
    public static String lockedChats() { return t("Чаты под замком", "Locked Chats"); }
    public static String bulkSave() { return t("Сохранить медиа и файлы", "Save Media and Files"); }
    public static String installation() { return t("Установка и подпись", "Installation and Signing"); }
    public static String hiddenChats() { return t("Скрытые чаты", "Hidden Chats"); }
    public static String hiddenChatsReason() { return t("Открыть скрытые чаты", "Open hidden chats"); }
    public static String hiddenChatsEmpty() { return t("Скрытых чатов нет.", "No hidden chats."); }
    public static String hiddenChatsNote() { return t("Скрытые чаты не видны в списке и поиске. Уведомления отключены. Для входа нужен отпечаток или код устройства. Удерживайте чат, чтобы вернуть его в список.", "Hidden chats are excluded from the list, search and notifications. Use a fingerprint or the device passcode to open them. Touch and hold a chat to unhide it."); }
    public static String hiddenChatsNeedsPasscode() { return t("Сначала установите код-пароль в настройках устройства. Он понадобится для доступа к скрытым чатам.", "Set a passcode in your device settings first. You’ll need it to access hidden chats."); }
    public static String unhideChat() { return t("Показать чат", "Unhide Chat"); }
    public static String unhideChatConfirm() { return t("Вернуть чат в список и поиск? Уведомления снова будут зависеть от настроек чата.", "Show this chat in the list and search again? Its usual notification settings will apply."); }
    public static String secondPasscode() { return t("Второй код-пароль", "Second Passcode"); }
    public static String secondPasscodeOn() { return t("Вкл.", "On"); }
    public static String secondPasscodeOff() { return t("Выкл.", "Off"); }
    public static String secondPasscodeNeedsMain() { return t("Сначала включите обычный код-пароль: Настройки → Конфиденциальность → «Код-пароль».", "Turn on the ordinary passcode first: Settings → Privacy and Security → Passcode."); }
    public static String secondPasscodeChange() { return t("Изменить второй код", "Change Second Passcode"); }
    public static String secondPasscodeNote() { return t("Введите его на экране блокировки вместо обычного, и AstraGram откроется без выбранных чатов. Вернуть их может только обычный код.", "Enter it on the lock screen instead of the ordinary one, and AstraGram opens without the chosen chats. Only the ordinary passcode brings them back."); }
    public static String secondPasscodeChats() { return t("Скрываемые чаты", "Chats to Hide"); }
    public static String secondPasscodeChatsNote() { return t("С обычным кодом они остаются на своих местах. У каждого аккаунта свой список: выберите чаты и в остальных. Виджет не показывает эти чаты никогда.", "With the ordinary passcode they stay where they are. Each account has a list of its own, so choose chats in the others too. The widget never shows these chats."); }
    public static String secondPasscodeRules() { return t("Со вторым кодом не видно и чатов из «Скрытых», а этой строки нет в настройках. Кошелёк им не открыть, обычный код-пароль не выключить.\n\nПока второй код включён, отпечаток не открывает AstraGram: иначе он показал бы все чаты. После входа по второму коду отпечаток работает и чаты не возвращает.\n\nЗвонок от человека из скрытого чата будет виден: его показывает сам телефон.", "With the second passcode, the chats in Hidden Chats are gone too, and this row is not in the settings. It neither opens the wallet nor turns the ordinary passcode off.\n\nWhile the second passcode is on, the fingerprint does not open AstraGram, as it would show every chat. After the second passcode is entered, the fingerprint works and does not bring the chats back.\n\nA call from a person in a hidden chat still shows: the phone displays it."); }
    public static String secondPasscodeSame() { return t("Второй код совпадает с обычным. Придумайте другой.", "The second passcode is the same as the ordinary one. Choose another."); }
    public static String secondPasscodeFailed() { return t("Не получилось сохранить. Попробуйте ещё раз.", "Could not save. Please try again."); }
    public static String secondPasscodeWentOff() { return t("Второй код-пароль выключен", "Second Passcode Is Off"); }
    public static String secondPasscodeWentOffText() { return t("Он должен быть того же вида, что и основной. Задайте его заново: AstraGram → Безопасность → «Второй код-пароль».", "It has to be of the same kind as the main one. Set it again in AstraGram → Security → Second Passcode."); }
    public static String secondPasscodeTurnOff() { return t("Выключить второй код", "Turn Off Second Passcode"); }
    public static String secondPasscodeTurnOffText() { return t("Список скрываемых чатов очистится во всех аккаунтах. Сами чаты останутся.", "The list of chats to hide is cleared in every account. The chats themselves stay."); }
    public static String hiddenChatsEdit() { return t("Изменить список", "Edit list"); }
    public static String lockedChatsNone() { return t("Нет", "None"); }
    public static String lockedChatsReason() { return t("Изменить список защищённых чатов", "Change the list of locked chats"); }
    public static String biometricForAstraGram() { return t("Отпечаток для настроек AstraGram", "Fingerprint for AstraGram Settings"); }
    public static String hideInAppSwitcher() { return t("Скрывать в переключателе", "Hide in App Switcher"); }
    public static String blockThirdPartyKeyboards() { return t("Запретить сторонние клавиатуры", "Block Third-Party Keyboards"); }
    public static String botWidgets() { return t("Интерактивные сообщения ботов", "Interactive Bot Messages"); }
    public static String warnSuspiciousLinks() { return t("Предупреждать о ссылках", "Warn About Links"); }
    public static String stripLinkTrackers() { return t("Убирать трекеры из ссылок", "Remove Trackers from Links"); }
    public static String clipboardExpire() { return t("Очищать буфер через минуту", "Clear Clipboard in a Minute"); }
    public static String clipboardLocalOnly() { return t("Буфер только на этом устройстве", "Local-Only Clipboard"); }
    public static String telegramPrivacy() { return t("Конфиденциальность Telegram", "Telegram Privacy"); }
    public static String securityFooter() { return t("Чаты под замком скрывают текст в списке. Сторонние клавиатуры видят всё, что вы набираете.", "Locked chats hide their text in the chat list. Third-party keyboards see everything you type."); }
    public static String pluginInstallTitle() { return t("Установить плагин?", "Install the Plugin?"); }
    public static String pluginInstallWarning() { return t("Плагин — это программа: она видит ваши сообщения и может менять то, что вы отправляете. Устанавливайте плагины только из источников, которым доверяете.", "A plugin is a program: it sees your messages and can change what you send. Install plugins only from sources you trust."); }
    public static String pluginInstallConfirm() { return t("Установить", "Install"); }
    public static String pluginStore() { return t("Магазин плагинов", "Plugin Store"); }
    public static String pluginStoreCommandsHint() { return t("команды", "commands"); }
    public static String pluginStoreIntro() { return t("Код каждого плагина проверен и открыт. Плагины из магазина не выходят в интернет и видят только то, что написано на их странице.", "The code of every plugin is checked and open. Plugins from the store cannot go online and see only what their page says."); }
    public static String pluginStoreOffline() { return t("Не удалось обновить магазин. Показаны плагины, которые уже загружены в приложение.", "Couldn't update the store. These are the plugins the app already has."); }
    public static String pluginStoreInstalled() { return t("Установлен", "Installed"); }
    public static String pluginStoreUpdateAvailable() { return t("Есть обновление", "Update available"); }
    public static String pluginStoreEnabled() { return t("Включён", "Enabled"); }
    public static String pluginStoreUsage() { return t("КАК ПОЛЬЗОВАТЬСЯ", "HOW TO USE"); }
    public static String pluginStoreAccess() { return t("ЧТО ВИДИТ ПЛАГИН", "WHAT THE PLUGIN SEES"); }
    public static String pluginStoreAccessFooter() { return t("За этим следит AstraGram: чего нет в списке, плагин не получит.", "AstraGram enforces this: a plugin does not get what is not on the list."); }
    public static String pluginStoreNoNetwork() { return t("Нет доступа к интернету, файлам, контактам и аккаунту", "No access to the internet, files, contacts or your account"); }
    public static String pluginStoreVersion() { return t("Версия", "Version"); }
    public static String pluginStoreAuthor() { return t("Автор", "Author"); }
    public static String pluginStoreSource() { return t("Исходный код", "Source Code"); }
    public static String pluginStoreGone() { return t("Этого плагина больше нет в магазине.", "This plugin is no longer in the store."); }
    public static String pluginVerified() { return t("✓ Проверен, из магазина AstraGram", "✓ Checked, from the AstraGram store"); }
    public static String pluginNotVerified() { return t("Не из магазина, AstraGram его не проверял", "Not from the store, not checked by AstraGram"); }
    public static String ownProfileMenuText() { return t("Свои значения в профиле. Это только вид: в Telegram ничего не меняется.", "Values of your own on your profile. Only the look: nothing changes on Telegram."); }
    public static String ownProfileTitle() { return t("Свои значения", "Your Own Values"); }
    public static String ownProfileBalancesHeader() { return t("БАЛАНСЫ", "BALANCES"); }
    public static String ownProfileProfileHeader() { return t("ПРОФИЛЬ", "PROFILE"); }
    public static String ownProfileCheck() { return t("Галочка", "Check Mark"); }
    public static String ownProfileStars() { return t("Баланс звёзд", "Stars Balance"); }
    public static String ownProfileGrams() { return t("Баланс Gram", "Gram Balance"); }
    public static String ownProfileRating() { return t("Рейтинг", "Rating"); }
    public static String ownProfilePhone() { return t("Номер", "Number"); }
    public static String serverPremiumCopyProtection() { return t("Запрет пересылки для двоих включает сервер Telegram, для него нужен Telegram Premium", "Telegram's server turns sharing off for both of you, and it takes Telegram Premium"); }
    public static String serverPremiumWallpaper() { return t("Фон поставлен у вас. Для собеседника его ставит сервер Telegram, для этого нужен Telegram Premium", "The wallpaper is set for you. For the other person it is set by Telegram's server, which takes Telegram Premium"); }
    public static String diceStakeTitle() { return t("Ставка на кубик", "Dice Stake"); }
    public static String diceStakeText() { return t("Поставьте Gram с баланса Money и бросьте кубик. Выигрыш вернётся на тот же баланс.", "Stake Gram from your Money balance and roll the dice. What you win returns to the same balance."); }
    public static String gramCopyLink() { return t("Скопировать ссылку", "Copy Link"); }
    public static String gramReceiveText() { return t("Откройте профиль по ссылке\nили отсканируйте QR-код.", "Open the profile by the link\nor scan the QR code."); }
    public static String gramInfoTitle() { return t("Gram в AstraGram", "Gram in AstraGram"); }
    public static String gramInfoText() { return t("Баланс в профиле и переводы прямо в чате.", "A balance in your profile and transfers right in the chat."); }
    public static String gramInfoSendTitle() { return t("Переводы друзьям", "Transfers to Friends"); }
    public static String gramInfoSendText() { return t("Отправляйте Gram из профиля человека или из раздела Money.", "Send Gram from a person's profile or from Money."); }
    public static String gramInfoCardTitle() { return t("Карточка в профиле", "A Card in the Profile"); }
    public static String gramInfoCardText() { return t("На ней баланс, до трёх подарков и QR-код со ссылкой на профиль.", "It has the balance, up to three gifts and a QR code with the profile's link."); }
    public static String gramInfoPlayTitle() { return t("Это игровые Gram", "This Is Play Gram"); }
    public static String gramInfoPlayText() { return t("Они есть только в AstraGram: их нельзя вывести, продать или отправить в сеть TON.", "It exists only in AstraGram: it can't be withdrawn, sold or sent to the TON network."); }
    public static String ownProfileWallet() { return t("Кошелёк Gram", "Gram Wallet"); }
    public static String ownProfileWalletHint() { return t("Баланс под именем в профиле. Другие пользователи AstraGram увидят его с пометкой «AstraGram», если включено подключение к серверу AstraGram. Пустое поле вернёт настоящий.", "The balance under the name on your profile. Other AstraGram users see it marked \"AstraGram\" while the AstraGram server connection is on. An empty field brings the real one back."); }
    public static String ownProfileUsernames() { return t("Юзернеймы", "Usernames"); }
    public static String ownProfileUsernamesHint() { return t("До 5 через пробел, от 4 символов: латиница, цифры и _. Свободные увидят и другие пользователи AstraGram, с пометкой. Занятые кем-то видны только вам. Пустое поле уберёт их.", "Up to 5 separated by spaces, from 4 characters: Latin letters, digits and _. Other AstraGram users see the free ones too, marked. The ones somebody has are visible only to you. An empty field takes them off."); }
    public static String ownProfileCheckAdded() { return t("Галочка в профиле. У себя вы видите синюю, другие пользователи AstraGram видят фиолетовую с пометкой ✎", "The check mark is on your profile. You see a blue one, other AstraGram users a purple one marked ✎"); }
    public static String ownProfileCheckStyle() { return t("Вид значка", "Badge Style"); }
    public static String ownProfileCheckStyleHint() { return t("Значок рядом с именем. Другие пользователи AstraGram увидят его фиолетовым.", "The badge beside the name. Other AstraGram users see it in purple."); }
    public static String visualBadgeLabel() { return t("Значок AstraGram", "AstraGram badge"); }
    public static String ownProfileProgress() { return t("Прогресс рейтинга", "Rating Progress"); }
    public static String ownProfileProgressHint() { return t("Очки и сколько нужно до следующего уровня, например 62711/90000. Видно только вам. Пустое поле вернёт обычный прогресс.", "The points and what the next level takes, such as 62711/90000. Only you see it. An empty field brings the usual progress back."); }
    public static String ownProfileChannel() { return t("Канал", "Channel"); }
    public static String ownProfileChannelHint() { return t("Любой публичный канал: @имя или ссылка. Он появится в вашем профиле, видно это только вам. Пустое поле уберёт его.", "Any public channel: @name or a link. It shows on your profile, and only you see it. An empty field takes it off."); }
    public static String ownProfileChannelNotFound() { return t("Такого публичного канала нет", "There is no such public channel"); }
    public static String ownProfilePhonePrice() { return t("Цена номера", "Number Price"); }
    public static String ownProfileGiftPrice() { return t("Цена подарка", "Gift Price"); }
    public static String ownProfilePriceHint() { return t("Сколько TON, например 4100. Видно только вам, с подписью AstraGram. Пустое поле уберёт цену.", "How many TON, such as 4100. Only you see it, with AstraGram's name. An empty field takes the price off."); }
    public static String doubleBottom() { return t("Двойное дно", "Double Bottom"); }
    public static String doubleBottomWrite() { return t("Спрятать другой текст", "Hide Another Text"); }
    public static String doubleBottomRead() { return t("Прочитать спрятанное", "Read the Hidden Text"); }
    public static String doubleBottomMark() { return t("Точка у «Двойного дна»", "Dot for Double Bottom"); }
    public static String doubleBottomPlaceholder() { return t("Спрятанный текст", "Hidden text"); }
    public static String doubleBottomNote() { return t("Это прячет текст от тех, кто смотрит в экран, и от обычного Telegram. Это не шифрование: кто знает способ, сможет прочитать. При пересылке спрятанное уходит вместе с сообщением.", "This hides the text from anyone looking at the screen and from the regular Telegram app. It is not encryption: someone who knows the method can read it. When forwarded, the hidden text goes along."); }
    public static String doubleBottomNext() { return t("Продолжить", "Continue"); }
    public static String doubleBottomTooLong() { return t("Не помещается в одно сообщение. Сократите текст", "It doesn't fit in one message. Make the text shorter"); }
    public static String doubleBottomNeedsPlus() { return t("Обычное сообщение, внутри которого другой текст. Читают его все с AstraGram бесплатно, а прятать можно с AstraGram Plus.", "An ordinary message with another text inside. Everyone with AstraGram reads it for free; hiding one takes AstraGram Plus."); }
    public static String askChats() { return t("Спроси свои чаты", "Ask Your Chats"); }
    public static String askThisChat() { return t("Спросить этот чат", "Ask This Chat"); }
    public static String askPlaceholder() { return t("Что найти?", "What are you looking for?"); }
    public static String askFind() { return t("Найти", "Find"); }
    public static String askAbout() { return t("Спросите своими словами. AstraGram найдёт ответ в сообщениях, а если прочитать голосовые и фото, то и в них.", "Ask in your own words. AstraGram finds the answer in messages, and in voice messages and photos once they are read."); }
    public static String askExamplesHeader() { return t("НАПРИМЕР", "FOR EXAMPLE"); }
    public static String askResultsHeader() { return t("ОТВЕТЫ", "ANSWERS"); }
    public static String askSearching() { return t("Ищу…", "Searching…"); }
    public static String askNothing() { return t("Ничего не нашлось. Попробуйте другие слова или прочитайте голосовые и фото ниже.", "Nothing found. Try other words, or read voice messages and photos below."); }
    public static String askTooShort() { return t("Напишите, что искать", "Write what to look for"); }
    public static String askVoice() { return t("голосовое", "voice message"); }
    public static String askPhoto() { return t("на фото", "on a photo"); }
    public static String askReadHeader() { return t("ГОЛОСОВЫЕ И ФОТО", "VOICE MESSAGES AND PHOTOS"); }
    public static String askRead() { return t("Прочитать голосовые и фото", "Read Voice Messages and Photos"); }
    public static String askCounting() { return t("Считаю сообщения… Остановить", "Counting messages… Stop"); }
    public static String askReadAll() { return t("Прочитать новые", "Read New Ones"); }
    public static String askForget() { return t("Забыть прочитанное", "Forget What Was Read"); }
    public static String askForgetConfirm() { return t("AstraGram сотрёт с этого телефона всё, что прочитал в голосовых и на фото. Сами сообщения останутся.", "AstraGram erases from this phone everything it read in voice messages and photos. The messages themselves stay."); }
    public static String askNeedsPlus() { return t("Спросите своими словами, и AstraGram найдёт ответ в сообщениях, голосовых и на фото. Бесплатные вопросы закончились, дальше это часть AstraGram Plus.", "Ask in your own words, and AstraGram finds the answer in messages, voice messages and photos. The free questions are used up; from here it is part of AstraGram Plus."); }
    public static String plusOpen() { return t("Открыть Plus", "Open Plus"); }
    public static String plusTalk() { return t("В чатах: «Двойное дно». Напишите обычное сообщение, удержите кнопку отправки и выберите «Спрятать другой текст».\n\n«Спроси свои чаты»: ищет ответ в переписке, голосовых и на фото. Открывается в настройках AstraGram и в меню «…» профиля.", "In chats: Double Bottom. Write an ordinary message, hold the send button and pick “Hide Another Text”.\n\nAsk Your Chats: finds the answer in messages, voice messages and photos. It is in AstraGram settings and in the “…” menu of a profile."); }
    public static String plusAbout() { return t("Оформление профиля, которое видят все с AstraGram. В обычном Telegram его не видно. Попробуйте ниже, как это выглядит: до покупки видите только вы.", "A profile look everyone with AstraGram sees. It does not show in the regular Telegram app. Try it below: until you buy it, only you see it."); }
    public static String plusActiveForever() { return t("У вас Plus навсегда. Спасибо! Оформление видят все с AstraGram.", "You have Plus forever. Thank you! Everyone with AstraGram sees your look."); }
    public static String plusGift() { return t("Подарить Plus", "Give Plus as a Gift"); }
    public static String plusGiftTitle() { return t("Подарить AstraGram Plus", "Give AstraGram Plus"); }
    public static String plusGiftMonth() { return t("1 месяц", "1 Month"); }
    public static String plusGiftYear() { return t("12 месяцев", "12 Months"); }
    public static String plusGiftOnlyPeople() { return t("Plus можно подарить только человеку: не боту и не удалённому аккаунту", "Plus can only be given to a person, not to a bot or a deleted account"); }
    public static String plusGiftHint() { return t("Оплачивается один раз, само не продлевается. Если Plus уже есть, подарок добавит время. В первые 3 дня звёзды можно вернуть на экране AstraGram Plus, один раз на аккаунт.", "Paid once, does not renew. If they already have Plus, the gift adds time. In the first 3 days you can take the Stars back on the AstraGram Plus screen, once per account."); }
    public static String plusRefundGiftText() { return t("Звёзды вернутся вам, а подаренное время у получателя пропадёт. Вернуть самому можно один раз на аккаунт.", "The Stars come back to you, and the recipient loses the gifted time. You can do this once per account."); }
    public static String plusPaymentHint() { return t("Оплата звёздами Telegram. Месяц продлевается сам каждые 30 дней, отключить можно здесь. 12 месяцев оплачиваются один раз. В первые 3 дня звёзды можно вернуть, один раз на аккаунт.", "Paid in Telegram Stars. The month renews every 30 days until you turn it off here. 12 months are paid once. In the first 3 days you can take the Stars back, once per account."); }
    public static String plusLayoutHeader() { return t("РАСПОЛОЖЕНИЕ", "LAYOUT"); }
    public static String plusLayoutHint() { return t("Каждую часть можно настроить отдельно. Без аватарки фото открывается касанием имени. В обычном Telegram профиль выглядит как всегда, и фото там видно.", "Set up each part on its own. Without the avatar, a tap on the name opens the photo. In the regular Telegram app the profile looks as always, photo included."); }
    public static String plusTemplates() { return t("Готовые виды", "Presets"); }
    public static String plusOwnLayout() { return t("Свой", "Custom"); }
    public static String plusAvatarTitle() { return t("Аватарка", "Avatar"); }
    public static String plusGiftsPlaceTitle() { return t("Подарки", "Gifts"); }
    public static String plusSideTitle() { return t("Имя", "Name"); }
    public static String plusFontTitle() { return t("Шрифт имени", "Name Font"); }
    public static String plusEntranceTitle() { return t("Появление имени", "Name Entrance"); }
    public static String plusBackgroundBlack() { return t("Чёрный", "Black"); }
    public static String plusLookHeader() { return t("ОФОРМЛЕНИЕ", "LOOK"); }
    public static String plusBadge() { return t("Значок Plus", "Plus Badge"); }
    public static String plusName() { return t("Цвета имени", "Name Colors"); }
    public static String plusFrame() { return t("Рамка аватарки", "Avatar Frame"); }
    public static String plusBackground() { return t("Фон профиля", "Profile Background"); }
    public static String plusNumber() { return t("Номер AstraGram", "AstraGram Number"); }
    public static String plusNumberHint() { return t("Личный номер от 1 до 999999, один на всех. Его видно в вашем профиле. Это номер AstraGram, а не телефон и не номер Telegram.", "Your personal number from 1 to 999999, nobody else has it. It shows on your profile. It is an AstraGram number, not a phone or a Telegram number."); }
    public static String plusNumberCopied() { return t("Номер AstraGram скопирован", "AstraGram number copied"); }
    public static String plusNumberTaken() { return t("Этот номер уже занят", "This number is taken"); }
    public static String plusNumberNeeds() { return t("Номер можно выбрать с AstraGram Plus", "You can pick a number with AstraGram Plus"); }
    public static String plusNone() { return t("Нет", "None"); }
    public static String plusEffect() { return t("Эффект", "Effect"); }
    public static String plusOwnColor() { return t("Свой цвет", "Custom Color"); }
    public static String plusMedia() { return t("Фото, GIF или видео", "Photo, GIF or Video"); }
    public static String plusMediaCrop() { return t("Размер и положение", "Size and Position"); }
    public static String plusMediaCropHint() { return t("Сдвигайте и растягивайте фон пальцами. Двойное нажатие вернёт обычный размер.", "Drag and pinch the background. Double-tap for the usual size."); }
    public static String plusMediaCropZoom() { return t("Размер фона", "Background size"); }
    public static String plusMediaPhoto() { return t("Фото", "Photo"); }
    public static String plusMediaVideo() { return t("Видео", "Video"); }
    public static String plusMediaHint() { return t("Видео на фоне идёт без звука, первые 10 секунд по кругу. Фон видят все с AstraGram и разработчик, поэтому не ставьте личное.", "A video background plays its first 10 seconds in a loop, without sound. Everyone with AstraGram and the developer can see it, so don't use anything private."); }
    public static String plusMediaPreparing() { return t("Готовлю фон…", "Preparing the background…"); }
    public static String plusMediaUnreadable() { return t("Не получилось прочитать этот файл. Попробуйте другой", "Couldn't read this file. Try another one"); }
    public static String plusMediaDone() { return t("Фон загружен, его видят все с AstraGram", "The background is uploaded, everyone with AstraGram sees it"); }
    public static String plusMediaLimit() { return t("Сегодня фон меняли слишком часто. Попробуйте завтра", "The background was changed too often today. Try tomorrow"); }
    public static String plusOwnColors() { return t("Свои", "Custom"); }
    public static String plusGiftsActive() { return t("С Plus другие видят все ваши подарки AstraGram.", "With Plus others see all your AstraGram gifts."); }
    public static String plusOthersFree() { return t("Все остальные функции AstraGram бесплатны.", "Every other AstraGram feature is free."); }
    public static String plusTerms() { return t("Условия", "Terms"); }
    public static String plusCancel() { return t("Отключить продление", "Turn Renewal Off"); }
    public static String plusCancelText() { return t("Plus будет работать до конца оплаченного месяца.", "Plus works until the end of the paid month."); }
    public static String plusCancelTextGifted() { return t("Списаний больше не будет. Plus будет работать до конца оплаченного месяца, а за ним пойдёт подаренное время.", "There will be no more payments. Plus works until the end of the paid month, and the gifted time follows it."); }
    public static String plusCanceled() { return t("Продление отключено", "Renewal is off"); }
    public static String plusRefundText() { return t("Звёзды вернутся вам. Вернуть самому можно один раз на аккаунт.", "The Stars come back to you. You can do this once per account."); }
    public static String plusRefunded() { return t("Звёзды вернулись вам", "The Stars are back with you"); }
    public static String plusBought() { return t("AstraGram Plus включён!", "AstraGram Plus is on!"); }
    public static String plusFailed() { return t("Не получилось. Проверьте интернет и попробуйте ещё раз", "Couldn't do it. Check the connection and try again"); }
    public static String plusLoading() { return t("Загрузка…", "Loading…"); }
    public static String plusNotOnSale() { return t("AstraGram Plus сейчас не продаётся.", "AstraGram Plus is not on sale now."); }
    public static String plusHas() { return t("У этого человека AstraGram Plus", "This person has AstraGram Plus"); }
    public static String plusFirst() { return t("Один из первых", "One of the First"); }
    public static String plusFirstText() { return t("Этот аккаунт пользовался AstraGram ещё до запуска Plus. Купить эту надпись нельзя", "This account used AstraGram before Plus was launched. This can't be bought"); }
    public static String moneyTopUp() { return t("Пополнить", "Add Funds"); }
    public static String moneyToppedUp() { return t("Пополнение", "Top-up"); }
    public static String moneySend() { return t("Отправить", "Send"); }
    public static String moneyOperations() { return t("Операции", "Transactions"); }
    public static String moneyCollectibles() { return t("Коллекционное", "Collectibles"); }
    public static String moneyNoOperations() { return t("Операций пока нет.", "No transactions yet."); }
    public static String giftUpgradeText() { return t("Подарок получит свой номер, модель, фон и узор. Его увидят пользователи AstraGram.", "The gift gets its own number, model, backdrop and symbol. AstraGram users see it."); }
    public static String giftUpgradePriceTitle() { return t("Своя цена", "Your Price"); }
    public static String giftUpgradePrice() { return t("На подарке можно указать цену. Продать его за деньги нельзя.", "You can put a price on the gift. It can't be sold for money."); }
    public static String giftUpgradeWear() { return t("Подарок можно носить у имени: это видят пользователи AstraGram.", "You can wear the gift by your name: AstraGram users see it."); }
    public static String moneyNoCollectibles() { return t("Здесь появятся ваш номер и улучшенные подарки.", "Your number and upgraded gifts will be here."); }
    public static String moneyFooter() { return t("Это игровые Gram из AstraGram, не деньги: их нельзя вывести или потратить в Telegram.", "This is play Gram from AstraGram, not money: it cannot be withdrawn or spent on Telegram."); }
    public static String moneyMayNotReachTitle() { return t("Gram могут не дойти", "The Gram may not arrive"); }
    public static String moneySendAnyway() { return t("Всё равно отправить", "Send Anyway"); }
    public static String moneyTopUpHint() { return t("Сколько Gram добавить.", "How many Gram to add."); }
    public static String moneyEmpty() { return t("Сначала пополните баланс", "Add funds first"); }
    public static String moneyNotEnough() { return t("На балансе столько нет", "The balance does not have that much"); }
    public static String moneyFailed() { return t("Не получилось отправить, Gram вернулись на баланс. Проверьте интернет и попробуйте ещё раз", "Couldn't send, the Gram is back on the balance. Check the connection and try again"); }
    public static String moneyLimit() { return t("Сегодня уже 30 переводов, больше можно завтра", "30 transfers today already, more tomorrow"); }
    public static String moneyConnectTitle() { return t("Подключить сервер AstraGram?", "Connect the AstraGram server?"); }
    public static String moneyConnect() { return t("Подключить", "Connect"); }
    public static String moneyQrCode() { return t("QR-код профиля", "Profile QR Code"); }
    public static String moneyQrCodeText() { return t("Покажите код, и вас откроют в Telegram, чтобы написать или отправить Gram.", "Show the code, and it opens you in Telegram to write or to send Gram."); }
    public static String starsHistory() { return t("История звёзд", "Stars History"); }
    public static String starsHistoryEmpty() { return t("Операций пока нет. Здесь появятся пополнения и покупки за звёзды.", "No transactions yet. Top-ups and what you buy with Stars will be here."); }
    public static String starsGift() { return t("Подарок", "Gift"); }
    public static String giftNotReady() { return t("Не получилось загрузить подарок. Проверьте интернет и попробуйте ещё раз", "Couldn't load the gift. Check the connection and try again"); }
    public static String cardOperation() { return t("Операция", "Transaction"); }
    public static String cardService() { return t("Сервис", "Service"); }
    public static String cardOpenMoney() { return t("Открыть Money", "Open Money"); }
    public static String cardPlayGram() { return t("Это игровые Gram", "This is play Gram"); }
    public static String cardChange() { return t("Изменить", "Change"); }
    public static String cardOwnCheck() { return t("Показывается рядом с именем в вашем профиле.", "Shown beside the name on your profile."); }
    public static String cardOwnAward() { return t("Показывается в вашем профиле.", "Shown on your profile."); }
    public static String cardOwnUsername() { return t("Показан в вашем профиле.", "Shown on your profile."); }
    public static String giftNumber() { return t("Номер подарка", "Gift Number"); }
    public static String giftNumberTaken() { return t("Этот номер уже занят, звёзды вернулись. Выберите другой", "This number is taken, the stars are back. Pick another"); }
    public static String giftNumberFailed() { return t("Не получилось, звёзды вернулись. Проверьте интернет и попробуйте ещё раз", "It didn't work, the stars are back. Check the connection and try again"); }
    public static String visualWalletExplanation() { return t("Баланс AstraGram: человек поставил его себе сам, этих денег в кошельке нет.", "An AstraGram balance the person set themselves: this money is not in the wallet."); }
    public static String visualUsername() { return t("юзернейм", "username"); }
    public static String visualUsernameExplanation() { return t("Юзернейм AstraGram: человек добавил его себе сам. В Telegram он ему не принадлежит.", "An AstraGram username the person added themselves. It is not theirs on Telegram."); }
    public static String ownProfileAwards() { return t("Награды", "Awards"); }
    public static String ownProfileAwardsText() { return t("Награды в профиле. Уровень бустов, место в аукционе и метку увидят и другие пользователи AstraGram, с пометкой ✎. Призы и доход видны только вам.", "Awards on your profile. Other AstraGram users see the boost level, the auction place and the tag too, marked ✎. Prizes and income are visible only to you."); }
    public static String ownProfileTag() { return t("Метка участника", "Member Tag"); }
    public static String ownProfileTagHint() { return t("До 16 символов. Увидят и другие пользователи AstraGram, с пометкой. Пустое поле уберёт метку.", "Up to 16 characters. Other AstraGram users see it too, marked. An empty field takes it off."); }
    public static String visualAwardExplanation() { return t("Награда AstraGram: человек поставил её себе сам, в Telegram её нет.", "An AstraGram award the person set themselves; it is not on Telegram."); }
    public static String ownProfileReset() { return t("Вернуть настоящие", "Bring Back the Real Ones"); }
    public static String ownProfileResetTitle() { return t("Вернуть настоящие значения?", "Bring back the real values?"); }
    public static String ownProfileResetText() { return t("Всё, что вы поставили сами, удалится: звёзды AstraGram, баланс и кошелёк Gram, рейтинг, номер, юзернеймы, галочка и награды. Подарки останутся. Их цены, значок, канал, прогресс рейтинга и история операций тоже удалятся.", "Everything you set yourself will be deleted: AstraGram Stars, the Gram balance and wallet, the rating, the number, the usernames, the check mark and the awards. The gifts stay. Their prices, the badge, the channel, the rating progress and the history of operations are deleted too."); }
    public static String ownProfileResetConfirm() { return t("Вернуть", "Bring Back"); }
    public static String ownProfileLocalHint() { return t("Видно только вам. Пустое поле вернёт настоящее значение.", "Only you see it. An empty field brings the real value back."); }
    public static String ownProfileRatingHint() { return t("Уровень от 1 до 999. Его увидят и другие пользователи AstraGram, с пометкой ✎, если включено подключение к серверу AstraGram. Пустое поле вернёт настоящий.", "A level from 1 to 999. Other AstraGram users see it too, marked ✎, while the AstraGram server connection is on. An empty field brings the real one back."); }
    public static String ownProfileBadValue() { return t("Такое значение не подходит", "This value does not fit"); }
    public static String ownProfilePhoneText() { return t("Показан в вашем профиле.", "Shown on your profile."); }
    public static String pinHistory() { return t("История закрепов", "Pin History"); }
    public static String pinHistoryLost() { return t("ПРОПАВШИЕ ЗАКРЕПЫ", "LOST PINS"); }
    public static String pinHistoryLostEmpty() { return t("Закрепы сами не пропадали.", "No pins were lost."); }
    public static String pinHistoryLog() { return t("ПОСЛЕДНИЕ ИЗМЕНЕНИЯ", "LATEST CHANGES"); }
    public static String pinHistoryLogEmpty() { return t("Изменений пока нет.", "No changes yet."); }
    public static String pinHistoryCopy() { return t("Скопировать", "Copy"); }
    public static String pinHistoryFooter() { return t("История этого аккаунта хранится только на этом устройстве. В копии нет названий и текста: только номера чатов. Скрытые чаты и чаты под замком в копии не указаны.", "This account's history stays on this device. A copy has no names or texts, only chat numbers. Hidden and locked chats are left out of it."); }
    public static String pinHistoryRestore() { return t("Вернуть закрепы", "Restore Pins"); }
    public static String pinHistoryRestoreFailed() { return t("Возвращать нечего.", "There is nothing to restore."); }
    public static String pinHistoryArchive() { return t("Архив", "Archive"); }
    public static String pageGhost() { return t("Режим призрака", "Ghost Mode"); }
    public static String pageHistory() { return t("Удалённые и правки", "Deleted and Edited"); }
    public static String pagePrivacy() { return t("Конфиденциальность", "Privacy"); }
    public static String pageSecurity() { return t("Безопасность", "Security"); }
    public static String pageAppearance() { return t("Оформление", "Appearance"); }
    public static String pageChats() { return t("Чаты и медиа", "Chats and Media"); }
    public static String pageNotifications() { return t("Уведомления", "Notifications"); }
    public static String pageStreaks() { return t("Огоньки", "Streaks"); }
    public static String pageGiftShop() { return t("Магазин подарков", "Gift Shop"); }
    public static String pageFeedback() { return t("Ошибки и идеи", "Bugs and Ideas"); }
    public static String pageDonate() { return t("Поддержать AstraGram", "Support AstraGram"); }
    public static String pageShareApp() { return t("Рассказать друзьям", "Tell Friends"); }
    public static String pageNewsChannel() { return t("Канал новостей", "News Channel"); }
    public static String shareAppText() { return t("AstraGram — открытый клиент Telegram: удалённые сообщения остаются, режим призрака, чаты под замком. Бесплатно:", "AstraGram is an open-source Telegram client: deleted messages stay, ghost mode, locked chats. Free:"); }
    public static String pageTools() { return t("AI и инструменты", "AI and Tools"); }
    public static String pageAbout() { return t("Об AstraGram", "About AstraGram"); }
    public static String valueOn() { return t("Вкл.", "On"); }
    public static String valueOff() { return t("Выкл.", "Off"); }
    public static String valuePartial() { return t("Частично", "Partly"); }
    public static String rootFooter() { return t("Настройки AstraGram действуют для всех аккаунтов на этом устройстве.", "AstraGram settings apply to all accounts on this device."); }

    /** What a setting does, shown on a long press. */
    public static String describe(int id) {
        switch (id) {
            case 1: return t("Включает сразу всё ниже: вас не видно в сети, не видно, что вы прочитали, печатаете или смотрели истории.", "Turns on everything below at once: nobody sees you online, reading, typing or viewing stories.");
            case 10: return t("Telegram не узнаёт, что вы в сети. Для других вы «был(а) недавно», даже когда сидите в приложении.", "Telegram is not told you are online. Others see \u201Clast seen recently\u201D even while you use the app.");
            case 11: return t("Собеседник не видит двух галочек: ваши прочтения не отправляются, пока вы сами не ответите.", "The other person sees no double check: reads are not sent until you reply.");
            case 12: return t("Можно смотреть истории — автор не увидит вас в списке просмотревших.", "Watch stories without appearing in the author's viewer list.");
            case 13: return t("Собеседник не видит «печатает…», пока вы набираете сообщение.", "The other person does not see \u201Ctyping\u2026\u201D while you write.");
            case 14: return t("Прослушанные голосовые и просмотренные кружки остаются для отправителя непрослушанными.", "Voice and round video messages you played stay unplayed for the sender.");
            case 15: return t("Когда вы отвечаете в чате, он отмечается прочитанным — иначе собеседник увидит ответ без прочтения.", "Replying in a chat marks it read, so the other person does not see a reply without a read.");
            case 17: return t("Поставили реакцию — чат отмечается прочитанным.", "Reacting to a message marks the chat read.");
            case 18: return t("Сообщения уходят через отложенную отправку, так вы не появляетесь «в сети» в момент отправки. Одноразовые медиа уходят сразу: отложить их Telegram не даёт.", "Messages go out through scheduling, so sending does not show you online. View-once media is sent at once: Telegram does not let it be scheduled.");
            case 4: return t("Одна кнопка заглушает уведомления сразу всех групп и каналов, личные чаты продолжают звонить.", "One button mutes every group and channel; private chats still notify.");
            case 21: return t("Если собеседник удалит сообщение, у вас оно останется. Хранится только на этом устройстве.", "Messages the other person deletes stay with you. Kept on this device only.");
            case 22: return t("Удалённые сообщения остаются прямо в чате с пометкой, а не только в списке «Удалённые».", "Deleted messages stay in the chat with a mark, not only in the Deleted list.");
            case 23: return t("Сохранять удалённые посты и в каналах. Занимает больше места.", "Also keep posts deleted in channels. Uses more space.");
            case 24: return t("Хранит прежние версии отредактированных сообщений — открыть через меню сообщения «История правок».", "Keeps earlier versions of edited messages; open them from the message menu, Edit History.");
            case 27: return t("Если собеседник изменит сообщение, прежний текст виден прямо в чате над новым. Все версии — в меню сообщения «История правок».", "When someone edits a message, its old text shows in the chat above the new one. All versions are in the message menu, Edit History.");
            case 216: return t("Удерживайте имя в шапке чата: обычные сообщения погаснут, а скрытое останется на своих местах. Это удалённые и изменённые сообщения, убранные реакции, прошлые имена и юзернеймы, удалённая переписка, а также сообщение, которое начали и не отправили. Нажмите на шапку ещё раз, чтобы вернуться. Собирается с момента включения и только на этом устройстве. Если выключить, удержание шапки открывает поиск по чату.", "Hold the name at the top of a chat: ordinary messages fade and what was hidden stays in its place. That is deleted and edited messages, reactions taken back, former names and usernames, a deleted chat history, and a message that was started but not sent. Tap the name again to go back. It is collected from the moment this is on, on this device only. When off, holding the name searches the chat.");
            case 25: return t("Одноразовые фото и видео не сгорают после просмотра — можно открыть снова.", "View-once photos and videos are not destroyed after viewing; you can open them again.");
            case 28: return t("Возвращает в чаты одноразовые фото, видео, кружки и голосовые, которые пропали, хотя их файлы ещё лежат на устройстве. Те, что вы сожгли сами до версии 1.0.96, могут вернуться тоже.", "Puts view-once photos, videos, round videos and voice messages that disappeared back into their chats when their files are still on this device. Those you burned yourself before 1.0.96 may come back too.");
            case 30: return t("Все сохранённые удалённые сообщения и правки, с поиском.", "All saved deleted messages and edits, searchable.");
            case 41: return t("Значок у удалённого сообщения в чате: готовый, например ❌ или 🗑️, любой свой или никакого.", "The mark beside a deleted message in a chat: a ready one such as ❌ or 🗑️, any of your own, or none.");
            case 42: return t("Свой значок вместо слова «изменено».", "Your own mark instead of the word \u201Cedited\u201D.");
            case 43: return t("Время у сообщений с секундами: 14:32:19.", "Message times with seconds: 14:32:19.");
            case 44: return t("Числовой ID пользователя, группы или канала в профиле. Нажмите — скопируется.", "The numeric ID of a user, group or channel in the profile. Tap to copy.");
            case 45: return t("Убирает рекламные посты внизу каналов.", "Removes sponsored posts at the end of channels.");
            case 46: return t("Убирает полосу историй над списком чатов.", "Removes the stories strip above the chat list.");
            case 47: return t("Перед отправкой стикера или GIF спрашивает подтверждение — чтобы не отправить случайно.", "Asks before sending a sticker or GIF, so none goes out by accident.");
            case 48: return t("Лёгкая вибрация при переключателях и действиях AstraGram.", "Light vibration on AstraGram switches and actions.");
            case 212: return t("Что и когда меняло закреплённые чаты этого аккаунта. Пропавшие закрепы можно вернуть.", "What changed this account's pinned chats, and when. Lost pins can be brought back.");
            case 52: return t("Сообщения заблокированных людей скрыты в группах.", "Messages from people you blocked are hidden in groups.");
            case 53: return t("Убирает блок «Похожие каналы» под каналами.", "Removes the Similar Channels block under channels.");
            case 54: return t("Без цифр непрочитанного на вкладках папок.", "No unread counts on folder tabs.");
            case 55: return t("Убирает вкладку «Все чаты», остаются только ваши папки.", "Removes the All Chats tab; only your folders stay.");
            case 201: return t("Переносит вкладки папок вниз, над панелью навигации.", "Moves chat folders to the bottom, above the navigation bar.");
            case 56: return t("В недавних стикерах помнится до 100 штук вместо 20.", "Up to 100 recent stickers instead of 20.");
            case 57: return t("Время у служебных сообщений: кто вошёл, закрепил, сменил название.", "Times on service messages: who joined, pinned, renamed.");
            case 58: return t("Ответы и цитаты без цветной полосы и фона отправителя — проще и спокойнее.", "Replies and quotes without the sender's colored bar and background.");
            case 59: return t("Перед отправкой каждого сообщения спрашивает «Отправить?».", "Asks \u201CSend?\u201D before every message.");
            case 150: return t("Что происходит при двойном тапе по сообщению: реакция, ответ, копирование, пересылка, в Избранное, изменение или ничего.", "What a double tap on a message does: reaction, reply, copy, forward, save to Saved Messages, edit or nothing.");
            case 151: return t("Убирает круглую кнопку «Поделиться» рядом с постами. Поделиться можно из меню сообщения.", "Removes the round Share button beside posts. Sharing stays in the message menu.");
            case 152: return t("Клавиатура прячется, как только вы начинаете листать чат.", "The keyboard hides as soon as you scroll a chat.");
            case 153: return t("Если сообщение начинается с упоминания, после него ставится запятая: «@ник, ».", "A mention at the start of a message gets a comma: \u201C@name, \u201D.");
            case 154: return t("**звёздочки**, __подчёркивания__ и `кавычки` отправляются как есть, а не превращаются в жирный и курсив.", "**Stars**, __underscores__ and `backticks` are sent as typed, not turned into bold or italic.");
            case 155: return t("Убирает кнопку выбора, от чьего имени писать в группе. Если выбран канал — кнопка остаётся.", "Removes the \u201Csend as\u201D button in groups. It stays while another identity is chosen.");
            case 156: return t("В новом пустом чате нет большого стикера с приветствием.", "No big greeting sticker in a new empty chat.");
            case 157: return t("Видно проценты опроса ещё до того, как вы проголосовали (если автор их не скрыл).", "See poll percentages before voting (unless the poll hides them).");
            case 158: return t("Размер стикеров в чатах: от 60 до 140%.", "Sticker size in chats, 60 to 140%.");
            case 159: return t("У стикеров и больших эмодзи нет времени снизу.", "No time under stickers and big emoji.");
            case 160: return t("«Ꙅ̷͓̿а̴̣͒л̵̹̾г̶͓͐о» — текст с горой значков поверх букв — показывается нормально, чтобы не ломал чат.", "\u201CZalgo\u201D text, letters buried under stacked marks, is shown plainly so it does not break the chat.");
            case 161: return t("Под сообщениями в личных чатах не видно реакций. Поставить реакцию всё равно можно.", "No reactions under messages in private chats. You can still react.");
            case 162: return t("Под сообщениями в группах не видно реакций.", "No reactions under messages in groups.");
            case 163: return t("Под постами в каналах не видно реакций.", "No reactions under posts in channels.");
            case 164: return t("У пузырей сообщений нет «хвостика» — просто скруглённые углы. Применяется после перезапуска.", "Message bubbles have no tail, just round corners. Applies after a restart.");
            case 165: return t("Просмотры, подписчики и счётчики показываются полностью: 12 345, а не 12K.", "Views, subscribers and counters in full: 12,345, not 12K.");
            case 166: return t("Убирает кнопку «Новое сообщение» в шапке списка чатов. Кнопка призрака остаётся.", "Removes the New Message button at the top of the chat list. The ghost button stays.");
            case 167: return t("Фото из меню вложений всегда уходят в высоком качестве, без нажатия «HD».", "Photos from the attachment menu always go in HD, no need to tap HD.");
            case 168: return t("Убирает живое превью камеры в начале сетки фото.", "Removes the live camera tile at the start of the photo grid.");
            case 169: return t("На сколько секунд перематывает двойной тап по видео: 5, 10, 15 или 30.", "How far a double tap on a video skips: 5, 10, 15 or 30 seconds.");
            case 170: return t("Напишите пример и «=» в конце — ответ появится сам: 12+30= → 12+30=42. Работают скобки, проценты, степень.", "Type a sum ending with \u201C=\u201D and the answer appears: 12+30= \u2192 12+30=42. Brackets, percent and powers work.");
            case 171: return t("Голосовые, кружки и музыка встают на паузу, когда сворачиваете приложение.", "Voice messages, round videos and music pause when you minimize the app.");
            case 203: return t("Если Telegram скрывает время захода, в шапке чата вместо «был(а) недавно» видно, когда человек последний раз писал вам или читал ваши сообщения. Точное время выхода остаётся неизвестным.", "When Telegram hides last seen, the chat header shows when the person last wrote to you or read your messages instead of “last seen recently”. The exact logout time remains unknown.");
            case 172: return t("«Был(а) 3 ч. назад», «2 дн. назад» вместо точного времени и даты — до недели.", "\u201CLast seen 3 hours ago\u201D, \u201C2 days ago\u201D instead of a time or a date, up to a week.");
            case 173: return t("Своя надпись вместо «Чаты» над списком чатов. Пусто — обычная.", "Your own text instead of \u201CChats\u201D above the chat list. Empty for the usual.");
            case 174: return t("Ваш номер не показывается вверху настроек — удобно для скриншотов и стримов.", "Your number is not shown at the top of Settings, handy for screenshots and streams.");
            case 175: return t("В профиле строка «DC» — в каком дата-центре Telegram хранится аккаунт (Майами, Амстердам или Сингапур).", "Profiles show the Telegram data center that keeps the account (Miami, Amsterdam or Singapore).");
            case 176: return t("Аватарки — скруглённые квадраты вместо кругов. Применяется после перезапуска.", "Avatars are rounded squares instead of circles. Applies after a restart.");
            case 178: return t("Записанное голосовое или кружок не уходит сразу: открывается предпросмотр, отправляете кнопкой.", "A recorded voice message or round video opens its preview instead of going out at once; send it from there.");
            case 209: return t("Собеседники слышат изменённый голос: выше, ниже, гелий, монстр или робот. Это эффект, а не защита: по речи вас всё равно могут узнать.", "Others hear a changed voice: higher, lower, helium, monster or robot. It is an effect, not protection: people may still recognize you by your speech.");
            case 210: return t("Эффект действует в личных и групповых звонках. Его можно сменить прямо во время разговора.", "The effect works in private and group calls. You can switch it during a call.");
            case 211: return t("Эффект записывается в голосовое или кружок сразу. Убрать его из готовой записи нельзя.", "The effect is recorded into the voice message or round video. It cannot be removed from a finished recording.");
            case 215: return t("Кнопка «Саундпад» на экране звонка, а в групповом звонке — в меню «…»: пук, аплодисменты, смех, грустный тромбон и ваши звуки. Их слышат все в звонке, даже с обычным Telegram. Свой звук: удерживайте голосовое → AstraGram → «В саундпад».", "A Soundpad button on the call screen, and in the menu of a group call: a fart, applause, laughter, a sad trombone and sounds of your own. Everyone in the call hears them, on any Telegram app. For your own, hold a voice message → AstraGram → Add to Soundpad.");
            case 179: return t("Удалённые сообщения, которые остались в чате, рисуются полупрозрачными — их видно с первого взгляда.", "Deleted messages kept in the chat are drawn half transparent, so they stand out at a glance.");
            case 180: return t("Текст под спойлером показывается сразу, без тапа.", "Spoiler text is shown at once, without a tap.");
            case 181: return t("Все сообщения уходят без звука — у собеседника не будет звукового уведомления.", "Every message is sent silently: the other person gets no notification sound.");
            case 182: return t("Не показывать эмодзи-статусы рядом с именами других людей — вместо них обычная звёздочка Premium. Ваши аккаунты свои статусы сохраняют. Полностью применяется после перезапуска.", "Hides the emoji statuses beside other people's names; the usual Premium star is shown instead. Your own accounts keep theirs. Fully applies after a restart.");
            case 183: return t("На иконке AstraGram не будет красного кружка с числом непрочитанных. Уведомления приходят как обычно.", "No red unread count on the AstraGram icon. Notifications still arrive.");
            case 184: return t("Снег, сакура, листопад, звёзды, сердечки или светлячки поверх сообщений в чатах. «По сезону» меняется сам: зимой снег, весной сакура, летом светлячки, осенью листья. Нажатиям не мешают.", "Snow, sakura, falling leaves, stars, hearts or fireflies over the messages in chats. By Season changes on its own. Taps go through.");
            case 185: return t("Своя клавиатура AstraGram с темами в поле сообщения: неон, сакура, матрица, золото и другие. Новые темы — из магазина или по ссылке.", "AstraGram's own themed keyboard in the message field: neon, sakura, matrix, gold and more. New themes come from the store or a link.");
            case 61: return t("Скрывает сообщения со словами или по регулярным выражениям, которые вы зададите.", "Hides messages matching words or regular expressions you set.");
            case 62: return t("Возвращает сообщения, которые вы скрыли на этом устройстве.", "Brings back messages you hid on this device.");
            case 64: return t("Сообщения занимают всю ширину экрана.", "Messages use the full screen width.");
            case 65: return t("Значок ◆ у постов, отправленных от имени канала в группах.", "A \u25C6 mark on posts sent as a channel in groups.");
            case 177: return t("Голосовые расшифровываются на самом телефоне, звук никуда не отправляется.", "Voice messages are transcribed on the phone itself; the sound is not sent anywhere.");
            case 76: return t("Дата регистрации аккаунта в профиле. Если Telegram её прислал, она точная до месяца, иначе примерная, по ID.", "The registration date in profiles. Exact to the month when Telegram sends it, otherwise approximate, from the account ID.");
            case 77: return t("Premium-оформление на этом устройстве: эмодзи-статус, цвет имени и профиля. Другие пользователи AstraGram его тоже видят.", "Premium looks on this device: emoji status, name and profile color. Other AstraGram users see them too.");
            case 67: return t("AstraGram сам показывает уведомления, даже без push от Telegram.", "AstraGram shows notifications itself, even without Telegram's push.");
            case 68: return t("Держит соединение в фоне, чтобы уведомления приходили сразу. Расходует больше батареи.", "Keeps the connection in the background so notifications arrive at once. Uses more battery.");
            case 205: return t("В чатах без звука показывать уведомления об упоминаниях и новых закрепах без звука и вибрации.", "Show silent notifications for mentions and new pins in muted chats.");
            case 71: return t("Кнопка «Перевести» в меню сообщения и перевод целых чатов.", "A Translate button in the message menu and whole-chat translation.");
            case 82: return t("Сообщает, когда вышла новая версия AstraGram.", "Tells you when a new AstraGram version is out.");
            case 91: return t("Стикеры от других людей скрыты в чатах.", "Stickers sent by others are hidden in chats.");
            case 92: return t("GIF от других людей скрыты в чатах.", "GIFs sent by others are hidden in chats.");
            case 101: return t("Ключ и модель для AI-функций: перевод, «Улучшить», пересказ, расшифровка голосовых.", "Key and model for AI features: translation, Improve, summaries, voice transcription.");
            case 102: return t("Готовые тексты: напишите ;имя — отправится сохранённый текст.", "Saved texts: type ;name to send the saved text.");
            case 103: return t("Уведомления о словах, даже в заглушённых чатах.", "Notifications for words, even in muted chats.");
            case 104: return t("Старые закладки AstraGram. Их можно перенести в «Избранное».", "Your old AstraGram bookmarks. You can move them to Saved Messages.");
            case 105: return t("Сохранить все настройки AstraGram в файл.", "Save all AstraGram settings to a file.");
            case 106: return t("Загрузить настройки AstraGram из файла.", "Load AstraGram settings from a file.");
            case 34: return t("Можно копировать и сохранять из чатов и каналов, где это запрещено.", "Copy and save from chats and channels that forbid it.");
            case 35: return t("Разрешает скриншоты в секретных чатах и там, где они запрещены.", "Allows screenshots in secret chats and wherever they are blocked.");
            case 36: return t("Содержимое AstraGram не попадает на снимки, в запись экрана и трансляции.", "AstraGram's content stays out of screenshots, screen recordings and broadcasts.");
            case 139: return t("Проверяет настройки аккаунта: пароль, сессии, кто видит номер.", "Checks your account: password, sessions, who sees your number.");
            case 134: return t("Выбранные чаты открываются только по отпечатку или коду.", "Chosen chats open only with a fingerprint or passcode.");
            case 133: return t("Настройки AstraGram открываются только по отпечатку или коду.", "AstraGram settings open only with a fingerprint or passcode.");
            case 131: return t("В переключателе приложений AstraGram закрыт заглушкой.", "AstraGram is covered in the app switcher.");
            case 132: return t("Запрещает сторонние клавиатуры — они могут читать то, что вы пишете.", "Blocks third-party keyboards, which could read what you type.");
            case 135: return t("Предупреждает перед открытием подозрительных ссылок.", "Warns before opening suspicious links.");
            case 136: return t("Убирает из ссылок метки слежки (utm, fbclid и подобные).", "Removes tracking tags (utm, fbclid and similar) from links.");
            case 137: return t("Скопированное из AstraGram стирается из буфера через минуту, а если приложение свёрнуто — когда вы в него вернётесь. Скопированное в других приложениях остаётся.", "What you copy from AstraGram is cleared from the clipboard after a minute, or, if the app is in the background, when you return to it. What was copied in other apps stays.");
            case 138: return t("Android не показывает скопированное во всплывающем окне буфера.", "Android does not show copied text in the clipboard pop-up.");
            case 111: return t("Чёрно-белое оформление приложения.", "A black and white look for the app.");
            case 121: return t("Однотонный фон в чатах вместо обоев.", "A plain chat background instead of wallpaper.");
            case 112: return t("Круглые кнопки действий в профиле.", "Round action buttons in profiles.");
            case 113: return t("Музыка в профиле — капсулой с эффектами под ритм.", "Profile music as a capsule with beat effects.");
            case 114: return t("Вкладка «Контакты» внизу экрана.", "A Contacts tab at the bottom.");
            case 115: return t("Вкладка «Звонки» внизу экрана, во всех аккаунтах. В обычном оформлении её место занимает вкладка «Новости», когда та включена.", "A Calls tab at the bottom, for all accounts. In the usual look the News tab takes its place while it is on.");
            case 202: return t("Публикации из ваших каналов в одной ленте. Скрытые и заблокированные чаты исключены.", "Posts from your channels in one feed. Hidden and locked chats are excluded.");
            case 119: return t("Материал стеклянных панелей: как в Telegram, прозрачный или матовый.", "Glass panel material: Telegram's, clear or matte.");
            case 120: return t("Кнопки пружинят при нажатии.", "Buttons spring when pressed.");
            case 142: return t("Надпись AstraGram на подарках AstraGram.", "The AstraGram label on AstraGram's gifts.");
            case 122: return t("Значок AstraGram у вашего имени — его видят другие пользователи AstraGram.", "An AstraGram badge by your name that other AstraGram users see.");
            case 124: return t("Огоньки: дни подряд, когда вы переписываетесь с человеком.", "Streaks: days in a row you and someone write to each other.");
            case 39: return t("Сколько места могут занять фото и видео из удалённых сообщений. Когда места не хватает, самые старые удаляются.", "How much space photos and videos from deleted messages may take. When it runs out, the oldest are removed.");
            case 81: return t("Ваши API ID и Hash с my.telegram.org: с ними приложение подключается к Telegram.", "Your API ID and Hash from my.telegram.org: the app connects to Telegram with them.");
            case 186: return t("Боты могут присылать сообщения с кнопками, играми и формами, которые работают прямо в чате. Если выключить, код ботов на телефоне не запускается.", "Bots can send messages with buttons, games and forms that work right in the chat. Off: no bot code runs on the phone.");
            case 187: return t("Чаты, где режим призрака не действует на прочтение и «печатает»: там всё отправляется как обычно.", "Chats where ghost mode does not hide reads and typing: there they are sent as usual.");
            case 188: return t("Режим призрака сам включается и выключается в выбранное время.", "Ghost mode turns itself on and off at the times you choose.");
            case 190: return t("Уведомит, когда выбранный человек появится в сети. Работает, если он показывает вам время захода.", "Notifies you when a chosen person comes online. Works if they show you their last seen.");
            case 192: return t("Сколько времени вы провели в AstraGram и сколько сообщений отправили за неделю. Считается только на этом устройстве.", "How long you used AstraGram and how many messages you sent this week. Counted on this device only.");
            case 194: return t("Сохраняет сразу много фото, видео и файлов из выбранного чата.", "Saves many photos, videos and files from a chosen chat at once.");
            case 195: return t("Чаты, которых не видно в списке, поиске и уведомлениях. Открываются по отпечатку или коду устройства.", "Chats left out of the list, search and notifications. They open with a fingerprint or the device passcode.");
            case 217: return t("Код, который открывает AstraGram без выбранных чатов.", "A code that opens AstraGram without the chosen chats.");
            case 223: return t("Панели, строки, пузыри, шрифт и цвета как в AstraGram для iPhone. Применяется после перезапуска приложения.", "Bars, rows, bubbles, the font and colors as in AstraGram for iPhone. Applied after the app restarts.");
            case 218: return t("Маленькая точка у времени сообщения, внутри которого спрятан другой текст. Видна только в AstraGram. Без неё прочитать можно так же: удерживайте сообщение.", "A small dot by the time of a message with another text hidden inside. It shows only in AstraGram. Without it you can still read the text: hold the message.");
            case 204: return t("Как установить AstraGram и продлить подпись, чтобы приложение не перестало открываться.", "How to install AstraGram and refresh its signature so the app keeps opening.");
            case 206: return t("Кнопка в меню вложений: отправляет видео из галереи как кружок.", "A button in the attachment menu that sends a video from the gallery as a round video message.");
            case 207: return t("Показывает каналы и чаты, которые Telegram скрывает только в версии из Google Play.", "Shows channels and chats that Telegram hides only in the Google Play version.");
            case 213: return t("Ставит ✎ рядом со значениями, которые вы сами задали в своём профиле. Пометку видите только вы.", "Puts ✎ beside the values you set yourself in your own profile. Only you see the mark.");
            case 214: return t("Помечает у других пользователей AstraGram то, что они придумали сами: галочку, баланс, рейтинг. Так вас не обманут.", "Marks what other AstraGram users made up themselves: a check mark, a balance, a rating, so you are not taken in.");
            default: return null;
        }
    }

    // Telegram's screens of Stars and Gram with the account's own values.
    public static String starsTitle() { return t("Звёзды AstraGram", "AstraGram Stars"); }
    public static String starsInfo() { return t("За них берут подарки AstraGram себе и другим. Это не звёзды Telegram.", "They buy AstraGram gifts for you and for others. These are not Telegram Stars."); }
    public static String giftShop() { return t("Магазин подарков", "Gift Shop"); }
    public static String receiptOperation() { return t("Операция", "Transaction"); }
    public static String receiptService() { return t("Сервис", "Service"); }
}
