import Foundation
import LocalAuthentication
import TelegramPresentationData
import TelegramCore

/// AstraGram's own interface strings (Russian and English; other languages fall back to English).
public struct AstraStrings {
    public let isRussian: Bool

    public init(_ strings: PresentationStrings) {
        let code = strings.baseLanguageCode.lowercased()
        self.isRussian = code.hasPrefix("ru") || code.hasPrefix("uk") || code.hasPrefix("be")
    }

    init(isRussian: Bool) {
        self.isRussian = isRussian
    }

    private func t(_ ru: String, _ en: String) -> String {
        return self.isRussian ? ru : en
    }

    /// What this device calls it.
    static let biometry: String = {
        let context = LAContext()
        // The type is known only after this call.
        let _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType == .touchID ? "Touch ID" : "Face ID"
    }()

    /// A file size in the app's language (`ByteCountFormatter` follows the device's).
    public func fileSize(_ size: Int64) -> String {
        let units = self.isRussian ? ["Б", "КБ", "МБ", "ГБ", "ТБ"] : ["B", "KB", "MB", "GB", "TB"]
        var value = Double(max(0, size))
        var index = 0
        while value >= 1000.0 && index < units.count - 1 {
            value /= 1000.0
            index += 1
        }
        // Whole bytes and kilobytes, one decimal place from megabytes on.
        var number = index < 2 ? String(format: "%.0f", value) : String(format: "%.1f", value)
        if number.hasSuffix(".0") {
            number = String(number.dropLast(2))
        }
        if self.isRussian {
            number = number.replacingOccurrences(of: ".", with: ",")
        }
        return "\(number) \(units[index])"
    }

    public var title: String { t("AstraGram", "AstraGram") }

    // Ghost mode
    public var ghostHeader: String { t("РЕЖИМ ПРИЗРАКА", "GHOST MODE") }
    public var ghostMode: String { t("Режим призрака", "Ghost Mode") }
    public var ghostFooter: String { t("Включает все переключатели ниже. Быстро включить режим можно кнопкой с призраком над списком чатов.", "Turns on all the switches below. The ghost button above the chat list turns it on and off too.") }
    public var hideOnline: String { t("Не отправлять «в сети»", "Hide Online Status") }
    public var hideRead: String { t("Не отправлять прочтение", "Hide Read Receipts") }
    public var hideStories: String { t("Не отмечать просмотр историй", "Hide Story Views") }
    public var hideTyping: String { t("Не отправлять «печатает»", "Hide Typing") }
    public var hideContents: String { t("Не отмечать голосовые и кружки", "Don't Mark Voice as Played") }
    public var markReadAfterSend: String { t("Читать при ответе", "Read When Replying") }
    public var markReadAfterSendFooter: String { t("Чат отмечается прочитанным, когда вы в него пишете.", "A chat is marked as read when you write to it.") }
    public var markReadAfterSendScheduledFooter: String { t("«Читать при ответе» не действует, пока скрыт статус «в сети» и сообщения уходят через отложку: отметка о прочтении показала бы вас в сети.", "Read When Replying has no effect while your online status is hidden and messages are sent via schedule: a read receipt would show you online.") }

    // Anti-delete
    public var antiDeleteHeader: String { t("ИСТОРИЯ СООБЩЕНИЙ", "MESSAGE HISTORY") }
    public var saveDeleted: String { t("Сохранять удалённые сообщения", "Save Deleted Messages") }
    public var keepDeletedInChat: String { t("Показывать удалённые в чате", "Keep Deleted in Chat") }
    public var saveInChannels: String { t("Сохранять и в каналах", "Also in Channels") }
    public var showPreviousText: String { t("Старый текст над изменённым", "Old Text Above Edited") }
    public var chatReveal: String { t("Изнанка чата", "Reverse Side of a Chat") }
    public var saveEdits: String { t("Сохранять историю правок", "Save Edit History") }
    public var keepSelfDestructing: String { t("Не сжигать одноразовые медиа", "Keep View-Once Media") }
    public var restoreViewOnce: String { t("Вернуть пропавшие одноразовые", "Restore Lost View-Once Media") }
    public func restoreViewOnceDone(_ count: Int) -> String {
        return count > 0 ? t("Одноразовых медиа возвращено: \(count)", "View-once media restored: \(count)") : t("Возвращать нечего: файлов пропавших одноразовых медиа на устройстве нет", "Nothing to restore: no files of lost view-once media are left on this device")
    }
    public var deletedMessages: String { t("Удалённые сообщения", "Deleted Messages") }
    public var antiDeleteFooter: String { t("Удалённые собеседниками сообщения и одноразовые медиа остаются у вас. Хранятся только на этом устройстве.", "Messages others delete and view-once media stay with you. Stored only on this device.") + t(" Фото и видео из удалённых сообщений хранятся отдельно от кэша Telegram: «Очистить кэш» их не удаляет.", " Photos and videos from deleted messages are kept apart from Telegram's cache, so Clear Cache does not remove them.") + t(" Чтобы они успели сохраниться, новые фото, голосовые и кружки скачиваются сразу (фото каналов — только по Wi-Fi). Сообщения, которые убрал таймер автоудаления чата, не сохраняются.", " So that they are saved in time, new photos, voice and round video messages are downloaded right away (channel photos on Wi-Fi only). Messages removed by a chat's auto-delete timer are not kept.") }
    public var ghostExceptions: String { t("Исключения", "Exceptions") }
    public var ghostSchedule: String { t("По расписанию", "On a Schedule") }
    public var ghostScheduleHint: String { t("Режим призрака сам включится в начале этого времени, а в конце вернутся ваши прежние настройки.", "Ghost mode turns on at the start of this time; at the end your previous settings come back.") }
    public var ghostPlusFooter: String { t("В чатах-исключениях прочтение и «печатает» отправляются как обычно («печатает» — только если «в сети» не скрыто).", "In exception chats, read receipts and typing are sent as usual (typing only while your online status is not hidden).") }
    public var onlineAlerts: String { t("Уведомлять, когда в сети", "Notify When Online") }
    public var onlineAlertsFooter: String { t("Уведомление, когда выбранный человек появляется в сети. Работает, только если он сам показывает вам своё время: кто его скрыл, о том уведомлений не будет. Пока приложение под код-паролем, имя не показывается.", "A notification when a chosen person comes online. Works only for people who show you their last seen: those who hide it are never reported. While the app is behind the passcode, the name is not shown.") }
    public var onlineAlertBody: String { t("в сети", "is online") }
    public var onlineAlertHiddenBody: String { t("Кто-то из выбранных людей в сети", "Someone you chose is online") }
    public var activityStats: String { t("Моя активность", "My Activity") }
    public var activityStatsFooter: String { t("Сколько вы были в AstraGram и сколько сообщений отправили за неделю. Считается только на этом устройстве.", "How long you were in AstraGram and how many messages you sent this week. Counted on this device only.") }
    public var keptMediaLimit: String { t("Место для медиа удалённых", "Space for Deleted Media") }
    public var keptMediaLimitHint: String { t("Когда фото и видео удалённых сообщений займут больше, самые старые удаляются.", "When photos and videos of deleted messages take more than this, the oldest are removed.") }
    public var keptMediaNoLimit: String { t("Без ограничения", "No Limit") }
    public var keptMediaNoLimitNote: String { t("Без ограничения ничего не удаляется само: место освобождает только «Очистить сохранённую историю».", "With no limit nothing is removed on its own: only Clear Saved History frees the space.") }
    public var keptMediaCustom: String { t("Своё значение…", "Custom…") }
    public var keptMediaCustomHint: String { t("Сколько гигабайт, целое число от 1 до 1000.", "How many gigabytes, a whole number from 1 to 1000.") }
    public func gigabytes(_ value: Int) -> String { t("\(value) ГБ", "\(value) GB") }
    public var storageUsage: String { t("Размер базы", "Database Size") }
    public var clearHistory: String { t("Очистить сохранённую историю", "Clear Saved History") }
    public var clearHistoryConfirm: String { t("Удалить все сохранённые удалённые сообщения и версии правок?", "Delete all saved deleted messages and edit versions?") }
    public var clearDeletedConfirm: String { t("Удалить эти сохранённые удалённые сообщения? Восстановить их будет нельзя.", "Delete these saved deleted messages? They cannot be restored.") }
    public var clearHistoryDone: String { t("Сохранённая история очищена", "Saved history cleared") }

    // Appearance
    public var appearanceHeader: String { t("ИНТЕРФЕЙС", "INTERFACE") }
    public var deletedMark: String { t("Метка удалённого", "Deleted Mark") }
    /// Marks offered for deleted messages besides the user's own; the first is the default.
    public static let deletedMarkChoices: [String] = ["⌫", "❌", "🗑️", "🚫", "👻"]
    public var deletedMarkDefault: String { t("стандартная", "default") }
    public var deletedMarkCustom: String { t("Своя…", "Custom…") }
    public var deletedMarkNone: String { t("Без метки", "No Mark") }
    public var deletedMarkHint: String { t("Любой эмодзи или короткий текст, до 24 символов.", "Any emoji or a short text, up to 24 characters.") }
    public var editedMark: String { t("Метка изменённого", "Edited Mark") }
    public var editedMarkPlaceholder: String { t("стандартная", "default") }
    public var showSeconds: String { t("Секунды во времени сообщений", "Seconds in Message Time") }
    public var showPeerId: String { t("Показывать ID в профиле", "Show ID in Profiles") }
    public var hideSponsored: String { t("Скрыть рекламу в каналах", "Hide Sponsored Messages") }
    public var hideStoriesInList: String { t("Скрыть истории над чатами", "Hide Stories Above Chats") }
    public var confirmSticker: String { t("Подтверждать отправку стикеров", "Confirm Sending Stickers") }
    public var confirmStickerQuestion: String { t("Отправить стикер?", "Send this sticker?") }
    public var confirmGifQuestion: String { t("Отправить GIF?", "Send this GIF?") }
    public var send: String { t("Отправить", "Send") }
    public var haptics: String { t("Тактильный отклик", "Haptic Feedback") }
    public var appearanceFooter: String { t("Темы, шрифты и иконки — в разделе «Оформление» Telegram.", "Themes, fonts and icons are in Telegram's Appearance settings.") }
    public var openAppearance: String { t("Оформление и темы", "Appearance and Themes") }

    // Filters
    public var filtersHeader: String { t("ФИЛЬТРЫ СООБЩЕНИЙ", "MESSAGE FILTERS") }
    public var filters: String { t("Фильтры сообщений", "Message Filters") }
    public var filtersEnabled: String { t("Включить фильтры", "Enable filters") }
    public var addFilter: String { t("Добавить фильтр", "Add Filter") }
    public var filterPlaceholder: String { t("слово или /регулярное выражение/", "word or /regular expression/") }
    public var filtersFooter: String { t("Сообщения со словом из списка или подходящие под /регулярное выражение/ скрываются.", "Messages with a listed word or matching a /regular expression/ are hidden.") }
    public var invalidRegex: String { t("Неверное регулярное выражение", "Invalid regular expression") }

    // Translator
    public var translatorHeader: String { t("ПЕРЕВОДЧИК", "TRANSLATOR") }
    public var translatorSettings: String { t("Язык и перевод", "Language and Translation") }
    public var translatorFooter: String { t("Кнопка «Перевести» в меню сообщения и перевод чатов.", "The Translate button in the message menu and chat translation.") }

    // About
    public var aboutHeader: String { t("О ПРИЛОЖЕНИИ", "ABOUT") }
    public var resetSettings: String { t("Сбросить настройки AstraGram", "Reset AstraGram Settings") }
    public var resetConfirm: String { t("Все настройки AstraGram вернутся к стандартным. Сотрутся шаблоны, фильтры сообщений, слова для уведомлений, исключения режима призрака и список «Уведомлять, когда в сети». Ключ и адрес AI, чаты под \(AstraStrings.biometry), \(AstraStrings.biometry) для настроек и выбор подключения к серверу AstraGram останутся.", "All AstraGram settings return to their defaults. Message templates, message filters, keyword alerts, ghost mode exceptions and the people in Notify When Online are erased. The AI key and address, chats locked with \(AstraStrings.biometry), \(AstraStrings.biometry) for these settings and your AstraGram server connection choice stay.") }
    public var notificationsDenied: String { t("Уведомления AstraGram выключены в настройках iPhone: без них не придёт ничего. Включите их: Настройки → Уведомления → AstraGram.", "AstraGram's notifications are off in the iPhone's settings, so nothing arrives. Turn them on in Settings → Notifications → AstraGram.") }
    public var resetDone: String { t("Настройки AstraGram сброшены", "AstraGram settings reset") }

    // Deleted messages screen
    public var nothingFound: String { t("Ничего не найдено.", "Nothing found.") }
    public var noDeletedMessages: String { t("Здесь появятся сообщения, которые были удалены.", "Deleted messages will appear here.") }
    public var allChats: String { t("Все чаты", "All Chats") }
    public var copyText: String { t("Копировать текст", "Copy Text") }
    public var saveMedia: String { t("Сохранить медиа", "Save Media") }
    public var openInChat: String { t("Показать в чате", "Show in Chat") }
    public var removeFromHistory: String { t("Удалить из истории", "Remove from History") }
    public var clearChatHistory: String { t("Очистить", "Clear") }
    public var deletedAt: String { t("удалено", "deleted") }
    public var sentAt: String { t("отправлено", "sent") }
    public var you: String { t("Вы", "You") }

    // Edit history
    public var editHistory: String { t("История правок", "Edit History") }
    public var originalVersion: String { t("Исходная версия", "Original") }
    public func versionN(_ n: Int) -> String {
        return self.isRussian ? "Версия \(n)" : "Version \(n)"
    }
    public var currentVersion: String { t("Текущая версия", "Current version") }
    public var noEditHistory: String { t("Для этого сообщения нет сохранённых версий: правки сохраняются с момента установки AstraGram.", "No saved versions for this message: edits are saved since AstraGram was installed.") }

