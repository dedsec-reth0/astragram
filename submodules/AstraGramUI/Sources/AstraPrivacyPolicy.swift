import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import TextFormat

/// AstraGram's privacy policy: what stays on the phone, what AstraGram's own server (the bot) gets, who sees it and for
/// how long. The same text, longer, is on the site (`AstraPrivacyPolicy.url`); the bot answers /privacy with a summary.
/// Keep all three in step with what the app and `astragram/streak-bot/worker.js` really do.
public enum AstraPrivacyPolicy {
    public static let url = "https://dedsec-reth0.github.io/astragram/privacy/"
    public static let revision = "01.01.2027"

    struct Section {
        let title: String
        let text: String
    }

    static func sections(isRussian ru: Bool) -> [Section] {
        func t(_ r: String, _ e: String) -> String { ru ? r : e }
        return [
            Section(title: t("Коротко", "In short"), text: t(
                "AstraGram — неофициальный клиент Telegram с открытым кодом. Ваши сообщения идут только через серверы Telegram, у AstraGram к ним доступа нет.\n\nДля огоньков, подарков, значка и поддержки у AstraGram есть свой сервер — бот @infoastragram_bot на Cloudflare. Ниже перечислено всё, что он получает. Подключение к нему можно выключить, а данные — удалить кнопками выше.\n\nНет рекламы, аналитики и трекеров. Данные не продаются и никому не передаются. Номер телефона никуда не отправляется.",
                "AstraGram is an unofficial, open-source Telegram client. Your messages go only through Telegram's servers; AstraGram has no access to them.\n\nFor streaks, gifts, the badge and support AstraGram has its own server — the @infoastragram_bot bot on Cloudflare. Everything it gets is listed below. You can turn the connection off and delete your data with the buttons above.\n\nNo ads, analytics or trackers. Data is never sold or handed to anyone. Your phone number is never sent anywhere.")),
            Section(title: t("Только на устройстве", "Only on your device"), text: t(
                "Удалённые сообщения, история правок, убранные реакции и прошлые имена собеседников (в базе, зашифрованной ключом базы Telegram), исчезающие медиа, шаблоны, старые закладки, режим призрака, чаты под Face ID, распознавание текста, плагины и их данные, настройки и темы клавиатуры. Всё это не покидает телефон, если вы сами не нажмёте «Перенести на другое устройство»: тогда настройки, плагины, старые закладки и значения своего профиля (номер, балансы, операции) уходят файлом в ваше «Избранное» в Telegram. Сервер AstraGram его не получает; удалить файл можно там же. Ключа ИИ, кодов-паролей и скрытых чатов в нём нет. Сохранённое можно очистить в «Удалённые и правки».",
                "Deleted messages, edit history, reactions taken back and former names of the people you chat with (in a database encrypted with the key of Telegram's database), self-destructing media, templates, old bookmarks, ghost mode, Face ID chats, text recognition, plugins and their data, keyboard settings and themes. None of it leaves the phone unless you tap Transfer to Another Device yourself: then the settings, plugins, old bookmarks and the values of your own profile (number, balances, operations) go as a file to your Saved Messages in Telegram. AstraGram's server does not get it, and you can delete the file there. The AI key, passcodes and hidden chats are not in it. Saved data can be cleared in Deleted and Edited.")),
            Section(title: t("Подключение к серверу", "Connection to the server"), text: t(
                "Пока подключение включено, аккаунт подключается к серверу AstraGram по подписанным данным Telegram. Сервер хранит Telegram ID, имя, фамилию, username, дату подключения, время последней активности и версию AstraGram (приложение сообщает о себе при открытии, не чаще раза в час). На этом работают огоньки и подарки. Выключите подключение — и приложение перестанет отправлять на сервер что-либо о вас.\n\nПри открытии приложение спрашивает у сервера, работает ли AstraGram. В этом запросе нет ничего о вас, и он остаётся при выключенном подключении.",
                "While the connection is on, the account connects to the AstraGram server using Telegram's signed login data. The server keeps the Telegram ID, first and last name, username, when you connected, when you were last active and your AstraGram version (the app checks in when opened, at most once an hour). Streaks and gifts run on this. Turn the connection off and the app stops sending the server anything about you.\n\nWhen opened, the app asks the server whether AstraGram is running. That request says nothing about you, and it stays with the connection off.")),
            Section(title: t("Бот AstraGram", "The AstraGram bot"), text: t(
                "При первом входе приложение предлагает запустить @infoastragram_bot — можно согласиться или нажать «Не подключать». Если запустить, Telegram передаёт боту ваш ID, имя, username и язык, а бот присылает новости и обновления AstraGram. /stop выключает и напоминания, и рассылку.\n\nСообщения от бота: тексты и номера того, что прислал вам бот, сервер хранит 48 часов, чтобы удалить ошибочные.",
                "On first login the app offers to start @infoastragram_bot — you can agree or tap Don't Connect. If you start it, Telegram gives the bot your ID, name, username and language, and the bot sends AstraGram news and updates. /stop turns off both reminders and announcements.\n\nMessages from the bot: the server keeps the texts and numbers of what the bot sent you for 48 hours, to delete ones sent by mistake.")),
            Section(title: t("Подарки и оформление", "Gifts and profile look"), text: t(
                "Чтобы показать подарки и оформление AstraGram у людей, приложение раз в 30 минут и при открытии профиля отправляет на сервер ID ваших чатов, контактов и открытых профилей (до 1000). Сервер отвечает только про тех, кто пользуется AstraGram, и сам список не сохраняет. Число проверок ограничено, чтобы никто не мог перебрать всех подряд.\n\nВаши подарки, оформление (эмодзи-статус, цвета) и рейтинг, который вы поставили себе сами, видят другие пользователи AstraGram. Так же им видны кошелёк AstraGram с подарками на его карте, галочка и её значок, свободные юзернеймы, уровень бустов, место в аукционе и метка участника, если вы добавили их в профиль. Для подаренного подарка сервер хранит, кому, какой и подпись; получатель видит отправителя, если подарок не анонимный. Если вы отправляете игровые Gram, сервер хранит, от кого они, кому, сколько и когда: по этому приложение получателя узнаёт, что перевод настоящий. Ещё сервер хранит номер последнего перевода вам, который приложение уже зачислило, чтобы не зачислить его снова. Если вы забрали подарок назад, сервер 30 дней помнит номер этого подарка и ваш ID. Цены, прогресс рейтинга, канал в профиле и список операций остаются на вашем устройстве, если вы сами не перенесёте их файлом на другое своё.",
                "To show people's AstraGram gifts and look, every 30 minutes and when you open a profile the app sends the server the IDs of your chats, contacts and opened profiles (up to 1000). The server answers only about people who use AstraGram and doesn't keep the list. Lookups are limited so nobody can sweep through everyone.\n\nOther AstraGram users see your gifts, your look (emoji status, colours) and a rating you set for yourself, as well as a wallet with the gifts on its card, a check mark and its badge, free usernames, a boost level, an auction place and a member tag if you added them to your profile. For a gift you send, the server keeps who it's for, which gift and the caption; the recipient sees the sender unless the gift is anonymous. When you send play Gram, the server keeps who sent it, to whom, how much and when, so the recipient's app knows the transfer is real. It also keeps the number of the last transfer to you that the app has counted, so that it is not counted again. If you take a gift back, the server remembers that gift's number and your ID for 30 days. Prices, rating progress, the channel in your profile and your list of operations stay on your device, unless you move them to another device of yours in a file.")),
            Section(title: t("Огоньки", "Streaks"), text: t(
                "Только для огоньков, которые вы начали сами: ID собеседника, сколько сообщений за день написали вы и он, длина серии, восстановления и часовой пояс. Тексты сообщений не отправляются никогда. Собеседник, запустивший бота, видит ваше имя и ваш общий огонёк.",
                "Only for streaks you started: the other person's ID, how many messages each of you wrote that day, the streak length, restores and your time zone. Message texts are never sent. The other person, if they started the bot, sees your name and your shared streak.")),
            Section(title: t("Значок AstraGram", "AstraGram badge"), text: t(
                "Только если он включён: ваш ID, ID ваших чатов и контактов и ID людей, чьи имена вы видите в группах, списках участников и поиске, — чтобы узнать, у кого из них тоже есть значок. Из каких они чатов, сервер не узнаёт и сам список не сохраняет.",
                "Only when it's on: your ID, the IDs of your chats and contacts, and the IDs of people whose names you see in groups, member lists and search, to find out which of them have the badge too. The server is not told which chats they are from and doesn't keep the list.")),
            Section(title: t("Отзывы, поддержка, донаты", "Feedback, support, donations"), text: t(
                "Отзыв: текст, версия приложения, модель устройства и IP-адрес (только против спама, стирается через 7 дней); ID, имя и username — если вы сами включите «Указать аккаунт». Всё, что вы пишете боту, читает разработчик: копия остаётся в чате разработчика с ботом. Сначала отвечает ИИ-помощник. Если вы позвали человека, вместо разработчика может ответить Claude (Anthropic). Донаты идут через Telegram Stars; разработчик видит имя, username и ID отправителя.",
                "Feedback: the text, app version, device model and IP address (only against spam, wiped after 7 days); your ID, name and username only if you turn on “Include my account”. The developer reads everything you write to the bot: a copy stays in the developer's chat with it. An AI helper answers first. If you ask for a human, Claude (Anthropic) may answer for the developer. Donations go through Telegram Stars; the developer sees the sender's name, username and ID.")),
            Section(title: "AstraGram Plus", text: t(
                "Если вы купили Plus, сервер хранит номер платежа Telegram, сколько звёзд, когда и до какого дня он действует: по этому он включает Plus и возвращает звёзды. У подарка ещё ID того, кто подарил, и того, кому. Получателю бот сообщает имя того, кто подарил. Карту и другие платёжные данные видит только Telegram. Оформление и личный номер AstraGram, которые вы выбрали, видят другие пользователи AstraGram. Фото или видео для фона профиля, без звука, хранится в Telegram: его видят другие пользователи AstraGram и разработчик, который может снять такой фон. Для тех, кто подключился до начала продаж, хранится отметка «Один из первых».\n\nТекст, спрятанный через «Двойное дно», идёт внутри самого сообщения в Telegram, на сервер AstraGram он не попадает. Это не шифрование: кто знает способ, сможет его прочитать.\n\n«Спроси свои чаты» ищет через обычный поиск Telegram: ему уходят слова из вашего вопроса. Голосовые и фото читает сам iPhone, а если у вас Telegram Premium и расшифровка на сервере, то голосовые расшифровывает Telegram. Прочитанное хранится только на этом iPhone, стереть его можно там же. На сервер AstraGram ничего из этого не попадает.",
                "If you bought Plus, the server keeps the Telegram payment number, how many Stars, when, and the day it runs until: that is how it turns Plus on and gives the Stars back. For a gift, also the IDs of the giver and the recipient. The bot tells the recipient the giver's name. Your card and other payment details are seen by Telegram only. Other AstraGram users see the look and the personal AstraGram number you picked. A photo or video for the profile's background, without sound, is kept in Telegram: other AstraGram users see it, and so does the developer, who can take it down. For those who connected before sales began, a “One of the First” mark is kept.\n\nA text hidden with Double Bottom travels inside the Telegram message itself and never reaches the AstraGram server. It is not encryption: someone who knows the method can read it.\n\nAsk Your Chats looks through Telegram's own search, which gets the words of your question. The iPhone itself reads voice messages and photos; with Telegram Premium and transcription on the server, Telegram transcribes the voice messages. What was read is kept only on this iPhone and can be erased on the same screen. None of it reaches the AstraGram server.")),
            Section(title: t("Кто видит данные", "Who sees the data"), text: t(
                "Разработчик AstraGram — в панели администратора: список пользователей (ID, имя, username, дата подключения, последняя активность, версия AstraGram, значок), общая статистика, сообщения поддержки и отзывы.\n\nДругие пользователи AstraGram видят ваши подарки и оформление, а собеседники по огонькам ваше имя и огонёк.\n\nCloudflare: хостинг сервера и базы данных, ИИ-помощник поддержки. Groq: запасной ИИ-помощник, получает только текст вопроса боту и последних реплик этого разговора, без имени и ID. Anthropic (Claude): если вы позвали человека, вместо разработчика может ответить Claude. Он видит переписку с поддержкой, ваше имя, username и ID; в ответе сказано, что пишет ИИ. Telegram: через него работает бот. Больше никому данные не передаются.",
                "The AstraGram developer, in the admin panel: the user list (ID, name, username, when connected, last active, AstraGram version, badge), overall statistics, support messages and feedback.\n\nOther AstraGram users see your gifts and look, and streak partners see your name and streak.\n\nCloudflare: hosts the server and database and runs the support AI helper. Groq: the spare AI helper, gets only the text of your question to the bot and the last replies of that conversation, without your name or ID. Anthropic (Claude): if you ask for a human, Claude may answer for the developer. It sees your support conversation, name, username and ID; the answer says that an AI wrote it. Telegram: the bot runs on it. Data is not shared with anyone else.")),
            Section(title: t("Другие сервисы", "Other services"), text: t(
                "Telegram — вся переписка и перевод сообщений. Cloudflare — хостинг сервера и ИИ-помощник поддержки в боте; если он недоступен, вопрос поддержке (только текст, без имени и ID) обрабатывает Groq. Anthropic (Claude) может ответить в поддержке вместо разработчика. GitHub — проверка обновлений и магазины плагинов и тем клавиатуры (какой плагин вы ставите, GitHub не узнаёт; картинка темы может загружаться с сайта её автора). ИИ — Pollinations.ai или ваш собственный сервис; текст отправляется только после вашего согласия.",
                "Telegram — all messaging and message translation. Cloudflare — server hosting and the support bot's AI helper; when it is unavailable, Groq handles the support question (text only, no name or ID). Anthropic (Claude) may answer in support for the developer. GitHub — update checks and the plugin and keyboard theme stores (GitHub does not learn which plugin you install; a theme's picture may load from its author's site). AI — Pollinations.ai or your own service; text is sent only after you agree.")),
            Section(title: t("Сколько хранится", "How long it's kept"), text: t(
                "Огоньки — 30 дней без обновлений. Переводы игровых Gram — год. Номер последнего зачисленного перевода хранится столько же, сколько сами переводы. Запись о подарке, который вы забрали назад, хранится 30 дней. Подключение — 30 дней без активности. Значок — 45 дней. Подарки, поставленный себе рейтинг, кошелёк AstraGram, галочка, юзернеймы, уровень бустов, место в аукционе и метка — 90 дней. Сообщения боту и поддержке — 30 дней. Отзывы — 180 дней, их IP — 7 дней. Платежи Plus за месяц и за год — год после окончания. История восстановлений огоньков — около года. Имя и username — полгода после отключения. Если вас ограничили за нарушение правил бота (/rules): Telegram ID, вид ограничения, срок и причина — до конца срока или до снятия.\n\nКнопка выше удаляет всё сразу, кроме действующего ограничения, записей о платежах Plus, копии ваших сообщений и фонов Plus в чате разработчика и огоньков, которые с вами ведут другие. После удаления год хранятся хеши ключей ваших устройств, без ID, — чтобы они не подключились снова сами. Сообщения, которые прислал вам бот — 48 часов.",
                "Streaks — 30 days without updates. Play Gram transfers — a year. The number of the last counted transfer is kept as long as the transfers are. The record of a gift you took back is kept for 30 days. Connection — 30 days without activity. Badge — 45 days. Gifts, a rating you set for yourself, a wallet, check mark, usernames, boost level, auction place and tag — 90 days. Messages to the bot and support — 30 days. Feedback — 180 days, its IP — 7 days. Monthly and yearly Plus payments — a year after they end. Streak restore history — about a year. Name and username — half a year after disconnecting. If you were restricted for breaking the bot's rules (/rules): your Telegram ID, the kind of restriction, its end and the reason, until it ends or is lifted.\n\nThe button above deletes everything at once except a restriction in force, the records of Plus payments, the copy of your messages and Plus backgrounds in the developer's chat and the streaks other people keep with you. After that the hashes of your devices' keys, without your ID, are kept for a year so they don't connect again by themselves. Messages the bot sent you: 48 hours.")),
            Section(title: t("Изменения", "Changes"), text: t(
                "Об изменениях политики будет написано в «Что нового» и на сайте. Редакция от \(revision).",
                "Changes to this policy will be announced in What's New and on the site. Version of \(revision)."))
        ]
    }
}

