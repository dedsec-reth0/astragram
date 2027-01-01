import Foundation
import CryptoKit
import JavaScriptCore
import UIKit
import Postbox
import SwiftSignalKit
import TelegramCore

/// What a plugin asks to see (`@permissions` in its header). The app calls only the hooks a plugin asked for.
public enum AstraPluginPermission: String, CaseIterable, Codable {
    /// The text after the plugin's own commands.
    case commands
    /// Every message the user sends: may change it or stop it.
    case outgoing
    /// Other people's messages in open chats: may hide them.
    case incoming
}

/// An installed AstraGram plugin.
public struct AstraPluginInfo: Equatable {
    public let id: String
    public let name: String
    public let nameEn: String
    public let version: String
    public let author: String
    public let description: String
    public let descriptionEn: String
    /// The store category (`@category`), empty without one.
    public let category: String
    /// Nil when the header has no `@permissions`: such a plugin (from a file, made before they existed) may use every hook.
    public let permissions: Set<AstraPluginPermission>?
    /// SHA-256 of the source: what tells a plugin checked for the store from another with the same id.
    public let sourceHash: String
    public let isEnabled: Bool
    /// The error of the last load, if the plugin failed to load.
    public let error: String?

    init(id: String, header: [String: String], source: String, isEnabled: Bool, error: String?) {
        self.id = id
        self.name = header["name"] ?? id
        self.nameEn = header["name:en"] ?? self.name
        self.version = header["version"] ?? ""
        self.author = header["author"] ?? ""
        self.description = header["description"] ?? ""
        self.descriptionEn = header["description:en"] ?? self.description
        self.category = header["category"] ?? ""
        self.permissions = AstraPluginManager.permissions(in: header)
        self.sourceHash = AstraPluginManager.hash(of: source)
        self.isEnabled = isEnabled
        self.error = error
    }

    public func title(russian: Bool) -> String {
        return russian ? self.name : self.nameEn
    }

    public func details(russian: Bool) -> String {
        return russian ? self.description : self.descriptionEn
    }
}

/// A command of an enabled plugin, for the list shown after "." in the message field.
public struct AstraPluginCommand: Equatable {
    /// Without the dot.
    public let name: String
    public let plugin: AstraPluginInfo
    /// The example the plugin's `@usage` lines give for this command, empty without one.
    let example: String
    let exampleEn: String

    public func hint(russian: Bool) -> String {
        let example = russian ? self.example : self.exampleEn
        return example.isEmpty ? self.plugin.title(russian: russian) : example
    }
}

/// Runs AstraGram plugins: JavaScript files executed with JavaScriptCore (sideloaded apps cannot load native code).
///
/// A plugin is a `.js` file. Its header comments describe it:
///
///     // @id      reverse
///     // @name    Reverse
///     // @version 1.0
///     // @author  you
///     // @description Reverses messages sent with .rev
///     // @permissions commands
///
/// and its code fills the `plugin` object:
///
///     plugin.commands.rev = function (args, chat) { return args.split("").reverse().join("") }
///     plugin.onOutgoing = function (text, chat) { return text }          // the text to send (null: send nothing)
///     plugin.shouldHide = function (message) { return false }            // hide an incoming message
///
/// `chat` and `message` are plain objects (`chat.id`; `message.text`, `message.chatId`, `message.authorId`,
/// `message.id`). Plugins can call `astra.log(text)`, `astra.storage.get(key)` / `astra.storage.set(key, value)` (kept per
/// plugin), `astra.notify(text)` (a window only the user sees, during a command) and read `astra.version`.
///
/// A plugin that declares `@permissions` runs in strict mode: only the hooks it asked for are called, and it cannot make
/// code from text (`runtime/strict.js`). Every plugin of the store does (`AstraPluginStore`).
public final class AstraPluginManager {
    public static let shared = AstraPluginManager()

    private final class LoadedPlugin {
        let id: String
        let context: JSContext
        let plugin: JSValue
        let permissions: Set<AstraPluginPermission>

