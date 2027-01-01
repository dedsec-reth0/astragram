import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramAudio
import TelegramPresentationData

/// The soundpad over a call: a tap on a button plays its sound to everyone in the call. Always dark, as calls are.
/// A sheet of UIKit's: it shows over the call's own screens.
public final class AstraSoundpadController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout {
    private let strings: AstraStrings
    private let cancelTitle: String
    private let isMuted: Signal<Bool, NoError>
    private let ended: Signal<Bool, NoError>
    private let preview: AstraSoundpadPreview?
    private var isMutedDisposable: Disposable?
    private var endedDisposable: Disposable?

    private var sounds: [AstraSound]
    private var isMutedValue = false
    private var playing: (source: AstraSound.Source, startTime: Double)?
    private var playingTimer: Foundation.Timer?

    private let hintLabel = UILabel()
    private let collectionView: UICollectionView
    private let volumeSlider = UISlider()

    /// `ended` turns true when the call is over: the sound stops and the panel closes. `previewAudioSession`: there is no
    /// call, the user listens to the sounds alone.
    public init(strings: PresentationStrings, isMuted: Signal<Bool, NoError>, ended: Signal<Bool, NoError>, previewAudioSession: ManagedAudioSession? = nil) {
        self.strings = AstraStrings(strings)
        self.cancelTitle = strings.Common_Cancel
        self.isMuted = isMuted
        self.ended = ended
        self.preview = previewAudioSession.map { AstraSoundpadPreview(audioSession: $0) }
        self.sounds = AstraSoundpad.sounds(isRussian: self.strings.isRussian)
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10.0
        layout.minimumLineSpacing = 10.0
        layout.sectionInset = UIEdgeInsets(top: 4.0, left: 16.0, bottom: 16.0, right: 16.0)
        self.collectionView = UICollectionView(frame: CGRect(), collectionViewLayout: layout)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.isMutedDisposable?.dispose()
        self.endedDisposable?.dispose()
        self.playingTimer?.invalidate()
    }

    /// Wraps the controller in a navigation controller, ready to present.
    public func wrapped() -> UIViewController {
        let navigationController = UINavigationController(rootViewController: self)
        navigationController.overrideUserInterfaceStyle = .dark
        if let sheet = navigationController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        return navigationController
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.strings.soundpad
        self.view.backgroundColor = UIColor(white: 0.11, alpha: 1.0)
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction(handler: { [weak self] _ in
            self?.dismiss(animated: true)
        }))

        self.hintLabel.font = Font.regular(14.0)
        self.hintLabel.textAlignment = .center
        self.hintLabel.numberOfLines = 0

        self.collectionView.backgroundColor = .clear
        self.collectionView.alwaysBounceVertical = true
        self.collectionView.delaysContentTouches = false
        self.collectionView.dataSource = self
        self.collectionView.delegate = self
        self.collectionView.register(AstraSoundCell.self, forCellWithReuseIdentifier: "sound")

        self.volumeSlider.value = AstraSoundpad.volume
        self.volumeSlider.minimumTrackTintColor = .white
        self.volumeSlider.minimumValueImage = UIImage(systemName: "speaker.fill")
        self.volumeSlider.maximumValueImage = UIImage(systemName: "speaker.wave.3.fill")
        self.volumeSlider.tintColor = UIColor(white: 1.0, alpha: 0.6)
        self.volumeSlider.accessibilityLabel = self.strings.soundpadVolume
        self.volumeSlider.addAction(UIAction(handler: { [weak self] _ in
            guard let self else {
                return
            }
            AstraSoundpad.volume = self.volumeSlider.value
            self.preview?.setVolume(self.volumeSlider.value)
        }), for: .valueChanged)

