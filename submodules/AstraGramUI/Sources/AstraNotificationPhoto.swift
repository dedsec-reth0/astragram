import Foundation
import UIKit
import UserNotifications
import Intents
import SwiftSignalKit
import TelegramCore
import AccountContext
import AvatarNode

/// The person's photo in AstraGram's own notifications.
///
/// iOS puts the photo in place of the app icon only for an app signed with the communication-notifications entitlement,
/// which Apple does not give to free accounts (AltStore, Xcode's personal team). Without it iOS accepts the message
/// intent and still shows the app icon, so there the photo is attached instead: it stands on the right of the banner.
public enum AstraNotificationPhoto {
    private static let attachmentIdentifier = "astragram.photo"

    /// Whether the app is signed with the entitlement, by the provisioning profile inside it. The App Store and
    /// TestFlight leave no profile in the app; the entitlement is in the build itself then.
    private static let isEntitled: Bool = {
        #if targetEnvironment(simulator)
        return false
        #else
        guard let path = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") else {
            return true
        }
        guard let profile = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return false
        }
        // The profile is a signed message with its property list in plain text inside.
        return profile.range(of: Data("com.apple.developer.usernotifications.communication".utf8)) != nil
        #endif
    }()

    /// `content` with the photo of `sender`, or their initials when there is no photo. `groupTitle` is set for a message
    /// in a group. Only for a notification that may say who it is about.
    public static func add(to content: UNMutableNotificationContent, context: AccountContext, sender: EnginePeer, conversationId: EnginePeer.Id, groupTitle: String?) -> UNMutableNotificationContent {
        guard let photo = self.image(context: context, peer: sender) else {
            return content
        }
        if #available(iOS 15.0, *), self.isEntitled, let updated = self.communicationContent(content, context: context, sender: sender, conversationId: conversationId, groupTitle: groupTitle, photo: photo) {
            return updated
        }
        // The notification center moves the file into its own storage when the notification is added.
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("astra-photo-\(UUID().uuidString).png")
        do {
            try photo.write(to: url)
            content.attachments = [try UNNotificationAttachment(identifier: self.attachmentIdentifier, url: url, options: nil)]
        } catch {
            try? FileManager.default.removeItem(at: url)
        }
        return content
    }

    @available(iOS 15.0, *)
    private static func communicationContent(_ content: UNMutableNotificationContent, context: AccountContext, sender: EnginePeer, conversationId: EnginePeer.Id, groupTitle: String?, photo: Data) -> UNMutableNotificationContent? {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let name = sender.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        var nameComponents = PersonNameComponents()
        nameComponents.nickname = name
        let image = INImage(imageData: photo)
        let senderId = "\(sender.id.toInt64())"
        let person = INPerson(
            personHandle: INPersonHandle(value: senderId, type: .unknown),
            nameComponents: nameComponents,
            displayName: name,
            image: image,
            contactIdentifier: nil,
            customIdentifier: senderId,
            isMe: false,
            suggestionType: .none
        )
        let me = INPerson(personHandle: INPersonHandle(value: "0", type: .unknown), nameComponents: nil, displayName: nil, image: nil, contactIdentifier: nil, customIdentifier: nil, isMe: true, suggestionType: .none)
        let intent = INSendMessageIntent(
            recipients: groupTitle != nil ? [me, person] : [me],
            outgoingMessageType: .outgoingMessageText,
            content: content.body,
            speakableGroupName: groupTitle.map { INSpeakableString(spokenPhrase: $0) },
            conversationIdentifier: "\(conversationId.toInt64())",
            serviceName: nil,
            sender: person,
            attachments: nil
        )
        intent.setImage(image, forParameterNamed: \.sender)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        interaction.donate(completion: nil)
        return (try? content.updating(from: intent))?.mutableCopy() as? UNMutableNotificationContent
    }

    /// The largest profile photo already downloaded, cut into a circle, or the initials in the person's color. A photo
    /// that is not downloaded yet is fetched for the next notification: this one must not wait, iOS may suspend the app.
    private static func image(context: AccountContext, peer: EnginePeer) -> Data? {
        let representations = peer.profileImageRepresentations.sorted { $0.dimensions.width > $1.dimensions.width }
        var photo: UIImage?
        for representation in representations {
            if let path = context.engine.resources.completedResourcePath(id: EngineMediaResource.Id(representation.resource.id)), let image = UIImage(contentsOfFile: path) {
                photo = image
                break
            }
        }
        if photo == nil, let smallest = representations.last, let peerReference = PeerReference(peer) {
            let _ = context.engine.resources.fetch(
                reference: .avatar(peer: peerReference, resource: smallest.resource),
                userLocation: .other,
                userContentType: .avatar
            ).startStandalone()
        }

        let size = CGSize(width: 320.0, height: 320.0)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        return UIGraphicsImageRenderer(size: size, format: format).pngData { rendererContext in
            if let photo {
                UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
                photo.draw(in: CGRect(origin: .zero, size: size))
            } else {
                drawPeerAvatarLetters(context: rendererContext.cgContext, size: size, font: avatarPlaceholderFont(size: 130.0), letters: peer.displayLetters, peerId: peer.id, nameColor: peer.nameColor)
            }
        }
    }
}
