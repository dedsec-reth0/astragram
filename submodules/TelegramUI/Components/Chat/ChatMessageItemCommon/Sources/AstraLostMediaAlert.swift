import Foundation
import UIKit
import Display
import TelegramCore

/// AstraGram: what the chat shows for opened view-once media whose file was not kept (`AstraLostMedia`).
public enum AstraLostMediaLook {
    public enum Kind {
        case photo
        case video
        case voice
        case roundVideo
    }

    /// For the round control of a voice or a round video message, which takes the alpha of the image only.
    public static let icon: UIImage? = {
        guard let symbol = UIImage(systemName: "eye.slash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.0, weight: .semibold))?.withTintColor(.white, renderingMode: .alwaysOriginal) else {
            return nil
        }
        return generateImage(symbol.size, rotatedContext: { size, context in
            context.clear(CGRect(origin: CGPoint(), size: size))
            UIGraphicsPushContext(context)
            symbol.draw(in: CGRect(origin: CGPoint(), size: size))
            UIGraphicsPopContext()
        })
    }()

    public static func badge(russian: Bool) -> String {
        return russian ? "Файл не сохранился" : "File not saved"
    }

    public static func alert(kind: Kind, russian: Bool) -> UIAlertController {
        let title: String
        switch kind {
        case .photo:
            title = russian ? "Фото не сохранилось" : "Photo Wasn't Saved"
        case .video:
            title = russian ? "Видео не сохранилось" : "Video Wasn't Saved"
        case .voice:
            title = russian ? "Голосовое не сохранилось" : "Voice Message Wasn't Saved"
        case .roundVideo:
            title = russian ? "Кружок не сохранился" : "Video Message Wasn't Saved"
        }
        let text = russian
            ? "Это сообщение уже открывали, а после просмотра Telegram удаляет файл со своего сервера. На этом устройстве копии тоже нет: например, её стёрла очистка кэша до версии 1.0.96. Вернуть файл нельзя.\n\nНовые одноразовые медиа AstraGram хранит отдельно от кэша."
            : "This message was already opened, and Telegram deletes the file from its server after that. There is no copy on this device either: for example, clearing the cache before version 1.0.96 erased it. The file can't be recovered.\n\nAstraGram keeps new view-once media apart from the cache."
        let alert = UIAlertController(title: title, message: AstraRemoteConfig.text("lostMedia.once.text", russian: russian, fallback: text), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        return alert
    }
}