        for view in [self.hintLabel, self.collectionView, self.volumeSlider] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(view)
        }
        let guide = self.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            self.hintLabel.topAnchor.constraint(equalTo: guide.topAnchor, constant: 4.0),
            self.hintLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 24.0),
            self.hintLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -24.0),
            self.collectionView.topAnchor.constraint(equalTo: self.hintLabel.bottomAnchor, constant: 10.0),
            self.collectionView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            self.collectionView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            self.volumeSlider.topAnchor.constraint(equalTo: self.collectionView.bottomAnchor, constant: 8.0),
            self.volumeSlider.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 24.0),
            self.volumeSlider.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -24.0),
            self.volumeSlider.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12.0)
        ])
        self.updateHint()

        self.isMutedDisposable = (self.isMuted
        |> deliverOnMainQueue).startStrict(next: { [weak self] isMuted in
            guard let self, self.isMutedValue != isMuted else {
                return
            }
            self.isMutedValue = isMuted
            if isMuted {
                // A muted call sends nothing: the user alone would hear the rest.
                self.stopPlaying()
            }
            self.updateHint()
            self.collectionView.reloadData()
        })
        self.endedDisposable = (self.ended
        |> filter { $0 }
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] _ in
            guard let self else {
                return
            }
            self.stopPlaying()
            self.presentingViewController?.dismiss(animated: true)
        })
    }

    private func updateHint() {
        if self.isMutedValue {
            self.hintLabel.text = self.strings.soundpadMuted
            self.hintLabel.textColor = UIColor(rgb: 0xff9f0a)
        } else {
            let hasOwn = self.sounds.contains(where: { $0.isOwn })
            if self.preview != nil {
                self.hintLabel.text = hasOwn ? self.strings.soundpadPreviewHint : self.strings.soundpadPreviewHintOwn
            } else {
                self.hintLabel.text = hasOwn ? self.strings.soundpadHint : self.strings.soundpadHintOwn
            }
            self.hintLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        }
    }

    private func reloadSounds() {
        self.sounds = AstraSoundpad.sounds(isRussian: self.strings.isRussian)
        self.updateHint()
        self.collectionView.reloadData()
    }

    // MARK: Playback

    private func stopPlaying() {
        AstraSoundpad.stop()
        self.preview?.stop()
        self.setPlaying(nil)
    }

    private func setPlaying(_ sound: AstraSound?) {
        self.playingTimer?.invalidate()
        self.playingTimer = nil
        self.playing = nil
        if let sound {
            self.playing = (sound.source, CACurrentMediaTime())
            self.playingTimer = Foundation.Timer.scheduledTimer(withTimeInterval: sound.duration, repeats: false, block: { [weak self] _ in
                self?.setPlaying(nil)
            })
        }
        for cell in self.collectionView.visibleCells {
            if let cell = cell as? AstraSoundCell, let indexPath = self.collectionView.indexPath(for: cell), indexPath.item < self.sounds.count {
                self.updateCell(cell, sound: self.sounds[indexPath.item])
            }
        }
    }

    private func updateCell(_ cell: AstraSoundCell, sound: AstraSound) {
        var elapsed: Double?
        if let playing = self.playing, playing.source == sound.source {
            elapsed = CACurrentMediaTime() - playing.startTime
        }
        cell.update(sound: sound, isEnabled: !self.isMutedValue, elapsed: elapsed)
    }

    // MARK: Collection

    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.sounds.count
    }

    public func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "sound", for: indexPath)
        if let cell = cell as? AstraSoundCell {
            self.updateCell(cell, sound: self.sounds[indexPath.item])
        }
        return cell
    }

    public func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = collectionView.bounds.width - 16.0 * 2.0
        let columns = max(3.0, floor((width + 10.0) / 130.0))
        return CGSize(width: max(1.0, floor((width - 10.0 * (columns - 1.0)) / columns)), height: 88.0)
    }

    override public func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        self.collectionView.collectionViewLayout.invalidateLayout()
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard !self.isMutedValue, indexPath.item < self.sounds.count else {
            return
        }
        let sound = self.sounds[indexPath.item]
        AstraHaptics.toggle()
        // A second tap stops it.
        if let playing = self.playing, playing.source == sound.source {
            self.stopPlaying()
            return
        }
        AstraSoundpad.play(sound, preview: self.preview, started: { [weak self] started in
            guard let self else {
                return
            }
            self.setPlaying(started ? sound : nil)
            if !started {
                AstraHaptics.warning()
            }
        })
    }

    public func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard indexPath.item < self.sounds.count, self.sounds[indexPath.item].isOwn else {
            return nil
        }
        let sound = self.sounds[indexPath.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: { [weak self] _ in
            guard let self else {
                return nil
            }
            return UIMenu(children: [
                UIAction(title: self.strings.soundpadRename, image: UIImage(systemName: "pencil"), handler: { [weak self] _ in
                    self?.rename(sound)
                }),
                UIAction(title: self.strings.soundpadDelete, image: UIImage(systemName: "trash"), attributes: .destructive, handler: { [weak self] _ in
                    guard let self else {
                        return
                    }
                    if let playing = self.playing, playing.source == sound.source {
                        self.stopPlaying()
                    }
                    AstraSoundpad.delete(sound)
                    self.reloadSounds()
                })
            ])
        })
    }

    private func rename(_ sound: AstraSound) {
        let alert = astraSoundNameAlert(strings: self.strings, cancelTitle: self.cancelTitle, value: sound.emoji + " " + sound.name, completion: { [weak self] name in
            AstraSoundpad.rename(sound, name: name)
            self?.reloadSounds()
        })
        alert.overrideUserInterfaceStyle = .dark
        self.present(alert, animated: true)
    }
}

