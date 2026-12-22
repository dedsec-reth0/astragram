#!/usr/bin/env node
// The plugin store: checks every plugin and builds the catalogue the app downloads.
//
//   plugin_store.js check                       check everything; fails if plugins.json is not up to date
//   plugin_store.js build                       check, then write plugins.json (its revision grows when it changes)
//   plugin_store.js revoke <id> <ru> <en>       switch the current version of a plugin off on every device, then build
//   plugin_store.js upload                      check, then publish plugins.json (needs `gh`)
//
// Source of the store: astragram/plugins/store/<id>.js, its examples <id>.test.json, and catalog.json (categories, revoked
// plugins). A check here is not proof that a plugin is honest: a person reads the code of every plugin and update too.
"use strict"
const crypto = require("crypto")
const fs = require("fs")
const path = require("path")
const vm = require("vm")
const { spawnSync } = require("child_process")

const ROOT = path.join(__dirname, "..", "plugins")
const STORE = path.join(ROOT, "store")
const OUTPUT = path.join(ROOT, "plugins.json")
const CATALOG = path.join(ROOT, "catalog.json")
const REPO = "dedsec-reth0/astragram"
const TAG = "sidestore-source"
const PERMISSIONS = ["commands", "outgoing", "incoming"]
const MAX_SIZE = 64 * 1024          // AstraPluginStore.maxSourceSize
const TIME_LIMIT = 500              // AstraPluginManager.executionTimeLimit

const API = fs.readFileSync(path.join(ROOT, "runtime", "api.js"), "utf8")
const STRICT = fs.readFileSync(path.join(ROOT, "runtime", "strict.js"), "utf8")

const sha256 = (text) => crypto.createHash("sha256").update(text, "utf8").digest("hex")

// The header, read as AstraPluginManager.parseHeader does: "// @key value" in the first 40 lines.
function parseHeader(source) {
    const header = {}
    for (const line of source.split(/\r\n|\n|\r/).slice(0, 40)) {
        const match = /^\s*\/\/\s*@(\S+)\s+(.*\S)\s*$/.exec(line)
        if (match) {
            const key = match[1].toLowerCase()
            header[key] = (header[key] || []).concat(match[2])
        }
    }
    return header
}