        init(id: String, context: JSContext, plugin: JSValue, permissions: Set<AstraPluginPermission>) {
            self.id = id
            self.permissions = permissions
            self.context = context
            self.plugin = plugin
        }
    }

    private let lock = NSRecursiveLock()
    private var loaded: [LoadedPlugin] = []
    private var infos: [AstraPluginInfo] = []
    /// The names of the enabled plugins' commands, without the dot. Under `lock`.
    private var commandNames = Set<String>()
    private let infosPromise = ValuePromise<[AstraPluginInfo]>([], ignoreRepeated: true)
    private let commandsPromise = ValuePromise<[AstraPluginCommand]>([], ignoreRepeated: true)
    private var hideCache: [String: Bool] = [:]
    /// What `astra.notify` said during the command that runs now; nil while none runs (then it does nothing). Under `lock`.
    private var commandNotices: [String]?

    /// Whether the app itself is in Russian (nil when not known yet); set by the app delegate, called on the main thread.
    public var usesRussian: () -> Bool? = { nil }

    private static let enabledKey = "ayugram.plugins.enabled.v1"

    private var directory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("ayugram-plugins", isDirectory: true)
    }

    private var enabledIds: Set<String> {
        get {
            return Set(UserDefaults.standard.stringArray(forKey: AstraPluginManager.enabledKey) ?? [])
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: AstraPluginManager.enabledKey)
        }
    }

    /// Plugins switched off at launch because a previous run never came back from them (see `runGuarded`).
    private var hungIds: Set<String> = []

    /// The file that names the plugin being run right now. JavaScriptCore's time limit does not stop everything (a
    /// promise chain that never ends runs in the microtask drain, past the watchdog), so a plugin can hang or crash the
    /// app; the file is written before each call into a plugin and removed after it, and a file still there at the next
    /// launch names the plugin that never returned. It is switched off then, so the app starts again.
    private var runningMarker: URL {
        return self.directory.appendingPathComponent(".running")
    }

    private func runGuarded<T>(_ id: String, _ body: () -> T) -> T {
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try? Data(id.utf8).write(to: self.runningMarker)
        let result = body()
        try? FileManager.default.removeItem(at: self.runningMarker)
        return result
    }

    /// Switches off the plugin a previous run never returned from (once, at launch).
    private func disableHungPlugin() {
        guard let data = try? Data(contentsOf: self.runningMarker) else {
            return
        }
        try? FileManager.default.removeItem(at: self.runningMarker)
        guard let id = String(data: data, encoding: .utf8), !id.isEmpty else {
            return
        }
        var ids = self.enabledIds
        if ids.remove(id) != nil {
            self.enabledIds = ids
            self.hungIds.insert(id)
        }
    }

    public var plugins: Signal<[AstraPluginInfo], NoError> {
        return self.infosPromise.get()
    }

    /// The commands of the plugins that run now. Of two plugins with the same command the first gets it, as when it is sent.
    public var commands: Signal<[AstraPluginCommand], NoError> {
        return self.commandsPromise.get()
    }

    /// Whether the text is a command (".name arguments") of an enabled plugin.
    public func isCommand(_ text: String) -> Bool {
        guard text.hasPrefix("."), let name = text.dropFirst().split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).first else {
            return false
        }
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.commandNames.contains(String(name))
    }

    public var enabledCount: Int {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.infos.filter { $0.isEnabled && $0.error == nil }.count
    }

    var hasPlugins: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return !self.infos.isEmpty
    }

    private init() {
    }

    /// Loads the installed plugins and connects them to TelegramCore. Called once at app launch.
    public func start() {
        self.disableHungPlugin()
        self.reload()
        AstraPluginHooks.setOutgoingHook({ [weak self] text, peerId in
            return self?.handleOutgoing(text: text, peerId: peerId)
        })
        AstraPluginHooks.setHideHook({ [weak self] message in
            return self?.shouldHide(message) ?? false
        })
    }

    // MARK: Management

    /// The installed plugin with this id, if there is one.
    public func installed(id: String) -> AstraPluginInfo? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.infos.first(where: { $0.id == id })
    }

    /// The header (name, author…) a source describes, as `AstraPluginInfo` (not installed, not enabled).
    public static func info(of source: String) -> AstraPluginInfo? {
        let header = AstraPluginManager.parseHeader(source)
        guard let id = header["id"], !id.isEmpty else {
            return nil
        }
        return AstraPluginInfo(id: id, header: header, source: source, isEnabled: false, error: nil)
    }

    /// Installs (or replaces) a plugin from its source. Returns the plugin id, or nil when the source has no `@id`.
    /// A plugin that replaces one with the same id but another author does not get what the old one kept (its storage is
    /// per id, and a stranger's plugin could otherwise take another's id to read it).
    @discardableResult
    public func install(source: String, enable: Bool = true) -> String? {
        let header = AstraPluginManager.parseHeader(source)
        guard let id = header["id"], !id.isEmpty, id.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else {
            return nil
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        let url = self.directory.appendingPathComponent(id + ".js")
        if let previousSource = try? String(contentsOf: url, encoding: .utf8) {
            let previousAuthor = AstraPluginManager.parseHeader(previousSource)["author"] ?? ""
            if previousAuthor != (header["author"] ?? "") {
                UserDefaults.standard.removeObject(forKey: "ayugram.plugins.storage." + id)
            }
        }
        self.hungIds.remove(id)
        do {
            try source.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        // A plugin installed switched off is switched off even when it replaces an enabled one with the same id.
        var enabled = self.enabledIds
        if enable {
            enabled.insert(id)
        } else {
            enabled.remove(id)
        }
        self.enabledIds = enabled
        self.reload()
        return id
    }

    /// The sources of the installed plugins (for AstraGram backups).
    public func exportSources() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "js" }.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    public func setEnabled(id: String, enabled: Bool) {
        self.hungIds.remove(id)
        var ids = self.enabledIds
        if enabled {
            ids.insert(id)
        } else {
            ids.remove(id)
        }
        self.enabledIds = ids
        self.reload()
    }

    public func remove(id: String) {
        try? FileManager.default.removeItem(at: self.directory.appendingPathComponent(id + ".js"))
        // What the plugin kept goes with it.
        UserDefaults.standard.removeObject(forKey: "ayugram.plugins.storage." + id)
        var ids = self.enabledIds
        ids.remove(id)
        self.enabledIds = ids
        self.reload()
    }

    public func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil)) ?? []
        let enabledIds = self.enabledIds
        var loaded: [LoadedPlugin] = []
        var infos: [AstraPluginInfo] = []
        var commands: [AstraPluginCommand] = []
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension == "js" {
            guard let source = try? String(contentsOf: url, encoding: .utf8) else {
                continue
            }
            let header = AstraPluginManager.parseHeader(source)
            let id = url.deletingPathExtension().lastPathComponent
            let isEnabled = enabledIds.contains(id)
            var error: String?
            var commandNames: [String] = []
            if !isEnabled && self.hungIds.contains(id) {
                error = AstraInterfaceLanguage.isRussian ? "Отключён: приложение зависло или закрылось в этом плагине" : "Switched off: the app hung or closed in this plugin"
            }
            if let reason = AstraPluginStore.revocation(ofHash: AstraPluginManager.hash(of: source)) {
                // Taken back from the store: not run, whatever its switch says.
                error = AstraInterfaceLanguage.isRussian ? "Отключён AstraGram: \(reason.ru)" : "Switched off by AstraGram: \(reason.en)"
            } else if isEnabled {
                switch self.runGuarded(id, { self.load(id: id, source: source, permissions: AstraPluginManager.permissions(in: header)) }) {
                case let .success(plugin):
                    loaded.append(plugin)
                    commandNames = self.runGuarded(id, { AstraPluginManager.commandNames(of: plugin) })
                case let .failure(loadError):
                    error = loadError.message
                }
            }
            let info = AstraPluginInfo(id: id, header: header, source: source, isEnabled: isEnabled, error: error)
            infos.append(info)
            if !commandNames.isEmpty {
                let usage = AstraPluginManager.usageLines(source, key: "usage")
                let usageEn = AstraPluginManager.usageLines(source, key: "usage:en")
                for name in commandNames where !commands.contains(where: { $0.name == name }) {
                    commands.append(AstraPluginCommand(name: name, plugin: info, example: AstraPluginManager.example(of: name, in: usage), exampleEn: AstraPluginManager.example(of: name, in: usageEn.isEmpty ? usage : usageEn)))
                }
            }
        }
        self.lock.lock()
        self.loaded = loaded
        self.infos = infos
        self.commandNames = Set(commands.map { $0.name })
        self.hideCache = [:]
        self.lock.unlock()
        self.infosPromise.set(infos)
        self.commandsPromise.set(commands)
    }

    // MARK: Loading

    private struct LoadError: Error {
        let message: String
    }

    /// The `@id` of a plugin's source, if it has one.
    public static func pluginId(of source: String) -> String? {
        let id = AstraPluginManager.parseHeader(source)["id"]
        return (id?.isEmpty ?? true) ? nil : id
    }

    /// Nil without `@permissions`; a word that is not a permission gives nothing.
    static func permissions(in header: [String: String]) -> Set<AstraPluginPermission>? {
        guard let text = header["permissions"] else {
            return nil
        }
        return Set(text.lowercased().components(separatedBy: CharacterSet(charactersIn: ", \t")).compactMap { AstraPluginPermission(rawValue: $0) })
    }

    static func hash(of source: String) -> String {
        return SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The names of a plugin's own commands, in the order it adds them. Read as one string, so what the plugin's code makes
    /// of arrays does not reach the app.
    private static func commandNames(of plugin: LoadedPlugin) -> [String] {
        guard plugin.permissions.contains(.commands), let commands = AstraPluginManager.property(plugin.plugin, "commands"), commands.isObject else {
            return []
        }
        let list: JSValue? = plugin.context.evaluateScript("(function (o) { return Object.keys(o).slice(0, 100).filter(function (k) { return typeof o[k] === 'function' }).join('\\n') })")
        guard let names = list.flatMap({ AstraPluginManager.call($0, [commands]) }), names.isString, let text = AstraPluginManager.string(names) else {
            return []
        }
        return text.components(separatedBy: "\n").prefix(100).filter { name in
            return !name.isEmpty && name.count <= 32 && name.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        }
    }

    /// The `@usage` lines of a plugin's header (`parseHeader` keeps one line per key).
    static func usageLines(_ source: String, key: String) -> [String] {
        return source.components(separatedBy: .newlines).prefix(40).compactMap { line -> String? in
            let parts = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 3, parts[0] == "//", parts[1].lowercased() == "@" + key else {
                return nil
            }
            return String(parts[2]).trimmingCharacters(in: .whitespaces)
        }
    }

    /// What a usage line says after the command: ".calc 2+2 → 4" gives "2+2 → 4", ".mutes — your list" gives "your list".
    static func example(of command: String, in usage: [String]) -> String {
        let prefix = "." + command + " "
        guard let line = usage.first(where: { $0.hasPrefix(prefix) }) else {
            return ""
        }
        let text = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        return text.hasPrefix("— ") ? String(text.dropFirst(2)) : text
    }

    static func parseHeader(_ source: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in source.components(separatedBy: .newlines).prefix(40) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("//") else {
                continue
            }
            let content = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
            guard content.hasPrefix("@") else {
                continue
            }
            let parts = content.dropFirst().split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            if parts.count == 2 {
                result[String(parts[0]).lowercased()] = String(parts[1]).trimmingCharacters(in: .whitespaces)
            } else if parts.count == 1, parts[0].lowercased() == "permissions" {
                // Named and left empty: the plugin asks for nothing. Without the line it would get everything.
                result["permissions"] = ""
            }
        }
        return result
    }

    // JavaScriptCore's Objective-C API is imported with implicitly unwrapped or non-optional types depending on the
    // SDK; these helpers give the same types either way.
    private static func newObject(in context: JSContext) -> JSValue {
        let value: JSValue = JSValue(newObjectIn: context)
        return value
    }

    private static func property(_ value: JSValue, _ name: String) -> JSValue? {
        let result: JSValue? = value.forProperty(name)
        if let result = result, !result.isUndefined, !result.isNull {
            return result
        }
        return nil
    }

    /// Nil when the call threw or was stopped by the time limit: JavaScriptCore then returns `undefined`, not nil, so
    /// the exception the context's handler records is what tells a failed call from one that returned nothing.
    private static func call(_ function: JSValue, _ arguments: [Any]) -> JSValue? {
        let context: JSContext? = function.context
        context?.exception = nil
        let result: JSValue? = function.call(withArguments: arguments)
        if context?.exception != nil {
            context?.exception = nil
            return nil
        }
        return result
    }

    /// The text of a thrown value without running any of its code: a string or number as is, an Error's `message` only
    /// when it is a plain data property holding a string (never a getter, never toString).
    private static func primitiveText(_ value: JSValue) -> String? {
        if value.isString || value.isNumber || value.isBoolean {
            let result: String? = value.toString()
            return result
        }
        guard value.isObject, let context = value.context else {
            return nil
        }
        let read: JSValue? = context.evaluateScript("(function (e) { try { var d = Object.getOwnPropertyDescriptor(e, 'message'); return d && typeof d.value === 'string' ? d.value : null } catch (x) { return null } })")
        guard let reader = read, let message = reader.call(withArguments: [value]), message.isString else {
            return nil
        }
        let result: String? = message.toString()
        return result
    }

    private static func string(_ value: JSValue) -> String? {
        let result: String? = value.toString()
        return result
    }

    private func load(id: String, source: String, permissions: Set<AstraPluginPermission>?) -> Result<LoadedPlugin, LoadError> {
        let context: JSContext = JSContext()
        var exceptionText: String?
        context.exceptionHandler = { _, exception in
            // Only a primitive is read: converting a thrown object calls its own toString, which may throw again and
            // re-enter this handler without end (a plugin that crashes the app at every launch).
            if exceptionText == nil {
                exceptionText = "error"
                let exceptionValue: JSValue? = exception
                exceptionText = exceptionValue.flatMap { AstraPluginManager.primitiveText($0) } ?? "error"
            }
        }

        let storageKey = "ayugram.plugins.storage." + id
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let log: @convention(block) (String) -> Void = { text in
            #if DEBUG
            NSLog("[AstraPlugin \(id)] \(text)")
            #endif
        }
        // The storage keeps JSON strings; the JavaScript wrapper below turns them back into values.
        let storageGet: @convention(block) (String) -> String? = { key in
            let values = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String] ?? [:]
            return values[key]
        }
        let storageSet: @convention(block) (String, String?) -> Void = { key, value in
            var values = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String] ?? [:]
            if let value = value {
                let size = values.reduce(key.utf8.count + value.utf8.count, { $1.key == key ? $0 : $0 + $1.key.utf8.count + $1.value.utf8.count })
                guard size <= AstraPluginManager.storageLimit else {
                    return
                }
                values[key] = value
            } else {
                values.removeValue(forKey: key)
            }
            UserDefaults.standard.set(values, forKey: storageKey)
        }
        let notify: @convention(block) (String) -> Void = { [weak self] text in
            guard let self else {
                return
            }
            self.lock.lock()
            defer { self.lock.unlock() }
            self.commandNotices?.append(text)
        }
        context.setObject(unsafeBitCast(log, to: AnyObject.self), forKeyedSubscript: "__astraLog" as NSString)
        context.setObject(unsafeBitCast(notify, to: AnyObject.self), forKeyedSubscript: "__astraNotify" as NSString)
        context.setObject(unsafeBitCast(storageGet, to: AnyObject.self), forKeyedSubscript: "__astraStorageGet" as NSString)
        context.setObject(unsafeBitCast(storageSet, to: AnyObject.self), forKeyedSubscript: "__astraStorageSet" as NSString)
        context.setObject(version, forKeyedSubscript: "__astraVersion" as NSString)
        context.evaluateScript(AstraPluginResources.api)
        if permissions != nil {
            context.evaluateScript(AstraPluginResources.strict)
        }
        if exceptionText != nil {
            return .failure(LoadError(message: AstraInterfaceLanguage.isRussian ? "Плагины не запустились на этом устройстве" : "Plugins did not start on this device"))
        }

        AstraPluginManager.limitExecutionTime(of: context)
        context.evaluateScript(source, withSourceURL: URL(string: "astragram-plugin://\(id).js"))
        if let exceptionText = exceptionText {
            return .failure(LoadError(message: exceptionText))
        }
        guard let plugin = AstraPluginManager.property(context.globalObject, "plugin") else {
            return .failure(LoadError(message: AstraInterfaceLanguage.isRussian ? "В коде плагина нет объекта plugin" : "The plugin's code has no plugin object"))
        }
        context.exceptionHandler = { ctx, exception in
            // Recorded so call() can tell a thrown or timed-out call from one that returned `undefined`.
            ctx?.exception = exception
            let exceptionValue: JSValue? = exception
            #if DEBUG
            NSLog("[AstraPlugin \(id)] error: \(exceptionValue.flatMap { AstraPluginManager.primitiveText($0) } ?? "")")
            #else
            let _ = exceptionValue
            #endif
        }
        return .success(LoadedPlugin(id: id, context: context, plugin: plugin, permissions: permissions ?? Set(AstraPluginPermission.allCases)))
    }

    // MARK: Time limit

    private typealias SetExecutionTimeLimit = @convention(c) (JSContextGroupRef?, Double, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void

    /// JavaScriptCore's watchdog (`JSContextGroupSetExecutionTimeLimit`, not in the public headers, so looked up at run
    /// time): a plugin call that runs longer than the limit is stopped with an exception instead of hanging sending
    /// and the chat list. Without the function nothing changes.
    private static let setExecutionTimeLimit: SetExecutionTimeLimit? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit") else {
            return nil
        }
        return unsafeBitCast(symbol, to: SetExecutionTimeLimit.self)
    }()

    /// Bytes a plugin may keep in its storage.
    private static let storageLimit = 256 * 1024

    /// Seconds a single call into a plugin may take.
    static let executionTimeLimit: Double = 0.5

    static func limitExecutionTime(of context: JSContext) {
        guard let setExecutionTimeLimit = AstraPluginManager.setExecutionTimeLimit else {
            return
        }
        setExecutionTimeLimit(JSContextGetGroup(context.jsGlobalContextRef), AstraPluginManager.executionTimeLimit, nil, nil)
    }

    // MARK: Hooks

    private func chatObject(_ peerId: PeerId, in context: JSContext) -> JSValue {
        let chat = AstraPluginManager.newObject(in: context)
        chat.setValue(NSNumber(value: astraBotApiId(peerId)), forProperty: "id")
        return chat
    }

    private func handleOutgoing(text: String, peerId: PeerId) -> AstraPluginOutgoingResult? {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.loaded.isEmpty {
            return nil
        }

        // A command: ".name arguments" handled by the first plugin that has it.
        if text.hasPrefix(".") {
            let body = text.dropFirst()
            let parts = body.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            if let name = parts.first.map(String.init), !name.isEmpty {
                let args = parts.count > 1 ? String(parts[1]) : ""
                for loaded in self.loaded where loaded.permissions.contains(.commands) {
                    // Only the plugin's own commands: ".toString" or ".constructor" must not reach Object.prototype.
                    guard let commands = AstraPluginManager.property(loaded.plugin, "commands"), commands.isObject else {
                        continue
                    }
                    let ownCheck: JSValue? = loaded.context.evaluateScript("(function (o, k) { return Object.prototype.hasOwnProperty.call(o, k); })")
                    guard let isOwn = ownCheck.flatMap({ AstraPluginManager.call($0, [commands, name]) }), isOwn.toBool() else {
                        continue
                    }
                    guard let command = AstraPluginManager.property(commands, name), command.isObject else {
                        continue
                    }
                    self.commandNotices = []
                    let commandResult = self.runGuarded(loaded.id, { AstraPluginManager.call(command, [args, self.chatObject(peerId, in: loaded.context)]) })
                    let notices = self.commandNotices ?? []
                    self.commandNotices = nil
                    // The command may have changed what the plugin hides.
                    self.hideCache = [:]
                    if !notices.isEmpty {
                        AstraPluginManager.present(notice: notices.joined(separator: "\n"), pluginId: loaded.id)
                    }
                    guard let result = commandResult else {
                        // The command failed (threw or timed out): the user's text goes out as written, not lost.
                        return nil
                    }
                    if result.isString, let resultText = AstraPluginManager.string(result), !resultText.isEmpty {
                        return .send(resultText)
                    }
                    return .drop
                }
            }
        }

        var current = text
        var changed = false
        for loaded in self.loaded where loaded.permissions.contains(.outgoing) {
            guard let hook = AstraPluginManager.property(loaded.plugin, "onOutgoing"), hook.isObject else {
                continue
            }
            guard let result = self.runGuarded(loaded.id, { AstraPluginManager.call(hook, [current, self.chatObject(peerId, in: loaded.context)]) }) else {
                continue
            }
            if result.isNull {
                return .drop
            }
            if result.isString, let resultText = AstraPluginManager.string(result) {
                if resultText != current {
                    current = resultText
                    changed = true
                }
            }
        }
        return changed ? .send(current) : nil
    }

    /// Shows what a command said with `astra.notify`, under the plugin's name (so it cannot pass for the app's own words).
    private static func present(notice: String, pluginId: String) {
        DispatchQueue.main.async {
            guard let controller = astraTopViewController(), !(controller is UIAlertController) else {
                return
            }
            let russian = AstraPluginManager.shared.usesRussian() ?? (Locale.preferredLanguages.first ?? "").astraUsesRussianTexts
            let name = AstraPluginManager.shared.installed(id: pluginId)?.title(russian: russian) ?? pluginId
            let alert = UIAlertController(title: name, message: String(notice.prefix(2000)), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            alert.astraFollowTheme()
            controller.present(alert, animated: true)
        }
    }

    private func shouldHide(_ message: Message) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.loaded.isEmpty {
            return false
        }
        let cacheKey = "\(message.id.peerId.toInt64()):\(message.id.namespace):\(message.id.id):\(message.text.hashValue)"
        if let cached = self.hideCache[cacheKey] {
            return cached
        }
        var hide = false
        for loaded in self.loaded where loaded.permissions.contains(.incoming) {
            guard let hook = AstraPluginManager.property(loaded.plugin, "shouldHide"), hook.isObject else {
                continue
            }
            let object = AstraPluginManager.newObject(in: loaded.context)
            object.setValue(message.text, forProperty: "text")
            object.setValue(NSNumber(value: message.id.id), forProperty: "id")
            object.setValue(NSNumber(value: astraBotApiId(message.id.peerId)), forProperty: "chatId")
            if let author = message.author {
                object.setValue(NSNumber(value: astraBotApiId(author.id)), forProperty: "authorId")
            }
            if let result = self.runGuarded(loaded.id, { AstraPluginManager.call(hook, [object]) }), result.toBool() {
                hide = true
                break
            }
        }
        if self.hideCache.count > 5000 {
            self.hideCache = [:]
        }
        self.hideCache[cacheKey] = hide
        return hide
    }
}
