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
    public static let revision = "30.11.2026"

    struct Section {
        let title: String
        let text: String
    }

    static func sections(isRussian ru: Bool) -> [Section] {
        func t(_ r: String, _ e: String) -> String { ru ? r : e }
        return [
            Section(title: t("Коротко", "In short"), text: t(
                "AstraGram — неофициальный клиент Telegram с открытым кодом. Ваши сообщения идут только через серверы Telegram, у AstraGram к ним доступа нет.\n\nДля огоньков, подарков, значка и поддержки у AstraGram есть свой сервер — бот @infoastragram_bot на Cloudflare. Ниже перечислено всё, что он получает.\n\nНет рекламы, аналитики и трекеров. Данные не продаются и никому не передаются. Номер телефона никуда не отправляется.",
                "AstraGram is an unofficial, open-source Telegram client. Your messages go only through Telegram's servers; AstraGram has no access to them.\n\nFor streaks, gifts, the badge and support AstraGram has its own server — the @infoastragram_bot bot on Cloudflare. Everything it gets is listed below.\n\nNo ads, analytics or trackers. Data is never sold or handed to anyone. Your phone number is never sent anywhere.")),
            Section(title: t("Только на устройстве", "Only on your device"), text: t(
                "Удалённые сообщения и история правок (в зашифрованной базе), исчезающие медиа, закладки, шаблоны, режим призрака, чаты под Face ID, распознавание текста, плагины и их данные, настройки и темы клавиатуры. Всё это не покидает телефон. Сохранённое можно очистить в «История и удалённые».",
                "Deleted messages and edit history (in an encrypted database), self-destructing media, bookmarks, templates, ghost mode, Face ID chats, text recognition, plugins and their data, keyboard settings and themes. None of it leaves the phone. Saved data can be cleared in History & Deleted.")),
            Section(title: t("Подключение к серверу", "Connection to the server"), text: t(
                "При входе каждый аккаунт подключается к серверу AstraGram автоматически, по подписанным данным Telegram. Сервер хранит Telegram ID, имя, фамилию, username, дату подключения и время последней активности (приложение сообщает о себе при открытии, не чаще раза в час). На этом работают огоньки и подарки.",
                "On login each account connects to the AstraGram server automatically, using Telegram's signed login data. The server keeps the Telegram ID, first and last name, username, when you connected and when you were last active (the app checks in when opened, at most once an hour). Streaks and gifts run on this.")),
            Section(title: t("Бот AstraGram", "The AstraGram bot"), text: t(
                "При первом входе приложение просит запустить @infoastragram_bot; если бот был заблокирован, он разблокируется. Telegram передаёт боту ваш ID, имя, username и язык. Бот присылает новости и обновления AstraGram. /stop выключает напоминания; чтобы не получать рассылку совсем, заблокируйте бота.",
                "On first login the app asks you to start @infoastragram_bot; if you had blocked it, it is unblocked. Telegram gives the bot your ID, name, username and language. The bot sends AstraGram news and updates. /stop turns reminders off; to get no announcements at all, block the bot.")),
            Section(title: t("Подарки и оформление", "Gifts and profile look"), text: t(
                "Чтобы показать подарки и оформление AstraGram у людей, приложение раз в 30 минут и при открытии профиля отправляет на сервер ID ваших чатов, контактов и открытых профилей (до 1000). Сервер отвечает только про тех, кто пользуется AstraGram, и сам список не сохраняет.\n\nВаши подарки и оформление (эмодзи-статус, цвета) видят другие пользователи AstraGram. Для подаренного подарка сервер хранит, кому, какой и подпись; получатель видит отправителя, если подарок не анонимный.",
                "To show people's AstraGram gifts and look, every 30 minutes and when you open a profile the app sends the server the IDs of your chats, contacts and opened profiles (up to 1000). The server answers only about people who use AstraGram and doesn't keep the list.\n\nOther AstraGram users see your gifts and look (emoji status, colours). For a gift you send, the server keeps who it's for, which gift and the caption; the recipient sees the sender unless the gift is anonymous.")),
            Section(title: t("Огоньки", "Streaks"), text: t(
                "Только для огоньков, которые вы начали сами: ID собеседника, сколько сообщений за день написали вы и он, длина серии, восстановления и часовой пояс. Тексты сообщений не отправляются никогда. Собеседник, запустивший бота, видит ваше имя и ваш общий огонёк.",
                "Only for streaks you started: the other person's ID, how many messages each of you wrote that day, the streak length, restores and your time zone. Message texts are never sent. The other person, if they started the bot, sees your name and your shared streak.")),
            Section(title: t("Значок AstraGram", "AstraGram badge"), text: t(
                "Только если он включён: ваш ID и ID ваших чатов и контактов — чтобы узнать, у кого из них тоже есть значок.",
                "Only when it's on: your ID and the IDs of your chats and contacts, to find out which of them have the badge too.")),
            Section(title: t("Отзывы, поддержка, донаты", "Feedback, support, donations"), text: t(
                "Отзыв: текст, версия приложения, модель устройства и IP-адрес (против спама); ID, имя и username — если включено «Указать аккаунт». В боте /support пересылает ваше следующее сообщение разработчику. Донаты идут через Telegram Stars; разработчик видит имя, username и ID отправителя.",
                "Feedback: the text, app version, device model and IP address (against spam); your ID, name and username if “Include my account” is on. In the bot, /support forwards your next message to the developer. Donations go through Telegram Stars; the developer sees the sender's name, username and ID.")),
            Section(title: t("Несколько аккаунтов", "Several accounts"), text: t(
                "Если аккаунт ещё не подключён, запросы подарков для него могут идти от имени другого вашего аккаунта на этом устройстве. Так сервер может понять, что аккаунты принадлежат одному человеку.",
                "If an account isn't connected yet, gift lookups for it may go out under another of your accounts on this device. That lets the server tell the accounts belong to one person.")),
            Section(title: t("Кто видит данные", "Who sees the data"), text: t(
                "Разработчик AstraGram — в панели администратора: список пользователей (ID, имя, username, дата подключения, последняя активность, значок), общая статистика, сообщения поддержки и отзывы. Кроме него — только хостинг (Cloudflare) и Telegram, через который работает бот.",
                "The AstraGram developer, in the admin panel: the user list (ID, name, username, when connected, last active, badge), overall statistics, support messages and feedback. Besides them, only the host (Cloudflare) and Telegram, which the bot runs on.")),
            Section(title: t("Другие сервисы", "Other services"), text: t(
                "Telegram — вся переписка и перевод сообщений. Cloudflare — хостинг сервера. GitHub — проверка обновлений и магазин тем клавиатуры (картинка темы может загружаться с сайта её автора). ИИ — Pollinations.ai или ваш собственный сервис; текст отправляется только после вашего согласия.",
                "Telegram — all messaging and message translation. Cloudflare — server hosting. GitHub — update checks and the keyboard theme store (a theme's picture may load from its author's site). AI — Pollinations.ai or your own service; text is sent only after you agree.")),
            Section(title: t("Сколько хранится", "How long it's kept"), text: t(
                "Огоньки — 30 дней без обновлений. Подключение — 30 дней без активности. Значок — 45 дней. Подарки — 90 дней. Переписка поддержки — 30 дней. Отзывы — 180 дней. История восстановлений огоньков — около года. Имя и username, подаренные подарки и оформление — пока вы не попросите удалить.",
                "Streaks — 30 days without updates. Connection — 30 days without activity. Badge — 45 days. Gifts — 90 days. Support chats — 30 days. Feedback — 180 days. Streak restore history — about a year. Name and username, sent gifts and look — until you ask for them to be deleted.")),
            Section(title: t("Как управлять", "Your choices"), text: t(
                "Значок и проверку обновлений можно выключить в настройках AstraGram. «Огоньки → Отключить бота» удаляет с сервера огоньки, значок, подарки и оформление, но при следующем запуске приложение подключает аккаунт снова. Чтобы удалить всё, включая имя и отзывы, напишите в бот /support — данные удалят вручную.",
                "The badge and update checks can be turned off in AstraGram settings. Streaks → Disconnect bot deletes your streaks, badge, gifts and look from the server, but the app connects the account again on next launch. To delete everything, including your name and feedback, write /support to the bot and the data will be deleted by hand.")),
            Section(title: t("Изменения", "Changes"), text: t(
                "Об изменениях политики будет написано в «Что нового» и на сайте. Редакция от \(revision).",
                "Changes to this policy will be announced in What's New and on the site. Version of \(revision)."))
        ]
    }
}

