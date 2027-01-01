load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# The plugin store's catalogue and the plugins' JavaScript runtime, as Swift strings: the same files
# astragram/ci/plugin_store.js checks the plugins with.
genrule(
    name = "PluginResources",
    srcs = [
        "//astragram/plugins:plugins.json",
        "//astragram/plugins:runtime/api.js",
        "//astragram/plugins:runtime/strict.js",
    ],
    outs = ["AstraPluginResources.swift"],
    cmd = """
{
    echo 'enum AstraPluginResources {'
    echo 'static let catalog = ##\"\"\"'
    cat $(location //astragram/plugins:plugins.json)
    echo '\"\"\"##'
    echo 'static let api = ##\"\"\"'
    cat $(location //astragram/plugins:runtime/api.js)
    echo '\"\"\"##'
    echo 'static let strict = ##\"\"\"'
    cat $(location //astragram/plugins:runtime/strict.js)
    echo '\"\"\"##'
    echo '}'
} > $@
""",
)

swift_library(
    name = "AstraGramUI",
    module_name = "AstraGramUI",
    srcs = glob([
        "Sources/**/*.swift",
    ]) + [
        ":PluginResources",
    ],
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
        "//submodules/AstraVoice:AstraVoice",
        "//submodules/MediaPlayer:UniversalMediaPlayer",
        "//submodules/Display:Display",
        "//submodules/TelegramCore:TelegramCore",
        "//submodules/BuildConfig:BuildConfig",
        "//submodules/TelegramPresentationData:TelegramPresentationData",
        "//submodules/TelegramUIPreferences:TelegramUIPreferences",
        "//submodules/AccountContext:AccountContext",
        "//submodules/TelegramAudio:TelegramAudio",
        "//submodules/ItemListUI:ItemListUI",
        "//submodules/PresentationDataUtils:PresentationDataUtils",
        "//submodules/TextFormat:TextFormat",
        "//submodules/UndoUI:UndoUI",
        "//submodules/Pasteboard:Pasteboard",
        "//submodules/SaveToCameraRoll:SaveToCameraRoll",
        "//submodules/AppBundle:AppBundle",
        "//submodules/GZip:GZip",
        "//submodules/ComponentFlow:ComponentFlow",
        "//submodules/Components/ViewControllerComponent:ViewControllerComponent",
        "//submodules/Components/SheetComponent:SheetComponent",
        "//submodules/Components/BundleIconComponent:BundleIconComponent",
        "//submodules/Components/BalancedTextComponent:BalancedTextComponent",
        "//submodules/TelegramUI/Components/GlassBarButtonComponent:GlassBarButtonComponent",
        "//submodules/TelegramUI/Components/Gifts/TableComponent:TableComponent",
        "//submodules/TelegramUI/Components/Premium/PremiumDiamondComponent:PremiumDiamondComponent",
        "//submodules/TelegramUI/Components/AvatarComponent:AvatarComponent",
        "//submodules/TelegramUI/Components/AlertComponent",
        "//submodules/TelegramUI/Components/AlertComponent/AlertInputFieldComponent",
        "//submodules/TelegramUI/Components/AlertComponent/AlertTransferHeaderComponent",
        "//submodules/TelegramUI/Components/AlertComponent/AlertMultilineInputFieldComponent",
        "//submodules/TelegramUI/Components/Gifts/GiftItemComponent:GiftItemComponent",
        "//submodules/TelegramUI/Components/Gifts/GiftUnpinScreen:GiftUnpinScreen",
        "//submodules/TelegramUI/Components/Gifts/GiftAnimationComponent:GiftAnimationComponent",
        "//submodules/TelegramUI/Components/ButtonComponent:ButtonComponent",
        "//submodules/Components/MultilineTextComponent:MultilineTextComponent",
        "//submodules/TelegramUI/Components/Wallet/WalletCardComponent",
        "//submodules/TelegramUI/Components/Wallet/WalletGiftStickerMediaComponent",
        "//submodules/TelegramUI/Components/Wallet/WalletSendKeyboardComponent",
        "//submodules/AvatarNode:AvatarNode",
        "//submodules/TelegramUI/Components/Chat/ChatInputDictation",
        "//submodules/TelegramUI/Components/Chat/ChatMessageLocalTranscription",
        "//submodules/TelegramUI/Components/SegmentControlComponent",
        "//submodules/TelegramStringFormatting",
        "//submodules/WalletContext",
        "//submodules/PasscodeCore",
        "//submodules/PasscodeUI",
        "//submodules/ContextUI",
        "//submodules/TelegramUI/Components/EmojiStatusComponent",
        "//submodules/AsyncDisplayKit:AsyncDisplayKit",
        "//submodules/AnimatedStickerNode:AnimatedStickerNode",
        "//submodules/TelegramAnimatedStickerNode:TelegramAnimatedStickerNode",
    ],
    visibility = [
        "//visibility:public",
    ],
)
