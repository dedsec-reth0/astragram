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
        return AstraDeletedMediaRescue.folderLimit(gigabytes: AstraGramSettings.current.keptMediaLimitGB)
    }

    /// Capped: a huge number from an imported file must not overflow.
    static func folderLimit(gigabytes: Int) -> Int64? {
        if gigabytes <= 0 {
            return nil
        }
        return Int64(min(gigabytes, AstraGramSettingsValues.maxKeptMediaLimitGB)) * 1024 * 1024 * 1024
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
        guard settings.keepDeletedMessagesInChat || settings.saveDeletedMessages else {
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

    /// Called from inside the transaction that replaces `message` with an edit that has other media: the file goes into
    /// the kept folder for the edit history. A file not on the phone yet is downloaded only when it is small, and not in
    /// broadcast channels, where posts are edited often.
    static func noteReplaced(_ message: Message, updatedMedia: [Media], mediaBox: MediaBox) {
        let updatedIds = Set(AstraDeletedMediaRescue.resources(media: updatedMedia).map { $0.1.id })
        let replaced = AstraDeletedMediaRescue.resources(of: message).filter { !updatedIds.contains($0.1.id) }
        if replaced.isEmpty {
            return
        }
        var fetch = replaced.allSatisfy { media, _, _ in
            return ((media as? TelegramMediaFile)?.size ?? 0) <= AstraDeletedMediaRescue.maxPrefetchSize
        }
        if let channel = message.peers[message.id.peerId] as? TelegramChannel, case .broadcast = channel.info {
            fetch = false
        }
        AstraDeletedMediaRescue.noteKept([message], mediaBox: mediaBox, fetch: fetch)
    }

    /// Called from inside the deletion transaction with the messages being kept. Without `fetch` only the files already
    /// on the phone are kept.
    static func noteKept(_ messages: [Message], mediaBox: MediaBox, fetch: Bool = true) {
        if messages.isEmpty {
            return
        }
        // Files already complete in the cache are linked right here: a deletion that also clears the cache follows, and
        // the notification service extension has no instance of this class to do it later. A link costs one system call.
        if !mediaBox.encryption.isConfigured {
            let directory = AstraDeletedMediaRescue.keptDirectory(postboxPath: URL(fileURLWithPath: mediaBox.basePath).deletingLastPathComponent().path)
            for message in messages {
                for (_, resource, _) in AstraDeletedMediaRescue.resources(of: message) {
                    if let path = mediaBox.completedResourceStoragePath(id: resource.id) {
                        AstraDeletedMediaRescue.link(cachePath: path, directory: directory, fileName: AstraDeletedMediaRescue.keptFileName(peerId: message.id.peerId, resourceId: resource.id))
                    }
                }
            }
        }
        if fetch {
            pipe.putNext((mediaBox.basePath, messages))
        }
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

    /// The kept files that go when saved records are cleared: those of the cleared messages, except what a message still
    /// in a chat shows. A file no cleared record knows of belongs to a kept message without a record, so it stays.
    static func removableKeptFileNames(cleared: [(messageId: MessageId, resourceIds: [MediaResourceId])], isInChat: (MessageId) -> Bool) -> Set<String> {
        var removable = Set<String>()
        var needed = Set<String>()
        for (messageId, resourceIds) in cleared where !resourceIds.isEmpty {
            let names = resourceIds.map { AstraDeletedMediaRescue.keptFileName(peerId: messageId.peerId, resourceId: $0) }
            if isInChat(messageId) {
                needed.formUnion(names)
            } else {
                removable.formUnion(names)
            }
        }
        return removable.subtracting(needed)
    }

    /// The kept files of these media of messages of `peerId`.
    static func keptFileNames(peerId: PeerId, media: [Media]) -> Set<String> {
        return Set(AstraDeletedMediaRescue.resources(media: media).map { AstraDeletedMediaRescue.keptFileName(peerId: peerId, resourceId: $0.1.id) })
    }

    static func removeKept(postboxPath: String, fileNames: Set<String>) {
        let directory = AstraDeletedMediaRescue.keptDirectory(postboxPath: postboxPath)
        for name in fileNames {
            let _ = try? FileManager.default.removeItem(atPath: directory + "/" + name)
        }
    }

    /// Media of a saved deleted message whose file is complete on this device, in the media cache or only in the kept
    /// folder; such a kept file goes back into the cache first, so the media can be read as usual.
    static func availableMedia(mediaBox: MediaBox, peerId: PeerId, media: [Media]) -> [AnyMediaReference] {
        let directory = AstraDeletedMediaRescue.keptDirectory(postboxPath: URL(fileURLWithPath: mediaBox.basePath).deletingLastPathComponent().path)
        var result: [AnyMediaReference] = []
        for (media, resource, _) in AstraDeletedMediaRescue.resources(media: media) {
            if mediaBox.completedResourceStoragePath(id: resource.id) == nil {
                let keptPath = directory + "/" + AstraDeletedMediaRescue.keptFileName(peerId: peerId, resourceId: resource.id)
                guard FileManager.default.fileExists(atPath: keptPath) else {
                    continue
                }
                mediaBox.copyResourceData(resource.id, fromTempPath: keptPath)
            }
            result.append(.standalone(media: media))
        }
        return result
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
    /// Media of deleted messages: urgent, since the file references stop working.
    private let rescueFetches: AstraFetchQueue
    /// Media of new messages, downloaded in case they are deleted.
    private let prefetches: AstraFetchQueue
    private var pipeDisposable: Disposable?
    private var restoreDisposable: Disposable?
    private var prefetchDisposable: Disposable?
    private var networkTypeDisposable: Disposable?
    private let viewOnceDisposable = MetaDisposable()

    init(postbox: Postbox, networkType: Signal<NetworkType, NoError>) {
        self.rescueFetches = AstraFetchQueue(queue: self.queue, limit: 16, timeout: 30.0 * 60.0)
        self.prefetches = AstraFetchQueue(queue: self.queue, limit: 4, timeout: 3.0 * 60.0)
        let isCellular = Atomic<Bool>(value: false)
        self.networkTypeDisposable = networkType.start(next: { value in
            #if os(iOS)
            if case .cellular = value {
                let _ = isCellular.swap(true)
                return
            }
            #endif
            let _ = isCellular.swap(false)
        })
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
                    self.rescueFetches.add { done in
                        let disposables = DisposableSet()
                        // Once the file is complete in the cache, it is linked into the kept folder.
                        disposables.add((mediaBox.resourceData(resource)
                        |> filter { $0.complete }
                        |> take(1)
                        |> deliverOn(queue)).start(next: { data in
                            AstraDeletedMediaRescue.keep(cachePath: data.path, directory: keptDirectory, fileName: fileName)
                            done()
                        }))
                        disposables.add(fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(message.id.peerId), userContentType: contentType, reference: reference, continueInBackground: true).start(error: { error in
                            Logger.shared.log("AstraDeletedMediaRescue", "fetch of \(message.id) failed: \(error)")
                            done()
                        }))
                        return disposables
                    }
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
                    self.prefetches.add { done in
                        // A channel's photos are many and rarely deleted: they are not worth mobile data.
                        if isBroadcast && isCellular.with({ $0 }) {
                            done()
                            return EmptyDisposable
                        }
                        return fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(message.id.peerId), userContentType: contentType, reference: reference).start(error: { _ in
                            done()
                        }, completed: {
                            done()
                        })
                    }
                }
            }
        })
        self.restoreDisposable = (AstraDeletedMediaRescue.restorePipe.signal()
        |> deliverOn(queue)).start(next: { _ in
            AstraDeletedMediaRescue.restore(mediaBox: mediaBox, directory: keptDirectory)
        })
        let viewOnceDisposable = self.viewOnceDisposable
        queue.after(5.0, {
            AstraDeletedMediaRescue.restore(mediaBox: mediaBox, directory: keptDirectory)
            viewOnceDisposable.set(AstraViewOnceRestore.keepCachedOnce(postbox: postbox).start())
        })
    }

    deinit {
        self.pipeDisposable?.dispose()
        self.restoreDisposable?.dispose()
        self.prefetchDisposable?.dispose()
        self.networkTypeDisposable?.dispose()
        self.viewOnceDisposable.dispose()
        self.rescueFetches.dispose()
        self.prefetches.dispose()
    }

    private static func keep(cachePath: String, directory: String, fileName: String) {
        if AstraDeletedMediaRescue.link(cachePath: cachePath, directory: directory, fileName: fileName) {
            AstraDeletedMediaRescue.trim(directory: directory)
        }
    }

    /// Returns whether a new file was put into the kept folder.
    @discardableResult
    private static func link(cachePath: String, directory: String, fileName: String) -> Bool {
        let fileManager = FileManager.default
        let _ = try? fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let target = directory + "/" + fileName
        if fileManager.fileExists(atPath: target) {
            return false
        }
        // A hard link shares the cache file's data, so keeping costs no space until the cache deletes its name.
        if (try? fileManager.linkItem(atPath: cachePath, toPath: target)) == nil {
            return (try? fileManager.copyItem(atPath: cachePath, toPath: target)) != nil
        }
        return true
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
        guard message.id.peerId.namespace != Namespaces.Peer.SecretChat else {
            return []
        }
        // The server gives view-once media out only once: what the chat keeps of it is kept here too. Nothing else that
        // expires or is protected is.
        if !(message.containsSecretMedia && AstraSelfDestructingMedia.keepsMedia(of: message)) && (message.isSelfExpiring || message.isCopyProtectedAtSource) {
            return []
        }
        return AstraDeletedMediaRescue.resources(media: message.media)
    }

    /// The files worth keeping of a message's media: the largest version of a photo, the file of anything else.
    static func resources(media: [Media]) -> [(Media, MediaResource, MediaResourceUserContentType)] {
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
        for media in media {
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

/// Runs downloads a few at a time, in order, and lets go of each once it finished or took too long.
/// Everything but `init` and `dispose` happens on `queue`.
final class AstraFetchQueue {
    /// Starts a download; the closure it gets must be called once the download ended, on any queue.
    typealias Start = (@escaping () -> Void) -> Disposable

    private let queue: Queue
    private let limit: Int
    private let timeout: Double
    private var pending: [Start] = []
    private var running: [Int: Disposable] = [:]
    private var nextId = 0
    private var isDisposed = false

    init(queue: Queue, limit: Int, timeout: Double) {
        self.queue = queue
        self.limit = limit
        self.timeout = timeout
    }

    func add(_ start: @escaping Start) {
        if self.isDisposed {
            return
        }
        self.pending.append(start)
        self.startNext()
    }

    func dispose() {
        // Strongly captured: the owner goes away right after this call.
        self.queue.async {
            self.isDisposed = true
            self.pending.removeAll()
            let running = self.running
            self.running.removeAll()
            for (_, disposable) in running {
                disposable.dispose()
            }
        }
    }

    private func startNext() {
        while !self.isDisposed && self.running.count < self.limit && !self.pending.isEmpty {
            let start = self.pending.removeFirst()
            let id = self.nextId
            self.nextId += 1
            // The slot is taken before the start, and given back in a later turn: a download may end at once.
            let disposable = MetaDisposable()
            self.running[id] = disposable
            let queue = self.queue
            disposable.set(start({ [weak self] in
                queue.justDispatch {
                    self?.finish(id)
                }
            }))
            queue.after(self.timeout, { [weak self] in
                self?.finish(id)
            })
        }
    }

    private func finish(_ id: Int) {
        guard let disposable = self.running.removeValue(forKey: id) else {
            return
        }
        disposable.dispose()
        self.startNext()
    }
}