private final class AstraPrivacyArguments {
    let openSite: () -> Void
    let openBot: () -> Void

    init(openSite: @escaping () -> Void, openBot: @escaping () -> Void) {
        self.openSite = openSite
        self.openBot = openBot
    }
}

private enum AstraPrivacyEntry: ItemListNodeEntry {
    case header(Int32, String)
    case text(Int32, String)
    case action(Int32, String, Bool)
    case footer(Int32, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(i, _), let .text(i, _), let .action(i, _, _), let .footer(i, _):
            return i / 10
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(i, _), let .text(i, _), let .action(i, _, _), let .footer(i, _):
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
        }
    }
}

/// The policy as a Telegram-style settings page, with links to the full text and to the bot (for /privacy, /support).
public func astraPrivacyPolicyController(context: AccountContext) -> ViewController {
    let strings = AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    let ru = strings.isRussian
    let arguments = AstraPrivacyArguments(openSite: {
        context.sharedContext.applicationBindings.openUrl(AstraPrivacyPolicy.url)
    }, openBot: {
        context.sharedContext.applicationBindings.openUrl("https://t.me/infoastragram_bot?text=/privacy")
    })

    var entries: [AstraPrivacyEntry] = []
    for (index, section) in AstraPrivacyPolicy.sections(isRussian: ru).enumerated() {
        let base = Int32(index) * 10
        entries.append(.header(base, section.title))
        entries.append(.text(base + 1, section.text))
    }
    let last = Int32(AstraPrivacyPolicy.sections(isRussian: ru).count) * 10
    entries.append(.action(last + 1, ru ? "Полная политика на сайте" : "Full policy on the site", true))
    entries.append(.action(last + 2, ru ? "Удалить данные или задать вопрос" : "Delete data or ask a question", false))
    entries.append(.footer(last + 3, ru ? "Откроется бот @infoastragram_bot: команда /privacy покажет, что он хранит, а /support — связь с разработчиком." : "Opens @infoastragram_bot: /privacy shows what it keeps, /support reaches the developer."))

    let signal = context.sharedContext.presentationData
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Конфиденциальность" : "Privacy"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(context: context, state: signal)
}
