import Foundation
import UIKit
import Photos
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AppBundle
import ContextUI
import ItemListUI

/// The choices of one part of the Plus look, as Telegram's own menu out of the row.

/// One line of the menu.
struct AstraPlusMenuChoice {
    let title: String
    let isSelected: Bool
    let icon: (PresentationTheme) -> UIImage?
    let action: () -> Void
}

private final class AstraPlusMenuSource: ContextReferenceContentSource {
    private weak var sourceView: UIView?

    init(sourceView: UIView) {
        self.sourceView = sourceView
    }

    func transitionInfo() -> ContextControllerReferenceViewInfo? {
        guard let sourceView = self.sourceView else {
            return nil
        }
        return ContextControllerReferenceViewInfo(referenceView: sourceView, contentAreaInScreenSpace: mainWindowScreenBounds, insets: UIEdgeInsets(top: -4.0, left: 0.0, bottom: -4.0, right: 0.0))
    }
}

/// `groups` stand apart by separators.
func astraPresentPlusMenu(context: AccountContext, from row: ItemListDisclosureItemNode, groups: [[AstraPlusMenuChoice]]) {
    var items: [ContextMenuItem] = []
    for group in groups where !group.isEmpty {
        if !items.isEmpty {
            items.append(.separator)
        }
        for choice in group {
            items.append(.action(ContextMenuActionItem(text: choice.title, icon: choice.icon, action: { _, f in
                f(.default)
                choice.action()
            }, accessibilityIsSelected: choice.isSelected)))
        }
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let controller = makeContextController(presentationData: presentationData, source: .reference(AstraPlusMenuSource(sourceView: row.labelNode.view)), items: .single(ContextController.Items(content: .list(items))), gesture: nil)
    row.updateHasContextMenu(hasContextMenu: true)
    controller.dismissed = { [weak row] in
        row?.updateHasContextMenu(hasContextMenu: false)
    }
    context.sharedContext.mainWindow?.presentInGlobalOverlay(controller)
}

// MARK: - Icons

func astraPlusMenuIcon(_ name: String) -> (PresentationTheme) -> UIImage? {
    return { theme in
        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/\(name)"), color: theme.contextMenu.primaryColor)
    }
}

func astraPlusMenuCheck(_ isSelected: Bool) -> (PresentationTheme) -> UIImage? {
    return isSelected ? astraPlusMenuIcon("Check") : { _ in return nil }
}

/// A sample of the choice, in a ring when it is the one worn (as Telegram marks a chosen colour).
private func astraPlusSample(isSelected: Bool, draw: @escaping (CGContext, CGRect) -> Void) -> (PresentationTheme) -> UIImage? {
    return { theme in
        let size = CGSize(width: 26.0, height: 26.0)
        return UIGraphicsImageRenderer(size: size).image { renderer in
            let context = renderer.cgContext
            let bounds = CGRect(origin: CGPoint(), size: size)
            if isSelected {
                context.setStrokeColor(theme.contextMenu.primaryColor.cgColor)
                context.setLineWidth(2.0)
                context.strokeEllipse(in: bounds.insetBy(dx: 1.0, dy: 1.0))
            }
            draw(context, bounds.insetBy(dx: isSelected ? 4.0 : 2.0, dy: isSelected ? 4.0 : 2.0))
        }
    }
}

func astraPlusColorSample(_ colors: [UIColor], isSelected: Bool) -> (PresentationTheme) -> UIImage? {
    return astraPlusSample(isSelected: isSelected, draw: { context, rect in
        context.addEllipse(in: rect)
        context.clip()
        let colors = colors.count == 1 ? colors + colors : colors
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map { $0.cgColor } as CFArray, locations: nil) {
            context.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    })
}

func astraPlusFrameSample(_ style: AstraPlusFrame, isSelected: Bool) -> (PresentationTheme) -> UIImage? {
    return astraPlusSample(isSelected: isSelected, draw: { context, rect in
        let colors = astraPlusFrameColors(style)
        let steps = 72
        let radius = rect.width / 2.0 - 1.75
        context.setLineWidth(3.5)
        for step in 0 ..< steps {
            let position = CGFloat(step) / CGFloat(steps) * CGFloat(colors.count - 1)
            let index = min(colors.count - 2, Int(position))
            let angle = CGFloat(step) / CGFloat(steps) * 2.0 * .pi - .pi / 2.0
            context.setStrokeColor(colors[index].mixedWith(colors[index + 1], alpha: position - CGFloat(index)).cgColor)
            // A little over the next one, so that no gaps show.
            context.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius, startAngle: angle, endAngle: angle + 2.0 * .pi / CGFloat(steps) * (style == .comet ? 1.0 : 1.3), clockwise: false)
            context.strokePath()
        }
    })
}

