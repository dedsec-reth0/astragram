import Foundation
import UIKit
import AVFoundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import Display
import AccountContext
import ChatPresentationInterfaceState
import LegacyMediaPickerUI

private final class AstraVideoNote {
    static let side = 480
    static let limit = 60.0

    let data: Data
    let url: URL
    let duration: Double
    let thumbnail: Data?

    static func exporter(for url: URL) -> AVAssetExportSession? {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first,
              asset.duration.seconds.isFinite, asset.duration.seconds >= 1.0,
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(.mp4) else {
            return nil
        }

        // Camera rotation and mirroring are stored in the track matrix. Crop in
        // display coordinates, including when that matrix moves the origin.
        let bounds = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let edge = CGFloat(side)
        let scale = edge / min(bounds.width, bounds.height)
        let crop = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: edge / 2 - bounds.midX * scale, ty: edge / 2 - bounds.midY * scale)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(track.preferredTransform.concatenating(crop), at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: CMTimeMinimum(asset.duration, CMTime(seconds: limit, preferredTimescale: 600)))
        instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.renderSize = CGSize(width: edge, height: edge)
        composition.frameDuration = CMTime(value: 1, timescale: 30)
        composition.instructions = [instruction]
        session.videoComposition = composition
        session.timeRange = instruction.timeRange
        session.outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.metadata = []
        return session
    }

    init?(session: AVAssetExportSession) {
        guard let url = session.outputURL else { return nil }
        var keepForPreview = false
        defer {
            if !keepForPreview { try? FileManager.default.removeItem(at: url) }
        }
        guard session.status == .completed, let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else { return nil }
        let asset = AVURLAsset(url: url)
        let duration = asset.duration.seconds
        guard duration.isFinite, duration >= 1.0 else { return nil }
        self.url = url
        self.data = data
        keepForPreview = true
        self.duration = min(duration, Self.limit)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 320, height: 320)
        self.thumbnail = (try? generator.copyCGImage(at: .zero, actualTime: nil)).flatMap {
            UIImage(cgImage: $0).jpegData(compressionQuality: 0.6)
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: self.url)
    }
}

/// Shows the exported, circular crop. A gallery selection alone never sends a message.
/// UIStackView resolves its arranged subviews after the controller's layout pass.
/// Resize the mask and the movie at the same time as the actual control.
private final class AstraVideoNoteCircle: UIControl {
    let playerLayer = AVPlayerLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.clipsToBounds = true
        self.layer.contentsGravity = .resizeAspectFill
        self.playerLayer.videoGravity = .resizeAspectFill
        self.layer.addSublayer(self.playerLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.layer.cornerRadius = min(self.bounds.width, self.bounds.height) * 0.5
        self.playerLayer.frame = self.bounds
        CATransaction.commit()
    }
}

private final class AstraVideoNotePreview: UIViewController {
    private let note: AstraVideoNote
    private let russian: Bool
    private let player: AVPlayer
    private let circle = AstraVideoNoteCircle(frame: .zero)
    private let layout = UIStackView()
    private let playButton = UIButton(type: .system)
    private var send: (() -> Void)?

