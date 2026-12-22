import Foundation
import SwiftSignalKit

/// Telegram's AI editor (`messages.composeMessageWithAI`) rewrites a text a few times a day without Premium. After that
/// AstraGram's own AI does it, for what the user asks by hand: the app sets the hook at launch, and the AI asks before
/// the first text leaves for its server. Never used for the automatic rewriting ("Always use in this chat").
public enum AstraComposeFallback {
    /// `system`, `text`, and the answer (nil: declined or failed).
    public typealias Hook = (_ system: String, _ text: String, _ completion: @escaping (String?) -> Void) -> Void

    private static let hook = Atomic<Hook?>(value: nil)

    public static func setHook(_ hook: Hook?) {
        let _ = AstraComposeFallback.hook.swap(hook)
    }

    /// What our AI is asked for `mode` on `text`; nil where Telegram alone can do it: a translation (AstraGram has its
    /// own), a structured text, a style of the server's whose prompt is not known here.
    static func request(text: ComposedRichMessage, mode: TelegramComposeAIMessageMode) -> (system: String, text: String)? {
        if case let .generate(prompt) = mode {
            return ("Write the chat message the user asks for, in the language of the request. Reply with the message only.", prompt)
        }
        guard case let .plain(plainText, _) = text, !plainText.isEmpty else {
            return nil
        }
        let ending = "Keep the text's meaning and language. Reply with the resulting text only."
        switch mode {
        case .proofread:
            return ("Fix grammar, spelling and punctuation in the text, changing nothing else. " + ending, plainText)
        case let .stylize(emojify, style):
            var parts: [String] = []
            switch style {
            case .neutral:
                break
            case let .prompt(prompt):
                parts.append("Rewrite the text as this instruction says: \(prompt)")
            case let .style(.standard(type)):
                parts.append("Rewrite the text in this style: \(type).")
            case .style:
                return nil
            }
            if emojify {
                parts.append("Add a few fitting emoji.")
            }
            if parts.isEmpty {
                return nil
            }
            parts.append(ending)
            return (parts.joined(separator: "\n"), plainText)
        case .translate, .generate:
            return nil
        }
    }

    fileprivate static func perform(text: ComposedRichMessage, mode: TelegramComposeAIMessageMode) -> Signal<TelegramAIComposeMessageResult, TelegramAIComposeMessageError> {
        guard let hook = AstraComposeFallback.hook.with({ $0 }), let request = AstraComposeFallback.request(text: text, mode: mode) else {
            return .fail(.nonPremiumFlood)
        }
        return Signal { subscriber in
            hook(request.system, request.text, { answer in
                if let answer, !answer.isEmpty {
                    subscriber.putNext(TelegramAIComposeMessageResult(text: .plain(text: answer, entities: []), diffRanges: []))
                    subscriber.putCompletion()
                } else {
                    // Telegram's own message about its limit is shown.
                    subscriber.putError(.nonPremiumFlood)
                }
            })
            return EmptyDisposable
        }
    }
}

public extension TelegramEngine.Messages {
    /// `composeAIMessage`, and AstraGram's AI once Telegram's free limit is used up (`AstraComposeFallback`).
    func composeAIMessageWithAstraFallback(text: ComposedRichMessage, mode: TelegramComposeAIMessageMode) -> Signal<TelegramAIComposeMessageResult, TelegramAIComposeMessageError> {
        return self.composeAIMessage(text: text, mode: mode)
        |> `catch` { error -> Signal<TelegramAIComposeMessageResult, TelegramAIComposeMessageError> in
            switch error {
            case .nonPremiumFlood:
                return AstraComposeFallback.perform(text: text, mode: mode)
            case .generic:
                return .fail(error)
            }
        }
    }
}