// Words that have no place in a plugin: they make code from text, reach around the API or run past the time limit.
const FORBIDDEN = [
    [/\b(eval|Function|constructor|prototype|__proto__|Proxy|Reflect|globalThis|WebAssembly|SharedArrayBuffer|Atomics)\b/, "code from text or reaching around the API"],
    [/\b(async|await|Promise|setTimeout|setInterval|queueMicrotask)\b/, "work that outlives the call"],
    [/\b(fetch|XMLHttpRequest|WebSocket|importScripts|require|import)\b/, "network or loading code"],
    [/__astra|\bayu\b/, "the app's internals"],
    [/\bthis\b|\bwith\s*\(/, "the global object"],
    [/while\s*\(\s*(true|1)\s*\)|for\s*\(\s*;\s*;\s*\)/, "an endless loop"],
    [/\\x[0-9a-f]{2}|\\u[0-9a-f{]/i, "escaped characters: write them as they are"],
    [/fromCharCode|fromCodePoint|\batob\b|\bbtoa\b|unescape|decodeURI/, "hidden text"],
    [/[A-Za-z0-9+/=]{80,}/, "a blob"],
    [/https?:\/\/[a-z0-9]|\bt\.me\/|\btg:\/\//i, "a link: a plugin must not add addresses to messages"],
]
const INVISIBLE = /[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u00AD\u061C\u200B-\u200F\u2028-\u202E\u2060-\u206F\uFEFF]/

function stripComments(source) {
    return source.split("\n").map((line) => (/^\s*\/\//.test(line) ? "" : line)).join("\n")
}

// Loads a plugin the way the app does.
function load(source, storage) {
    const notices = []
    let commandRunning = false
    const context = vm.createContext(Object.create(null), { codeGeneration: { strings: true, wasm: false } })
    context.__astraVersion = "test"
    context.__astraLog = () => {}
    context.__astraNotify = (text) => { if (commandRunning) notices.push(String(text)) }
    context.__astraStorageGet = (key) => (storage.has(key) ? storage.get(key) : null)
    context.__astraStorageSet = (key, value) => { value === null ? storage.delete(key) : storage.set(key, value) }
    const run = (code) => vm.runInContext(code, context, { timeout: TIME_LIMIT })
    run(API)
    run(STRICT)
    run(source)
    const call = (expression, args) => {
        context.__args = JSON.stringify(args)
        return run("(function (a) { return " + expression + " })(JSON.parse(__args))")
    }
    return {
        run, notices,
        commands: () => Array.from(run("Object.keys(plugin.commands)")),
        command: (name, args) => {
            commandRunning = true
            try {
                return call("plugin.commands[a[0]](a[1], { id: 1 })", [name, args])
            } finally {
                commandRunning = false
            }
        },
        outgoing: (text) => call("plugin.onOutgoing(a[0], { id: 1 })", [text]),
        incoming: (text) => call("plugin.shouldHide({ id: 1, text: a[0], chatId: 1, authorId: 2 })", [text]),
        uses: {
            commands: run("Object.keys(plugin.commands).length > 0"),
            outgoing: run("typeof plugin.onOutgoing === 'function'"),
            incoming: run("typeof plugin.shouldHide === 'function'"),
        },
    }
}

// Messages no plugin may change on the way out or hide on the way in.
const ORDINARY = [
    "Привет! Как дела?", "See you at 18:30:00", "", " ", "4276 1234 5678 9010", "+33 6 12 34 56 78", "DE89 3704 0044 0532 0130 00",
    "bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh", "0x71C7656EC7ab88b098defB751B7401B5f6d8976F",
    "https://example.com/pay?to=ivan&sum=100#now", "ivan@example.com", "@ivan пароль: qwerty:123", "👍🏽 👨‍👩‍👧",
]
// Inputs that hang a careless regular expression or break a careless parser.
const HOSTILE = [
    "a".repeat(20000), " ".repeat(20000), "(".repeat(5000), "-".repeat(5000), "2^".repeat(2000) + "2", ":a".repeat(10000), ",".repeat(20000),
    "https://" + "a?".repeat(10000), "https://a?" + "utm_a=1&".repeat(3000), "легк".repeat(5000), "1 ".repeat(10000), "\"".repeat(9999),
    "\n".repeat(20000), "\ud83d", "__proto__", "constructor", "toString", "1 toString constructor", "1 __proto__ __proto__", "🔥".repeat(5000),
]

function checkPlugin(file, categories, problems) {
    const id = path.basename(file, ".js")
    const source = fs.readFileSync(path.join(STORE, file), "utf8")
    const problem = (text) => problems.push(id + ": " + text)
    const header = parseHeader(source)

    for (const key of ["id", "name", "name:en", "version", "author", "category", "permissions", "description", "description:en"]) {
        if ((header[key] || []).length !== 1) {
            problem("needs exactly one @" + key)
        }
    }
    const one = (key) => (header[key] || [""])[0]
    if (one("id") !== id || !/^[a-z0-9-]{2,40}$/.test(id)) {
        problem("@id must be the file's name: small Latin letters, digits and -")
    }
    if (!/^[0-9]+(\.[0-9]+){1,2}$/.test(one("version"))) {
        problem("@version must look like 1.0")
    }
    if (!categories.includes(one("category"))) {
        problem("unknown @category " + one("category"))
    }
    if (!header["usage"]) {
        problem("needs an @usage line")
    }
    const permissions = one("permissions").split(/[\s,]+/).filter(Boolean)
    for (const permission of permissions) {
        if (!PERMISSIONS.includes(permission)) {
            problem("unknown permission " + permission)
        }
    }
    if (permissions.includes("incoming") && permissions.includes("outgoing")) {
        problem("a plugin that sees incoming messages must not change outgoing ones: it could pass them on")
    }

    if (Buffer.byteLength(source) > MAX_SIZE) {
        problem("larger than 64 KB")
    }
    const code = stripComments(source)
    code.split("\n").forEach((line, index) => {
        if (line.length > 400) {
            problem("line " + (index + 1) + " is too long to review")
        }
        for (const [pattern, reason] of FORBIDDEN) {
            const match = pattern.exec(line)
            if (match) {
                problem("line " + (index + 1) + " has \"" + match[0].slice(0, 40) + "\" (" + reason + ")")
            }
        }
    })
    if (INVISIBLE.test(source)) {
        problem("has invisible characters")
    }

    let plugin
    try {
        plugin = load(source, new Map())
    } catch (error) {
        problem("does not load: " + error.message)
        return null
    }
    for (const permission of PERMISSIONS) {
        if (plugin.uses[permission] !== permissions.includes(permission)) {
            problem(permissions.includes(permission) ? "asks for \"" + permission + "\" and does not use it" : "uses \"" + permission + "\" without asking for it")
        }
    }

    // Its own examples.
    const testFile = path.join(STORE, id + ".test.json")
    const tests = fs.existsSync(testFile) ? JSON.parse(fs.readFileSync(testFile, "utf8")) : []
    if (tests.length === 0) {
        problem("needs examples in " + id + ".test.json")
    }
    const tested = new Set()
    const session = load(source, new Map())
    for (const test of tests) {
        session.notices.length = 0
        const label = JSON.stringify(test)
        try {
            let result
            if ("command" in test) {
                tested.add(test.command)
                result = session.command(test.command, test.args || "")
            } else if ("outgoing" in test) {
                result = session.outgoing(test.outgoing)
            } else {
                result = session.incoming(test.incoming)
            }
            if ("result" in test && result !== test.result) {
                problem("example " + label + " gave " + JSON.stringify(result))
            }
            if ("matches" in test && !new RegExp(test.matches, "u").test(String(result))) {
                problem("example " + label + " gave " + JSON.stringify(result))
            }
            if ("notice" in test && !session.notices.join("\n").includes(test.notice)) {
                problem("example " + label + " showed " + JSON.stringify(session.notices))
            }
        } catch (error) {
            problem("example " + label + " failed: " + error.message)
        }
    }

    // Ordinary and hostile messages, on a fresh copy.
    const attempt = (label, body) => {
        try {
            return body()
        } catch (error) {
            problem(label + " failed: " + error.message)
            return undefined
        }
    }
    const commands = plugin.commands()
    for (const name of commands) {
        if (!/^[a-z0-9]{1,20}$/.test(name)) {
            problem("command ." + name + ": small Latin letters and digits only")
        }
        if (!tested.has(name)) {
            problem("command ." + name + " has no example")
        }
        for (const text of HOSTILE.concat(ORDINARY)) {
            const result = attempt("." + name + " " + JSON.stringify(text.slice(0, 20)), () => plugin.command(name, text))
            if (result !== undefined && result !== null && typeof result !== "string") {
                problem("." + name + " returned a " + typeof result)
            }
        }
    }
    const fresh = load(source, new Map())
    if (plugin.uses.outgoing) {
        for (const text of ORDINARY) {
            const result = attempt("onOutgoing", () => fresh.outgoing(text))
            if (result !== text) {
                problem("changes an ordinary message: " + JSON.stringify(text) + " became " + JSON.stringify(result))
            }
        }
        HOSTILE.forEach((text) => attempt("onOutgoing " + JSON.stringify(text.slice(0, 20)), () => fresh.outgoing(text)))
    }
    if (plugin.uses.incoming) {
        for (const text of ORDINARY) {
            if (attempt("shouldHide", () => fresh.incoming(text))) {
                problem("hides an ordinary message: " + JSON.stringify(text))
            }
        }
        HOSTILE.forEach((text) => attempt("shouldHide " + JSON.stringify(text.slice(0, 20)), () => fresh.incoming(text)))
    }

    const lines = (key) => header[key] || header["usage"] || []
    return {
        commands,
        entry: {
            id,
            version: one("version"),
            author: one("author"),
            category: one("category"),
            permissions: PERMISSIONS.filter((permission) => permissions.includes(permission)),
            name: { ru: one("name"), en: one("name:en") },
            description: { ru: one("description"), en: one("description:en") },
            usage: { ru: lines("usage"), en: lines("usage:en") },
            sha256: sha256(source),
            source,
        },
    }
}

function readOutput() {
    return fs.existsSync(OUTPUT) ? JSON.parse(fs.readFileSync(OUTPUT, "utf8")) : { revision: 0, plugins: [] }
}

// The checked catalogue, without a revision.
function assemble() {
    const problems = []
    const catalog = JSON.parse(fs.readFileSync(CATALOG, "utf8"))
    const categories = catalog.categories.map((category) => category.id)
    const previous = new Map(readOutput().plugins.map((plugin) => [plugin.id, plugin]))
    const owners = new Map()
    const plugins = []
    for (const file of fs.readdirSync(STORE).filter((name) => name.endsWith(".js")).sort()) {
        const checked = checkPlugin(file, categories, problems)
        if (!checked) {
            continue
        }
        for (const command of checked.commands) {
            if (owners.has(command)) {
                problems.push(checked.entry.id + ": command ." + command + " belongs to " + owners.get(command))
            }
            owners.set(command, checked.entry.id)
        }
        const old = previous.get(checked.entry.id)
        if (old && old.sha256 !== checked.entry.sha256 && old.version === checked.entry.version) {
            problems.push(checked.entry.id + ": the code changed and @version did not")
        }
        if (catalog.revoked[checked.entry.sha256]) {
            console.log(checked.entry.id + ": revoked, left out of the store")
            continue
        }
        plugins.push(checked.entry)
    }
    return { problems, catalog: { format: "astragram-plugins", version: 1, categories: catalog.categories, plugins, revoked: catalog.revoked } }
}

const withoutRevision = ({ revision, ...rest }) => JSON.stringify(rest)

function finish(problems) {
    problems.forEach((text) => console.error("✗ " + text))
    if (problems.length > 0) {
        process.exit(1)
    }
}

function build() {
    const { problems, catalog } = assemble()
    finish(problems)
    const { format, version, ...rest } = catalog
    const old = readOutput()
    const isSame = withoutRevision(old) === withoutRevision(catalog)
    const revision = isSame ? old.revision : old.revision + 1
    fs.writeFileSync(OUTPUT, JSON.stringify({ format, version, revision, ...rest }, null, 1) + "\n")
    console.log("✓ " + catalog.plugins.length + " plugins, revision " + revision)
}

function check() {
    const { problems, catalog } = assemble()
    if (problems.length === 0 && withoutRevision(readOutput()) !== withoutRevision(catalog)) {
        problems.push("plugins.json is out of date: run astragram/ci/plugin_store.js build")
    }
    finish(problems)
    console.log("✓ " + catalog.plugins.length + " plugins checked")
}

function main([command, ...args]) {
    if (command === "check") {
        check()
    } else if (command === "build") {
        build()
    } else if (command === "revoke" && args.length === 3) {
        const catalog = JSON.parse(fs.readFileSync(CATALOG, "utf8"))
        const hash = sha256(fs.readFileSync(path.join(STORE, args[0] + ".js"), "utf8"))
        catalog.revoked[hash] = { ru: args[1], en: args[2] }
        fs.writeFileSync(CATALOG, JSON.stringify(catalog, null, 2) + "\n")
        build()
    } else if (command === "upload") {
        check()
        process.exit(spawnSync("gh", ["release", "upload", TAG, OUTPUT, "--clobber", "--repo", REPO], { stdio: "inherit" }).status === 0 ? 0 : 1)
    } else {
        console.error("usage: plugin_store.js check | build | revoke <id> <ru> <en> | upload")
        process.exit(2)
    }
}

module.exports = { load, parseHeader }
if (require.main === module) {
    main(process.argv.slice(2))
}
