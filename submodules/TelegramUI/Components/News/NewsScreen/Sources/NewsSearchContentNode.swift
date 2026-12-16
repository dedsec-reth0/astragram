import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import SearchUI
import CoreList
import CoreListComponentHost
import NewsFeedSupport

/// Search only the loaded subscription feed, using its current membership and privacy filters.
final class NewsSearchContentNode: SearchDisplayControllerContentNode {
    private let added: NewsAddedFeedBinding
    private var presentationData: PresentationData
    private let itemEnvironment: (NewsFeedListView) -> NewsFeedItemEnvironment?
    private let listView = NewsFeedListView()

    private var query = ""
    private var validLayout: (layout: ContainerViewLayout, navigationBarHeight: CGFloat)?

    override var isSearching: Signal<Bool, NoError> {
        return .single(false)
    }

    init(added: NewsAddedFeedBinding, presentationData: PresentationData, itemEnvironment: @escaping (NewsFeedListView) -> NewsFeedItemEnvironment?) {
        self.added = added
        self.presentationData = presentationData
        self.itemEnvironment = itemEnvironment

        super.init()

        self.listView.reduceMotion = presentationData.reduceMotion
        self.view.addSubview(self.listView)
        self.listView.onWillBeginDragging = { [weak self] in
            self?.dismissInput?()
        }
    }

    override func updatePresentationData(_ presentationData: PresentationData) {
        self.presentationData = presentationData
        self.listView.reduceMotion = presentationData.reduceMotion
        self.updateResults(scrollToTop: false)
    }

    override func searchTextUpdated(text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query != self.query else {
            return
        }
        self.query = query
        self.updateResults(scrollToTop: true)
    }

    func feedUpdated() {
        self.updateResults(scrollToTop: false)
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, navigationBarHeight: CGFloat, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, navigationBarHeight: navigationBarHeight, transition: transition)
        self.validLayout = (layout, navigationBarHeight)
        transition.updateFrame(view: self.listView, frame: CGRect(origin: CGPoint(), size: layout.size))
        self.updateResults(scrollToTop: false, transition: CoreListTransition(transition))
    }

    override func scrollToTop() {
        self.listView.scrollToTop()
    }

    /// Show more on one of the results: the rows are laid out again on `transition`, the window first widened by the
    /// post's growth so the rows under it slide down (`NewsFeedListView.prepareHeightChange`).
    func textExpansionChanged(identity: AnyHashable, expands: Bool, transition: CoreListTransition) {
        if expands, let growth = self.listView.postRow(identity: identity)?.textExpansionGrowth {
            self.listView.prepareHeightChange(travel: growth, preloadsRows: false, duration: transition.duration)
        }
        self.updateResults(scrollToTop: false, transition: transition)
    }

    private func updateResults(scrollToTop: Bool, transition: CoreListTransition = .immediate) {
        guard let (layout, navigationBarHeight) = self.validLayout else {
            return
        }
        let insets = UIEdgeInsets(top: navigationBarHeight, left: layout.safeInsets.left, bottom: layout.insets(options: [.input]).bottom, right: layout.safeInsets.right)
        let theme = self.presentationData.theme
        let strings = self.presentationData.strings

        var items: [CoreListComponentItem] = []
        if !self.query.isEmpty, let state = self.added.state, let environment = self.itemEnvironment(self.listView) {
            let messages = self.added.messages
            var usedIdentities = Set<AnyHashable>()
            for entry in newsResolvedEntries(state.entries, availableMessageIds: Set(messages.keys)) {
                let matches = entry.messageIds.contains { id in
                    guard let message = messages[id] else { return false }
                    return message.text.localizedCaseInsensitiveContains(self.query) ||
                        (message.peers[entry.peerId] as? TelegramChannel)?.title.localizedCaseInsensitiveContains(self.query) == true
                }
                if matches, let item = newsPostItem(entry: entry, messages: messages, environment: environment), usedIdentities.insert(item.identity).inserted {
                    items.append(item)
                }
            }
            if items.isEmpty && !state.isLoadingInitial {
                items.append(newsStatusItem(theme: theme, text: strings.ChatList_Search_NoResults, actionTitle: nil, action: nil))
            }
        }
        let scrollTo = scrollToTop && !items.isEmpty ? CoreListScrollTarget(index: 0, pointOffset: 0.0) : nil
        self.listView.update(size: layout.size, insets: insets, items: items, scrollTo: scrollTo, anchorMode: .automatic, transition: transition)
    }
}
