import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext

/// The size and the place of a photo or clip behind the profile with Plus: dragged and pinched in the profile's own shape.

/// The completion gets the part chosen (nil: the usual one). Not called when it is closed without Done.
func astraPresentPlusCrop(context: AccountContext, media: AstraPlusMedia, completion: @escaping (AstraPlusCrop?) -> Void) {
    guard let presenter = astraTopViewController() else {
        completion(media.crop)
        return
    }
    let controller = AstraPlusCropController(context: context, media: media, completion: completion)
    controller.modalPresentationStyle = .fullScreen
    presenter.present(controller, animated: true)
}

private final class AstraPlusCropController: UIViewController, UIGestureRecognizerDelegate {
    private var media: AstraPlusMedia
    private let completion: (AstraPlusCrop?) -> Void
    private var crop: AstraPlusCrop

    private let stage = UIView()
    private let mediaView = AstraPlusMediaView(frame: CGRect())
    private let avatarView = UIImageView()
    private let titleLabel = UILabel()
    private let hintLabel = UILabel()
    private let slider = UISlider()
    private let cancelButton = UIButton(type: .system)
    private let doneButton = UIButton(type: .system)

    init(context: AccountContext, media: AstraPlusMedia, completion: @escaping (AstraPlusCrop?) -> Void) {
        self.crop = media.crop ?? .standard
        self.media = media
        self.completion = completion

        super.init(nibName: nil, bundle: nil)

        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = AstraStrings(presentationData.strings)
        self.titleLabel.text = strings.plusMediaCrop
        self.hintLabel.text = strings.plusMediaCropHint
        self.slider.accessibilityLabel = strings.plusMediaCropZoom
        self.slider.minimumTrackTintColor = presentationData.theme.list.itemAccentColor
        for (button, title, isProminent) in [(self.cancelButton, presentationData.strings.Common_Cancel, false), (self.doneButton, presentationData.strings.Common_Done, true)] {
            var configuration: UIButton.Configuration
            if #available(iOS 26.0, *) {
                configuration = isProminent ? .prominentGlass() : .glass()
            } else {
                configuration = isProminent ? .filled() : .gray()
                configuration.cornerStyle = .capsule
            }
            configuration.title = title
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = Font.semibold(17.0)
                return attributes
            }
            if isProminent {
                configuration.baseBackgroundColor = presentationData.theme.list.itemCheckColors.fillColor
                configuration.baseForegroundColor = presentationData.theme.list.itemCheckColors.foregroundColor
            } else {
                configuration.baseForegroundColor = .white
            }
            button.configuration = configuration
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        self.overrideUserInterfaceStyle = .dark
        self.view.backgroundColor = .black

        self.stage.clipsToBounds = true
        self.stage.addSubview(self.mediaView)
        self.view.addSubview(self.stage)