    public func mediaKind(_ kind: AstraSavedMediaKind) -> String {
        switch kind {
        case .photo: return t("Фото", "Photo")
        case .video: return t("Видео", "Video")
        case .voice: return t("Голосовое сообщение", "Voice message")
        case .roundVideo: return t("Видеосообщение", "Video message")
        case .sticker: return t("Стикер", "Sticker")
        case .gif: return t("GIF", "GIF")
        case .music: return t("Музыка", "Music")
        case .file: return t("Файл", "File")
        case .poll: return t("Опрос", "Poll")
        case .contact: return t("Контакт", "Contact")
        case .location: return t("Геопозиция", "Location")
        case .webpage: return t("Ссылка", "Link")
        case .service: return t("Служебное сообщение", "Service message")
        case .other: return t("Медиа", "Media")
        case .none: return ""
        }
    }

    // AstraGram features, second batch
    public var messageMenu: String { t("AstraGram", "AstraGram") }
    public var messageDetails: String { t("Детали сообщения", "Message Details") }
    public var repeatMessage: String { t("Повторить", "Repeat") }
    public var copyPlain: String { t("Копировать без форматирования", "Copy Without Formatting") }
    public var readUntil: String { t("Прочитать до этого места", "Read Until Here") }
    public var hideMessage: String { t("Скрыть сообщение", "Hide Message") }
    public var copied: String { t("Скопировано", "Copied") }
    public var readUntilDone: String { t("Отмечено прочитанным", "Marked as read") }
    public var hiddenDone: String { t("Сообщение скрыто на этом устройстве", "Message hidden on this device") }
    public var detailsMessageId: String { t("ID сообщения", "Message ID") }
    public var detailsChatId: String { t("ID чата", "Chat ID") }
    public var detailsAuthorId: String { t("ID автора", "Author ID") }
    public var detailsDate: String { t("Дата", "Date") }
    public var detailsEdited: String { t("Изменено", "Edited") }
    public var detailsViews: String { t("Просмотры", "Views") }
    public var detailsForwards: String { t("Пересылки", "Forwards") }
    public var detailsForwardedFrom: String { t("Переслано от", "Forwarded from") }
    public var detailsOriginalDate: String { t("Дата оригинала", "Original date") }
    public var detailsFile: String { t("Файл", "File") }
    public var detailsSize: String { t("Размер", "Size") }
    public var detailsPackId: String { t("ID набора", "Pack ID") }
    public var detailsPackOwner: String { t("ID автора набора", "Pack author ID") }
    public var detailsPack: String { t("Набор", "Pack") }
    public var detailsPhoto: String { t("Фото", "Photo") }
    public var ghostButtonHint: String { t("", "") }
    public var markReadAfterReaction: String { t("Читать при реакции", "Read When Reacting") }
    public var sendViaSchedule: String { t("Отправлять через отложку", "Send via Schedule") }
    public var sendViaScheduleFooter: String { t("Сообщения уходят как отложенные через 12 секунд — так отправка не показывает вас «в сети». Одноразовые и исчезающие медиа Telegram отложить не даёт: они уходят сразу, и вы можете на мгновение появиться «в сети».", "Messages are sent as scheduled in 12 seconds, so sending doesn't show you online. Telegram does not let view-once and self-destructing media be scheduled: they are sent at once, and you may appear online for a moment.") }
    public var privacyHeader: String { t("ОГРАНИЧЕНИЯ", "RESTRICTIONS") }
    public var removeCopyRestrictions: String { t("Снять запрет копирования", "Remove Copy Restrictions") }
    public var allowScreenshots: String { t("Разрешить скриншоты", "Allow Screenshots") }
    public var streamerMode: String { t("Режим стримера", "Streamer Mode") }
    public var privacyFooter: String { t("Позволяет копировать и сохранять из защищённых чатов и делать скриншоты без уведомления. Режим стримера скрывает приложение на записи экрана.", "Copy and save from protected chats and take screenshots without notice. Streamer Mode hides the app from screen recording.") }
    public var chatsHeader: String { t("ЧАТЫ", "CHATS") }
    public var hideBlocked: String { t("Скрывать сообщения заблокированных", "Hide Messages of Blocked Users") }
    public var hideSimilarChannels: String { t("Скрывать похожие каналы", "Hide Similar Channels") }
    public var hideFolderCounters: String { t("Скрывать счётчики на папках", "Hide Folder Unread Counters") }
    public var foldersAtBottom: String { t("Папки внизу", "Folders at the Bottom") }
    public var hideAllChatsFolder: String { t("Скрывать папку «Все чаты»", "Hide the \"All Chats\" Folder") }
    public var hideAllChatsFolderFooter: String { t("Если скрыть папку «Все чаты», в списке остаются только чаты из ваших папок. Остальные чаты, в том числе из архива, можно найти через поиск.", "With the \"All Chats\" folder hidden, the list shows only the chats in your folders. Use search to find other chats, archived ones included.") }
    public var increaseRecentStickers: String { t("До 100 недавних стикеров", "Up to 100 Recent Stickers") }
    public var showServiceTime: String { t("Время служебных сообщений", "Service Message Time") }
    public var simpleReplies: String { t("Простые ответы и цитаты", "Simple Replies and Quotes") }
    public var confirmMessageSend: String { t("Подтверждать отправку сообщений", "Confirm Sending Messages") }
    public var unhideMessages: String { t("Показать скрытые сообщения", "Show Hidden Messages") }
    public var plugins: String { t("Плагины", "Plugins") }
    public var unhideMessagesDone: String { t("Скрытые сообщения снова видны (откройте чат заново)", "Hidden messages are visible again (reopen the chat)") }
    public var pluginsFooter: String { t("Плагины на JavaScript меняют сообщения и добавляют команды. Плагины из магазина проверены. Из файла ставьте только те, которым доверяете.", "JavaScript plugins change messages and add commands. The store's plugins are checked. From a file, install only ones you trust.") }
    public var pluginsInstall: String { t("Установить из файла", "Install from File") }
    public var pluginsInstallFromClipboard: String { t("Установить из буфера обмена", "Install from Clipboard") }
    public var pluginsInstalled: String { t("УСТАНОВЛЕННЫЕ", "INSTALLED") }
    public var pluginsEmpty: String { t("Плагинов пока нет. Готовые есть в магазине. Свой плагин — это файл .js с описанием в начале.", "No plugins yet. The store has ready ones. A plugin of your own is a .js file with a header.") }
    public var pluginsDelete: String { t("Удалить", "Delete") }
    public var pluginsDeleteTitle: String { t("Удалить плагин?", "Delete the Plugin?") }
    public func pluginsDeleteText(_ name: String) -> String { t("Плагин «\(name)» и всё, что он сохранил, удалятся с этого устройства.", "“\(name)” and everything it kept will be deleted from this device.") }
    public var pluginsInvalid: String { t("Не удалось загрузить плагин", "Could not load the plugin") }
    public var pluginsNoSource: String { t("Буфер обмена пуст или iOS не дала его прочитать. Скопируйте код плагина и при запросе разрешите вставку.", "The clipboard is empty or iOS did not let AstraGram read it. Copy the plugin's code and allow pasting when asked.") }
    public var pluginsNoHeader: String { t("Это не плагин AstraGram: в первых строках нет «// @id …». Пример — в разделе «Как писать плагины».", "This is not an AstraGram plugin: its first lines have no \"// @id …\". See Writing Plugins for an example.") }
    public var pluginsInstalledDone: String { t("Плагин установлен", "Plugin installed") }
    public var pluginsHelp: String { t("Как писать плагины", "Writing Plugins") }
    public var burnNow: String { t("Сжечь сейчас", "Burn Now") }
    public var burnDone: String { t("Медиа сожжено", "Media burned") }
    public var messageShot: String { t("Скриншот сообщения", "Message Shot") }
    public var registrationDate: String { t("Регистрация", "Registered") }
    public var localPremium: String { t("Локальный Premium", "Local Premium") }
    public var showRegistrationDate: String { t("Дата регистрации", "Registration Date") }
    public var localPremiumFooter: String { t("Открывает функции Premium и Telegram для бизнеса. Они работают на этом устройстве: другим эмодзи придут обычными, список дел придёт текстом. Приветствие и «нет на месте» уходят, пока AstraGram работает. Если у аккаунта есть настоящий Premium, переключатель ничего не меняет.", "Unlocks Premium features and Telegram Business. They work on this device: others get ordinary emoji and checklists as text. Greeting and away messages are sent while AstraGram is running. If the account has real Premium, the switch changes nothing.") }
    public var hiddenMenus: String { t("Новый вид и скрытые меню", "New Look and Hidden Menus") }
    var hiddenMenuNewProfile: String { t("Новый экран профиля", "New Profile Screen") }
    var hiddenMenuNewSettings: String { t("Новый экран настроек", "New Settings Screen") }
    var hiddenMenuSpringSend: String { t("Пружинная отправка сообщений", "Spring Send Animation") }
    var hiddenMenuKeepChats: String { t("Не закрывать предыдущий чат", "Keep Previous Chat Open") }
    var hiddenMenuClearGlass: String { t("Прозрачное стекло в чате", "Clear Glass in Chats") }
    var hiddenMenuSwitchesFooter: String { t("Новые экраны профиля и настроек включены сразу. Выключите, чтобы вернуть прежний вид: профиль сменится сразу, настройки после перезапуска. Остальное в Telegram выключено и может быть недоделано.", "The new profile and settings screens are on by default. Turn one off to bring the old look back: the profile changes at once, settings after a restart. Telegram keeps the rest off, so it may be unfinished.") }
    var hiddenMenuGestures: String { t("МЕНЮ, КОТОРЫЕ ОТКРЫВАЮТСЯ ЖЕСТОМ", "MENUS OPENED BY A GESTURE") }
    var hiddenMenuGestureList: [(title: String, text: String)] {
        return [
            (t("Удерживать кнопку отправки", "Hold the send button"), t("Отправка без звука, по расписанию и с эффектом.", "Send silently, on schedule or with an effect.")),
            (t("Удерживать чат в списке", "Hold a chat in the list"), t("Просмотр чата без отметки о прочтении.", "Look into a chat without reading it.")),
            (t("Удерживать кнопку «Назад»", "Hold the back button"), t("Список открытых перед этим чатов.", "The chats opened before this one.")),
            (t("Удерживать вкладку «Настройки»", "Hold the Settings tab"), t("Быстрая смена аккаунта.", "Switch accounts.")),
            (t("Десять раз нажать вкладку «Настройки»", "Tap the Settings tab ten times"), t("Меню разработчиков Telegram.", "Telegram's debug menu."))
        ]
    }
    var hiddenMenuDebug: String { t("Меню разработчиков", "Debug Menu") }
    var hiddenMenuDebugFooter: String { t("То же меню, что открывают десять нажатий на вкладку «Настройки». Оно сделано для разработчиков, на английском, и некоторые кнопки удаляют данные.", "The same menu ten taps on the Settings tab open. It is made for developers, and some of its buttons delete data.") }
    public var apiCredentials: String { t("API ID и Hash", "API ID and Hash") }
    public var viewHeader: String { t("ВИД СООБЩЕНИЙ", "MESSAGES") }
    public var wideMessages: String { t("Широкие сообщения", "Wide Messages") }
    public var channelBadge: String { t("Значок ◆ у постов от каналов", "◆ for Posts as Channel") }
    public var checkForUpdates: String { t("Проверять обновления", "Check for Updates") }
    public var checkingUpdates: String { t("Проверяем обновления…", "Checking for updates…") }
    public var checkUpdatesNow: String { t("Проверить обновления сейчас", "Check for Updates Now") }
    public var notificationsHeader: String { t("УВЕДОМЛЕНИЯ", "NOTIFICATIONS") }
    public var backgroundNotifications: String { t("Уведомления без push", "Notifications Without Push") }
    public var quietMentionsAndPins: String { t("Тихие упоминания и закрепы", "Quiet Mentions and Pins") }
    public var keepAliveInBackground: String { t("Держать соединение в фоне", "Stay Connected in Background") }
    public var backgroundNotificationsFooter: String { t("Push-уведомления не приходят в приложения из AltStore. «Держать соединение в фоне» доставляет сообщения сразу, но тратит больше заряда.", "Push notifications don't reach apps from AltStore. Staying connected delivers messages at once but uses more battery.") }
    public var shortcutGhostOn: String { t("Включить режим призрака", "Turn On Ghost Mode") }
    public var shortcutGhostOff: String { t("Выключить режим призрака", "Turn Off Ghost Mode") }
    public var shortcutStateOn: String { t("Сейчас включён", "Now on") }
    public var shortcutStateOff: String { t("Сейчас выключен", "Now off") }
    public var shortcutDedsecOn: String { t("DEDSEC: тишина групп и каналов", "DEDSEC: Silence Groups & Channels") }
    public var shortcutDedsecOff: String { t("DEDSEC: вернуть звук групп и каналов", "DEDSEC: Unmute Groups & Channels") }
    public var shortcutDedsecSubtitleOn: String { t("Группы и каналы молчат", "Groups and channels are silent") }
    public var shortcutDedsecSubtitleOff: String { t("Одна кнопка для всех групп и каналов", "One switch for all groups and channels") }
    public var ghostToastOn: String { t("Режим призрака включён", "Ghost Mode is on") }
    public var ghostToastOff: String { t("Режим призрака выключен", "Ghost Mode is off") }
    public var dedsecToastOn: String { t("DEDSEC: группы и каналы без звука и уведомлений", "DEDSEC: groups and channels are silent") }
    public var dedsecToastOff: String { t("DEDSEC: уведомления групп и каналов включены", "DEDSEC: group and channel notifications are on") }
    public var dedsecHeader: String { t("DEDSEC", "DEDSEC") }
    public var dedsecSilence: String { t("Тишина групп и каналов", "Silence Groups and Channels") }
    public var dedsecFooter: String { t("Выключает уведомления всех групп и каналов, включая новые. Исключения задаются в профиле чата.", "Mutes all groups and channels, new ones too. Set exceptions in a chat's profile.") }
    public var listAdd: String { t("Добавить", "Add") }
    public var aiHeader: String { t("OPENAI-СОВМЕСТИМЫЙ API", "OPENAI-COMPATIBLE API") }
    public var aiKey: String { t("Ключ", "Key") }
    public var aiModel: String { t("Модель", "Model") }
    public var aiTesting: String { t("Проверяем…", "Testing…") }
    public var aiTest: String { t("Проверить подключение", "Test Connection") }
    public var aiFooter: String { t("Без ключа работает бесплатный сервис Pollinations (1 запрос в 45 секунд). Со своим ключом ограничений нет. Текст уходит в сервис только по вашему действию.", "Without a key, the free Pollinations service is used (1 request per 45 s). With your own key there are no limits. Text is sent only when you choose an AI action.") }
    public var bookmarks: String { t("Закладки", "Bookmarks") }
    public var bookmarksEmpty: String { t("Закладок больше нет. Сохраняйте сообщения в «Избранное»: долгое нажатие на сообщение → AstraGram → «В Избранное».", "No bookmarks left. Keep messages in Saved Messages: long press a message → AstraGram → Save to Saved Messages.") }
    public var bookmarksMove: String { t("Перенести в «Избранное»", "Move to Saved Messages") }
    public var bookmarksMoveFooter: String { t("Вместо закладок теперь «Избранное» Telegram: оно есть на всех ваших устройствах. Сообщения перешлются туда. Закладки на удалённые сообщения, на чаты с запретом пересылки и на чаты другого аккаунта останутся здесь.", "Telegram's Saved Messages replace bookmarks: they are on all your devices. The messages are forwarded there. Bookmarks of deleted messages, of chats that forbid forwarding and of another account's chats stay here.") }
    public func bookmarksMoved(_ moved: Int, kept: Int) -> String {
        if moved == 0 {
            return t("Перенести не удалось, закладки остались здесь", "Nothing could be moved, the bookmarks stay here")
        }
        if kept == 0 {
            return t("Перенесено в «Избранное»: \(moved)", "Moved to Saved Messages: \(moved)")
        }
        return t("Перенесено в «Избранное»: \(moved). Осталось здесь: \(kept)", "Moved to Saved Messages: \(moved). Still here: \(kept)")
    }
    public var bookmarkRemove: String { t("Удалить закладку", "Delete Bookmark") }
    public var bookmarksClear: String { t("Удалить все закладки", "Delete All Bookmarks") }
    public var bookmarksClearConfirm: String { t("Удалить все закладки? Сами сообщения останутся в чатах.", "Delete all bookmarks? The messages stay in their chats.") }
    public var toolsHeader: String { t("ИНСТРУМЕНТЫ", "TOOLS") }
    public var aiSettings: String { t("AI", "AI") }
    public var templates: String { t("Шаблоны сообщений", "Message Templates") }
    public var templateInvalid: String { t("Нужен знак «=»: имя = текст", "Write it as name = text, with the = sign") }
    public var templatePlaceholder: String { t("имя = текст", "name = text") }
    public var templatesFooter: String { t("Шаблон пишется как «имя = текст» (\\n — перенос строки). Отправьте «;имя», и вместо этого уйдёт текст шаблона.", "Write a template as \"name = text\" (\\n is a line break). Send \";name\" and the template text is sent instead.") }
    public var keywordAlerts: String { t("Уведомления по словам", "Keyword Alerts") }
    public var keywordPlaceholder: String { t("слово или фраза", "word or phrase") }
    public var keywordAlertsFooter: String { t("Сообщения с этими словами уведомляют, даже если чат без звука (работает вместе с «Уведомления без push»).", "Messages with these words notify even when the chat is muted (works with Notifications without push).") }
    public var transferSend: String { t("Перенести на другое устройство", "Transfer to Another Device") }
    public var transferSendText: String { t("Файл с настройками AstraGram, плагинами, своим номером, балансами и другими своими значениями профиля будет отправлен в ваше «Избранное» в Telegram. Сервер AstraGram его не получит.", "A file with your AstraGram settings, plugins, your own number, balances and the other values you set for your profile goes to your Saved Messages in Telegram. AstraGram's server does not get it.") }
    public var transferSendAction: String { t("Отправить", "Send") }
    public var transferCaption: String { t("Настройки и профиль AstraGram с iPhone. Откройте AstraGram на другом устройстве, и оно предложит их забрать.", "AstraGram settings and profile from iPhone. Open AstraGram on the other device and it offers to take them.") }
    public var transferSent: String { t("Файл в «Избранном». Откройте AstraGram на другом устройстве.", "The file is in Saved Messages. Open AstraGram on your other device.") }
    public var transferSendFailed: String { t("Не получилось отправить файл", "Couldn't send the file") }
    public var transferTooLarge: String { t("Файл слишком большой: удалите ненужные плагины и попробуйте ещё раз", "The file is too large: delete plugins you don't need and try again") }
    public var transferTakeRow: String { t("Забрать с другого устройства", "Get from Another Device") }
    public var transferLooking: String { t("Ищем файл в «Избранном»…", "Looking in Saved Messages…") }
    public var transferNone: String { t("В «Избранном» нет файла переноса. Отправьте его с другого устройства и проверьте интернет.", "There is no transfer file in Saved Messages. Send it from your other device and check the connection.") }
    public var transferFailed: String { t("Не получилось прочитать файл переноса", "Couldn't read the transfer file") }
    public var transferOwn: String { t("Последний файл переноса отправлен с этого же устройства", "The newest transfer file was sent from this device") }
    public var transferOfferTitle: String { t("Настройки AstraGram", "AstraGram Settings") }
    public func transferOfferText(device: String, date: String) -> String {
        return t("На другом устройстве (\(device), \(date)) вы сохранили настройки и профиль AstraGram. Перенести их сюда? Свои значения и настройки на этом устройстве заменятся.", "You saved AstraGram settings and your profile on another device (\(device), \(date)). Transfer them here? Your own values and settings on this device will be replaced.")
    }
    public var transferTake: String { t("Перенести", "Transfer") }
    public var transferNotNow: String { t("Не сейчас", "Not Now") }
    public var transferDone: String { t("Перенесено", "Transferred") }
    public var backupExport: String { t("Экспорт настроек AstraGram", "Export AstraGram Settings") }
    public var backupImport: String { t("Импорт настроек AstraGram", "Import AstraGram Settings") }
    public var backupDone: String { t("Настройки восстановлены", "Settings restored") }
    public var backupInvalid: String { t("Это не резервная копия AstraGram или файл повреждён", "This is not an AstraGram backup, or the file is damaged") }
    public var backupImportConfirm: String { t("Настройки AstraGram заменятся настройками из файла. Закладки добавятся к вашим. Плагины из файла будут выключены: включите нужные сами.", "AstraGram settings are replaced with the ones in the file. Bookmarks are added to yours. Plugins from the file arrive turned off: turn on the ones you need.") }
    public var backupImportAction: String { t("Восстановить", "Restore") }
    public var mediaHeader: String { t("ФИЛЬТРЫ МЕДИА", "MEDIA FILTERS") }
    public var hideStickers: String { t("Скрывать стикеры других", "Hide Stickers from Others") }
    public var hideGifs: String { t("Скрывать GIF других", "Hide GIFs from Others") }
    public var aiMenu: String { t("AI", "AI") }
    public var aiTranslate: String { t("Перевести", "Translate") }
    public var aiSummarize: String { t("Кратко пересказать", "Summarize") }
    public var aiExplain: String { t("Объяснить", "Explain") }
    public var aiReply: String { t("Предложить ответ", "Suggest a Reply") }
    public var aiImprove: String { t("Исправить и улучшить", "Fix and Improve") }
    public var aiFormal: String { t("Сделать официальнее", "Make It Formal") }
    public var aiFriendly: String { t("Сделать дружелюбнее", "Make It Friendly") }
    public var aiChatSummary: String { t("Пересказ чата (100 сообщений)", "Chat Summary (100 messages)") }
    public var aiActionPoints: String { t("Главное и задачи из чата", "Key Points and Tasks") }
    public var aiTranscribe: String { t("Расшифровать голосовое (AI)", "Transcribe Voice (AI)") }
    public var ocr: String { t("Распознать текст на фото", "Recognize Text") }
    public var exportChat: String { t("Экспорт чата и статистика", "Export Chat and Statistics") }
    /// The title of the result sheet, short enough for the navigation bar.
    public var exportChatTitle: String { t("Статистика чата", "Chat Statistics") }
    public var aiNotConfiguredShort: String { t("Сначала добавьте ключ в Настройки → AstraGram → AI", "First add a key in Settings → AstraGram → AI") }
    public var aiFree: String { t("Бесплатно", "Free") }
    public var lookHeader: String { t("ВИД", "LOOK") }
    public var roundProfileButtons: String { t("Круглые кнопки в профиле", "Round Profile Buttons") }
    public var profileMusicCapsule: String { t("Музыка капсулой в профиле", "Profile Music as a Capsule") }
    public var contactsTab: String { t("Вкладка «Контакты»", "Contacts Tab") }
    public var callsTab: String { t("Вкладка «Звонки»", "Calls Tab") }
    public var newsTab: String { t("Вкладка «Новости»", "News Tab") }
    public var monochrome: String { t("Монохромное оформление", "Monochrome Look") }
    public var lookFooter: String { t("Монохром оставляет только чёрный, белый и серые. Значок AstraGram виден у тех, у кого он тоже включён. Часть изменений применяется после перезапуска.", "Monochrome keeps only black, white and grays. The AstraGram badge is seen by people who have it on too. Some changes apply after a restart.") }
    public var restartApp: String { t("Перезапустить AstraGram", "Restart AstraGram") }
    public var restartFooter: String { t("AstraGram закроется и пришлёт уведомление, чтобы открыться снова.", "AstraGram closes and sends a notification to reopen it.") }
    public var restartWithoutNotification: String { t("Уведомления для AstraGram выключены, поэтому напоминание не придёт. Приложение закроется — откройте его снова с экрана «Домой».", "Notifications are off for AstraGram, so no reminder will come. The app will close: open it again from the Home Screen.") }
    public var restartClose: String { t("Закрыть", "Close") }
    /// After the title of a switch whose feature is turned off through the remote settings.
    public var remotelyOffSuffix: String { t(" (временно недоступно)", " (temporarily unavailable)") }
    public var restartNotificationTitle: String { t("AstraGram закрыт", "AstraGram is closed") }
    public var restartNotificationText: String { t("Нажмите, чтобы открыть снова.", "Tap to open it again.") }
    public var glassMaterial: String { t("Материал стекла", "Glass Material") }
    public var glassMaterialStandard: String { t("Стандартный", "Standard") }
    public var glassMaterialClear: String { t("Прозрачный", "Clear") }
    public var glassMaterialMatte: String { t("Матовый", "Matte") }
    public var springPresses: String { t("Пружинящие нажатия", "Springy Presses") }
    public var showOwnVisualMarks: String { t("Пометка ✎ на своих визуальных значениях", "✎ Mark on My Visual Values") }
    public var showOthersVisualMarks: String { t("Пометка AstraGram ✎ у других людей", "AstraGram ✎ Mark on Other People") }
    public var visualGiftNote: String { t("Подарок AstraGram ✎", "An AstraGram gift ✎") }
    public var showAstraGiftRibbon: String { t("Надпись AstraGram на подарках", "AstraGram Label on Gifts") }
    public var doubleTapAction: String { t("Двойной тап по сообщению", "Double Tap on a Message") }
    public var doubleTapActionNames: [String] {
        return self.isRussian
            ? ["Реакция", "Ответить", "Копировать", "Переслать", "В Избранное", "Изменить", "Ничего"]
            : ["Reaction", "Reply", "Copy", "Forward", "Save to Saved Messages", "Edit", "Nothing"]
    }
    public var hideShareButton: String { t("Скрыть кнопку «Поделиться» у постов", "Hide Share Button on Posts") }
    public var onDeviceTranscription: String { t("Запасная расшифровка Apple", "Apple Transcription as a Spare") }
    public var hideKeyboardOnScroll: String { t("Скрывать клавиатуру при прокрутке", "Hide Keyboard on Scroll") }
    public var commaAfterMention: String { t("Запятая после упоминания", "Comma After Mention") }
    public var disableMarkdown: String { t("Отправлять **разметку** как есть", "Send **Markdown** as Typed") }
    public var hideSendAsPeer: String { t("Скрыть кнопку «Отправить как»", "Hide \u{201C}Send As\u{201D} Button") }
    public var disableGreetingSticker: String { t("Без приветственного стикера", "No Greeting Sticker") }
    public var showPollResultsBeforeVoting: String { t("Результаты опроса до голосования", "Poll Results Before Voting") }
    public var stickerSize: String { t("Размер стикеров", "Sticker Size") }
    public var hideStickerTime: String { t("Без времени на стикерах", "No Time on Stickers") }
    public var filterZalgo: String { t("Фильтр «zalgo»-текста", "Filter \u{201C}Zalgo\u{201D} Text") }
    public var hideReactionsPrivate: String { t("Скрыть реакции в личных чатах", "Hide Reactions in Private Chats") }
    public var hideReactionsGroups: String { t("Скрыть реакции в группах", "Hide Reactions in Groups") }
    public var hideReactionsChannels: String { t("Скрыть реакции в каналах", "Hide Reactions in Channels") }
    public var removeBubbleTail: String { t("Пузыри без «хвостика» (с перезапуска)", "No Bubble Tails (After Restart)") }
    public var exactNumbers: String { t("Точные числа вместо 12K", "Exact Numbers (12,345, Not 12K)") }
    public var hideComposeButton: String { t("Скрыть кнопку «Новое сообщение»", "Hide \u{201C}New Message\u{201D} Button") }
    public var alwaysSendHD: String { t("Всегда отправлять фото в HD", "Always Send Photos in HD") }
    public var hideCameraTile: String { t("Без камеры в меню вложений", "No Camera in Attachment Menu") }
    public var videoSeek: String { t("Шаг перемотки видео", "Video Skip Step") }
    public func seconds(_ value: Int) -> String { self.isRussian ? "\(value) сек" : "\(value) s" }
    public var inlineCalculator: String { t("Калькулятор в поле ввода (2+2=)", "Calculator in Message Field (2+2=)") }
    public var pauseMediaOnMinimize: String { t("Пауза медиа при сворачивании", "Pause Media When Minimized") }
    public var galleryVideoNoteButton: String { t("Кнопка «Кружок» во вложениях", "Video Note Button in Attachments") }
    public var showAppStoreRestricted: String { t("Каналы, скрытые для App Store", "Channels Hidden for the App Store") }
    public var showObservedActivity: String { t("Последняя активность в шапке чата", "Last Activity in Chat Header") }
    public var relativeLastSeen: String { t("«Был(а) 3 ч. назад»", "\u{201C}Last Seen 3 Hours Ago\u{201D}") }
    public var chatListTitle: String { t("Заголовок списка чатов", "Chat List Title") }
    public var chatListTitleDefault: String { t("Чаты", "Chats") }
    public var chatListTitleHint: String { t("Пусто — обычный «Чаты». До 32 символов.", "Empty for the usual \u{201C}Chats\u{201D}. Up to 32 characters.") }
    public var hideOwnPhone: String { t("Скрыть свой номер в настройках", "Hide My Number in Settings") }
    public var showDataCenter: String { t("Показывать DC в профиле", "Show DC in Profiles") }
    public var squareAvatars: String { t("Квадратные аватарки (с перезапуска)", "Square Avatars (After Restart)") }
    public var newRoundVideoRecorder: String { t("Кружочки с формами и масками", "Round Videos with Shapes and Masks") }
    public var confirmVoiceSend: String { t("Подтверждать голосовые и кружки", "Confirm Voice and Round Videos") }
    public var voiceEffect: String { t("Изменение голоса", "Voice Changer") }
    /// In the order of AstraVoice's effects.
    public var voiceEffectNames: [String] {
        return self.isRussian ? ["Выключено", "Выше", "Ниже", "Гелий", "Монстр", "Робот"] : ["Off", "Higher", "Lower", "Helium", "Monster", "Robot"]
    }
    public var voiceEffectInCalls: String { t("Менять голос в звонках", "Change Voice in Calls") }
    public var voiceEffectInRecordings: String { t("Менять в голосовых и кружках", "Change Voice in Recordings") }
    public var soundpad: String { t("Саундпад", "Soundpad") }
    public var soundpadInCalls: String { t("Саундпад в звонках", "Soundpad in Calls") }
    /// Telegram's own texts of the live captions in calls, in Russian: its language pack does not have them yet.
    public var liveCaptions: (title: String, on: String, off: String, settings: String, downloading: String, unavailable: String)? {
        return self.isRussian ? ("Живые субтитры", "Включены", "Выключены", "Настройки распознавания", "Скачивается модель речи…", "Субтитры сейчас недоступны") : nil
    }
    public var sharperCallVideo: String { t("Чёткое видео в звонках", "Sharper Video in Calls") }
    public var soundpadHint: String { t("Нажмите, и звук услышат все в звонке. Свой звук можно удержать, чтобы изменить.", "Tap, and everyone in the call hears it. Hold a sound of your own to change it.") }
    public var soundpadHintOwn: String { t("Нажмите, и звук услышат все в звонке. Свой звук: удерживайте голосовое в чате → AstraGram → «В саундпад».", "Tap, and everyone in the call hears it. For a sound of your own, hold a voice message in a chat → AstraGram → Add to Soundpad.") }
    public var soundpadPreviewHint: String { t("Здесь звук слышите только вы, в звонке его услышат все. Свой звук можно удержать, чтобы изменить.", "Here only you hear the sound, in a call everyone does. Hold a sound of your own to change it.") }
    public var soundpadPreviewHintOwn: String { t("Здесь звук слышите только вы, в звонке его услышат все. Свой звук: удерживайте голосовое в чате → AstraGram → «В саундпад».", "Here only you hear the sound, in a call everyone does. For a sound of your own, hold a voice message in a chat → AstraGram → Add to Soundpad.") }
    public var soundpadMuted: String { t("Включите микрофон: без него звук никто не услышит.", "Turn your microphone on: nobody hears the sound without it.") }
    public var soundpadVolume: String { t("Громкость звука", "Sound Volume") }
    public var soundpadAdd: String { t("В саундпад", "Add to Soundpad") }
    public var soundpadName: String { t("Название звука", "Sound Name") }
    public var soundpadNameHint: String { t("Эмодзи в начале станет картинкой кнопки. Берутся первые 10 секунд.", "An emoji at the start becomes the button's picture. The first 10 seconds are used.") }
    public var soundpadNamePlaceholder: String { t("😂 Название", "😂 Name") }
    public var soundpadNameDefault: String { t("🎙 Голосовое", "🎙 Voice") }
    public var soundpadSave: String { t("Сохранить", "Save") }
    public var soundpadRename: String { t("Переименовать", "Rename") }
    public var soundpadDelete: String { t("Удалить", "Delete") }
    public var soundpadAdded: String { t("Добавлено. Звук ждёт на кнопке «Саундпад» во время звонка и в настройках AstraGram → «Инструменты».", "Added. The sound is on the Soundpad button during a call and in AstraGram settings → Tools.") }
    public var soundpadFull: String { t("В саундпаде уже 24 своих звука. Удалите лишний: настройки AstraGram → «Инструменты» → «Саундпад».", "The soundpad already has 24 sounds of yours. Delete one in AstraGram settings → Tools → Soundpad.") }
    public var soundpadFailed: String { t("Не удалось взять звук из этого сообщения", "The sound of this message could not be used") }
    public var dimDeletedMessages: String { t("Удалённые — полупрозрачные", "Dim Deleted Messages") }
    public var revealSpoilers: String { t("Показывать спойлеры сразу", "Reveal Spoilers") }
    public var sendSilentlyByDefault: String { t("Отправлять без звука", "Send Silently by Default") }
    public var hidePremiumStatuses: String { t("Скрыть эмодзи-статусы у имён", "Hide Emoji Statuses") }
    public var allMessagesFromUser: String { t("Все сообщения участника", "All Messages from Member") }
    public var copyPhoto: String { t("Копировать фото", "Copy Photo") }
    public var hideAppBadge: String { t("Без цифры на иконке приложения", "No Badge on App Icon") }
    public var screenEffects: String { t("Эффекты на экране", "Screen Effects") }
    public var keyboardLook: String { t("Клавиатуры", "Keyboards") }
    public var saveToSavedMessages: String { t("В Избранное", "Save to Saved Messages") }
    public var savedToSavedMessages: String { t("Сохранено в Избранное", "Saved to Saved Messages") }
    public var monochromePlainBackground: String { t("Однотонный фон чатов", "Plain Chat Background") }
    public var astraBadge: String { t("Значок AstraGram у имени", "AstraGram Badge by My Name") }
    public var streaks: String { t("🔥 Огоньки", "🔥 Streaks") }
    public var astraBadgeClear: String { t("Убрать метку из имени", "Remove Mark from Name") }
    public var astraBadgeCleared: String { t("Метка AstraGram убрана из имени, значок выключен", "The AstraGram mark is removed from your name and the badge is off") }
    public var astraBadgeNothing: String { t("В имени нет метки AstraGram, значок выключен", "Your name has no AstraGram mark; the badge is off") }
    public var securityHeader: String { t("БЕЗОПАСНОСТЬ", "SECURITY") }
    public var securityCheck: String { t("Проверка безопасности", "Security Check") }
    public var lockedChats: String { t("Чаты под \(AstraStrings.biometry)", "Chats Locked with \(AstraStrings.biometry)") }
    public var bulkSave: String { t("Сохранить медиа и файлы", "Save Media and Files") }
    public var roundVideoReport: String { t("Отчёт о записи кружочка", "Round Video Recording Report") }
    public var installation: String { t("Установка и подпись", "Installation and Signing") }
    public var hiddenChats: String { t("Скрытые чаты", "Hidden Chats") }
    public var hiddenChatsReason: String { t("Открыть скрытые чаты", "Open hidden chats") }
    public var hiddenChatsEmpty: String { t("Скрытых чатов нет.", "No hidden chats.") }
    public var hiddenChatsNote: String { t("Скрытые чаты не видны в списке и поиске. Уведомления отключены. Для входа нужен Face ID, Touch ID или код устройства. Удерживайте чат, чтобы вернуть его в список.", "Hidden chats are excluded from the list, search and notifications. Use Face ID, Touch ID or the device passcode to open them. Touch and hold a chat to unhide it.") }
    public var hiddenChatsNeedsPasscode: String { t("Сначала установите код-пароль в настройках устройства. Он понадобится для доступа к скрытым чатам.", "Set a passcode in your device settings first. You’ll need it to access hidden chats.") }
    public var unhideChat: String { t("Показать чат", "Unhide Chat") }
    public var unhideChatConfirm: String { t("Вернуть чат в список и поиск? Уведомления снова будут зависеть от настроек чата.", "Show this chat in the list and search again? Its usual notification settings will apply.") }
    public var secondPasscode: String { t("Второй код-пароль", "Second Passcode") }
    public var secondPasscodeOn: String { self.valueOn }
    public var secondPasscodeOff: String { self.valueOff }
    public var secondPasscodeNeedsMain: String { t("Сначала включите обычный код-пароль: Настройки → Конфиденциальность → «Код-пароль».", "Turn on the ordinary passcode first: Settings → Privacy and Security → Passcode.") }
    public var secondPasscodeChange: String { t("Изменить второй код", "Change Second Passcode") }
    public var secondPasscodeNote: String { t("Введите его на экране блокировки вместо обычного, и AstraGram откроется без выбранных чатов. Вернуть их может только обычный код.", "Enter it on the lock screen instead of the ordinary one, and AstraGram opens without the chosen chats. Only the ordinary passcode brings them back.") }
    public var secondPasscodeChats: String { t("Скрываемые чаты", "Chats to Hide") }
    public var secondPasscodeChatsNote: String { t("С обычным кодом они остаются на своих местах. У каждого аккаунта свой список: выберите чаты и в остальных. Виджет, Siri и поиск iPhone не показывают эти чаты никогда.", "With the ordinary passcode they stay where they are. Each account has a list of its own, so choose chats in the others too. The widget, Siri and iPhone search never show these chats.") }
    public var secondPasscodeRules: String { t("Со вторым кодом не видно и чатов из «Скрытых», а этой строки нет в настройках. Кошелёк им не открыть, обычный код-пароль не выключить.\n\nПока второй код включён, \(AstraStrings.biometry) не открывает AstraGram: иначе он показал бы все чаты. После входа по второму коду \(AstraStrings.biometry) работает и чаты не возвращает.\n\nЗвонок от человека из скрытого чата будет виден: его показывает iPhone.", "With the second passcode, the chats in Hidden Chats are gone too, and this row is not in the settings. It neither opens the wallet nor turns the ordinary passcode off.\n\nWhile the second passcode is on, \(AstraStrings.biometry) does not open AstraGram, as it would show every chat. After the second passcode is entered, \(AstraStrings.biometry) works and does not bring the chats back.\n\nA call from a person in a hidden chat still shows: iPhone displays it.") }
    public var secondPasscodeSame: String { t("Второй код совпадает с обычным. Придумайте другой.", "The second passcode is the same as the ordinary one. Choose another.") }
    public var secondPasscodeFailed: String { t("Не получилось сохранить. Попробуйте ещё раз.", "Could not save. Please try again.") }
    public var secondPasscodeTurnOff: String { t("Выключить второй код", "Turn Off Second Passcode") }
    public var secondPasscodeTurnOffText: String { t("Список скрываемых чатов очистится во всех аккаунтах. Сами чаты останутся.", "The list of chats to hide is cleared in every account. The chats themselves stay.") }
    public var hiddenChatsEdit: String { t("Изменить список", "Edit list") }
    public var lockedChatsNone: String { t("Нет", "None") }
    public var lockedChatsReason: String { t("Изменить список защищённых чатов", "Change the list of locked chats") }
    public var biometricForAstraGram: String { t("\(AstraStrings.biometry) для настроек AstraGram", "\(AstraStrings.biometry) for AstraGram Settings") }
    public var hideInAppSwitcher: String { t("Скрывать в переключателе", "Hide in App Switcher") }
    public var blockThirdPartyKeyboards: String { t("Запретить сторонние клавиатуры", "Block Third-Party Keyboards") }
    public var botWidgets: String { t("Интерактивные сообщения ботов", "Interactive Bot Messages") }
    public var warnSuspiciousLinks: String { t("Предупреждать о ссылках", "Warn About Links") }
    public var stripLinkTrackers: String { t("Убирать трекеры из ссылок", "Remove Trackers from Links") }
    public var clipboardExpire: String { t("Очищать буфер через минуту", "Clear Clipboard in a Minute") }
    public var clipboardLocalOnly: String { t("Буфер только на этом устройстве", "Local-Only Clipboard") }
    public var telegramPrivacy: String { t("Конфиденциальность Telegram", "Telegram Privacy") }
    public var securityFooter: String { t("Чаты под \(AstraStrings.biometry) скрывают текст в списке. Сторонние клавиатуры видят всё, что вы набираете.", "Chats locked with \(AstraStrings.biometry) hide their text in the chat list. Third-party keyboards see everything you type.") }
    public var pluginInstallTitle: String { t("Установить плагин?", "Install the Plugin?") }
    /// A new plugin takes the id of one already installed: it replaces it.
    public func pluginReplaceWarning(oldName: String, oldAuthor: String, newName: String, newAuthor: String) -> String {
        let sameAuthor = oldAuthor == newAuthor
        func quoted(_ name: String, _ author: String) -> String {
            let name = self.t("«\(name)»", "“\(name)”")
            return author.isEmpty ? name : "\(name) (\(author))"
        }
        let old = quoted(oldName, oldAuthor)
        let new = quoted(newName, newAuthor)
        if self.isRussian {
            return "Этот плагин заменит установленный \(old) на \(new)." + (sameAuthor ? "" : " Автор другой: данные старого плагина будут удалены.") + "\n\n" + self.pluginInstallWarning
        }
        return "This plugin replaces the installed \(old) with \(new)." + (sameAuthor ? "" : " The author is different: what the old plugin kept is deleted.") + "\n\n" + self.pluginInstallWarning
    }
    public var pluginInstallWarning: String { t("Плагин — это программа: она видит ваши сообщения и может менять то, что вы отправляете. Устанавливайте плагины только из источников, которым доверяете.", "A plugin is a program: it sees your messages and can change what you send. Install plugins only from sources you trust.") }
    public var pluginInstallConfirm: String { t("Установить", "Install") }

