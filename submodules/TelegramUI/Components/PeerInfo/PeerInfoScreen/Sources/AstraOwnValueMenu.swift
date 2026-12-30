import Foundation
import UIKit
import Display
import AccountContext
import AsyncDisplayKit
import ContextUI
import UndoUI

/// AstraGram: Telegram's menu of the number and the username rows (Edit, Copy) for a value the user added to their own
/// profile. Nothing here looks the value up on Telegram.
func astraOpenOwnValueMenu(context: AccountContext, interaction: PeerInfoInteraction, node: ASDisplayNode, gesture: ContextGesture?, value: String, editTitle: String, copyTitle: String, copiedText: String, tip: (text: String, action: () -> Void)? = nil, edit: @escaping () -> Void) {
    guard let sourceNode = node as? ContextExtractedContentContainingNode, let controller = interaction.getController() else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let items: [ContextMenuItem] = [
        .action(ContextMenuActionItem(text: editTitle, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Edit"), color: theme.contextMenu.primaryColor) }, action: { c, _ in
            c?.dismiss {
                edit()
            }
        })),
        .action(ContextMenuActionItem(text: copyTitle, icon: { theme in generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Copy"), color: theme.contextMenu.primaryColor) }, action: { [weak controller] c, _ in
            c?.dismiss {
                UIPasteboard.general.string = value
                controller?.present(UndoOverlayController(presentationData: presentationData, content: .copy(text: copiedText), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), in: .current)
            }
        }))
    ]
    var actions = ContextController.Items(content: .list(items))
    if let tip {
        actions.tip = .animatedEmoji(text: tip.text, arguments: nil, file: nil, action: tip.action)
    }
    let contextController = makeContextController(presentationData: presentationData, source: .extracted(PeerInfoContextExtractedContentSource(sourceNode: sourceNode)), items: .single(actions), gesture: gesture)
    controller.present(contextController, in: .window(.root))
}