func astraPlusEffectSample(_ effect: AstraScreenEffect, isSelected: Bool) -> (PresentationTheme) -> UIImage? {
    let image: CGImage?
    let color: UIColor
    switch effect {
    case .sakura:
        image = AstraParticleImages.petal
        color = UIColor(rgb: 0xFF9EBB)
    case .leaves:
        image = AstraParticleImages.leaf
        color = UIColor(rgb: 0xE5622A)
    case .stars:
        image = AstraParticleImages.sparkle
        color = UIColor(rgb: 0xF2B93B)
    case .hearts:
        image = AstraParticleImages.heart
        color = UIColor(rgb: 0xFF4F81)
    case .fireflies:
        image = AstraParticleImages.glow
        color = UIColor(rgb: 0xE8B62E)
    default:
        image = AstraParticleImages.crystal
        color = UIColor(rgb: 0x6CB4F5)
    }
    return astraPlusSample(isSelected: isSelected, draw: { _, rect in
        guard let image, let tinted = generateTintedImage(image: UIImage(cgImage: image), color: color) else {
            return
        }
        let scale = min(rect.width / tinted.size.width, rect.height / tinted.size.height)
        let size = CGSize(width: tinted.size.width * scale, height: tinted.size.height * scale)
        tinted.draw(in: CGRect(x: rect.midX - size.width / 2.0, y: rect.midY - size.height / 2.0, width: size.width, height: size.height))
    })
}

// MARK: - A colour of one's own

private final class AstraPlusColorPicker: UIColorPickerViewController, UIColorPickerViewControllerDelegate {
    var changed: ((UInt32) -> Void)?
    var finished: (() -> Void)?

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: nil) else {
            return
        }
        // A wide-gamut colour goes past 0 ... 1.
        func part(_ value: CGFloat) -> UInt32 {
            return UInt32(max(0.0, min(255.0, (value * 255.0).rounded())))
        }
        self.changed?(part(red) << 16 | part(green) << 8 | part(blue))
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        self.finished?()
        self.finished = nil
    }
}

/// `changed` with every colour tried; `finished` once the picker is closed.
func astraPickPlusColor(context: AccountContext, title: String, current: UInt32?, changed: @escaping (UInt32) -> Void, finished: @escaping () -> Void) {
    let picker = AstraPlusColorPicker()
    picker.title = title
    picker.supportsAlpha = false
    if let current {
        picker.selectedColor = UIColor(rgb: current)
    }
    picker.overrideUserInterfaceStyle = context.sharedContext.currentPresentationData.with({ $0 }).theme.overallDarkAppearance ? .dark : .light
    picker.changed = changed
    picker.finished = finished
    picker.delegate = picker
    if let sheet = picker.sheetPresentationController {
        // Half the screen: the profile above shows the colour at once.
        sheet.detents = [.medium(), .large()]
        sheet.largestUndimmedDetentIdentifier = .medium
    }
    astraTopViewController()?.present(picker, animated: true)
}

/// Two light colours for a name made of the one picked: a darker one would not show on a dark background.
func astraPlusOwnNameColors(_ color: UInt32) -> [Int32] {
    var hue: CGFloat = 0.0
    var saturation: CGFloat = 0.0
    var brightness: CGFloat = 0.0
    UIColor(rgb: color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
    let first = UIColor(hue: hue, saturation: min(saturation, 0.72), brightness: max(brightness, 0.92), alpha: 1.0)
    let second = UIColor(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1.0), saturation: min(saturation, 0.6), brightness: 1.0, alpha: 1.0)
    return [first, second].map { Int32(bitPattern: $0.rgb) }
}

// MARK: - A photo, GIF or video

/// Telegram's own picker. The completion gets what was tapped, already on the device.
func astraPickPlusMedia(context: AccountContext, completion: @escaping (PHAsset) -> Void) {
    var dismiss: (() -> Void)?
    let isDark = context.sharedContext.currentPresentationData.with { $0 }.theme.overallDarkAppearance
    let controller = context.sharedContext.makeStoryMediaPickerScreen(context: context, isDark: isDark, forCollage: false, selectionLimit: nil, getSourceRect: {
        // For an iPad, where the picker stands over this point.
        return CGRect(x: mainWindowScreenBounds.midX, y: mainWindowScreenBounds.maxY - 60.0, width: 1.0, height: 1.0)
    }, completion: { result, _, _, _, _, finished in
        finished()
        guard let asset = result as? PHAsset else {
            return
        }
        dismiss?()
        completion(asset)
    }, multipleCompletion: { _, _ in
    }, dismissed: {
    }, groupsPresented: {
    })
    dismiss = { [weak controller] in
        controller?.dismiss(animated: true)
    }
    (context.sharedContext.mainWindow?.viewController as? NavigationController)?.pushViewController(controller)
}