    // The plugin store.
    public var pluginStore: String { t("Магазин плагинов", "Plugin Store") }
    public var pluginStoreCommandsHint: String { t("команды", "commands") }
    public var pluginStoreIntro: String { t("Код каждого плагина проверен и открыт. Плагины из магазина не выходят в интернет и видят только то, что написано на их странице.", "The code of every plugin is checked and open. Plugins from the store cannot go online and see only what their page says.") }
    public var pluginStoreOffline: String { t("Не удалось обновить магазин. Показаны плагины, которые уже загружены в приложение.", "Couldn't update the store. These are the plugins the app already has.") }
    public var pluginStoreInstalled: String { t("Установлен", "Installed") }
    public var pluginStoreUpdateAvailable: String { t("Есть обновление", "Update available") }
    public func pluginStoreUpdate(_ version: String) -> String { t("Обновить до \(version)", "Update to \(version)") }
    public var pluginStoreEnabled: String { t("Включён", "Enabled") }
    public var pluginStoreUsage: String { t("КАК ПОЛЬЗОВАТЬСЯ", "HOW TO USE") }
    public func pluginStoreUsageFooter(hasCommands: Bool) -> String {
        if hasCommands {
            return t("Поставьте точку в начале сообщения и выберите команду из списка. Сама команда в чат не попадёт, уйдёт только её результат, если он есть.", "Type a dot at the start of a message and pick a command from the list. The command itself is not sent, only its result, if it has one.")
        }
        return t("Команд нет, плагин работает сам, пока включён.", "There are no commands; the plugin works by itself while it is on.")
    }
    public var pluginStoreAccess: String { t("ЧТО ВИДИТ ПЛАГИН", "WHAT THE PLUGIN SEES") }
    public var pluginStoreAccessFooter: String { t("За этим следит AstraGram: чего нет в списке, плагин не получит.", "AstraGram enforces this: a plugin does not get what is not on the list.") }
    public var pluginStoreNoNetwork: String { t("Нет доступа к интернету, файлам, контактам и аккаунту", "No access to the internet, files, contacts or your account") }
    public var pluginStoreVersion: String { t("Версия", "Version") }
    public var pluginStoreAuthor: String { t("Автор", "Author") }
    public var pluginStoreSource: String { t("Исходный код", "Source Code") }
    public var pluginStoreGone: String { t("Этого плагина больше нет в магазине.", "This plugin is no longer in the store.") }
    public var pluginVerified: String { t("✓ Проверен, из магазина AstraGram", "✓ Checked, from the AstraGram store") }
    public var pluginNotVerified: String { t("Не из магазина, AstraGram его не проверял", "Not from the store, not checked by AstraGram") }
    public func pluginPermission(_ permission: AstraPluginPermission) -> String {
        switch permission {
        case .commands: return t("Видит текст своих команд", "Sees the text of its own commands")
        case .outgoing: return t("Видит и может менять сообщения, которые вы отправляете", "Sees and can change the messages you send")
        case .incoming: return t("Видит чужие сообщения в открытых чатах и может их скрывать", "Sees other people's messages in open chats and can hide them")
        }
    }
    public func pluginPermissionDenied(_ permission: AstraPluginPermission) -> String {
        switch permission {
        case .commands: return t("Не добавляет команд", "Adds no commands")
        case .outgoing: return t("Не видит обычные сообщения, которые вы отправляете", "Does not see the ordinary messages you send")
        case .incoming: return t("Не видит чужие сообщения", "Does not see other people's messages")
        }
    }
    public func pluginStorePermissionWarning(_ permissions: [String]) -> String {
        return t("Этот плагин:", "This plugin:") + "\n" + permissions.map { "• " + $0 }.joined(separator: "\n") + "\n\n" + t("Выхода в интернет у него нет.", "It cannot go online.")
    }
    public func pluginStoreReplaceWarning(oldName: String, oldAuthor: String) -> String {
        let old = oldAuthor.isEmpty ? "«\(oldName)»" : "«\(oldName)» (\(oldAuthor))"
        return t("Плагин из магазина заменит установленный из файла \(old). Данные старого плагина будут удалены.", "The store's plugin replaces \(old), installed from a file. What the old plugin kept is deleted.")
    }

