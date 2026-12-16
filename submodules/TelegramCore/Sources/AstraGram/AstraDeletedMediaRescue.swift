import Foundation
import Postbox
import SwiftSignalKit

/// Downloads the media of a message the moment its deletion arrives, and keeps it apart from Telegram's cache.
///
/// A message kept as deleted still points at its photo or video, but nothing downloads the file before you open it,
/// and once the message is gone the server can no longer renew the file reference, so opening it later spins
/// forever. Right after the deletion the reference the message carries is usually still valid, so fetching then
/// saves the file into the media cache, where the kept message finds it.
///
/// The media cache is Telegram's to clean: "Clear Cache" and the automatic cleanup would delete those files too, and
/// the server can no longer give them back. So each rescued file is also hard-linked into `astragram-kept-media` next to
/// the account's Postbox (a link costs no space while both exist), and copied back into the cache whenever the cache
/// lost it. The folder has a size cap the user picks (or none); past it, the oldest files go first.
public final class AstraDeletedMediaRescue {
    /// Files larger than this are not fetched: a busy channel deleting long videos would otherwise use a lot of data.
    static let maxFileSize: Int64 = 150 * 1024 * 1024
    /// The most the kept folder may hold, from the settings; nil when the user turned the limit off.
    static var keptFolderLimit: Int64? {
        let gigabytes = AstraGramSettings.current.keptMediaLimitGB
        if gigabytes <= 0 {
            return nil
        }
        return Int64(gigabytes) * 1024 * 1024 * 1024
    }

    private static let pipe = ValuePipe<(String, [Message])>()
    private static let prefetchPipe = ValuePipe<(String, [Message])>()

    /// Round videos and voice messages larger than this are not downloaded on arrival.
    static let maxPrefetchSize: Int64 = 20 * 1024 * 1024

    /// Called from inside the transaction that stores newly received messages. Media that cannot be saved once the
    /// message is deleted is downloaded at once: after a deletion the server no longer renews the file reference, so
    /// a photo nobody opened before it was deleted would spin forever (bug report #8 for round videos, and a channel
    /// post's photo deleted minutes after posting).
    /// - Photos, in every chat anti-delete covers (broadcast channels only with "also in channels").
    /// - Round videos and voice messages up to `maxPrefetchSize`, in private chats and groups.
    static func noteReceived(transaction: Transaction, ids: [MessageId], mediaBox: MediaBox) {
        let settings = AstraGramSettings.current
        guard settings.keepDeletedMessagesInChat else {
            return
        }
        var messages: [Message] = []
        for id in ids where id.namespace == Namespaces.Message.Cloud {
            guard let message = transaction.getMessage(id), message.flags.contains(.Incoming) else {
                continue
            }
            let isBroadcast: Bool
            if let channel = message.peers[id.peerId] as? TelegramChannel, case .broadcast = channel.info {
                isBroadcast = true
            } else {
                isBroadcast = false
            }
            if isBroadcast && !settings.saveDeletedInChannels {
                continue
            }
            if !AstraDeletedMediaRescue.prefetchResources(of: message, isBroadcast: isBroadcast).isEmpty {
                messages.append(message)
            }
        }
        if !messages.isEmpty {
            prefetchPipe.putNext((mediaBox.basePath, messages))
        }
    }