/// Asks for the name of a sound; `completion` gets it unless the user cancels or leaves it empty.
public func astraSoundNameAlert(strings: AstraStrings, cancelTitle: String, value: String, completion: @escaping (String) -> Void) -> UIAlertController {
    let alert = UIAlertController(title: strings.soundpadName, message: strings.soundpadNameHint, preferredStyle: .alert)
    alert.addTextField(configurationHandler: { field in
        field.text = value
        field.placeholder = strings.soundpadNamePlaceholder
        field.clearButtonMode = .whileEditing
        field.autocapitalizationType = .sentences
    })
    alert.addAction(UIAlertAction(title: cancelTitle, style: .cancel))
    alert.addAction(UIAlertAction(title: strings.soundpadSave, style: .default, handler: { [weak alert] _ in
        let name = String((alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        if !name.isEmpty {
            completion(name)
        }
    }))
    return alert
}

private final class AstraSoundCell: UICollectionViewCell {
    private let progressView = UIView()
    private let emojiLabel = UILabel()
    private let nameLabel = UILabel()
    private var progress: (elapsed: Double, duration: Double)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.contentView.backgroundColor = UIColor(white: 1.0, alpha: 0.1)
        self.contentView.layer.cornerRadius = 20.0
        self.contentView.layer.cornerCurve = .continuous
        self.contentView.clipsToBounds = true

        self.progressView.backgroundColor = UIColor(white: 1.0, alpha: 0.25)
        self.progressView.layer.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        self.progressView.isHidden = true
        self.contentView.addSubview(self.progressView)

        self.emojiLabel.font = UIFont.systemFont(ofSize: 32.0)
        self.emojiLabel.textAlignment = .center
        self.contentView.addSubview(self.emojiLabel)

        self.nameLabel.font = Font.medium(13.0)
        self.nameLabel.textColor = .white
        self.nameLabel.textAlignment = .center
        self.nameLabel.adjustsFontSizeToFitWidth = true
        self.nameLabel.minimumScaleFactor = 0.8
        self.contentView.addSubview(self.nameLabel)

        self.isAccessibilityElement = true
        self.accessibilityTraits = .button
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.94, y: 0.94) : .identity
            })
        }
    }

    func update(sound: AstraSound, isEnabled: Bool, elapsed: Double?) {
        self.emojiLabel.text = sound.emoji
        self.nameLabel.text = sound.name
        self.contentView.alpha = isEnabled ? 1.0 : 0.4
        self.accessibilityLabel = sound.name.isEmpty ? sound.emoji : sound.name
        self.accessibilityTraits = isEnabled ? (elapsed != nil ? [.button, .selected] : .button) : [.button, .notEnabled]
        self.progress = elapsed.map { ($0, sound.duration) }
        self.progressView.layer.removeAllAnimations()
        self.progressView.isHidden = elapsed == nil
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.contentView.bounds.size
        self.emojiLabel.frame = CGRect(x: 0.0, y: 12.0, width: size.width, height: 40.0)
        self.nameLabel.frame = CGRect(x: 6.0, y: 58.0, width: max(0.0, size.width - 12.0), height: 18.0)
        self.progressView.bounds = CGRect(origin: CGPoint(), size: size)
        self.progressView.layer.position = CGPoint(x: 0.0, y: size.height * 0.5)

        if let progress = self.progress, progress.duration > 0.0 {
            self.progress = nil
            let animation = CABasicAnimation(keyPath: "transform.scale.x")
            animation.fromValue = min(1.0, progress.elapsed / progress.duration)
            animation.toValue = 1.0
            animation.duration = max(0.01, progress.duration - progress.elapsed)
            self.progressView.layer.add(animation, forKey: "progress")
        }
    }
}
