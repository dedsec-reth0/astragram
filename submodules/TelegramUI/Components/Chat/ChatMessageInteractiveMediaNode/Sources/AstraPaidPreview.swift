import Foundation
import UIKit
import CoreImage
import TinyThumbnail
import TelegramCore
import UIKitRuntimeUtils

/// Only a stripped JPEG from an existing preview, with no reference to a purchasable file.
struct AstraPaidPreview {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let cache: NSCache<NSData, UIImage> = {
        let cache = NSCache<NSData, UIImage>()
        cache.totalCostLimit = 16 * 1024 * 1024
        cache.countLimit = 24
        return cache
    }()

    let image: UIImage
    let size: CGSize
    let duration: Int32?

    init?(_ media: TelegramExtendedMedia) {
        guard case let .preview(dimensions, data?, duration) = media,
              let image = Self.decode(data) else { return nil }
        self.image = image
        self.duration = duration
        if let dimensions, dimensions.width > 0, dimensions.height > 0 {
            self.size = dimensions.cgSize
        } else {
            self.size = image.size
        }
    }

    private static func decode(_ data: Data) -> UIImage? {
        let key = data as NSData
        if let image = cache.object(forKey: key) { return image }
        guard let jpeg = decodeTinyThumbnail(data: data), let source = CIImage(data: jpeg) else { return nil }
        let size = source.extent.size
        guard size.width > 0, size.height > 0 else { return nil }

        // Resample once, keeping the edges intact. The original JPEG is often only 40 px across.
        let scale = 720 / max(size.width, size.height)
        let rect = CGRect(x: 0, y: 0, width: floor(size.width * scale), height: floor(size.height * scale))
        let scaled = source.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [
            kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0
        ])
        guard let rendered = context.createCGImage(scaled, from: rect) else { return nil }
        let image = UIImage(cgImage: rendered)
        cache.setObject(image, forKey: key, cost: rendered.bytesPerRow * rendered.height)
        return image
    }

    func title(russian: Bool) -> String {
        if let duration {
            let time = duration > 0 ? String(format: " · %d:%02d", duration / 60, duration % 60) : ""
            return (russian ? "Превью видео" : "Video preview") + time
        }
        return russian ? "Превью фото" : "Photo preview"
    }
}

final class AstraPaidPreviewViewController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let previews: [AstraPaidPreview]
    private let russian: Bool
    private var index: Int
    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let caption = UILabel()
    private let closeButton = UIButton(type: .system)
    private var fittedSize: CGSize = .zero

    init?(media: [TelegramExtendedMedia], selected: Int, russian: Bool) {
        let items = media.enumerated().compactMap { index, item in
            AstraPaidPreview(item).map { (index, $0) }
        }
        guard let index = items.firstIndex(where: { $0.0 == selected }) else { return nil }
        self.previews = items.map { $0.1 }
        self.index = index
        self.russian = russian
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override var prefersStatusBarHidden: Bool { return true }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .black
        self.scrollView.delegate = self
        self.scrollView.maximumZoomScale = 6
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.showsHorizontalScrollIndicator = false
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.view.addSubview(self.scrollView)
        setLayerDisableScreenshots(self.imageView.layer, true)
        self.scrollView.addSubview(self.imageView)

        self.caption.textColor = .white
        self.caption.font = .preferredFont(forTextStyle: .subheadline)
        self.caption.adjustsFontForContentSizeCategory = true
        self.caption.textAlignment = .center
        self.caption.numberOfLines = 0
        self.view.addSubview(self.caption)

        self.closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        self.closeButton.tintColor = .white
        self.closeButton.backgroundColor = UIColor(white: 0.18, alpha: 0.85)
        self.closeButton.layer.cornerRadius = 22
        self.closeButton.accessibilityLabel = self.russian ? "Закрыть" : "Close"
        self.closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.view.addSubview(self.closeButton)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(self.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        self.scrollView.addGestureRecognizer(doubleTap)
        for direction in [UISwipeGestureRecognizer.Direction.down, .left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(self.swiped(_:)))
            swipe.direction = direction
            swipe.delegate = self
            self.scrollView.addGestureRecognizer(swipe)
        }
        self.showItem()
    }

    private func showItem() {
        let preview = self.previews[self.index]
        self.imageView.image = preview.image
        var title = preview.title(russian: self.russian)
        if self.previews.count > 1 {
            title += "   ·   \(self.index + 1) / \(self.previews.count)"
        }
        let subtitle = self.russian ? "Оригинал доступен после оплаты" : "Original available after payment"
        self.caption.text = title + "\n" + subtitle
        self.fittedSize = .zero
        self.view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = self.view.safeAreaLayoutGuide.layoutFrame
        self.closeButton.frame = CGRect(x: safe.maxX - 56, y: safe.minY + 8, width: 44, height: 44)
        let width = max(1, safe.width - 32)
        let height = min(safe.height * 0.25, self.caption.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        self.caption.frame = CGRect(x: safe.minX + 16, y: safe.maxY - height - 12, width: width, height: height)
        let frame = CGRect(x: safe.minX, y: self.closeButton.frame.maxY + 8, width: safe.width, height: max(1, self.caption.frame.minY - self.closeButton.frame.maxY - 20))
        self.scrollView.frame = frame
        guard frame.width > 0, self.fittedSize != frame.size else { return }
        self.fittedSize = frame.size
        self.scrollView.setZoomScale(1, animated: false)
        let size = self.previews[self.index].size
        let fit = min(frame.width / size.width, frame.height / size.height)
        self.imageView.frame = CGRect(x: 0, y: 0, width: size.width * fit, height: size.height * fit)
        self.scrollView.contentSize = self.imageView.bounds.size
        self.scrollViewDidZoom(self.scrollView)
        self.scrollView.contentOffset = CGPoint(x: -self.scrollView.contentInset.left, y: -self.scrollView.contentInset.top)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { return self.imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let x = max(0, (scrollView.bounds.width - scrollView.contentSize.width) / 2)
        let y = max(0, (scrollView.bounds.height - scrollView.contentSize.height) / 2)
        scrollView.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        scrollView.panGestureRecognizer.isEnabled = scrollView.zoomScale > 1.01
    }

    @objc private func closePressed() {
        self.dismiss(animated: true)
    }

    override func accessibilityPerformEscape() -> Bool {
        self.closePressed()
        return true
    }

    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        if self.scrollView.zoomScale > 1.01 {
            self.scrollView.setZoomScale(1, animated: true)
        } else {
            let point = recognizer.location(in: self.imageView)
            guard self.imageView.bounds.contains(point) else { return }
            let size = CGSize(width: self.scrollView.bounds.width / 3, height: self.scrollView.bounds.height / 3)
            self.scrollView.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return self.scrollView.zoomScale <= 1.01 && !self.scrollView.isZooming
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        if gesture.direction == .down {
            self.closePressed()
            return
        }
        let next = self.index + (gesture.direction == .left ? 1 : -1)
        guard self.previews.indices.contains(next) else { return }
        self.index = next
        self.showItem()
    }
}
