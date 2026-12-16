import Foundation
import UIKit
import Photos
import UniformTypeIdentifiers
import SwiftSignalKit
import TelegramCore
import AccountContext

private struct ExportCounts {
    var saved = 0
    var skipped = 0
    var failed = 0
    var processed: Int { saved + skipped + failed }

    func summary(russian: Bool) -> String {
        if russian {
            return "Сохранено: \(saved) · Пропущено: \(skipped) · Ошибок: \(failed)"
        }
        return "Saved: \(saved) · Skipped: \(skipped) · Failed: \(failed)"
    }
}

private struct ExportItem {
    let reference: AnyMediaReference
    let resource: TelegramMediaResource
    let contentType: MediaResourceUserContentType
    let name: String
    let photoType: PHAssetResourceType?

    init?(message: EngineMessage, documents: Bool) {
        let message = message._asMessage()
        guard message.allowsAstraMediaExport else {
            return nil
        }
        let source = MessageReference(message)
        for media in message.media {
            if !documents, let image = media as? TelegramMediaImage,
               let representation = largestImageRepresentation(image.representations) {
                self.reference = ImageMediaReference.message(message: source, media: image).abstract
                self.resource = representation.resource
                self.contentType = .image
                self.name = "Photo-\(message.id.id).jpg"
                self.photoType = .photo
                return
            }
            guard let file = media as? TelegramMediaFile, !file.isSticker, !file.isInstantVideo,
                  !file.isVoice, documents || file.isVideo else {
                continue
            }
            self.reference = FileMediaReference.message(message: source, media: file).abstract
            self.resource = file.resource
            self.contentType = MediaResourceUserContentType(file: file)
            self.name = file.fileName ?? (documents ? "Document-\(message.id.id)" : "Video-\(message.id.id).mp4")
            self.photoType = documents ? nil : .video
            return
        }
        return nil
    }

    func download(context: AccountContext, peerId: EnginePeer.Id) -> Signal<URL?, NoError> {
        return Signal<URL?, NoError> { subscriber in
            let fetch = context.engine.resources.fetch(
                reference: self.reference.resourceReference(self.resource),
                userLocation: .peer(peerId),
                userContentType: self.contentType
            ).start(error: { _ in
                subscriber.putNext(nil)
                subscriber.putCompletion()
            })
            let data = (context.engine.resources.data(
                resource: EngineMediaResource(self.resource),
                pathExtension: self.photoType.map { $0 == .video ? "mp4" : "jpg" }
            )
            |> filter { $0.isComplete }
            |> take(1)).start(next: { file in
                let url = URL(fileURLWithPath: file.path)
                let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                subscriber.putNext((size ?? 0) > 0 ? url : nil)
                subscriber.putCompletion()
            })
            return ActionDisposable {
                fetch.dispose()
                data.dispose()
            }
        }
        |> timeout(600.0, queue: .mainQueue(), alternate: .single(nil))
        |> take(1)
        |> deliverOnMainQueue
    }
}

// File providers may rename a directory or synchronize it while the picker grant is active.
// Coordinate the write and never replace files already in the selected folder.
private func copyDocument(source: URL, folder: URL, name: String) -> Bool {
    let leaf = (name as NSString).lastPathComponent
    guard !leaf.isEmpty, !leaf.hasPrefix("."), leaf != "/", !leaf.contains("\0") else {
        return false
    }
    let ext = (leaf as NSString).pathExtension
    let stem = (leaf as NSString).deletingPathExtension
    var error: NSError?
    var copied = false
    NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: &error) { directory in
        let manager = FileManager.default
        var target = directory.appendingPathComponent(leaf)
        var suffix = 2
        while manager.fileExists(atPath: target.path) {
            let renamed = "\(stem) (\(suffix))" + (ext.isEmpty ? "" : ".\(ext)")
            target = directory.appendingPathComponent(renamed)
            suffix += 1
        }
        do {
            try manager.copyItem(at: source, to: target)
            copied = true
        } catch {
            copied = false
        }
    }
    return copied && error == nil
}