    // The menu a triple tap on the own name opens.
    public var ownProfileMenuText: String { t("Свои значения в профиле. Это только вид: в Telegram ничего не меняется.", "Values of your own on your profile. Only the look: nothing changes on Telegram.") }
    public var ownProfileTitle: String { t("Свои значения", "Your Own Values") }
    public var ownProfileBalancesHeader: String { t("БАЛАНСЫ", "BALANCES") }
    public var ownProfileProfileHeader: String { t("ПРОФИЛЬ", "PROFILE") }
    public var ownProfileCheck: String { t("Галочка", "Check Mark") }
    public func ownProfileWithdrawn(_ amount: String) -> String { t("\(amount) Gram теперь в вашем кошельке", "\(amount) Gram is now in your wallet") }
    public var ownProfileStars: String { t("Баланс звёзд", "Stars Balance") }
    public var ownProfileGrams: String { t("Баланс Gram", "Gram Balance") }
    public var ownProfileRating: String { t("Рейтинг", "Rating") }
    public var ownProfilePhone: String { t("Номер", "Number") }
    public var serverPremiumCopyProtection: String { t("Запрет пересылки для двоих включает сервер Telegram, для него нужен Telegram Premium", "Telegram's server turns sharing off for both of you, and it takes Telegram Premium") }
    public var serverPremiumWallpaper: String { t("Фон поставлен у вас. Для собеседника его ставит сервер Telegram, для этого нужен Telegram Premium", "The wallpaper is set for you. For the other person it is set by Telegram's server, which takes Telegram Premium") }
    public var diceStakeTitle: String { t("Ставка на кубик", "Dice Stake") }
    public var diceStakeText: String { t("Поставьте Gram с баланса Money и бросьте кубик. Выигрыш вернётся на тот же баланс.", "Stake Gram from your Money balance and roll the dice. What you win returns to the same balance.") }
    public var gramCopyLink: String { t("Скопировать ссылку", "Copy Link") }
    public var gramReceiveText: String { t("Откройте профиль по ссылке\nили отсканируйте QR-код.", "Open the profile by the link\nor scan the QR code.") }
    public var gramInfoTitle: String { t("Gram в AstraGram", "Gram in AstraGram") }
    public var gramInfoText: String { t("Баланс в профиле и переводы прямо в чате.", "A balance in your profile and transfers right in the chat.") }
    public var gramInfoSendTitle: String { t("Переводы друзьям", "Transfers to Friends") }
    public var gramInfoSendText: String { t("Отправляйте Gram из профиля человека или из раздела Money.", "Send Gram from a person's profile or from Money.") }
    public var gramInfoCardTitle: String { t("Карточка в профиле", "A Card in the Profile") }
    public var gramInfoCardText: String { t("На ней баланс, до трёх подарков и QR-код со ссылкой на профиль.", "It has the balance, up to three gifts and a QR code with the profile's link.") }
    public var gramInfoPlayTitle: String { t("Это игровые Gram", "This Is Play Gram") }
    public var gramInfoPlayText: String { t("Они есть только в AstraGram: их нельзя вывести, продать или отправить в сеть TON.", "It exists only in AstraGram: it can't be withdrawn, sold or sent to the TON network.") }
    public var ownProfileWallet: String { t("Кошелёк Gram", "Gram Wallet") }
    public var ownProfileWalletHint: String { t("Баланс под именем в профиле. Другие пользователи AstraGram увидят его с пометкой «AstraGram», если включено подключение к серверу AstraGram. Пустое поле вернёт настоящий.", "The balance under the name on your profile. Other AstraGram users see it marked \"AstraGram\" while the AstraGram server connection is on. An empty field brings the real one back.") }
    public var ownProfileUsernames: String { t("Юзернеймы", "Usernames") }
    public var ownProfileUsernamesHint: String { t("До 5 через пробел, от 4 символов: латиница, цифры и _. Свободные увидят и другие пользователи AstraGram, с пометкой. Занятые кем-то видны только вам. Пустое поле уберёт их.", "Up to 5 separated by spaces, from 4 characters: Latin letters, digits and _. Other AstraGram users see the free ones too, marked. The ones somebody has are visible only to you. An empty field takes them off.") }
    public func ownProfileUsernamesTaken(_ names: String) -> String { t("Видно только вам, потому что имя занято или его не удалось проверить: \(names)", "Visible only to you, as the name is taken or could not be checked: \(names)") }
    public var ownProfileCheckAdded: String { t("Галочка в профиле. У себя вы видите синюю, другие пользователи AstraGram видят фиолетовую с пометкой ✎", "The check mark is on your profile. You see a blue one, other AstraGram users a purple one marked ✎") }
    /// For somebody else's profile: one's own is `cardOwnCheck`.
    public func visualCheckExplanation(style: AstraCheckStyle?) -> String {
        if let style {
            let name = self.checkStyleName(style)
            return t("Значок AstraGram «\(name)»: человек поставил его себе сам. Telegram аккаунт не подтверждал.", "The AstraGram \(name) badge was added by the person themselves. Telegram has not verified the account.")
        }
        return t("Галочка AstraGram: человек поставил её себе сам. Telegram аккаунт не подтверждал.", "An AstraGram check mark the person added themselves. Telegram has not verified the account.")
    }
    public var visualWord: String { "AstraGram" }
    public func checkStyleName(_ style: AstraCheckStyle?) -> String {
        switch style {
        case nil:
            return t("Галочка", "Check Mark")
        case .star:
            return t("Звезда", "Star")
        case .crown:
            return t("Корона", "Crown")
        case .heart:
            return t("Сердце", "Heart")
        case .bolt:
            return t("Молния", "Bolt")
        case .flame:
            return t("Огонь", "Flame")
        case .diamond:
            return t("Ромб", "Diamond")
        case .moon:
            return t("Луна", "Moon")
        case .music:
            return t("Нота", "Note")
        }
    }
    public var ownProfileCheckStyle: String { t("Вид значка", "Badge Style") }
    public var ownProfileCheckStyleHint: String { t("Значок рядом с именем. Другие пользователи AstraGram увидят его фиолетовым.", "The badge beside the name. Other AstraGram users see it in purple.") }
    public var visualBadgeLabel: String { t("Значок AstraGram", "AstraGram badge") }
    public func visualBadgeText(_ style: AstraCheckStyle, isOwn: Bool) -> String {
        let name = self.checkStyleName(style)
        return isOwn ? name : t("\(name), человек поставил его сам", "\(name), set by the person themselves")
    }
    public var ownProfileProgress: String { t("Прогресс рейтинга", "Rating Progress") }
    public var ownProfileProgressHint: String { t("Очки и сколько нужно до следующего уровня, например 62711/90000. Видно только вам. Пустое поле вернёт обычный прогресс.", "The points and what the next level takes, such as 62711/90000. Only you see it. An empty field brings the usual progress back.") }
    public var ownProfileChannel: String { t("Канал", "Channel") }
    public var ownProfileChannelHint: String { t("Любой публичный канал: @имя или ссылка. Он появится в вашем профиле, видно это только вам. Пустое поле уберёт его.", "Any public channel: @name or a link. It shows on your profile, and only you see it. An empty field takes it off.") }
    public var ownProfileChannelNotFound: String { t("Такого публичного канала нет", "There is no such public channel") }
    public var ownProfilePhonePrice: String { t("Цена номера", "Number Price") }
    public var ownProfileGiftPrice: String { t("Цена подарка", "Gift Price") }
    public var ownProfilePriceHint: String { t("Сколько TON, например 4100. Видно только вам, с подписью AstraGram. Пустое поле уберёт цену.", "How many TON, such as 4100. Only you see it, with AstraGram's name. An empty field takes the price off.") }
    // A message with a second bottom.
    public var doubleBottom: String { t("Двойное дно", "Double Bottom") }
    public var doubleBottomWrite: String { t("Спрятать другой текст", "Hide Another Text") }
    public var doubleBottomRead: String { t("Прочитать спрятанное", "Read the Hidden Text") }
    public var doubleBottomMark: String { t("Точка у «Двойного дна»", "Dot for Double Bottom") }
    public var doubleBottomPlaceholder: String { t("Спрятанный текст", "Hidden text") }
    public func doubleBottomPrompt(cover: String) -> String { t("Все увидят «\(cover)». Спрятанное прочитают в AstraGram, если удержат сообщение.", "Everyone sees “\(cover)”. In AstraGram the hidden text is read by holding the message.") }
    /// Said once: what it hides from, and what not.
    public var doubleBottomNote: String { t("Это прячет текст от тех, кто смотрит в экран, и от обычного Telegram. Это не шифрование: кто знает способ, сможет прочитать. При пересылке спрятанное уходит вместе с сообщением.", "This hides the text from anyone looking at the screen and from the regular Telegram app. It is not encryption: someone who knows the method can read it. When forwarded, the hidden text goes along.") }
    public var doubleBottomNext: String { t("Продолжить", "Continue") }
    public var doubleBottomTooLong: String { t("Не помещается в одно сообщение. Сократите текст", "It doesn't fit in one message. Make the text shorter") }
    public var doubleBottomNeedsPlus: String { t("Обычное сообщение, внутри которого другой текст. Читают его все с AstraGram бесплатно, а прятать можно с AstraGram Plus.", "An ordinary message with another text inside. Everyone with AstraGram reads it for free; hiding one takes AstraGram Plus.") }
    // Ask Your Chats.
    public var askChats: String { t("Спроси свои чаты", "Ask Your Chats") }
    public var askThisChat: String { t("Спросить этот чат", "Ask This Chat") }
    public var askPlaceholder: String { t("Что найти?", "What are you looking for?") }
    public var askFind: String { t("Найти", "Find") }
    public var askAbout: String { t("Спросите своими словами. AstraGram найдёт ответ в сообщениях, а если прочитать голосовые и фото, то и в них.", "Ask in your own words. AstraGram finds the answer in messages, and in voice messages and photos once they are read.") }
    public var askExamplesHeader: String { t("НАПРИМЕР", "FOR EXAMPLE") }
    public func askExamples(oneChat: Bool) -> [String] {
        if oneChat {
            return isRussian ? ["Какой адрес?", "Когда день рождения?", "Какой пароль от вайфая?"] : ["What is the address?", "When is the birthday?", "What is the wifi password?"]
        }
        return isRussian ? ["Когда у Вани день рождения?", "Где тот адрес?", "Какой пароль от вайфая?"] : ["When is Anna's birthday?", "Where is that address?", "What is the wifi password?"]
    }
    public var askResultsHeader: String { t("ОТВЕТЫ", "ANSWERS") }
    public var askSearching: String { t("Ищу…", "Searching…") }
    public var askNothing: String { t("Ничего не нашлось. Попробуйте другие слова или прочитайте голосовые и фото ниже.", "Nothing found. Try other words, or read voice messages and photos below.") }
    public var askTooShort: String { t("Напишите, что искать", "Write what to look for") }
    public func askWish(_ day: String) -> String { t("Поздравляли \(day)", "Congratulated on \(day)") }
    public var askVoice: String { t("голосовое", "voice message") }
    public var askPhoto: String { t("на фото", "on a photo") }
    public var askReadHeader: String { t("ГОЛОСОВЫЕ И ФОТО", "VOICE MESSAGES AND PHOTOS") }
    public var askRead: String { t("Прочитать голосовые и фото", "Read Voice Messages and Photos") }
    public var askCounting: String { t("Считаю сообщения… Остановить", "Counting messages… Stop") }
    public func askReading(done: Int, total: Int) -> String { t("Прочитано \(done) из \(total). Остановить", "\(done) of \(total) read. Stop") }
    public func askReadOn(left: Int) -> String { t("Продолжить, осталось \(left)", "Continue, \(left) left") }
    public var askReadAll: String { t("Прочитать новые", "Read New Ones") }
    public var askForget: String { t("Забыть прочитанное", "Forget What Was Read") }
    public var askForgetConfirm: String { t("AstraGram сотрёт с этого iPhone всё, что прочитал в голосовых и на фото. Сами сообщения останутся.", "AstraGram erases from this iPhone everything it read in voice messages and photos. The messages themselves stay.") }
    public func askReadFooter(oneChat: Bool, count: Int) -> String {
        let scope = oneChat ? t("Последние голосовые и фото этого чата.", "The latest voice messages and photos of this chat.") : t("Последние голосовые и фото из 20 недавних личных чатов. Чтобы прочитать больше в одном чате, откройте профиль человека, «…» и «Спросить этот чат».", "The latest voice messages and photos of 20 recent private chats. To read more of one chat, open the person's profile, “…” and “Ask This Chat”.")
        let read = count > 0 ? t(" Уже прочитано: \(count).", " Read so far: \(count).") : ""
        return scope + read + t(" Читает сам iPhone, прочитанное хранится только на нём. Пока экран открыт, чтение продолжается.", " The iPhone reads them itself and keeps the text only here. Reading goes on while this screen is open.")
    }
    public func askTrial(left: Int) -> String { t("Бесплатных вопросов осталось: \(left). Дальше с AstraGram Plus.", "Free questions left: \(left). After that, with AstraGram Plus.") }
    public var askNeedsPlus: String { t("Спросите своими словами, и AstraGram найдёт ответ в сообщениях, голосовых и на фото. Бесплатные вопросы закончились, дальше это часть AstraGram Plus.", "Ask in your own words, and AstraGram finds the answer in messages, voice messages and photos. The free questions are used up; from here it is part of AstraGram Plus.") }
    // AstraGram Plus.
    public var plusOpen: String { t("Открыть Plus", "Open Plus") }
    public var plusTalk: String { t("В чатах: «Двойное дно». Напишите обычное сообщение, удержите кнопку отправки и выберите «Спрятать другой текст».\n\n«Спроси свои чаты»: ищет ответ в переписке, голосовых и на фото. Открывается в настройках AstraGram и в меню «…» профиля.", "In chats: Double Bottom. Write an ordinary message, hold the send button and pick “Hide Another Text”.\n\nAsk Your Chats: finds the answer in messages, voice messages and photos. It is in AstraGram settings and in the “…” menu of a profile.") }
    public var plus: String { "AstraGram Plus" }
    public var plusAbout: String { t("Оформление профиля, которое видят все с AstraGram. В обычном Telegram его не видно. Попробуйте ниже, как это выглядит: до покупки видите только вы.", "A profile look everyone with AstraGram sees. It does not show in the regular Telegram app. Try it below: until you buy it, only you see it.") }
    public var plusActiveForever: String { t("У вас Plus навсегда. Спасибо! Оформление видят все с AstraGram.", "You have Plus forever. Thank you! Everyone with AstraGram sees your look.") }
    public func plusActiveUntil(_ date: String, renews: Bool) -> String {
        return renews ? t("Plus включён, следующее списание \(date). Оформление видят все с AstraGram.", "Plus is on, the next payment is on \(date). Everyone with AstraGram sees your look.") : t("Plus включён до \(date), сам не продлится.", "Plus is on until \(date) and does not renew by itself.")
    }
    /// A subscriber who was given Plus too: the gift goes on after the paid month.
    public func plusActiveGifted(until: String, payment: String) -> String { t("Plus включён до \(until), вместе с подарком. Следующее списание \(payment). Оформление видят все с AstraGram.", "Plus is on until \(until), with the gift. The next payment is on \(payment). Everyone with AstraGram sees your look.") }
    public var plusGift: String { t("Подарить Plus", "Give Plus as a Gift") }
    public var plusGiftTitle: String { t("Подарить AstraGram Plus", "Give AstraGram Plus") }
    public func plusGiftText(_ name: String) -> String { t("Кому: \(name). Значок, цвета имени, рамка, эффекты, фон профиля и личный номер.", "To: \(name). A badge, name colors, a frame, effects, a profile background and a personal number.") }
    public var plusGiftMonth: String { t("1 месяц", "1 Month") }
    public var plusGiftYear: String { t("12 месяцев", "12 Months") }
    public func plusGiftFor(_ price: String) -> String { t("Подарить за \(price)", "Give for \(price)") }
    public var plusGiftOnlyPeople: String { t("Plus можно подарить только человеку: не боту и не удалённому аккаунту", "Plus can only be given to a person, not to a bot or a deleted account") }
    public var plusGiftHint: String { t("Оплачивается один раз, само не продлевается. Если Plus уже есть, подарок добавит время. В первые 3 дня звёзды можно вернуть на экране AstraGram Plus, один раз на аккаунт.", "Paid once, does not renew. If they already have Plus, the gift adds time. In the first 3 days you can take the Stars back on the AstraGram Plus screen, once per account.") }
    public func plusGiftDone(_ name: String) -> String { t("Plus подарен! Получатель: \(name)", "Plus is given to \(name)!") }
    public func plusRefundGift(_ stars: Int) -> String { t("Вернуть \(stars) ⭐️ за подарок", "Refund \(stars) ⭐️ for the Gift") }
    public var plusRefundGiftText: String { t("Звёзды вернутся вам, а подаренное время у получателя пропадёт. Вернуть самому можно один раз на аккаунт.", "The Stars come back to you, and the recipient loses the gifted time. You can do this once per account.") }
    public func plusMonth(_ stars: Int) -> String { t("Месяц · \(stars) ⭐️", "Month · \(stars) ⭐️") }
    public func plusYear(_ stars: Int) -> String { t("12 месяцев · \(stars) ⭐️", "12 months · \(stars) ⭐️") }
    public func plusEarly(price: Int, later: Int, left: Int) -> String { t("12 месяцев стоят \(price) ⭐️ для первых 50 покупателей, потом \(later) ⭐️. Осталось мест: \(left).", "12 months are \(price) ⭐️ for the first 50 buyers, then \(later) ⭐️. Places left: \(left).") }
    public var plusPaymentHint: String { t("Оплата звёздами Telegram. Месяц продлевается сам каждые 30 дней, отключить можно здесь. 12 месяцев оплачиваются один раз. В первые 3 дня звёзды можно вернуть, один раз на аккаунт.", "Paid in Telegram Stars. The month renews every 30 days until you turn it off here. 12 months are paid once. In the first 3 days you can take the Stars back, once per account.") }
    public var plusLayoutHeader: String { t("РАСПОЛОЖЕНИЕ", "LAYOUT") }
    public var plusLayoutHint: String { t("Каждую часть можно настроить отдельно. Без аватарки фото открывается касанием имени. В обычном Telegram профиль выглядит как всегда, и фото там видно.", "Set up each part on its own. Without the avatar, a tap on the name opens the photo. In the regular Telegram app the profile looks as always, photo included.") }
    public var plusTemplates: String { t("Готовые виды", "Presets") }
    public var plusOwnLayout: String { t("Свой", "Custom") }
    func plusTemplate(_ template: AstraPlusTemplate) -> String {
        switch template {
        case .usual:
            return t("Как обычно", "Usual")
        case .nameOnly:
            return t("Только имя", "Name Only")
        case .nameAndGifts:
            return t("Имя и подарки", "Name and Gifts")
        case .left:
            return t("Аватарка слева", "Avatar on the Left")
        case .right:
            return t("Аватарка справа", "Avatar on the Right")
        case .showcase:
            return t("Витрина", "Showcase")
        case .poster:
            return t("Афиша", "Poster")
        }
    }
    public var plusAvatarTitle: String { t("Аватарка", "Avatar") }
    public func plusAvatar(_ avatar: AstraPlusLayout.Avatar?) -> String {
        switch avatar {
        case nil:
            return t("По центру", "Center")
        case .left:
            return t("Слева", "Left")
        case .right:
            return t("Справа", "Right")
        case .hidden:
            return t("Скрыта", "Hidden")
        }
    }
    public var plusGiftsPlaceTitle: String { t("Подарки", "Gifts") }
    public func plusGiftsPlace(_ gifts: AstraPlusLayout.Gifts?) -> String {
        switch gifts {
        case nil:
            return t("Вокруг", "Around")
        case .row:
            return t("В ряд", "In a Row")
        case .one:
            return t("Один, крупный", "One, Large")
        case .hidden:
            return t("Скрыты", "Hidden")
        }
    }
    public var plusSideTitle: String { t("Имя", "Name") }
    public func plusSide(_ side: AstraPlusLayout.Side?) -> String {
        switch side {
        case nil:
            return t("По центру", "Center")
        case .left:
            return t("Слева", "Left")
        case .right:
            return t("Справа", "Right")
        }
    }
    public var plusFontTitle: String { t("Шрифт имени", "Name Font") }
    public func plusFont(_ font: AstraPlusLayout.Font?) -> String {
        switch font {
        case nil:
            return t("Обычный", "Regular")
        case .wide:
            return t("Широкий", "Wide")
        case .poster:
            return t("Плакат", "Poster")
        case .hand:
            return t("Рукописный", "Handwritten")
        case .book:
            return t("Книжный", "Book")
        case .pixel:
            return t("Пиксели", "Pixel")
        }
    }
    public var plusEntranceTitle: String { t("Появление имени", "Name Entrance") }
    public func plusEntrance(_ entrance: AstraPlusLayout.Entrance?) -> String {
        switch entrance {
        case nil:
            return t("Сразу", "At Once")
        case .type:
            return t("Печатается", "Typed")
        case .up:
            return t("Всплывает", "Floats Up")
        case .drop:
            return t("Падает", "Drops In")
        }
    }
    public var plusBackgroundBlack: String { t("Чёрный", "Black") }
    public var plusLookHeader: String { t("ОФОРМЛЕНИЕ", "LOOK") }
    public var plusBadge: String { t("Значок Plus", "Plus Badge") }
    public var plusName: String { t("Цвета имени", "Name Colors") }
    public var plusFrame: String { t("Рамка аватарки", "Avatar Frame") }
    public var plusBackground: String { t("Фон профиля", "Profile Background") }
    public var plusNumber: String { t("Номер AstraGram", "AstraGram Number") }
    public var plusNumberHint: String { t("Личный номер от 1 до 999999, один на всех. Его видно в вашем профиле. Это номер AstraGram, а не телефон и не номер Telegram.", "Your personal number from 1 to 999999, nobody else has it. It shows on your profile. It is an AstraGram number, not a phone or a Telegram number.") }
    public var plusNumberCopied: String { t("Номер AstraGram скопирован", "AstraGram number copied") }
    public var plusNumberTaken: String { t("Этот номер уже занят", "This number is taken") }
    public var plusNumberNeeds: String { t("Номер можно выбрать с AstraGram Plus", "You can pick a number with AstraGram Plus") }
    public var plusNone: String { t("Нет", "None") }
    public var plusEffect: String { t("Эффект", "Effect") }
    public var plusOwnColor: String { t("Свой цвет", "Custom Color") }
    public var plusMedia: String { t("Фото, GIF или видео", "Photo, GIF or Video") }
    public var plusMediaCrop: String { t("Размер и положение", "Size and Position") }
    public var plusMediaCropHint: String { t("Сдвигайте и растягивайте фон пальцами. Двойное нажатие вернёт обычный размер.", "Drag and pinch the background. Double-tap for the usual size.") }
    public var plusMediaCropZoom: String { t("Размер фона", "Background size") }
    public var plusMediaPhoto: String { t("Фото", "Photo") }
    public var plusMediaVideo: String { t("Видео", "Video") }
    public var plusMediaHint: String { t("Видео на фоне идёт без звука, первые 10 секунд по кругу. Фон видят все с AstraGram и разработчик, поэтому не ставьте личное.", "A video background plays its first 10 seconds in a loop, without sound. Everyone with AstraGram and the developer can see it, so don't use anything private.") }
    public var plusMediaPreparing: String { t("Готовлю фон…", "Preparing the background…") }
    public var plusMediaUnreadable: String { t("Не получилось прочитать этот файл. Попробуйте другой", "Couldn't read this file. Try another one") }
    public var plusMediaDone: String { t("Фон загружен, его видят все с AstraGram", "The background is uploaded, everyone with AstraGram sees it") }
    public var plusMediaLimit: String { t("Сегодня фон меняли слишком часто. Попробуйте завтра", "The background was changed too often today. Try tomorrow") }
    public var plusOwnColors: String { t("Свои", "Custom") }
    public func plusFrameName(_ frame: AstraPlusFrame) -> String {
        switch frame {
        case .gold:
            return t("Золото", "Gold")
        case .neon:
            return t("Неон", "Neon")
        case .ice:
            return t("Лёд", "Ice")
        case .fire:
            return t("Огонь", "Fire")
        case .rainbow:
            return t("Радуга", "Rainbow")
        case .rose:
            return t("Роза", "Rose")
        case .emerald:
            return t("Изумруд", "Emerald")
        case .galaxy:
            return t("Галактика", "Galaxy")
        case .comet:
            return t("Комета", "Comet")
        }
    }
    public func plusBackgroundName(_ background: AstraPlusBackground) -> String {
        switch background {
        case .sunset:
            return t("Закат", "Sunset")
        case .ocean:
            return t("Океан", "Ocean")
        case .aurora:
            return t("Сияние", "Aurora")
        case .night:
            return t("Ночь", "Night")
        case .rose:
            return t("Роза", "Rose")
        }
    }
    public func plusNameColors(_ colors: AstraPlusNameColors) -> String {
        switch colors {
        case .gold:
            return t("Золото", "Gold")
        case .candy:
            return t("Конфета", "Candy")
        case .sea:
            return t("Море", "Sea")
        case .fire:
            return t("Огонь", "Fire")
        case .mint:
            return t("Мята", "Mint")
        case .rainbow:
            return t("Радуга", "Rainbow")
        }
    }
    public var plusGiftsActive: String { t("С Plus другие видят все ваши подарки AstraGram.", "With Plus others see all your AstraGram gifts.") }
    public func plusGifts(from date: String) -> String { t("С \(date) без Plus другие видят один ваш подарок AstraGram: первый закреплённый. С Plus видят все. Сами вы видите свои подарки всегда.", "From \(date) others see one of your AstraGram gifts without Plus: the first pinned one. With Plus they see all. You always see your own gifts.") }
    public var plusOthersFree: String { t("Все остальные функции AstraGram бесплатны.", "Every other AstraGram feature is free.") }
    public var plusTerms: String { t("Условия", "Terms") }
    public var plusCancel: String { t("Отключить продление", "Turn Renewal Off") }
    public var plusCancelText: String { t("Plus будет работать до конца оплаченного месяца.", "Plus works until the end of the paid month.") }
    public var plusCancelTextGifted: String { t("Списаний больше не будет. Plus будет работать до конца оплаченного месяца, а за ним пойдёт подаренное время.", "There will be no more payments. Plus works until the end of the paid month, and the gifted time follows it.") }
    public var plusCanceled: String { t("Продление отключено", "Renewal is off") }
    public func plusRefund(_ stars: Int) -> String { t("Вернуть \(stars) ⭐️", "Refund \(stars) ⭐️") }
    public var plusRefundText: String { t("Звёзды вернутся вам. Вернуть самому можно один раз на аккаунт.", "The Stars come back to you. You can do this once per account.") }
    public var plusRefunded: String { t("Звёзды вернулись вам", "The Stars are back with you") }
    public var plusBought: String { t("AstraGram Plus включён!", "AstraGram Plus is on!") }
    public var plusFailed: String { t("Не получилось. Проверьте интернет и попробуйте ещё раз", "Couldn't do it. Check the connection and try again") }
    public var plusLoading: String { t("Загрузка…", "Loading…") }
    public var plusNotOnSale: String { t("AstraGram Plus сейчас не продаётся.", "AstraGram Plus is not on sale now.") }
    public func plusConnectText(bot: String) -> String { t("Plus работает через сервер AstraGram, бота @\(bot) (без сообщений в его чат). Сервер получит ваш Telegram ID, имя и username.", "Plus runs on the AstraGram server, the bot @\(bot) (with no message in its chat). The server gets your Telegram ID, name and username.") }
    public var plusHas: String { t("У этого человека AstraGram Plus", "This person has AstraGram Plus") }
    public var plusFirstLabel: String { "AstraGram" }
    public var plusFirst: String { t("Один из первых", "One of the First") }
    public var plusFirstText: String { t("Этот аккаунт пользовался AstraGram ещё до запуска Plus. Купить эту надпись нельзя", "This account used AstraGram before Plus was launched. This can't be bought") }