    init(note: AstraVideoNote, russian: Bool, send: @escaping () -> Void) {
        self.note = note
        self.russian = russian
        self.send = send
        let player = AVPlayer(url: note.url)
        self.player = player
        self.circle.playerLayer.player = player
        super.init(nibName: nil, bundle: nil)
        self.title = russian ? "Видеосообщение" : "Video Message"
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(self.cancel))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground
        self.circle.backgroundColor = .black
        self.circle.accessibilityElementsHidden = true
        self.circle.isAccessibilityElement = false
        if let jpeg = self.note.thumbnail {
            self.circle.layer.contents = UIImage(data: jpeg)?.cgImage
        }
        self.circle.addTarget(self, action: #selector(self.togglePlayback), for: .touchUpInside)

        self.playButton.addTarget(self, action: #selector(self.togglePlayback), for: .touchUpInside)
        self.updateControls(playing: false)

        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.title = self.russian ? "Отправить" : "Send"
        config.image = UIImage(systemName: "arrow.up.circle.fill")
        config.imagePadding = 7
        config.buttonSize = .large
        let sendButton = UIButton(configuration: config)
        sendButton.addTarget(self, action: #selector(self.confirm), for: .touchUpInside)

        let controls = UIStackView(arrangedSubviews: [self.playButton, sendButton])
        controls.axis = .vertical
        controls.alignment = .center
        controls.spacing = 16
        let layout = self.layout
        layout.addArrangedSubview(self.circle)
        layout.addArrangedSubview(controls)
        layout.axis = .vertical
        layout.alignment = .center
        layout.spacing = 16
        layout.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(layout)
        let bounds = self.view.safeAreaLayoutGuide
        let diameter = self.circle.widthAnchor.constraint(equalToConstant: 320)
        diameter.priority = .defaultHigh
        NSLayoutConstraint.activate([
            layout.centerXAnchor.constraint(equalTo: bounds.centerXAnchor),
            layout.centerYAnchor.constraint(equalTo: bounds.centerYAnchor),
            layout.topAnchor.constraint(greaterThanOrEqualTo: bounds.topAnchor, constant: 8),
            layout.leadingAnchor.constraint(greaterThanOrEqualTo: bounds.leadingAnchor, constant: 16),
            self.circle.heightAnchor.constraint(equalTo: self.circle.widthAnchor),
            diameter,
            self.playButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            sendButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 200),
            sendButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
        ])
        self.circle.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        self.circle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NotificationCenter.default.addObserver(self, selector: #selector(self.finished), name: .AVPlayerItemDidPlayToEndTime, object: self.player.currentItem)
        NotificationCenter.default.addObserver(self, selector: #selector(self.pause), name: UIApplication.willResignActiveNotification, object: nil)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let available = self.view.safeAreaLayoutGuide.layoutFrame
        let axis: NSLayoutConstraint.Axis = available.width >= 520 && available.height < 500 ? .horizontal : .vertical
        if self.layout.axis != axis {
            self.layout.axis = axis
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.pause()
    }

    private func updateControls(playing: Bool) {
        var config = UIButton.Configuration.tinted()
        config.cornerStyle = .capsule
        let seconds = Int(ceil(self.note.duration))
        let label = playing ? (self.russian ? "Пауза" : "Pause") : (self.russian ? "Смотреть" : "Play")
        config.title = label + String(format: " · %d:%02d", seconds / 60, seconds % 60)
        config.image = UIImage(systemName: playing ? "pause.fill" : "play.fill")
        config.imagePadding = 7
        self.playButton.configuration = config
    }

    @objc private func togglePlayback() {
        if self.player.timeControlStatus == .paused {
            self.player.play()
            self.updateControls(playing: true)
        } else {
            self.pause()
        }
    }

    @objc private func pause() {
        self.player.pause()
        self.updateControls(playing: false)
    }

    @objc private func finished() {
        self.pause()
        self.player.seek(to: .zero)
    }

    @objc private func cancel() {
        self.send = nil
        self.dismiss(animated: true)
    }

    @objc private func confirm() {
        guard let send = self.send else { return }
        self.send = nil
        self.dismiss(animated: true, completion: send)
    }
}

extension ChatControllerImpl: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    var astraCanSendVideoNote: Bool {
        let state = self.presentationInterfaceState
        guard state.subject != .scheduledMessages, state.interfaceState.editMessage == nil,
              state.voiceMessagesAvailable, canSendMessagesToChat(state), let peer = state.renderedPeer?.peer,
              self.chatLocation.peerId != nil, UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            return false
        }
        if let channel = peer as? TelegramChannel {
            return channel.hasBannedPermission(.banSendInstantVideos, ignoreDefault: canBypassRestrictions(chatPresentationInterfaceState: state)) == nil
        } else if let group = peer as? TelegramGroup {
            return !group.hasBannedPermission(.banSendInstantVideos)
        }
        return true
    }

    private var astraVideoNoteRussian: Bool {
        return self.presentationData.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    }

    private func astraVideoNoteAlert(_ text: String) {
        let actions = [TextAlertAction(type: .defaultAction, title: self.presentationData.strings.Common_OK, action: {})]
        self.present(textAlertController(context: self.context, title: nil, text: text, actions: actions), in: .window(.root))
    }

    private func astraCheckVideoNotePermissions() -> Bool {
        if !self.astraCanSendVideoNote {
            self.astraVideoNoteAlert(self.astraVideoNoteRussian ? "В этот чат нельзя отправить кружок." : "You can’t send video notes in this chat.")
            return false
        }
        if self.presentationInterfaceState.slowmodeState != nil {
            self.astraVideoNoteAlert(self.astraVideoNoteRussian ? "В чате включён медленный режим. Попробуйте чуть позже." : "Slow mode is on. Try again shortly.")
            return false
        }
        return true
    }

    func astraPickVideoNote() {
        guard self.astraCheckVideoNotePermissions(), let root = self.view.window?.rootViewController else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.movie"]
        picker.allowsEditing = true
        picker.videoMaximumDuration = AstraVideoNote.limit
        picker.videoQuality = .typeHigh
        picker.delegate = self
        picker.modalPresentationStyle = .fullScreen
        root.present(picker, animated: true)
    }

    public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }

    public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let russian = self.astraVideoNoteRussian
        let failure = russian ? "Не удалось подготовить кружок. Выберите видео длиной от одной секунды." : "Couldn’t prepare this video note. Choose a clip at least one second long."
        guard let url = info[.mediaURL] as? URL, let export = AstraVideoNote.exporter(for: url) else {
            picker.dismiss(animated: true) { [weak self] in self?.astraVideoNoteAlert(failure) }
            return
        }

        // Keep the system picker alive until the export is done. It owns the trimmed movie URL.
        let progress = UIAlertController(title: russian ? "Подготовка кружка…" : "Preparing video note…", message: nil, preferredStyle: .alert)
        var cancelled = false
        progress.addAction(UIAlertAction(title: self.presentationData.strings.Common_Cancel, style: .cancel, handler: { _ in
            cancelled = true
            export.cancelExport()
        }))
        picker.present(progress, animated: true) { [weak self, weak picker] in
            export.exportAsynchronously {
                let note = AstraVideoNote(session: export)
                DispatchQueue.main.async {
                    picker?.presentingViewController?.dismiss(animated: true) {
                        guard let self, !cancelled, self.viewIfLoaded?.window != nil else { return }
                        guard let note else {
                            self.astraVideoNoteAlert(failure)
                            return
                        }
                        guard let root = self.view.window?.rootViewController else { return }
                        let preview = AstraVideoNotePreview(note: note, russian: russian, send: { [weak self] in
                            self?.astraSendVideoNote(note)
                        })
                        let controller = UINavigationController(rootViewController: preview)
                        controller.modalPresentationStyle = .formSheet
                        root.present(controller, animated: true)
                    }
                }
            }
        }
    }