final class AstraBulkSaveController: UIViewController, UIDocumentPickerDelegate {
    private let context: AccountContext
    private let peer: EnginePeer
    private let strings: AstraStrings
    private let operation = MetaDisposable()
    private let protection = MetaDisposable()
    private let headline = UILabel()
    private let status = UILabel()
    private let choices = UIStackView()
    private let allFiles = UIButton(type: .system)
    private let done = UIButton(type: .system)
    private let progress = UIProgressView(progressViewStyle: .default)
    private let photos = UIButton(type: .system)
    private let documents = UIButton(type: .system)
    private var folder: URL?
    // Telegram has different search indexes for photos/videos and documents. When
    // both are requested, finish one index before paging the other into the same folder.
    private var combined = false
    private var loadingDocuments = false
    private var previousCount = 0
    private var counts = ExportCounts()
    private var seen = Set<EngineMessage.Id>()
    private var page: ArraySlice<EngineMessage> = []
    private var nextState: SearchMessagesState?
    private var total = 0
    private var writing = false
    private var stoppingReason: String?
    private var finished = false

    init(context: AccountContext, peer: EnginePeer, strings: AstraStrings) {
        self.context = context
        self.peer = peer
        self.strings = strings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.operation.dispose()
        self.protection.dispose()
        self.folder?.stopAccessingSecurityScopedResource()
    }

