import Foundation
import Postbox
import SwiftSignalKit

/// Downloads the media of a message the moment its deletion arrives.
///
/// A message kept as deleted still points at its photo or video, but nothing downloads the file before you open it,
/// and once the message is gone the server can no longer renew the file reference, so opening it later spins
/// forever. Right after the deletion the reference the message carries is usually still valid, so fetching then
/// saves the file into the media cache, where the kept message finds it.
final class AstraDeletedMediaRescue {
    /// Files larger than this are not fetched: a busy channel deleting long videos would otherwise use a lot of data.
    static let maxFileSize: Int64 = 150 * 1024 * 1024

    private static let pipe = ValuePipe<(String, [Message])>()

    /// Called from inside the deletion transaction with the messages being kept.
    static func noteKept(_ messages: [Message], mediaBox: MediaBox) {
        if messages.isEmpty {
            return
        }
        pipe.putNext((mediaBox.basePath, messages))
    }

    private let queue = Queue()
    private let fetches = DisposableSet()
    private var pipeDisposable: Disposable?

    init(postbox: Postbox) {
        let mediaBox = postbox.mediaBox
        let basePath = mediaBox.basePath
        self.pipeDisposable = (AstraDeletedMediaRescue.pipe.signal()
        |> deliverOn(self.queue)).start(next: { [weak self] path, messages in
            guard let self, path == basePath else {
                return
            }
            for message in messages {
                for (media, resource, contentType) in AstraDeletedMediaRescue.resources(of: message) {
                    let reference = AnyMediaReference.message(message: MessageReference(message), media: media).resourceReference(resource)
                    Logger.shared.log("AstraDeletedMediaRescue", "fetching \(resource.id.stringRepresentation) of deleted \(message.id)")
                    self.fetches.add(fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(message.id.peerId), userContentType: contentType, reference: reference, continueInBackground: true).start(error: { error in
                        Logger.shared.log("AstraDeletedMediaRescue", "fetch of \(message.id) failed: \(error)")
                    }))
                }
            }
        })
    }

    deinit {
        self.pipeDisposable?.dispose()
        self.fetches.dispose()
    }

    private static func resources(of message: Message) -> [(Media, MediaResource, MediaResourceUserContentType)] {
        var result: [(Media, MediaResource, MediaResourceUserContentType)] = []
        func add(_ media: Media) {
            if let image = media as? TelegramMediaImage {
                if let representation = largestImageRepresentation(image.representations) {
                    result.append((image, representation.resource, .image))
                }
            } else if let file = media as? TelegramMediaFile {
                guard let size = file.size, size > 0, size <= maxFileSize else {
                    return
                }
                let contentType: MediaResourceUserContentType
                if file.isVideo {
                    contentType = .video
                } else if file.isVoice || file.isMusic {
                    contentType = .audio
                } else if file.isSticker || file.isAnimatedSticker {
                    contentType = .sticker
                } else {
                    contentType = .file
                }
                result.append((file, file.resource, contentType))
            }
        }
        for media in message.media {
            if let paid = media as? TelegramMediaPaidContent {
                // Bought paid media is regular media inside; media not bought cannot be downloaded anyway.
                for item in paid.extendedMedia {
                    if case let .full(fullMedia) = item {
                        add(fullMedia)
                    }
                }
            } else {
                add(media)
            }
        }
        return result
    }
}