private final class AstraPrivacyArguments {
    let openSite: () -> Void
    let openBot: () -> Void
    let toggleConnection: (Bool) -> Void
    let deleteData: () -> Void

    init(openSite: @escaping () -> Void, openBot: @escaping () -> Void, toggleConnection: @escaping (Bool) -> Void, deleteData: @escaping () -> Void) {
        self.openSite = openSite
        self.openBot = openBot
        self.toggleConnection = toggleConnection
        self.deleteData = deleteData
    }
}

private enum AstraPrivacyEntry: ItemListNodeEntry {
    case header(Int32, String)
    case text(Int32, String)
    case action(Int32, String, Bool)
    case footer(Int32, String)
    case connection(Int32, String, Bool)
    case delete(Int32, String, Bool)

    var section: ItemListSectionId {
        return self.stableId / 10
    }

    var stableId: Int32 {
        switch self {
        case let .header(i, _), let .text(i, _), let .action(i, _, _), let .footer(i, _), let .connection(i, _, _), let .delete(i, _, _):
            return i
        }
    }

    static func <(lhs: AstraPrivacyEntry, rhs: AstraPrivacyEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AstraPrivacyArguments
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text.uppercased(), sectionId: self.section)
        case let .text(_, text):
            return ItemListMultilineTextItem(presentationData: presentationData, text: text, enabledEntityTypes: [], sectionId: self.section, style: .blocks)
        case let .action(id, title, _):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                if id % 10 == 1 {
                    arguments.openSite()
                } else {
                    arguments.openBot()
                }
            })
        case let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .connection(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggleConnection(value)
            })
        case let .delete(_, title, working):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: working ? .disabled : .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.deleteData()
            })
        }
    }
}