    // The Money screen.
    public var money: String { t("Деньги", "Money") }
    public var moneyTopUp: String { t("Пополнить", "Add Funds") }
    public var moneyToppedUp: String { t("Пополнение", "Top-up") }
    public var moneySend: String { t("Отправить", "Send") }
    public var moneyOperations: String { t("Операции", "Transactions") }
    public var moneyCollectibles: String { t("Коллекционное", "Collectibles") }
    var moneyCollectionHint: String { t("Удерживайте подарок, чтобы добавить его на карту или окрасить её. На карте подарок можно передвинуть, а двумя пальцами повернуть и изменить размер.", "Hold a gift to add it to the card or to color the card. On the card a gift can be moved; two fingers turn and resize it.") }
    var moneyCardApplyColor: String { t("Окрасить карту", "Apply Color") }
    var moneyCardRemoveColor: String { t("Убрать цвет", "Remove Color") }
    var moneyCardAdd: String { t("Добавить на карту", "Add to Card") }
    var moneyCardRemove: String { t("Убрать с карты", "Remove from Card") }
    func moneyCardFull(_ limit: Int) -> String { t("На карте помещается до \(limit) подарков. Уберите один, чтобы добавить другой.", "Up to \(limit) gifts fit on the card. Remove one to add another.") }
    public var moneyNoOperations: String { t("Операций пока нет.", "No transactions yet.") }
    public var moneyNoCollectibles: String { t("Здесь появятся ваш номер и улучшенные подарки.", "Your number and upgraded gifts will be here.") }
    public var moneyFooter: String { t("Это игровые Gram из AstraGram, не деньги: их нельзя вывести или потратить в Telegram.", "This is play Gram from AstraGram, not money: it cannot be withdrawn or spent on Telegram.") }
    public var moneyMayNotReachTitle: String { t("Gram могут не дойти", "The Gram may not arrive") }
    public func moneyMayNotReachText(name: String) -> String { t("AstraGram не видит, что \(name) им пользуется. В обычном Telegram придёт только текст, без карточки и без Gram на балансе. Они появятся, если открыть этот аккаунт в новой версии AstraGram с подключённым сервером.", "AstraGram does not see \(name) using it. Telegram's own app gets only a text, with no card and no Gram on a balance. They appear once this account is opened in a new version of AstraGram with the server connected.") }
    public var moneySendAnyway: String { t("Всё равно отправить", "Send Anyway") }
    public var moneyTopUpHint: String { t("Сколько Gram добавить.", "How many Gram to add.") }
    public func moneySendHint(_ balance: String) -> String { t("Доступно \(balance).", "\(balance) available.") }
    public var moneyEmpty: String { t("Сначала пополните баланс", "Add funds first") }
    public var moneyNotEnough: String { t("На балансе столько нет", "The balance does not have that much") }
    public var moneyFailed: String { t("Не получилось отправить, Gram вернулись на баланс. Проверьте интернет и попробуйте ещё раз", "Couldn't send, the Gram is back on the balance. Check the connection and try again") }
    public var moneyUnconfirmed: String { t("Сервер пока не ответил. Перевод уйдёт, когда появится связь, или Gram вернутся на баланс", "No answer from the server yet. The transfer goes through once there is a connection, or the Gram comes back to the balance") }
    public var moneyLimit: String { t("Сегодня уже 30 переводов, больше можно завтра", "30 transfers today already, more tomorrow") }
    public var moneyConnectTitle: String { t("Подключить сервер AstraGram?", "Connect the AstraGram server?") }
    public func moneyConnectText(bot: String, name: String) -> String { t("Перевод идёт через бота огоньков @\(bot) (без сообщений в его чат). Сервер получит ваш Telegram ID, ID \(name) и сумму.", "The transfer goes through the streak bot @\(bot) (with no message in its chat). The server gets your Telegram ID, \(name)'s ID and the amount.") }
    public var moneyConnect: String { t("Подключить", "Connect") }
    public var moneyQrCode: String { t("QR-код профиля", "Profile QR Code") }
    public var moneyQrCodeText: String { t("Покажите код, и вас откроют в Telegram, чтобы написать или отправить Gram.", "Show the code, and it opens you in Telegram to write or to send Gram.") }
    // The history of the AstraGram Stars.
    public var starsHistory: String { t("История звёзд", "Stars History") }
    /// The history's parts: the whole of it, what came and what went.
    var starsHistoryTabs: [String] { [t("Все", "All"), t("Входящие", "Incoming"), t("Исходящие", "Outgoing")] }
    var starsHistoryNone: String { t("Таких операций пока нет.", "No such transactions yet.") }
    var starsHistoryEmpty: String { t("Операций пока нет. Здесь появятся пополнения и покупки за звёзды.", "No transactions yet. Top-ups and what you buy with Stars will be here.") }
    var starsGift: String { t("Подарок", "Gift") }
    func starsOperation(_ operation: AstraStarsOperation) -> String {
        if operation.isReaction == true {
            return t("Платная реакция", "Paid Reaction")
        }
        if operation.isExchange == true {
            return t("Обмен подарка", "Gift Exchange")
        }
        switch operation.kind {
        case .topUp:
            return self.moneyToppedUp
        case .reduced:
            return t("Баланс уменьшен", "Balance Lowered")
        case .bought:
            return t("Покупка подарка", "Gift Purchase")
        case .given:
            return t("Подарок человеку", "Gift to a Person")
        case .returned:
            return t("Возврат за подарок", "Gift Refund")
        case .number:
            return self.giftNumber
        }
    }
    // What an upgraded gift can do besides.
    var giftNotReady: String { t("Не получилось загрузить подарок. Проверьте интернет и попробуйте ещё раз", "Couldn't load the gift. Check the connection and try again") }
    func giftShareText(_ gift: String) -> String { t("🎁 Мой подарок в AstraGram: \(gift)\nЭто подарок приложения AstraGram, его видно там в моём профиле", "🎁 My gift in AstraGram: \(gift)\nIt is a gift of the AstraGram app, shown there on my profile") }
    // The cards of the operations, the usernames, the check mark and the awards.
    var cardOperation: String { t("Операция", "Transaction") }
    var cardGift: String { t("Подарок", "Gift") }
    var cardService: String { t("Сервис", "Service") }
    var moneyWithdrawn: String { t("Вывод дохода", "Income Withdrawal") }
    var moneyComment: String { t("Комментарий", "Comment") }
    var moneyCommentHint: String { t("Получатель увидит его под переводом.", "The recipient will see it under the transfer.") }
    func moneyDice(isWin: Bool) -> String { isWin ? t("Выигрыш в кубик", "Dice Winnings") : t("Ставка на кубик", "Dice Stake") }
    func gramNeeded(_ amount: String) -> String { t("Не хватает \(amount) Gram", "\(amount) Gram Needed") }
    // How the transfers work: from the Money screen's settings and from a transfer's card.
    var moneyHelp: String { t("Как работают переводы", "How Transfers Work") }
    var moneyHelpLink: String { t("Как это работает?", "How does it work?") }
    var moneyHelpText: String {
        return t(
            "Это игровые Gram: обменять их на деньги или вывести на биржу нельзя.\n\nПеревод увидит и получит на баланс тот, у кого есть AstraGram. В обычном Telegram придёт только сообщение.\n\nGram списываются сразу. Если сервер не принял перевод, они вернутся сами. Принятый перевод отменить нельзя.",
            "This is play Gram: it can't be changed for money or moved to an exchange.\n\nWhoever has AstraGram sees the transfer and gets it on their balance. The regular Telegram app shows only a message.\n\nGram is taken at once. If the server doesn't accept the transfer, it comes back by itself. An accepted transfer can't be undone."
        )
    }
    // The Stars' operations.
    var starsLastMonth: String { t("За 30 дней", "Last 30 Days") }
    var starsIncome: String { t("Получено", "Received") }
    var starsSpent: String { t("Потрачено", "Spent") }
    // What a gift needs before something can be done with it.
    var craftNeedsGiftsTitle: String { t("Нужны три улучшенных подарка", "Three Upgraded Gifts Needed") }
    func craftNeedsGiftsText(count: Int) -> String { t("Крафт собирает новый подарок из трёх и более улучшенных. У вас сейчас: \(count). Купите подарки в магазине и улучшите их бесплатно.", "Crafting makes a new gift out of three or more upgraded ones. You have \(count) now. Get gifts in the shop and upgrade them for free.") }
    var openGiftShop: String { t("Открыть магазин", "Open the Shop") }
    var cardOpenMoney: String { t("Открыть Money", "Open Money") }
    /// On what somebody sent: always there.
    var cardPlayGram: String { t("Это игровые Gram", "This is play Gram") }
    var cardChange: String { t("Изменить", "Change") }
    var cardOwnCheck: String { t("Показывается рядом с именем в вашем профиле.", "Shown beside the name on your profile.") }
    var cardOwnAward: String { t("Показывается в вашем профиле.", "Shown on your profile.") }
    public func cardOwnUsernameTitle(_ name: String) -> String { t("@\(name) — юзернейм в профиле", "@\(name) is a username in the profile of") }
    /// The tip under one's own +888 number's menu. It names no purchase: there was none.
    public var ownPhoneTip: String { t("Номер без SIM-карты, показан в вашем профиле в AstraGram. [Подробнее >]()", "A number with no SIM card, shown on your profile in AstraGram. [Learn more >]()") }
    var cardState: String { t("Состояние", "Status") }
    var cardStateSending: String { t("Отправляется", "Sending") }
    var cardStateFailed: String { t("Сообщение не ушло", "Message not sent") }
    var cardWhereSeen: String { t("Кто видит", "Seen by") }
    var cardSeenByMe: String { t("Только вы", "Only you") }
    var cardSeenInAstraGram: String { t("Вы и люди в AstraGram", "You and people in AstraGram") }
    public var cardOwnUsername: String { t("Показан в вашем профиле.", "Shown on your profile.") }
    func cardStarsNeeded(_ stars: String) -> String { t("Не хватает звёзд: \(stars)", "\(stars) Stars Needed") }
    func cardStarsNeededText(price: String, balance: String) -> String { t("Подарок стоит \(price) звёзд, на балансе \(balance).", "The gift costs \(price) Stars, the balance has \(balance).") }
    public var giftNumber: String { t("Номер подарка", "Gift Number") }
    public func giftNumberHint(balance: String) -> String { t("От 1 до 1 000 000. Цена в звёздах: одна цифра 10 000, две 5 000, три 2 500, длиннее 500. У вас \(balance).", "From 1 to 1,000,000. In Stars: one digit 10,000, two 5,000, three 2,500, longer 500. You have \(balance).") }
    public func giftNumberNotEnough(price: String, balance: String) -> String { t("Этот номер стоит \(price) звёзд, у вас \(balance)", "This number costs \(price) Stars, you have \(balance)") }
    public var giftNumberTaken: String { t("Этот номер уже занят, звёзды вернулись. Выберите другой", "This number is taken, the stars are back. Pick another") }
    public var giftNumberFailed: String { t("Не получилось, звёзды вернулись. Проверьте интернет и попробуйте ещё раз", "It didn't work, the stars are back. Check the connection and try again") }
    public func giftNumberDone(_ number: Int32) -> String { t("Теперь у подарка номер #\(number)", "The gift now has number #\(number)") }
    /// For somebody else's profile.
    public var visualWalletExplanation: String {
        return t("Баланс AstraGram: человек поставил его себе сам, этих денег в кошельке нет.", "An AstraGram balance the person set themselves: this money is not in the wallet.")
    }
    /// On one's own card, where the mark is asked for (`AstraOwnProfile.showsMark`).
    public var visualWalletNotice: String { t("Баланс AstraGram \(AstraOwnProfile.mark)", "AstraGram balance \(AstraOwnProfile.mark)") }
    public var visualUsername: String { t("юзернейм", "username") }
    /// For somebody else's profile: one's own opens a card.
    public var visualUsernameExplanation: String {
        return t("Юзернейм AstraGram: человек добавил его себе сам. В Telegram он ему не принадлежит.", "An AstraGram username the person added themselves. It is not theirs on Telegram.")
    }
    public var ownProfileAwards: String { t("Награды", "Awards") }
    public var ownProfileAwardsText: String { t("Награды в профиле. Уровень бустов, место в аукционе и метку увидят и другие пользователи AstraGram, с пометкой ✎. Призы и доход видны только вам.", "Awards on your profile. Other AstraGram users see the boost level, the auction place and the tag too, marked ✎. Prizes and income are visible only to you.") }
    public func awardName(_ award: AstraVisualAward) -> String {
        switch award {
        case .boost:
            return t("Уровень бустов канала", "Channel Boost Level")
        case .auction:
            return t("Место в аукционе подарков", "Gift Auction Place")
        case .giveaway:
            return t("Выигрыш в розыгрыше", "Giveaway Prize")
        case .premium:
            return t("Подаренный Premium", "Gifted Premium")
        case .channel:
            return t("Доход канала", "Channel Income")
        case .partner:
            return t("Партнёрская программа", "Affiliate Program")
        }
    }
    public func awardValue(_ award: AstraVisualAward, _ value: Int64) -> String {
        switch award {
        case .boost:
            return t("⚡️ Уровень \(value)", "⚡️ Level \(value)")
        case .auction:
            return t("🏆 \(value)-е место", "🏆 Place \(value)")
        case .giveaway:
            return "🎉 ⭐️ \(value)"
        case .premium:
            return t("🎁 \(value) мес.", "🎁 \(value) mo.")
        case .channel, .partner:
            return "⭐️ \(value)"
        }
    }
    public func ownProfileAwardHint(_ award: AstraVisualAward) -> String {
        let limit = t("От 1 до \(award.maxValue).", "From 1 to \(award.maxValue).")
        let who = award.isShared ? t("Увидят и другие пользователи AstraGram, с пометкой.", "Other AstraGram users see it too, marked.") : t("Видно только вам.", "Only you see it.")
        return "\(limit) \(who) " + t("Пустое поле уберёт награду.", "An empty field takes it off.")
    }
    public var ownProfileTag: String { t("Метка участника", "Member Tag") }
    public var ownProfileTagHint: String { t("До 16 символов. Увидят и другие пользователи AstraGram, с пометкой. Пустое поле уберёт метку.", "Up to 16 characters. Other AstraGram users see it too, marked. An empty field takes it off.") }
    public func visualAwardLabel(_ name: String) -> String { t("\(name) (AstraGram)", "\(name) (AstraGram)") }
    /// For somebody else's profile: one's own is `cardOwnAward`.
    public var visualAwardExplanation: String {
        return t("Награда AstraGram: человек поставил её себе сам, в Telegram её нет.", "An AstraGram award the person set themselves; it is not on Telegram.")
    }
    public var ownProfileReset: String { t("Вернуть настоящие", "Bring Back the Real Ones") }
    public var ownProfileResetTitle: String { t("Вернуть настоящие значения?", "Bring back the real values?") }
    public var ownProfileResetText: String { t("Всё, что вы поставили сами, удалится: звёзды AstraGram, баланс и кошелёк Gram, рейтинг, номер, юзернеймы, галочка и награды. Подарки останутся. Их цены, значок, канал, прогресс рейтинга и история операций тоже удалятся.", "Everything you set yourself will be deleted: AstraGram Stars, the Gram balance and wallet, the rating, the number, the usernames, the check mark and the awards. The gifts stay. Their prices, the badge, the channel, the rating progress and the history of operations are deleted too.") }
    public var ownProfileResetConfirm: String { t("Вернуть", "Bring Back") }
    public var ownProfileLocalHint: String { t("Видно только вам. Пустое поле вернёт настоящее значение.", "Only you see it. An empty field brings the real value back.") }
    public var ownProfileRatingHint: String { t("Уровень от 1 до 999. Его увидят и другие пользователи AstraGram, с пометкой ✎, если включено подключение к серверу AstraGram. Пустое поле вернёт настоящий.", "A level from 1 to 999. Other AstraGram users see it too, marked ✎, while the AstraGram server connection is on. An empty field brings the real one back.") }
    public var ownProfileBadValue: String { t("Такое значение не подходит", "This value does not fit") }
    public func ownProfilePhoneTitle(_ phone: String) -> String { t("\(phone) — номер в профиле", "\(phone) is the number in the profile of") }
    public func ownProfilePhoneText(price: String?) -> String {
        guard let price else {
            return self.ownProfilePhoneText
        }
        // "~" is drawn as the TON sign.
        return t("Цена: ~\(price). \(self.ownProfilePhoneText)", "Price: ~\(price). \(self.ownProfilePhoneText)")
    }
    private var ownProfilePhoneText: String { t("Показан в вашем профиле.", "Shown on your profile.") }
    public func ownProfileBalanceExplanation(real: String) -> String { t("С этого баланса покупаются подарки AstraGram. Покупки в Telegram идут с баланса Telegram: \(real).", "This balance buys AstraGram gifts. Purchases on Telegram use the Telegram balance: \(real).") }
    /// Empty on one's own card, which then reads as Telegram's.
    public func customRatingExplanation(isOwn: Bool, realLevel: Int32?) -> String {
        if isOwn {
            return ""
        }
        let real = realLevel.map { t(" Уровень в Telegram: \($0).", " The level in Telegram: \($0).") } ?? ""
        return t("Этот рейтинг человек поставил себе сам в AstraGram, он не от Telegram.", "This person set the rating themselves in AstraGram, it is not Telegram's.") + real
    }