    private func t(_ ru: String, _ en: String) -> String {
        return self.strings.isRussian ? ru : en
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.strings.bulkSave
        self.view.backgroundColor = .systemBackground
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.close))
        self.headline.font = .preferredFont(forTextStyle: .title2)
        self.headline.adjustsFontForContentSizeCategory = true
        self.headline.textAlignment = .center
        self.headline.numberOfLines = 0
        self.headline.text = self.peer.compactDisplayTitle
        self.headline.accessibilityTraits.insert(.header)
        self.status.numberOfLines = 0
        self.status.textAlignment = .center
        self.status.font = .preferredFont(forTextStyle: .subheadline)
        self.status.adjustsFontForContentSizeCategory = true
        self.status.textColor = .secondaryLabel
        self.status.text = self.t(
            "Сохраните фото, видео и документы из чата. Защищённые вложения будут пропущены.",
            "Save photos, videos and documents from this chat. Protected attachments will be skipped."
        )
        self.progress.isHidden = true

        func configure(_ button: UIButton, icon: String, title: String, primary: Bool, action: Selector) {
            var configuration = primary ? UIButton.Configuration.filled() : .tinted()
            configuration.cornerStyle = .capsule
            configuration.image = UIImage(systemName: icon)
            configuration.imagePadding = 7
            configuration.title = title
            configuration.titleAlignment = .center
            configuration.buttonSize = .large
            button.configuration = configuration
            button.titleLabel?.numberOfLines = 0
            button.addTarget(self, action: action, for: .touchUpInside)
            let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant: 46)
            height.priority = .defaultHigh
            height.isActive = true
        }
        configure(self.allFiles, icon: "folder", title: self.t("Всё в одну папку", "All in One Folder"), primary: true, action: #selector(self.chooseFolder(_:)))
        configure(self.photos, icon: "photo.on.rectangle", title: self.t("Фото и видео в «Фото»", "Pictures and Videos to Photos"), primary: false, action: #selector(self.choosePhotos))
        configure(self.documents, icon: "doc", title: self.t("Документы в «Файлы»", "Documents to Files"), primary: false, action: #selector(self.chooseFolder(_:)))
        configure(self.done, icon: "checkmark", title: self.t("Готово", "Done"), primary: true, action: #selector(self.close))
        self.done.isHidden = true
        self.choices.axis = .vertical
        self.choices.spacing = 10
        for button in [self.allFiles, self.photos, self.documents] {
            self.choices.addArrangedSubview(button)
        }
        self.choices.isUserInteractionEnabled = false

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(scroll)
        let stack = UIStackView(arrangedSubviews: [self.headline, self.status, self.progress, self.choices, self.done])
        stack.axis = .vertical
        stack.spacing = 18
        stack.setCustomSpacing(8, after: self.headline)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let content = scroll.contentLayoutGuide
        let frame = scroll.frameLayoutGuide
        let bounds = self.view.safeAreaLayoutGuide
        let fitHeight = content.heightAnchor.constraint(equalTo: frame.heightAnchor)
        fitHeight.priority = .defaultLow
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: bounds.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bounds.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: bounds.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: bounds.trailingAnchor),
            content.widthAnchor.constraint(equalTo: frame.widthAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor),
            fitHeight,
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: 16),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        ])

        let id = self.peer.id
        let protected = self.context.engine.data.subscribe(
            TelegramEngine.EngineData.Item.Peer.CopyProtectionEnabled(id: id, respectLocalOverride: false),
            TelegramEngine.EngineData.Item.Peer.MyCopyProtectionEnabled(id: id)
        )
        |> map { $0 || $1 }
        self.protection.set((combineLatest(protected, AstraHiddenChats.changes, AstraGramSettings.signal)
        |> deliverOnMainQueue).start(next: { [weak self] protected, hidden, settings in
            guard let self, !self.finished else { return }
            if id.namespace == Namespaces.Peer.SecretChat || protected || hidden.contains(id.toInt64()) || settings.lockedChats.contains(id.toInt64()) {
                self.stop(self.t("Сохранение из этого чата недоступно.", "Saving from this chat is unavailable."))
            } else if !self.choices.isHidden {
                self.choices.isUserInteractionEnabled = true
            }
        }))
    }

    @objc private func close() {
        self.dismiss(animated: true)
    }

    @objc private func choosePhotos() {
        guard !self.finished else { return }
        self.combined = false
        self.loadingDocuments = false
        self.choices.isHidden = true
        self.status.text = self.t("Проверяю доступ к «Фото»…", "Checking Photos access…")
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] permission in
            DispatchQueue.main.async {
                guard let self, !self.finished, self.view.window != nil else { return }
                if permission == .authorized || permission == .limited {
                    self.start()
                } else {
                    self.stop(self.t("Нет доступа к «Фото». Разрешите добавление фото в настройках iOS.", "Allow adding photos in iOS Settings."))
                }
            }
        }
    }

    @objc private func chooseFolder(_ sender: UIButton) {
        guard !self.finished else { return }
        self.combined = sender === self.allFiles
        self.loadingDocuments = !self.combined
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = self
        self.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !self.finished else { return }
        guard let folder = urls.first, folder.startAccessingSecurityScopedResource() else {
            self.stop(self.t("Нет доступа к папке.", "Cannot access this folder."))
            return
        }
        self.folder = folder
        self.start()
    }

    private func start() {
        self.navigationController?.isModalInPresentation = true
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(self.cancel))
        self.choices.isHidden = true
        self.progress.isHidden = false
        self.loadPage()
    }

    private func loadPage() {
        self.status.text = self.t("Поиск вложений…", "Finding attachments…") + "\n" + self.counts.summary(russian: self.strings.isRussian)
        let location = SearchMessagesLocation.peer(peerId: self.peer.id, fromId: nil, tags: self.loadingDocuments ? .file : .photoOrVideo, reactions: nil, threadId: nil, minDate: nil, maxDate: nil)
        let search = self.context.engine.messages.searchMessages(location: location, query: "", state: self.nextState)
        |> map { result, state in Optional((result, state)) }
        |> timeout(60.0, queue: .mainQueue(), alternate: .single(nil))
        |> take(1)
        |> deliverOnMainQueue
        self.operation.set(search.start(next: { [weak self] response in
            guard let self, !self.finished else { return }
            guard let (result, state) = response, result.completed || state != self.nextState else {
                self.stop(self.t("Не удалось загрузить список вложений.", "Could not load attachments."))
                return
            }
            // Search returns a cumulative history. A migrated chat can also have a second peer.
            self.page = result.messages.filter { self.seen.insert($0.id).inserted }.map(EngineMessage.init)[...]
            self.total = max(self.previousCount + Int(result.totalCount), self.seen.count)
            self.nextState = result.completed ? nil : state
            self.advance()
        }))
    }

    private func advance() {
        guard !self.finished else { return }
        if let reason = self.stoppingReason {
            self.stop(reason)
            return
        }
        while let message = self.page.popFirst() {
            guard message.id.peerId == self.peer.id, let item = ExportItem(message: message, documents: self.loadingDocuments) else {
                self.counts.skipped += 1
                continue
            }
            self.status.text = "\(self.counts.processed + 1) / \(self.total)\n" + self.counts.summary(russian: self.strings.isRussian)
            let fraction = Float(self.counts.processed - self.previousCount) / Float(max(1, self.total - self.previousCount))
            self.progress.progress = self.combined ? ((self.loadingDocuments ? 1 : 0) + fraction) / 2 : fraction
            self.operation.set(item.download(context: self.context, peerId: self.peer.id).start(next: { [weak self] url in
                guard let self, !self.finished else { return }
                guard let url else {
                    self.record(false)
                    return
                }
                self.write(item, url: url)
            }))
            return
        }
        if self.nextState != nil {
            self.loadPage()
        } else if self.combined && !self.loadingDocuments {
            self.loadingDocuments = true
            self.previousCount = self.counts.processed
            self.loadPage()
        } else {
            self.stop(self.seen.isEmpty ? self.t("Вложения не найдены или чат недоступен.", "No attachments found or chat unavailable.") : "")
        }
    }

    private func write(_ item: ExportItem, url: URL) {
        self.writing = true
        let completion: (Bool) -> Void = { [weak self] success in
            DispatchQueue.main.async {
                self?.record(success)
            }
        }
        if let folder = self.folder {
            DispatchQueue.global(qos: .utility).async {
                completion(copyDocument(source: url, folder: folder, name: item.name))
            }
        } else if let type = item.photoType {
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: url, options: nil)
            }, completionHandler: { success, _ in
                completion(success)
            })
        } else {
            completion(false)
        }
    }

    private func record(_ success: Bool) {
        self.writing = false
        if success {
            self.counts.saved += 1
        } else {
            self.counts.failed += 1
        }
        DispatchQueue.main.async { [weak self] in self?.advance() }
    }

    @objc private func cancel() {
        self.stop(self.t("Отменено.", "Cancelled."))
    }

    private func stop(_ reason: String) {
        self.operation.dispose()
        self.protection.dispose()
        self.choices.isHidden = true
        self.progress.isHidden = true
        if self.writing {
            // PhotoKit and file-provider writes cannot be rolled back once submitted.
            self.stoppingReason = reason
            self.navigationItem.leftBarButtonItem?.isEnabled = false
            self.status.text = self.t("Завершаю текущую запись…", "Finishing the current write…")
            return
        }
        self.finished = true
        self.folder?.stopAccessingSecurityScopedResource()
        self.folder = nil
        self.navigationController?.isModalInPresentation = false
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.close))
        let summary = self.counts.processed == 0 ? "" : self.counts.summary(russian: self.strings.isRussian)
        self.headline.text = reason.isEmpty ? self.t("Сохранение завершено", "Export Complete") : self.peer.compactDisplayTitle
        self.status.text = [reason, summary].filter { !$0.isEmpty }.joined(separator: "\n")
        self.done.isHidden = false
        UIAccessibility.post(notification: .layoutChanged, argument: self.headline)
    }
}
