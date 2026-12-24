import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext

private func astraIsRussian(_ context: AccountContext) -> Bool {
    return context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.astraUsesRussianTexts
}

/// The made-up Stars that visual gifts cost: the balance the user sets for themselves (`AstraOwnProfileValues.stars`).
/// Telegram's Stars are never touched here, and Telegram's own purchases never look at these.
enum AstraVisualStars {
    static func balance(accountPeerId: EnginePeer.Id) -> Int64 {
        return AstraOwnProfile.values(accountPeerId: accountPeerId).stars ?? 0
    }

    /// Takes `price` off the balance; false when there is not enough.
    static func take(_ price: Int64, accountPeerId: EnginePeer.Id) -> Bool {
        let balance = AstraVisualStars.balance(accountPeerId: accountPeerId)
        guard price >= 0, balance >= price else {
            return false
        }
        if price > 0 {
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = balance - price })
        }
        return true
    }

    /// Gives back what a purchase that failed took.
    static func giveBack(_ price: Int64, accountPeerId: EnginePeer.Id) {
        guard price > 0 else {
            return
        }
        AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = min(AstraOwnProfile.maxStars, ($0.stars ?? 0) + price) })
    }

    /// "1 250 ⭐️"
    static func text(_ stars: Int64) -> String {
        var digits = "\(stars)"
        var index = digits.count - 3
        while index > 0 {
            digits.insert("\u{00a0}", at: digits.index(digits.startIndex, offsetBy: index))
            index -= 3
        }
        return "\(digits) ⭐️"
    }

    /// Asks for a new balance.
    static func edit(context: AccountContext) {
        let accountPeerId = context.account.peerId
        let isRussian = astraIsRussian(context)
        let alert = UIAlertController(
            title: isRussian ? "Визуальные звёзды" : "Visual Stars",
            message: isRussian ? "Поставьте себе сколько хотите: на них покупаются визуальные подарки. Это не настоящие звёзды Telegram, баланс видите только вы." : "Set as many as you like: visual gifts are bought with them. These are not Telegram's real Stars, and only you see the balance.",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.keyboardType = .numberPad
            field.placeholder = "10000"
            field.clearButtonMode = .whileEditing
            if let stars = AstraOwnProfile.values(accountPeerId: accountPeerId).stars {
                field.text = "\(stars)"
            }
        }
        alert.addAction(UIAlertAction(title: isRussian ? "Отмена" : "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: isRussian ? "Готово" : "Done", style: .default, handler: { [weak alert] _ in
            let text = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                return
            }
            guard let stars = AstraOwnProfile.parseStars(text) else {
                astraSay(context: context, isRussian ? "Введите целое число до 999 999 999 999" : "Enter a whole number up to 999,999,999,999")
                return
            }
            AstraOwnProfile.update(accountPeerId: accountPeerId, { $0.stars = stars })
            AstraHaptics.success()
        }))
        astraTopViewController()?.present(alert, animated: true)
    }

    /// Whether the balance covers `price`; when it does not, says so and offers to set more.
    static func covers(_ price: Int64, context: AccountContext) -> Bool {
        let balance = AstraVisualStars.balance(accountPeerId: context.account.peerId)
        if balance >= price {
            return true
        }
        let isRussian = astraIsRussian(context)
        let alert = UIAlertController(
            title: isRussian ? "Не хватает визуальных звёзд" : "Not Enough Visual Stars",
            message: isRussian ? "Подарок стоит \(text(price)), у вас \(text(balance)). Накрутите сколько нужно: настоящие звёзды не тратятся." : "The gift costs \(text(price)), you have \(text(balance)). Set as many as you need: real Stars are not spent.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: isRussian ? "Отмена" : "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: isRussian ? "Накрутить" : "Set Balance", style: .default, handler: { _ in
            Queue.mainQueue().after(0.3, {
                AstraVisualStars.edit(context: context)
            })
        }))
        astraTopViewController()?.present(alert, animated: true)
        return false
    }
}

/// A toast, or an alert over a sheet of UIKit's (the gift shop): a toast shows under it.
func astraSay(context: AccountContext, _ text: String) {
    guard let top = astraTopViewController() as? UINavigationController, top.viewControllers.first is AstraGiftShopController else {
        astraToast(context: context, text)
        return
    }
    let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default))
    top.present(alert, animated: true)
}