    // Pin history
    public var pinHistory: String { t("История закрепов", "Pin History") }
    public var pinHistoryLost: String { t("ПРОПАВШИЕ ЗАКРЕПЫ", "LOST PINS") }
    public var pinHistoryLostEmpty: String { t("Закрепы сами не пропадали.", "No pins were lost.") }
    public var pinHistoryLog: String { t("ПОСЛЕДНИЕ ИЗМЕНЕНИЯ", "LATEST CHANGES") }
    public var pinHistoryLogEmpty: String { t("Изменений пока нет.", "No changes yet.") }
    public var pinHistoryCopy: String { t("Скопировать", "Copy") }
    public var pinHistoryFooter: String { t("История этого аккаунта хранится только на этом устройстве. В копии нет названий и текста: только номера чатов. Скрытые чаты и чаты под замком в копии не указаны.", "This account's history stays on this device. A copy has no names or texts, only chat numbers. Hidden and locked chats are left out of it.") }
    public var pinHistoryRestore: String { t("Вернуть закрепы", "Restore Pins") }
    public var pinHistoryRestoreFailed: String { t("Возвращать нечего.", "There is nothing to restore.") }
    public var pinHistoryArchive: String { t("Архив", "Archive") }

    func pinHistorySource(_ entry: AstraPinHistory.Entry) -> String {
        switch entry.source {
        case .user: return t("Вы изменили закрепы", "You changed the pins")
        case .restore: return t("Вы вернули закрепы", "You restored the pins")
        case .page: return t("Загрузка списка чатов", "Chat list loaded")
        case .update: return t("Обновление от Telegram", "Update from Telegram")
        case .reset: return t("Полная перезагрузка аккаунта", "Account reloaded in full")
        case .sync: return t("Синхронизация закрепов", "Pin sync")
        case .send: return t("Отправка в Telegram", "Sent to Telegram")
        case .answer: return entry.accepted == true ? t("Telegram принял закрепы", "Telegram accepted the pins") : t("Telegram не принял закрепы", "Telegram did not accept the pins")
        case .other: return t("Другая причина: например, чат удалён или убран в архив", "Another reason, such as a deleted or archived chat")
        }
    }

