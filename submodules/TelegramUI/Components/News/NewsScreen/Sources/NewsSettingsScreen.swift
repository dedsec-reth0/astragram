import Foundation
import UIKit
import Display
import SwiftSignalKit
import ComponentFlow
import AccountContext
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import TranslateUI
import ViewControllerComponent
import ResizableSheetComponent
import MultilineTextComponent
import BundleIconComponent
import GlassBarButtonComponent
import ListSectionComponent
import ListActionItemComponent
import NewsFeedSupport

/// AstraGram: the device's News settings with one account's sources, and the app's translation settings, changed.
func updateNewsFeedSources(context: AccountContext, _ f: @escaping (NewsFeedSourcesSettings) -> NewsFeedSourcesSettings) {
    let key = newsFeedSourcesKey(context: context)
    let _ = updateNewsFeedSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
        var settings = settings
        settings.sources[key] = f(settings.sources[key] ?? .default)
        return settings
    }).startStandalone()
}

/// The folders are an account's own, the settings the device's: an account's sources are kept by its id.
func newsFeedSourcesKey(context: AccountContext) -> String {
    return "\(context.account.peerId.toInt64())"
}

/// What the sheet shows.
private struct NewsSettingsSheetState: Equatable {
    var sources: NewsFeedSourcesSettings
    /// nil until the chats are counted.
    var counts: EngineFeedChannelCounts?
    var folders: [EngineFeedChannelCounts.Folder]
    var translatesPosts: Bool
    var translateTo: String
    var doNotTranslate: [String]
}

private final class NewsSettingsContentComponent: Component {
    typealias EnvironmentType = ViewControllerComponentContainer.Environment

    let context: AccountContext
    let theme: PresentationTheme
    let sheetState: NewsSettingsSheetState
    let setArchiveIncluded: (Bool) -> Void
    let setFolder: (Int32, Bool) -> Void
    let setTranslationOn: (Bool) -> Void
    let openTranslateTo: () -> Void
    let openDoNotTranslate: () -> Void

    init(
        context: AccountContext,
        theme: PresentationTheme,
        sheetState: NewsSettingsSheetState,
        setArchiveIncluded: @escaping (Bool) -> Void,
        setFolder: @escaping (Int32, Bool) -> Void,
        setTranslationOn: @escaping (Bool) -> Void,
        openTranslateTo: @escaping () -> Void,
        openDoNotTranslate: @escaping () -> Void
    ) {
        self.context = context
        self.theme = theme
        self.sheetState = sheetState
        self.setArchiveIncluded = setArchiveIncluded
        self.setFolder = setFolder
        self.setTranslationOn = setTranslationOn
        self.openTranslateTo = openTranslateTo
        self.openDoNotTranslate = openDoNotTranslate
    }

    static func ==(lhs: NewsSettingsContentComponent, rhs: NewsSettingsContentComponent) -> Bool {
        return lhs.context === rhs.context && lhs.theme === rhs.theme && lhs.sheetState == rhs.sheetState
    }

    final class View: UIView {
        private let sourcesSection = ComponentView<Empty>()
        private let translationSection = ComponentView<Empty>()