/// Buys a visual gift for the account itself with its visual stars. `completion` gets whether the gift is on the profile.
func astraBuyOwnVisualGift(context: AccountContext, gift: StarGift.Gift, completion: @escaping (Bool) -> Void) {
    let accountPeerId = context.account.peerId
    let isRussian = astraIsRussian(context)
    let ids = AstraVisualGifts.mine(accountPeerId: accountPeerId)
    let isLinked = AstraStreakBot.isLinked(accountPeerId: accountPeerId)

    func buy() {
        // Asked again: the balance may have changed while the server was being connected.
        guard AstraVisualStars.take(gift.price, accountPeerId: accountPeerId) else {
            let _ = AstraVisualStars.covers(gift.price, context: context)
            completion(false)
            return
        }
        // The list holds each gift once; more of a kind are kept on the server.
        let ids = AstraVisualGifts.mine(accountPeerId: accountPeerId)
        if !ids.contains(gift.id) {
            AstraVisualGifts.setMine(context: context, ids: ids + [gift.id], completion: { _ in })
            AstraHaptics.success()
            completion(true)
            return
        }
        AstraVisualGifts.addAnother(context: context, gift: gift.id, completion: { result in
            if case .done = result {
                AstraHaptics.success()
                completion(true)
                return
            }
            AstraVisualStars.giveBack(gift.price, accountPeerId: accountPeerId)
            if case .limit = result {
                astraSay(context: context, isRussian ? "В профиле нет места: можно до 100 купленных и подаренных визуальных подарков" : "No room on the profile: up to 100 bought and given visual gifts")
            } else {
                astraSay(context: context, isRussian ? "Не получилось купить, звёзды вернулись. Проверьте интернет и попробуйте ещё раз" : "Couldn't buy it, the stars are back. Check the connection and try again")
            }
            completion(false)
        })
    }

    guard AstraVisualStars.covers(gift.price, context: context) else {
        completion(false)
        return
    }
    if !ids.contains(gift.id) && ids.count >= AstraVisualGifts.maxGifts {
        astraSay(context: context, isRussian ? "В профиле уже \(AstraVisualGifts.maxGifts) визуальных подарков" : "Your profile has \(AstraVisualGifts.maxGifts) visual gifts already")
        completion(false)
        return
    }
    if isLinked {
        buy()
        return
    }
    // Others see the gifts through the streak bot's server: it is connected once, after saying what it gets.
    let isAnother = ids.contains(gift.id)
    let alert = UIAlertController(
        title: isRussian ? "Показать подарки другим?" : "Show the gifts to others?",
        message: isRussian
            ? "\(isAnother ? "Второй такой же подарок хранится на сервере. " : "")Чтобы другие пользователи AstraGram видели ваши подарки, AstraGram подключит бота огоньков @\(AstraStreakBot.username) (без сообщений в его чат). Серверу уходят ваш Telegram ID и номера ваших визуальных подарков. Он отдаёт их приложению AstraGram, которое спросит о вашем Telegram ID: так их видят те, у кого вы есть в чатах, но может узнать и тот, кто знает ваш ID. Подаренные вам подарки с подписью и дарителем (если он не скрыл себя) видны так же, как на профиле в Telegram."
            : "\(isAnother ? "A second gift of a kind is kept on the server. " : "")For other AstraGram users to see your gifts, AstraGram connects the streak bot @\(AstraStreakBot.username) (with no message in its chat). The server gets your Telegram ID and the numbers of your visual gifts. It gives them to any AstraGram app that asks about your Telegram ID: that is how people who have you in their chats see them, but anyone who knows your ID can see them too. Gifts given to you show with their caption and giver (unless the giver stayed anonymous), as on a Telegram profile.",
        preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: isAnother ? (isRussian ? "Отмена" : "Cancel") : (isRussian ? "Только у себя" : "Only Here"), style: .cancel, handler: { _ in
        if isAnother {
            completion(false)
        } else {
            buy()
        }
    }))
    alert.addAction(UIAlertAction(title: isRussian ? "Показывать" : "Show", style: .default, handler: { _ in
        AstraStreakBot.linkSilently(context: context, completion: { _ in
            // The server may take a moment to know the new token: the gift goes a moment later.
            Queue.mainQueue().after(5.0, {
                buy()
            })
        })
    }))
    guard let top = astraTopViewController() else {
        completion(false)
        return
    }
    top.present(alert, animated: true)
}

/// Why a visual craft cannot start yet, on the crafting screen's button.
public func astraCraftMissingGiftsText(context: AccountContext, count: Int) -> String {
    if astraIsRussian(context) {
        return count == 1 ? "Добавьте ещё 1 подарок" : "Добавьте ещё \(count) подарка"
    }
    return count == 1 ? "Add 1 more gift" : "Add \(count) more gifts"
}