    func pinHistoryCounts(_ entry: AstraPinHistory.Entry) -> String {
        switch entry.source {
        case .send: return t("В Telegram было: \(entry.before), отправлено: \(entry.after)", "Telegram had: \(entry.before), sent: \(entry.after)")
        case .answer: return t("В списке: \(entry.after)", "In the list: \(entry.after)")
        default: return t("Было: \(entry.before), стало: \(entry.after)", "Before: \(entry.before), after: \(entry.after)")
        }
    }

    func pinHistoryRestoreText(names: [String], locked: Int, restored: AstraPinHistory.Restored) -> String {
        var lines: [String] = []
        if names.isEmpty && locked == 0 {
            lines.append(self.pinHistoryRestoreFailed)
        } else {
            lines.append(t("Будут закреплены:", "These will be pinned:"))
            lines.append(contentsOf: names)
            if locked != 0 {
                lines.append(t("Скрытые или под замком: \(locked)", "Hidden or locked: \(locked)"))
            }
        }
        if restored.alreadyPinned != 0 {
            lines.append(t("Уже закреплены: \(restored.alreadyPinned)", "Already pinned: \(restored.alreadyPinned)"))
        }
        if restored.missing != 0 {
            lines.append(t("Больше нет в этом списке: \(restored.missing)", "No longer in this list: \(restored.missing)"))
        }
        if restored.overLimit != 0 {
            lines.append(t("Не поместятся в лимит: \(restored.overLimit)", "Over the limit: \(restored.overLimit)"))
        }
        return lines.joined(separator: "\n")
    }