        // Where the avatar will stand over the background.
        self.avatarView.image = UIImage(systemName: "person.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34.0, weight: .regular))
        self.avatarView.tintColor = UIColor(white: 1.0, alpha: 0.7)
        self.avatarView.contentMode = .center
        self.avatarView.backgroundColor = UIColor(white: 0.0, alpha: 0.35)
        self.avatarView.layer.borderColor = UIColor(white: 1.0, alpha: 0.5).cgColor
        self.avatarView.layer.borderWidth = 1.0
        self.stage.addSubview(self.avatarView)

        self.titleLabel.font = Font.semibold(17.0)
        self.titleLabel.textColor = .white
        self.titleLabel.textAlignment = .center
        self.view.addSubview(self.titleLabel)

        self.hintLabel.font = Font.regular(14.0)
        self.hintLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        self.hintLabel.textAlignment = .center
        self.hintLabel.numberOfLines = 0
        self.view.addSubview(self.hintLabel)

        self.slider.addTarget(self, action: #selector(self.sliderChanged), for: .valueChanged)
        self.view.addSubview(self.slider)

        self.cancelButton.addTarget(self, action: #selector(self.cancelPressed), for: .touchUpInside)
        self.doneButton.addTarget(self, action: #selector(self.donePressed), for: .touchUpInside)
        self.view.addSubview(self.cancelButton)
        self.view.addSubview(self.doneButton)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(self.panned(_:)))
        pan.delegate = self
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(self.pinched(_:)))
        pinch.delegate = self
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(self.doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        for gesture in [pan, pinch, doubleTap] {
            self.stage.addGestureRecognizer(gesture)
        }

        self.mediaView.contentSizeUpdated = { [weak self] in
            self?.update()
        }
        self.update()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        let bounds = self.view.bounds
        let safe = self.view.safeAreaInsets
        let titleHeight: CGFloat = 44.0
        let buttonHeight: CGFloat = 50.0
        let sideInset: CGFloat = 20.0
        let width = max(1.0, bounds.width - safe.left - safe.right)

        self.titleLabel.frame = CGRect(x: safe.left + sideInset, y: safe.top, width: width - sideInset * 2.0, height: titleHeight)

        let buttonsY = bounds.height - max(safe.bottom, 16.0) - buttonHeight
        let buttonWidth = floor((width - sideInset * 2.0 - 12.0) / 2.0)
        self.cancelButton.frame = CGRect(x: safe.left + sideInset, y: buttonsY, width: buttonWidth, height: buttonHeight)
        self.doneButton.frame = CGRect(x: safe.left + sideInset + buttonWidth + 12.0, y: buttonsY, width: buttonWidth, height: buttonHeight)
        self.slider.frame = CGRect(x: safe.left + sideInset + 8.0, y: buttonsY - 56.0, width: width - sideInset * 2.0 - 16.0, height: 36.0)
        let hintWidth = width - sideInset * 2.0
        let hintHeight = ceil(self.hintLabel.sizeThatFits(CGSize(width: hintWidth, height: 200.0)).height)
        self.hintLabel.frame = CGRect(x: safe.left + sideInset, y: self.slider.frame.minY - 10.0 - hintHeight, width: hintWidth, height: hintHeight)

        // The profile's own shape, smaller only where it does not fit.
        let top = safe.top + titleHeight + 4.0
        let available = CGSize(width: width, height: max(1.0, self.hintLabel.frame.minY - 16.0 - top))
        let profile = AstraPlusSceneView.ownProfile
        let size = profile?.size ?? CGSize(width: width, height: width * 0.95)
        let scale = min(available.width / size.width, available.height / size.height)
        let stageSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        self.stage.frame = CGRect(origin: CGPoint(x: safe.left + floor((width - stageSize.width) / 2.0), y: top + floor((available.height - stageSize.height) / 2.0)), size: stageSize)
        self.mediaView.frame = self.stage.bounds

        if let avatar = profile?.avatar, avatar.width > 1.0 {
            self.avatarView.isHidden = false
            self.avatarView.frame = CGRect(x: avatar.minX * scale, y: avatar.minY * scale, width: avatar.width * scale, height: avatar.height * scale)
            self.avatarView.layer.cornerRadius = avatar.width * scale / 2.0
        } else {
            self.avatarView.isHidden = true
        }
        self.update()
    }

    // MARK: The part that shows

    private var minZoom: CGFloat {
        guard let content = self.mediaView.contentSize else {
            return 1.0
        }
        return astraPlusMinZoom(content: content, in: self.stage.bounds.size)
    }

    private func update() {
        let isReady = self.mediaView.contentSize != nil && self.stage.bounds.width > 1.0
        self.slider.isEnabled = isReady
        if isReady {
            self.crop.zoom = min(AstraPlusCrop.maxZoom, max(Double(self.minZoom), self.crop.zoom))
            if !self.slider.isTracking {
                // Every step of the slider makes the picture larger by the same part of itself.
                let from = log(Double(self.minZoom))
                self.slider.value = Float((log(self.crop.zoom) - from) / (log(AstraPlusCrop.maxZoom) - from))
            }
        }
        self.media.crop = self.crop
        self.mediaView.update(media: self.media)
    }

    /// Zooms with the picture's point under `anchor` staying there, and moves it by `offset`.
    private func change(zoom: Double, anchor: CGPoint, offset: CGPoint) {
        guard let content = self.mediaView.contentSize else {
            return
        }
        let size = self.stage.bounds.size
        let before = astraPlusCropRect(content: content, in: size, crop: self.crop)
        var crop = self.crop
        crop.zoom = min(AstraPlusCrop.maxZoom, max(Double(self.minZoom), zoom))
        let after = astraPlusCropRect(content: content, in: size, crop: crop)
        let ratio = after.width / before.width

        func position(_ start: CGFloat, _ length: CGFloat, _ space: CGFloat, _ current: Double) -> Double {
            let free = space - length
            // As long as the space: any position is the same.
            return abs(free) < 0.5 ? current : min(1.0, max(0.0, Double(start / free)))
        }
        crop.x = position(anchor.x - (anchor.x - before.minX) * ratio + offset.x, after.width, size.width, crop.x)
        crop.y = position(anchor.y - (anchor.y - before.minY) * ratio + offset.y, after.height, size.height, crop.y)
        self.crop = crop
        self.update()
    }

    private var stageCenter: CGPoint {
        return CGPoint(x: self.stage.bounds.midX, y: self.stage.bounds.midY)
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        let offset = gesture.translation(in: self.stage)
        gesture.setTranslation(CGPoint(), in: self.stage)
        self.change(zoom: self.crop.zoom, anchor: self.stageCenter, offset: offset)
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.state == .began || gesture.state == .changed else {
            return
        }
        let scale = Double(gesture.scale)
        gesture.scale = 1.0
        self.change(zoom: self.crop.zoom * scale, anchor: gesture.location(in: self.stage), offset: CGPoint())
    }

    @objc private func sliderChanged() {
        let from = log(Double(self.minZoom))
        self.change(zoom: exp(from + Double(self.slider.value) * (log(AstraPlusCrop.maxZoom) - from)), anchor: self.stageCenter, offset: CGPoint())
    }

    @objc private func doubleTapped() {
        self.crop = .standard
        AstraHaptics.toggle()
        self.update()
    }

    @objc private func cancelPressed() {
        self.dismiss(animated: true)
    }

    @objc private func donePressed() {
        // As the server keeps it, so that what comes back is equal.
        let value = self.crop.thousandths
        let crop = AstraPlusCrop(thousandths: value.zoom, value.x, value.y)
        self.completion(crop == .standard ? nil : crop)
        self.dismiss(animated: true)
    }
}
