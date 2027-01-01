import Foundation
import TelegramCore
import TelegramPresentationData
import DualRoundVideoModel

/// Every user-visible string of the recording screen, read once from the app's strings: Telegram's own where it has
/// one, `DualVideo.*` for the rest.
public struct DualVideoMessageStrings {
    public let slideToCancel: String
    public let cancel: String
    public let switchCamera: String
    public let dualCamera: String
    public let music: String
    public let musicPlaying: String
    public let musicPaused: String
    public let gestureReactions: String
    public let dualCameraMode: String
    public let newBadge: String
    public let flash: String
    public let on: String
    public let off: String
    public let playOnce: String
    public let playOnceEnabled: String
    /// Markdown: the bold part is the button's name.
    public let playOnceHint: String
    public let showSignOrTap: String
    public let continueRecording: String
    /// A locked button's value, read with its name.
    public let premiumRequired: String
    public let close: String
    /// The paywall's pages: a feature's name and a line about it.
    public let premiumTexts: [DualVideoMessageFeature: (title: String, text: String)]
    /// The paywall's line asking for a sign: what comes before the sign and after it.
    public let premiumShowSign: (before: String, after: String)
    public let premiumSubscribe: String
    public let premiumSubscribed: String
    /// Markdown: the bold part says what has happened.
    public let premiumRecordingPaused: String
    /// The part kept could not be cut out of the recording: nothing went.
    public let trimFailed: String
    /// The same under "continue recording": the recording did not go on.
    public let trimFailedContinue: String
    public let shapeNames: [DualRoundVideoShape: String]
    /// The front camera's masks, as the dial names them.
    public let maskNames: [DualCameraMask: String]

    public init(strings: PresentationStrings) {
        // AstraGram: Telegram's Russian language pack has no texts for this screen yet; its own are used once it does.
        let isRussian = strings.baseLanguageCode.astraUsesRussianTexts
        func text(_ value: String, _ russian: String) -> String {
            guard isRussian, value.range(of: "[А-Яа-яЁё]", options: .regularExpression) == nil else {
                return value
            }
            return russian
        }
        self.slideToCancel = strings.Conversation_SlideToCancel
        self.cancel = strings.Common_Cancel
        self.switchCamera = strings.VoiceOver_Camera_SwitchCamera
        self.dualCamera = strings.VoiceOver_Camera_DualCamera
        self.music = text(strings.DualVideo_Music, "Музыка")
        self.musicPlaying = text(strings.DualVideo_MusicPlaying, "Играет")
        self.musicPaused = text(strings.DualVideo_MusicPaused, "На паузе")
        self.gestureReactions = text(strings.DualVideo_GestureReactions, "Реакции жестами")
        self.dualCameraMode = text(strings.DualVideo_DualCameraMode, "Режим двух камер")
        self.newBadge = strings.Settings_New
        self.flash = strings.VoiceOver_Camera_Flash
        self.on = strings.VoiceOver_Common_On
        self.off = strings.VoiceOver_Common_Off
        self.playOnce = text(strings.DualVideo_PlayOnce, "Один просмотр")
        self.playOnceEnabled = strings.Chat_PlayVideoMessageOnceTooltip
        self.playOnceHint = text(strings.DualVideo_PlayOnceHint, "Нажмите, чтобы кружок посмотрели **только один раз**")
        self.showSignOrTap = text(strings.DualVideo_ShowSignOrTap, "Покажите жест камере или нажмите на него")
        self.continueRecording = text(strings.DualVideo_ContinueRecording, "Продолжить запись")
        self.premiumRequired = text(strings.DualVideo_Premium_Required, "Нужен Telegram Premium")
        self.close = strings.Common_Close
        self.premiumTexts = [
            .dual: (text(strings.DualVideo_Premium_DualTitle, "Две камеры"), text(strings.DualVideo_Premium_DualText, "Снимайте передней и задней камерой сразу и меняйте их местами одним нажатием.")),
            .shapes: (text(strings.DualVideo_Premium_ShapesTitle, "Формы кружочка"), text(strings.DualVideo_Premium_ShapesText, "Сделайте кружок сердцем, шестиугольником или квадратом, даже во время записи.")),
            .effects: (text(strings.DualVideo_Premium_EffectsTitle, "Эффекты жестами"), text(strings.DualVideo_Premium_EffectsText, "Покажите камере 👍, ✌️ или 🫶 либо нажмите на жест, и он вылетит из видео."))
        ]
        let sign = "\u{1}"
        let showSign = text(strings.DualVideo_Premium_ShowSign(sign).string, "Покажите \(sign) камере").components(separatedBy: sign).map { $0.trimmingCharacters(in: .whitespaces) }
        self.premiumShowSign = (showSign.first ?? "", showSign.count > 1 ? showSign[1] : "")
        self.premiumSubscribe = text(strings.DualVideo_Premium_Subscribe, "Подключить Premium")
        self.premiumSubscribed = text(strings.DualVideo_Premium_Subscribed, "Premium подключён")
        self.premiumRecordingPaused = text(strings.DualVideo_Premium_RecordingPaused, "**Запись на паузе.** Ничего не потеряно, можно продолжить с того же места.")
        self.trimFailed = text(strings.DualVideo_TrimFailed, "Не удалось сохранить обрезанное видео. Ничего не отправлено.")
        self.trimFailedContinue = text(strings.DualVideo_TrimFailedContinue, "Не удалось сохранить обрезанное видео. Попробуйте ещё раз.")
        self.shapeNames = [
            .circle: text(strings.DualVideo_Shape_Circle, "Круг"),
            .heart: text(strings.DualVideo_Shape_Heart, "Сердце"),
            .hexagon: text(strings.DualVideo_Shape_Hexagon, "Шестиугольник"),
            .squircle: text(strings.DualVideo_Shape_Squircle, "Квадрат")
        ]
        self.maskNames = [
            .none: text(strings.DualVideo_Mask_None, "Без маски"),
            .beauty: text(strings.DualVideo_Mask_Beauty, "Макияж"),
            .incognito: text(strings.DualVideo_Mask_Incognito, "Скрыть лицо"),
            .blur: text("Blur", "Размыть"),
            .meme: text(strings.DualVideo_Mask_Meme, "Мем")
        ]
    }
}