        func update(component: NewsSettingsContentComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<ViewControllerComponentContainer.Environment>, transition: ComponentTransition) -> CGSize {
            let environment = environment[ViewControllerComponentContainer.Environment.self].value
            let presentationData = component.context.sharedContext.currentPresentationData.with { $0 }
            let strings = environment.strings
            let theme = component.theme
            let sheetState = component.sheetState
            let sideInset: CGFloat = 16.0 + environment.safeInsets.left
            let sectionWidth = availableSize.width - sideInset - 16.0 - environment.safeInsets.right
            let sectionSpacing: CGFloat = 24.0
            let baseFontSize = presentationData.listsFontSize.baseDisplaySize
            let headerFont = Font.regular(presentationData.listsFontSize.itemListBaseHeaderFontSize)

            let sectionText: (String) -> AnyComponent<Empty> = { text in
                return AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: text, font: headerFont, textColor: theme.list.freeTextColor)),
                    maximumNumberOfLines: 0
                ))
            }
            let titleWithSubtitle: (String, String?) -> AnyComponent<Empty> = { title, subtitle in
                var items: [AnyComponentWithIdentity<Empty>] = [AnyComponentWithIdentity(id: 0, component: AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: title, font: Font.regular(baseFontSize), textColor: theme.list.itemPrimaryTextColor)),
                    maximumNumberOfLines: 1
                )))]
                if let subtitle {
                    items.append(AnyComponentWithIdentity(id: 1, component: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(string: subtitle, font: Font.regular(floor(baseFontSize * 14.0 / 17.0)), textColor: theme.list.itemSecondaryTextColor)),
                        maximumNumberOfLines: 1
                    ))))
                }
                return AnyComponent(VStack(items, alignment: .left, spacing: 2.0))
            }

            var contentHeight: CGFloat = 76.0 + 15.0
            let place: (ComponentView<Empty>, AnyComponent<Empty>?) -> Void = { section, sectionComponent in
                guard let sectionComponent else {
                    if let view = section.view, view.superview != nil {
                        view.removeFromSuperview()
                    }
                    return
                }
                section.parentState = state
                let size = section.update(transition: transition, component: sectionComponent, environment: {}, containerSize: CGSize(width: sectionWidth, height: 100000.0))
                let frame = CGRect(origin: CGPoint(x: sideInset, y: contentHeight), size: size)
                if let view = section.view {
                    if view.superview == nil {
                        self.addSubview(view)
                        view.frame = frame
                        transition.animateAlpha(view: view, from: 0.0, to: 1.0)
                    } else {
                        transition.setFrame(view: view, frame: frame)
                    }
                }
                contentHeight += size.height + sectionSpacing
            }

            // Show in News: the archive, then the folders (on: in `folderIds`; none on: every channel).
            var sourcesComponent: AnyComponent<Empty>?
            if let counts = sheetState.counts {
                let sources = sheetState.sources
                var items: [AnyComponentWithIdentity<Empty>] = []
                items.append(AnyComponentWithIdentity(id: "archive", component: AnyComponent(ListActionItemComponent(
                    theme: theme,
                    style: .glass,
                    title: titleWithSubtitle(strings.News_Settings_Added_Archived, strings.News_Settings_ChannelCount(Int32(clamping: counts.archivedChannelCount))),
                    accessory: .toggle(ListActionItemComponent.Toggle(style: .regular, isOn: !sources.excludeArchive, action: { isOn in
                        component.setArchiveIncluded(isOn)
                    })),
                    action: nil
                ))))
                let selected = Set(sources.folderIds)
                for folder in sheetState.folders {
                    items.append(AnyComponentWithIdentity(id: AnyHashable(folder.id), component: AnyComponent(ListActionItemComponent(
                        theme: theme,
                        style: .glass,
                        title: titleWithSubtitle(folder.title.text, strings.News_Settings_ChannelCount(Int32(clamping: folder.channelCount))),
                        accessory: .toggle(ListActionItemComponent.Toggle(style: .regular, isOn: selected.contains(folder.id), action: { isOn in
                            component.setFolder(folder.id, isOn)
                        })),
                        action: nil
                    ))))
                }
                sourcesComponent = AnyComponent(ListSectionComponent(
                    theme: theme,
                    style: .glass,
                    header: sectionText(strings.News_Settings_Sources_Header),
                    footer: sectionText(strings.News_Settings_Sources_Footer),
                    items: items
                ))
            }
            place(self.sourcesSection, sourcesComponent)

            // Translation: its language and exclusions only while on.
            var translationComponent: AnyComponent<Empty>?
            do {
                var items: [AnyComponentWithIdentity<Empty>] = []
                items.append(AnyComponentWithIdentity(id: "translate", component: AnyComponent(ListActionItemComponent(
                    theme: theme,
                    style: .glass,
                    title: titleWithSubtitle(strings.News_Settings_Translation_TranslatePosts, nil),
                    accessory: .toggle(ListActionItemComponent.Toggle(style: .regular, isOn: sheetState.translatesPosts, action: { isOn in
                        component.setTranslationOn(isOn)
                    })),
                    action: nil
                ))))
                if sheetState.translatesPosts {
                    let valueText: (String) -> ListActionItemComponent.Icon = { value in
                        return ListActionItemComponent.Icon(component: AnyComponentWithIdentity(id: 0, component: AnyComponent(MultilineTextComponent(
                            text: .plain(NSAttributedString(string: value, font: Font.regular(baseFontSize), textColor: theme.list.itemSecondaryTextColor)),
                            maximumNumberOfLines: 1
                        ))))
                    }
                    items.append(AnyComponentWithIdentity(id: "translateTo", component: AnyComponent(ListActionItemComponent(
                        theme: theme,
                        style: .glass,
                        title: titleWithSubtitle(strings.News_Translation_TranslateTo_Title, nil),
                        icon: valueText(newsTranslationLanguageName(sheetState.translateTo, strings: strings)),
                        accessory: .arrow,
                        action: { _ in
                            component.openTranslateTo()
                        }
                    ))))
                    items.append(AnyComponentWithIdentity(id: "doNotTranslate", component: AnyComponent(ListActionItemComponent(
                        theme: theme,
                        style: .glass,
                        title: titleWithSubtitle(strings.DoNotTranslate_Title, nil),
                        icon: valueText(sheetState.doNotTranslate.count == 1 ? newsTranslationLanguageName(sheetState.doNotTranslate[0], strings: strings) : sheetState.doNotTranslate.joined(separator: ", ")),
                        accessory: .arrow,
                        action: { _ in
                            component.openDoNotTranslate()
                        }
                    ))))
                }
                translationComponent = AnyComponent(ListSectionComponent(
                    theme: theme,
                    style: .glass,
                    header: sectionText(strings.News_Settings_Translation_Header),
                    footer: sectionText(strings.News_Settings_Translation_Footer),
                    items: items
                ))
            }
            place(self.translationSection, translationComponent)

            contentHeight += environment.safeInsets.bottom
            return CGSize(width: availableSize.width, height: contentHeight)
        }
    }

    func makeView() -> View {
        return View(frame: CGRect())
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<ViewControllerComponentContainer.Environment>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

/// The sheet: follows the saved values; every change is saved on the device at once.
private final class NewsSettingsSheetComponent: Component {
    typealias EnvironmentType = ViewControllerComponentContainer.Environment

    let context: AccountContext
    let openLanguagePicker: (NewsTranslationLanguagePickerMode) -> Void

    init(context: AccountContext, openLanguagePicker: @escaping (NewsTranslationLanguagePickerMode) -> Void) {
        self.context = context
        self.openLanguagePicker = openLanguagePicker
    }

    static func ==(lhs: NewsSettingsSheetComponent, rhs: NewsSettingsSheetComponent) -> Bool {
        return lhs.context === rhs.context
    }

    final class View: UIView {
        private let sheet = ComponentView<(ViewControllerComponentContainer.Environment, ResizableSheetComponentEnvironment)>()
        private let animateOut = ActionSlot<Action<Void>>()
        private var component: NewsSettingsSheetComponent?
        private weak var state: EmptyComponentState?
        private var isDismissing = false

        private var sheetState: NewsSettingsSheetState?
        /// The folders on since the sheet opened: one turned off keeps its row until the sheet closes.
        private var seenFolderIds = Set<Int32>()
        private var dataDisposable: Disposable?

        deinit {
            self.dataDisposable?.dispose()
        }

        private func start(context: AccountContext) {
            let key = newsFeedSourcesKey(context: context)
            let counts: Signal<EngineFeedChannelCounts?, NoError> = .single(nil)
            |> then(context.engine.feed.channelCounts() |> map(Optional.init))
            self.dataDisposable = (combineLatest(queue: .mainQueue(), newsFeedSettingsSignal(context: context), counts)).start(next: { [weak self] settings, counts in
                guard let self else {
                    return
                }
                let sources = settings.feed.sources[key] ?? .default
                self.seenFolderIds.formUnion(sources.folderIds)
                let sheetState = NewsSettingsSheetState(
                    sources: sources,
                    counts: counts,
                    folders: counts.map { newsSettingsFolderRows(folders: $0.folders, selectedIds: Array(self.seenFolderIds)) } ?? [],
                    translatesPosts: settings.feed.translatesPosts,
                    translateTo: newsTranslationTarget(context: context, appSettings: settings.translation),
                    doNotTranslate: newsExcludedTranslationLanguages(context: context, appSettings: settings.translation).sorted()
                )
                guard self.sheetState != sheetState else {
                    return
                }
                let isFirst = self.sheetState == nil
                self.sheetState = sheetState
                if !isFirst {
                    self.state?.updated(transition: .spring(duration: 0.4))
                }
            })
        }

        func update(component: NewsSettingsSheetComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<ViewControllerComponentContainer.Environment>, transition: ComponentTransition) -> CGSize {
            let environmentValue = environment[ViewControllerComponentContainer.Environment.self].value
            let controller = environmentValue.controller
            let theme = environmentValue.theme.withModalBlocksBackground()
            let context = component.context

            let isFirstUpdate = self.component == nil
            self.component = component
            self.state = state
            if isFirstUpdate {
                self.start(context: context)
            }

            let dismiss: (Bool) -> Void = { [weak self] animated in
                guard let self, !self.isDismissing else {
                    return
                }
                self.isDismissing = true
                let performDismiss: () -> Void = {
                    if let controller = controller() as? NewsSettingsScreen {
                        controller.completePendingDismiss()
                        controller.dismiss(animated: false)
                    }
                }
                if animated {
                    self.animateOut.invoke(Action { _ in
                        performDismiss()
                    })
                } else {
                    performDismiss()
                }
            }

            let sheetState = self.sheetState ?? NewsSettingsSheetState(sources: .default, counts: nil, folders: [], translatesPosts: false, translateTo: "en", doNotTranslate: [])
            let sheetSize = self.sheet.update(
                transition: transition,
                component: AnyComponent(ResizableSheetComponent<ViewControllerComponentContainer.Environment>(
                    content: AnyComponent<ViewControllerComponentContainer.Environment>(NewsSettingsContentComponent(
                        context: context,
                        theme: theme,
                        sheetState: sheetState,
                        setArchiveIncluded: { isIncluded in
                            updateNewsFeedSources(context: context, { sources in
                                var sources = sources
                                sources.excludeArchive = !isIncluded
                                return sources
                            })
                        },
                        setFolder: { [weak self] id, isOn in
                            let existing = self?.sheetState?.counts?.folders.map(\.id) ?? [id]
                            updateNewsFeedSources(context: context, { sources in
                                var sources = sources
                                sources.folderIds = newsSettingsFolderSelection(sources.folderIds, folder: id, isOn: isOn, existingFolders: existing)
                                return sources
                            })
                        },
                        setTranslationOn: { isOn in
                            let _ = updateNewsFeedSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                                var settings = settings
                                settings.translatesPosts = isOn
                                return settings
                            }).startStandalone()
                        },
                        openTranslateTo: { [weak self] in
                            guard let self, let sheetState = self.sheetState else {
                                return
                            }
                            self.component?.openLanguagePicker(.translateTo(selected: sheetState.translateTo, picked: { code in
                                let _ = updateTranslationSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                                    return settings.withUpdatedTranslateToLanguage(code)
                                }).startStandalone()
                            }))
                        },
                        openDoNotTranslate: { [weak self] in
                            guard let self, let sheetState = self.sheetState else {
                                return
                            }
                            self.component?.openLanguagePicker(.doNotTranslate(selected: sheetState.doNotTranslate, updated: { selection in
                                let _ = updateTranslationSettingsInteractively(accountManager: context.sharedContext.accountManager, { settings in
                                    return settings.withUpdatedIgnoredLanguages(selection)
                                }).startStandalone()
                            }))
                        }
                    )),
                    titleItem: AnyComponent(MultilineTextComponent(
                        text: .plain(NSAttributedString(
                            string: environmentValue.strings.News_Settings_Title,
                            font: Font.semibold(17.0),
                            textColor: theme.list.itemPrimaryTextColor
                        )),
                        maximumNumberOfLines: 1
                    )),
                    leftItem: AnyComponent(GlassBarButtonComponent(
                        size: CGSize(width: 44.0, height: 44.0),
                        backgroundColor: nil,
                        isDark: theme.overallDarkAppearance,
                        state: .glass,
                        component: AnyComponentWithIdentity(id: "close", component: AnyComponent(BundleIconComponent(
                            name: "Navigation/Close",
                            tintColor: theme.chat.inputPanel.panelControlColor
                        ))),
                        action: { _ in
                            dismiss(true)
                        }
                    )),
                    backgroundColor: .color(theme.list.modalBlocksBackgroundColor),
                    animateOut: self.animateOut
                )),
                environment: {
                    environmentValue
                    ResizableSheetComponentEnvironment(
                        theme: theme,
                        statusBarHeight: environmentValue.statusBarHeight,
                        safeInsets: environmentValue.safeInsets,
                        inputHeight: 0.0,
                        metrics: environmentValue.metrics,
                        deviceMetrics: environmentValue.deviceMetrics,
                        isDisplaying: environmentValue.isVisible,
                        isCentered: environmentValue.presentsFloatingPanels,
                        screenSize: availableSize,
                        regularMetricsSize: nil,
                        dismiss: { animated in
                            dismiss(animated)
                        }
                    )
                },
                forceUpdate: true,
                containerSize: availableSize
            )
            self.sheet.parentState = state
            if let sheetView = self.sheet.view {
                if sheetView.superview == nil {
                    self.addSubview(sheetView)
                }
                transition.setFrame(view: sheetView, frame: CGRect(origin: CGPoint(), size: sheetSize))
            }
            return availableSize
        }
    }

    func makeView() -> View {
        return View(frame: CGRect())
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<ViewControllerComponentContainer.Environment>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

/// AstraGram: News Settings (the gear in the header): the feed's sources and its translation, all of it on the device.
final class NewsSettingsScreen: ViewControllerComponentContainer {
    private var isDismissed = false
    private var dismissCompletion: (() -> Void)?

    init(context: AccountContext, openLanguagePicker: @escaping (NewsTranslationLanguagePickerMode) -> Void) {
        super.init(context: context, component: NewsSettingsSheetComponent(context: context, openLanguagePicker: openLanguagePicker), navigationBarAppearance: .none)

        self.statusBar.statusBarStyle = .Ignore
        // Pushed as a modal sheet, which takes the focus from News: its reads end until the sheet closes.
        self.navigationPresentation = .flatModal
        self.blocksBackgroundWhenInOverlay = true
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        // The sheet's own pan dismisses it, through its close.
        self.view.disablesInteractiveModalDismiss = true
    }

    fileprivate func completePendingDismiss() {
        let dismissCompletion = self.dismissCompletion
        self.dismissCompletion = nil
        dismissCompletion?()
    }

    override func dismiss(completion: (() -> Void)? = nil) {
        if !self.isDismissed {
            self.isDismissed = true
            self.dismissCompletion = completion

            if let view = self.node.hostView.findTaggedView(tag: ResizableSheetComponent<ViewControllerComponentContainer.Environment>.View.Tag()) as? ResizableSheetComponent<ViewControllerComponentContainer.Environment>.View {
                view.dismissAnimated()
            } else {
                self.completePendingDismiss()
                self.dismiss(animated: false)
            }
        }
    }
}
