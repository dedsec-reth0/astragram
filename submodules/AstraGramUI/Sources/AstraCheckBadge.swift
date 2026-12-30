import Foundation
import UIKit
import Display
import AppBundle
import TelegramCore

/// The colour of a check mark somebody else put beside their name in AstraGram: one Telegram's check mark never has.
public let astraOthersCheckColor = UIColor(rgb: 0x8e5cf7)

private let astraCheckBadgeImages = NSCache<NSString, UIImage>()

/// Telegram's badge shape with an AstraGram sign on it; without a `symbolColor` the sign is cut out of the badge.
public func astraCheckBadgeImage(style: AstraCheckStyle, fillColor: UIColor, symbolColor: UIColor?) -> UIImage? {
    let key = "\(style.rawValue)-\(fillColor.argb)-\(symbolColor?.argb ?? 0)" as NSString
    if let image = astraCheckBadgeImages.object(forKey: key) {
        return image
    }
    guard let background = generateTintedImage(image: UIImage(bundleImageName: "Peer Info/VerifiedIconBackground"), color: fillColor) else {
        return nil
    }
    let symbol = UIImage(systemName: style.symbolName, withConfiguration: UIImage.SymbolConfiguration(pointSize: background.size.height * 0.5, weight: .bold))?.withTintColor(symbolColor ?? .black, renderingMode: .alwaysOriginal)
    let image = UIGraphicsImageRenderer(size: background.size).image { _ in
        background.draw(at: CGPoint())
        if let symbol {
            let scale = min(1.0, background.size.width * 0.56 / max(symbol.size.width, symbol.size.height))
            let size = CGSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
            symbol.draw(in: CGRect(x: (background.size.width - size.width) / 2.0, y: (background.size.height - size.height) / 2.0, width: size.width, height: size.height), blendMode: symbolColor == nil ? .destinationOut : .normal, alpha: 1.0)
        }
    }
    astraCheckBadgeImages.setObject(image, forKey: key)
    return image
}