    /// What `noteReceived` downloads for a message on arrival.
    static func prefetchResources(of message: Message, isBroadcast: Bool) -> [(Media, MediaResource, MediaResourceUserContentType)] {
        guard message.id.peerId.namespace != Namespaces.Peer.SecretChat, !message.isSelfExpiring, !message.isCopyProtectedAtSource else {
            return []
        }
        var result: [(Media, MediaResource, MediaResourceUserContentType)] = []
        func add(_ media: Media) {
            if let image = media as? TelegramMediaImage {
                if let representation = largestImageRepresentation(image.representations) {
                    result.append((image, representation.resource, .image))
                }
            } else if !isBroadcast, let file = media as? TelegramMediaFile, file.isInstantVideo || file.isVoice {
                if (file.size ?? 0) <= AstraDeletedMediaRescue.maxPrefetchSize {
                    result.append((file, file.resource, file.isVoice ? .audio : .video))
                }
            }
        }
        for media in message.media {
            if let paid = media as? TelegramMediaPaidContent {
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
    private static let restorePipe = ValuePipe<Void>()

    /// Called from inside the deletion transaction with the messages being kept.
    static func noteKept(_ messages: [Message], mediaBox: MediaBox) {
        if messages.isEmpty {
            return
        }
        pipe.putNext((mediaBox.basePath, messages))
    }

    /// Puts kept files back into the media cache of every account where the cache lost them. Called when the app
    /// becomes active, so media cleared from the cache comes back without a relaunch.
    public static func restoreKeptMedia() {
        restorePipe.putNext(Void())
    }

    /// The folder of kept files for the Postbox folder `postboxPath` (the parent of the media folder).
    static func keptDirectory(postboxPath: String) -> String {
        return postboxPath + "/astragram-kept-media"
    }

    /// Deletes kept files: those of one chat, or all of them. Called when saved deleted messages are cleared.
    static func removeKept(postboxPath: String, peerId: PeerId?) {
        let directory = AstraDeletedMediaRescue.keptDirectory(postboxPath: postboxPath)
        guard let peerId = peerId else {
            let _ = try? FileManager.default.removeItem(atPath: directory)
            return
        }
        let prefix = "\(peerId.toInt64())_"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [] where name.hasPrefix(prefix) {
            let _ = try? FileManager.default.removeItem(atPath: directory + "/" + name)
        }
    }

    /// A kept file is named `<peer id>_<resource id as hex>`: the peer lets one chat's files be cleared, the hex keeps
    /// any resource id a valid file name and gives it back exactly.
    static func keptFileName(peerId: PeerId, resourceId: MediaResourceId) -> String {
        let hex = resourceId.stringRepresentation.utf8.map { String(format: "%02x", $0) }.joined()
        return "\(peerId.toInt64())_\(hex)"
    }

    static func resourceId(keptFileName name: String) -> MediaResourceId? {
        guard let separator = name.firstIndex(of: "_") else {
            return nil
        }
        let hex = Array(name[name.index(after: separator)...].utf8)
        guard !hex.isEmpty, hex.count % 2 == 0 else {
            return nil
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hex.count / 2)
        var index = 0
        while index < hex.count {
            guard let byte = UInt8(String(decoding: hex[index ..< index + 2], as: UTF8.self), radix: 16) else {
                return nil
            }
            bytes.append(byte)
            index += 2
        }
        guard let string = String(bytes: bytes, encoding: .utf8) else {
            return nil
        }
        return MediaResourceId(string)
    }

    private let queue = Queue()
    private let fetches = DisposableSet()
    private var pipeDisposable: Disposable?
    private var restoreDisposable: Disposable?
    private var prefetchDisposable: Disposable?

    init(postbox: Postbox) {
        let mediaBox = postbox.mediaBox
        let basePath = mediaBox.basePath
        let keptDirectory = AstraDeletedMediaRescue.keptDirectory(postboxPath: URL(fileURLWithPath: basePath).deletingLastPathComponent().path)
        let queue = self.queue
        self.pipeDisposable = (AstraDeletedMediaRescue.pipe.signal()
        |> deliverOn(queue)).start(next: { [weak self] path, messages in
            guard let self, path == basePath else {
                return
            }
            for message in messages {
                for (media, resource, contentType) in AstraDeletedMediaRescue.resources(of: message) {
                    let reference = AnyMediaReference.message(message: MessageReference(message), media: media).resourceReference(resource)
                    let fileName = AstraDeletedMediaRescue.keptFileName(peerId: message.id.peerId, resourceId: resource.id)
                    Logger.shared.log("AstraDeletedMediaRescue", "fetching \(resource.id.stringRepresentation) of deleted \(message.id)")
                    self.fetches.add(fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(message.id.peerId), userContentType: contentType, reference: reference, continueInBackground: true).start(error: { error in
                        Logger.shared.log("AstraDeletedMediaRescue", "fetch of \(message.id) failed: \(error)")
                    }))
                    // Once the file is complete in the cache, it is linked into the kept folder.
                    self.fetches.add((mediaBox.resourceData(resource)
                    |> filter { $0.complete }
                    |> take(1)
                    |> deliverOn(queue)).start(next: { data in
                        AstraDeletedMediaRescue.keep(cachePath: data.path, directory: keptDirectory, fileName: fileName)
                    }))
                }
            }
        })
        self.prefetchDisposable = (AstraDeletedMediaRescue.prefetchPipe.signal()
        |> deliverOn(queue)).start(next: { [weak self] path, messages in
            guard let self, path == basePath else {
                return
            }
            for message in messages {
                let isBroadcast: Bool
                if let channel = message.peers[message.id.peerId] as? TelegramChannel, case .broadcast = channel.info {
                    isBroadcast = true
                } else {
                    isBroadcast = false
                }
                for (media, resource, contentType) in AstraDeletedMediaRescue.prefetchResources(of: message, isBroadcast: isBroadcast) {
                    let reference = AnyMediaReference.message(message: MessageReference(message), media: media).resourceReference(resource)
                    self.fetches.add(fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(message.id.peerId), userContentType: contentType, reference: reference).start())
                }
            }
        })
        self.restoreDisposable = (AstraDeletedMediaRescue.restorePipe.signal()
        |> deliverOn(queue)).start(next: { _ in
            AstraDeletedMediaRescue.restore(mediaBox: mediaBox, directory: keptDirectory)
        })
        queue.after(5.0, {
            AstraDeletedMediaRescue.restore(mediaBox: mediaBox, directory: keptDirectory)
        })
    }

    deinit {
        self.pipeDisposable?.dispose()
        self.restoreDisposable?.dispose()
        self.prefetchDisposable?.dispose()
        self.fetches.dispose()
    }

    private static func keep(cachePath: String, directory: String, fileName: String) {
        let fileManager = FileManager.default
        let _ = try? fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let target = directory + "/" + fileName
        if fileManager.fileExists(atPath: target) {
            return
        }
        // A hard link shares the cache file's data, so keeping costs no space until the cache deletes its name.
        if (try? fileManager.linkItem(atPath: cachePath, toPath: target)) == nil {
            let _ = try? fileManager.copyItem(atPath: cachePath, toPath: target)
        }
        AstraDeletedMediaRescue.trim(directory: directory)
    }

    /// Removes the oldest kept files while the folder is over its limit. Without a limit nothing is removed.
    static func trim(directory: String, limit: Int64? = AstraDeletedMediaRescue.keptFolderLimit) {
        guard let limit = limit else {
            return
        }
        let fileManager = FileManager.default
        let url = URL(fileURLWithPath: directory)
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: keys) else {
            return
        }
        var files: [(url: URL, size: Int64, date: Date)] = urls.compactMap { fileUrl in
            guard let values = try? fileUrl.resourceValues(forKeys: Set(keys)) else {
                return nil
            }
            return (fileUrl, Int64(values.fileSize ?? 0), values.contentModificationDate ?? Date.distantPast)
        }
        var total = files.reduce(Int64(0), { $0 + $1.size })
        if total <= limit {
            return
        }
        files.sort(by: { $0.date < $1.date })
        for file in files {
            if total <= limit {
                break
            }
            let _ = try? fileManager.removeItem(at: file.url)
            total -= file.size
        }
    }

    /// Copies every kept file the media cache no longer has back into it.
    private static func restore(mediaBox: MediaBox, directory: String) {
        // A limit lowered in the settings takes effect here, at the next launch or return to the app.
        AstraDeletedMediaRescue.trim(directory: directory)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
            return
        }
        var restored = 0
        for name in names {
            guard let id = AstraDeletedMediaRescue.resourceId(keptFileName: name) else {
                continue
            }
            if mediaBox.completedResourcePath(id: id) == nil {
                mediaBox.copyResourceData(id, fromTempPath: directory + "/" + name)
                restored += 1
            }
        }
        if restored > 0 {
            Logger.shared.log("AstraDeletedMediaRescue", "restored \(restored) kept files into the media cache")
        }
    }

    private static func resources(of message: Message) -> [(Media, MediaResource, MediaResourceUserContentType)] {
        guard message.id.peerId.namespace != Namespaces.Peer.SecretChat, !message.isSelfExpiring, !message.isCopyProtectedAtSource else {
            return []
        }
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
