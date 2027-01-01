import Foundation
import AccountContext
import AstraGramUI
import TelegramCore
import SwiftSignalKit
import Display
import TelegramPresentationData
import PresentationDataUtils
import UndoUI
import EmojiGameStakeScreen
import ChatPresentationInterfaceState
import TelegramStringFormatting

extension ChatControllerImpl {
    func presentEmojiGameStake() {
        let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Configuration.EmojiGame())
        |> deliverOnMainQueue).start(next: { [weak self] gameInfo in
            guard let self else {
                return
            }
            let info: EmojiGameInfo.Info
            var isGameAvailable = false
            if case .available = gameInfo {
                isGameAvailable = true
            }
            // AstraGram: the stake may come from the own balance of the Money screen.
            let isOwnGram = astraStakesOwnGram(context: self.context, isGameAvailable: isGameAvailable)
            if isOwnGram {
                info = AstraDiceStake.info(accountPeerId: self.context.account.peerId)
            } else if case let .available(value) = gameInfo {
                info = value
            } else {
                return
            }
            let controller = EmojiGameStakeScreen(
                context: self.context,
                gameInfo: info,
                isOwnGram: isOwnGram,
                completion: { [weak self] stake in
                    guard let self else {
                        return
                    }
                    self.presentPaidMessageAlertIfNeeded(completion: { [weak self] postpone in
                        guard let self else {
                            return
                        }
                        self.sendMessages([.message(text: "", attributes: isOwnGram ? self.astraDiceStake(stake.value) : [], inlineStickers: [:], mediaReference: AnyMediaReference.standalone(media: TelegramMediaDice(emoji: "🎲", tonAmount: stake.value > 0 && !isOwnGram ? stake.value : nil)), threadId: self.chatLocation.threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])], postpone: postpone)
                    })
                }
            )
            self.push(controller)
        })
    }
    
    /// AstraGram: what a dice is sent with to have `amount` of the own Gram on it.
    private func astraDiceStake(_ amount: Int64) -> [EngineMessage.Attribute] {
        guard amount > 0, self.presentationInterfaceState.subject != .scheduledMessages else {
            return []
        }
        return [AstraDiceStake.send(stake: amount, accountPeerId: self.context.account.peerId)]
    }
    
    func displayDiceTooltip(dice: TelegramMediaDice) {
        guard let _ = dice.value else {
            return
        }
        self.window?.forEachController({ controller in
            if let controller = controller as? UndoOverlayController {
                controller.dismissWithCommitAction()
            }
        })
        self.forEachController({ controller in
            if let controller = controller as? UndoOverlayController {
                controller.dismissWithCommitAction()
            }
            return true
        })
        
        let emoji = dice.emoji.strippedEmoji
        
        
        let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Configuration.EmojiGame())
        |> deliverOnMainQueue).start(next: { [weak self] gameInfo in
            guard let self else {
                return
            }
            
            let canSendMessages = canSendMessagesToChat(self.presentationInterfaceState)
            let value: String?
            var changeAction: String?
            var tonAmount: Int64?
            var isGameAvailable = false
            if case .available = gameInfo {
                isGameAvailable = true
            }
            let isOwnGram = emoji == "🎲" && astraStakesOwnGram(context: self.context, isGameAvailable: isGameAvailable)
            let gameInfo = isOwnGram ? EmojiGameInfo.available(AstraDiceStake.info(accountPeerId: self.context.account.peerId)) : gameInfo
            if canSendMessages, emoji == "🎲", case let .available(info) = gameInfo {
                let currentStake = info.previousStake
                value = "\(self.presentationData.strings.Conversation_Dice_Stake)  $ \(formatTonAmountText(currentStake, dateTimeFormat: self.presentationData.dateTimeFormat))"
                changeAction = self.presentationData.strings.Conversation_Dice_Change
                tonAmount = info.previousStake
            } else {
                switch emoji {
                    case "🎲":
                        value = self.presentationData.strings.Conversation_Dice_u1F3B2
                    case "🎯":
                        value = self.presentationData.strings.Conversation_Dice_u1F3AF
                    case "🏀":
                        value = self.presentationData.strings.Conversation_Dice_u1F3C0
                    case "⚽":
                        value = self.presentationData.strings.Conversation_Dice_u26BD
                    case "🎰":
                        value = self.presentationData.strings.Conversation_Dice_u1F3B0
                    case "🎳":
                        value = self.presentationData.strings.Conversation_Dice_u1F3B3
                    default:
                        let emojiHex = emoji.unicodeScalars.map({ String(format:"%02x", $0.value) }).joined().uppercased()
                        let key = "Conversation.Dice.u\(emojiHex)"
                        if let string = self.presentationData.strings.primaryComponent.dict[key] {
                            value = string
                        } else if let string = self.presentationData.strings.secondaryComponent?.dict[key] {
                            value = string
                        } else {
                            value = nil
                        }
                }
            }
            if let value = value {
                self.present(UndoOverlayController(presentationData: self.presentationData, content: .dice(dice: dice, context: self.context, text: value, action: canSendMessages ? self.presentationData.strings.Conversation_SendDice : nil, changeAction: changeAction), elevatedLayout: false, action: { [weak self] action in
                    if let self, canSendMessagesToChat(self.presentationInterfaceState) {
                        switch action {
                        case .undo:
                            self.presentPaidMessageAlertIfNeeded(completion: { [weak self] postpone in
                                guard let self else {
                                    return
                                }
                                // AstraGram: the balance may have gone down since the last roll.
                                if isOwnGram, let tonAmount, tonAmount > 0, !astraCoversStake(context: self.context, stake: tonAmount, dismiss: {}) {
                                    return
                                }
                                self.sendMessages([.message(text: "", attributes: isOwnGram ? self.astraDiceStake(tonAmount ?? 0) : [], inlineStickers: [:], mediaReference: AnyMediaReference.standalone(media: TelegramMediaDice(emoji: dice.emoji, tonAmount: isOwnGram ? nil : tonAmount)), threadId: self.chatLocation.threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])], postpone: postpone)
                            })
                        case .info:
                            if let _ = changeAction {
                                self.presentEmojiGameStake()
                            }
                        default:
                            break
                        }
                    }
                    return false
                }), in: .current)
            }
        })
    }
}