    private func astraSendVideoNote(_ note: AstraVideoNote) {
        guard self.astraCheckVideoNotePermissions() else { return }
        let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
        let resources = self.context.engine.resources
        resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: note.data, synchronous: true)
        var previews: [TelegramMediaImageRepresentation] = []
        if let thumbnail = note.thumbnail {
            let preview = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
            resources.storeResourceData(id: EngineMediaResource.Id(preview.id), data: thumbnail)
            previews.append(TelegramMediaImageRepresentation(dimensions: PixelDimensions(width: 320, height: 320), resource: preview, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false))
        }
        let side = Int32(AstraVideoNote.side)
        let file = TelegramMediaFile(
            fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)),
            partialReference: nil, resource: resource, previewRepresentations: previews, videoThumbnails: [], immediateThumbnailData: nil,
            mimeType: "video/mp4", size: Int64(note.data.count),
            attributes: [
                .FileName(fileName: "video.mp4"),
                .Video(duration: note.duration, size: PixelDimensions(width: side, height: side), flags: [.instantRoundVideo], preloadSize: nil, coverTime: nil, videoCodec: nil)
            ], alternativeRepresentations: []
        )
        let message = EnqueueMessage.message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: self.chatLocation.threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        let item = LegacyAssetPickerEnqueueMessage(message: message, uniqueId: nil, isFile: false)
        self.enqueuePreparedMediaMessages(.single([item]), count: 1, silentPosting: self.presentationInterfaceState.interfaceState.silentPosting, scheduleTime: nil, replyToSubject: nil, parameters: nil)
    }
}