/// The policy as a Telegram-style settings page: on top the switch for the server connection and "Delete my data",
/// then the policy, then links to the full text and to the bot.
public func astraPrivacyPolicyController(context: AccountContext) -> ViewController {
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    let ru = strings.isRussian
    func t(_ r: String, _ e: String) -> String { ru ? r : e }
    var presentControllerImpl: ((ViewController) -> Void)?
    let deleting = ValuePromise<Bool>(false, ignoreRepeated: true)
    var isDeleting = false

    let showDone: (String) -> Void = { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [
            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
        ]))
    }

    let arguments = AstraPrivacyArguments(openSite: {
        context.sharedContext.applicationBindings.openUrl(AstraPrivacyPolicy.url)
    }, openBot: {
        context.sharedContext.applicationBindings.openUrl("https://t.me/infoastragram_bot?text=/privacy")
    }, toggleConnection: { value in
        if value {
            AstraGramSettings.update { $0.serverConnection = true }
            AstraBotGate.clearDeclined(accountPeerId: context.account.peerId)
            // The switch is for the whole device: the other accounts that agreed connect now too.
            let _ = (context.sharedContext.activeAccountContexts |> take(1) |> deliverOnMainQueue).start(next: { contexts in
                for (_, account, _) in contexts.accounts {
                    AstraStreakBot.register(context: account)
                }
            })
            return
        }
        // The switch shows off at once; Cancel turns it back on (a real change, so the list redraws the switch).
        AstraGramSettings.update { $0.serverConnection = false }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(context: context, title: t("Выключить подключение?", "Turn the connection off?"), text: t("Огоньки, подарки AstraGram, значок и новости бота перестанут работать. Приложение больше ничего о вас не будет отправлять на сервер, а огоньки, подарки и оформление этого устройства удалятся с сервера. Подарки, которые вы дарили друзьям, пропадут и у них.\(astraPlusKeepsText(accountPeerId: context.account.peerId, isRussian: true))", "Streaks, AstraGram gifts, the badge and the bot's news will stop working. The app will send the server nothing more about you, and the streaks, gifts and look from this device will be deleted from the server. The gifts you gave friends disappear from their profiles too.\(astraPlusKeepsText(accountPeerId: context.account.peerId, isRussian: false))"), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {
                AstraGramSettings.update { $0.serverConnection = true }
            }),
            TextAlertAction(type: .destructiveAction, title: t("Выключить", "Turn Off"), action: {
                AstraStreakBot.unlinkEveryAccountOnDevice()
            })
        ]))
    }, deleteData: {
        if isDeleting {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(context: context, title: t("Удалить данные с сервера?", "Delete data from the server?"), text: t("С сервера AstraGram удалится всё об этом аккаунте: имя и username, огоньки, подарки, оформление, значок, отзывы и переписка поддержки. Это нельзя отменить. Подключение к серверу выключится, чтобы аккаунт не подключился снова, — и на других ваших устройствах тоже.\n\nДругие аккаунты на этом устройстве — удалите, переключившись на них.", "Everything the AstraGram server keeps about this account will be deleted: name and username, streaks, gifts, look, badge, feedback and support chats. This can't be undone. The server connection turns off so the account doesn't connect again, on your other devices too.\n\nFor other accounts on this device, switch to them and delete there."), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: t("Удалить", "Delete"), action: {
                isDeleting = true
                deleting.set(true)
                AstraGramSettings.update { $0.serverConnection = false }
                AstraStreakBot.deleteServerData(context: context, completion: { ok, isRenewalPending in
                    isDeleting = false
                    deleting.set(false)
                    showDone(ok ? t("Готово: данные этого аккаунта удалены с сервера AstraGram. Огоньки, которые с вами ведут другие, остаются у них.", "Done: this account's data is deleted from the AstraGram server. Streaks other people keep with you stay with them.") + (isRenewalPending ? t("\n\nПродление Plus пока не отключилось. Проверьте в Telegram: Настройки → «Мои звёзды».", "\n\nThe renewal of Plus is not off yet. Check Telegram Settings → My Stars.") : "") : t("Не получилось связаться с сервером. Проверьте интернет и попробуйте ещё раз.", "Couldn't reach the server. Check the connection and try again."))
                })
            })
        ]))
    })

    let sections = AstraPrivacyPolicy.sections(isRussian: ru)
    let signal = combineLatest(context.sharedContext.presentationData, AstraGramSettings.signal, deleting.get())
    |> map { presentationData, settings, isDeleting -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var entries: [AstraPrivacyEntry] = []
        entries.append(.header(0, t("Сервер AstraGram", "AstraGram server")))
        entries.append(.connection(1, t("Подключение к серверу", "Server Connection"), settings.serverConnection))
        entries.append(.delete(2, isDeleting ? t("Удаление…", "Deleting…") : t("Удалить мои данные с сервера", "Delete My Data from the Server"), isDeleting))
        entries.append(.footer(3, settings.serverConnection ? t("На сервере работают огоньки, подарки AstraGram, значок и новости бота. Выключите — и приложение ничего о вас не будет туда отправлять.", "Streaks, AstraGram gifts, the badge and the bot's news run on the server. Turn it off and the app sends it nothing about you.") : t("Выключено: приложение ничего о вас не отправляет на сервер AstraGram. Огоньки, подарки AstraGram, значок и новости бота не работают.", "Off: the app sends the AstraGram server nothing about you. Streaks, AstraGram gifts, the badge and the bot's news don't work.")))
        for (index, section) in sections.enumerated() {
            let base = Int32(index + 1) * 10
            entries.append(.header(base, section.title))
            entries.append(.text(base + 1, section.text))
        }
        let last = Int32(sections.count + 1) * 10
        entries.append(.action(last + 1, t("Полная политика на сайте", "Full policy on the site"), true))
        entries.append(.action(last + 2, t("Задать вопрос в боте", "Ask in the bot"), false))
        entries.append(.footer(last + 3, t("Откроется бот @infoastragram_bot: /privacy покажет, что он хранит, а /support — связь с разработчиком.", "Opens @infoastragram_bot: /privacy shows what it keeps, /support reaches the developer.")))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(t("Конфиденциальность", "Privacy")), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