    func pinHistoryRestored(_ count: Int) -> String {
        return t("Возвращено закрепов: \(count)", "Pins restored: \(count)")
    }

    // Pages of the AstraGram settings (the main page lists them, Telegram-settings style).
    public var pageGhost: String { t("Режим призрака", "Ghost Mode") }
    public var pageHistory: String { t("Удалённые и правки", "Deleted and Edited") }
    public var pagePrivacy: String { t("Конфиденциальность", "Privacy") }
    public var pageSecurity: String { t("Безопасность", "Security") }
    public var pageAppearance: String { t("Оформление", "Appearance") }
    public var pageChats: String { t("Чаты и медиа", "Chats and Media") }
    public var pageNotifications: String { t("Уведомления", "Notifications") }
    public var pageStreaks: String { t("Огоньки", "Streaks") }
    public var pageGiftShop: String { t("Магазин подарков", "Gift Shop") }
    public var pageFeedback: String { t("Ошибки и идеи", "Bugs and Ideas") }
    public var pageDonate: String { t("Поддержать AstraGram", "Support AstraGram") }
    public var pageShareApp: String { t("Рассказать друзьям", "Tell Friends") }
    public var pageNewsChannel: String { t("Канал новостей", "News Channel") }
    public var shareAppText: String { t("AstraGram — открытый клиент Telegram для iPhone и Android: удалённые сообщения остаются, режим призрака, чаты под замком. Бесплатно:", "AstraGram is an open-source Telegram client for iPhone and Android: deleted messages stay, ghost mode, locked chats. Free:") }
    public var pageTools: String { t("AI и инструменты", "AI and Tools") }
    public var pageAbout: String { t("Об AstraGram", "About AstraGram") }
    public var valueOn: String { t("Вкл.", "On") }
    public var valueOff: String { t("Выкл.", "Off") }
    public var valuePartial: String { t("Частично", "Partly") }
    public var rootFooter: String { t("Настройки AstraGram действуют для всех аккаунтов на этом устройстве.", "AstraGram settings apply to all accounts on this device.") }
}
