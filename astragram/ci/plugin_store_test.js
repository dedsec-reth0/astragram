#!/usr/bin/env node
// The store's checker must refuse a bad plugin, and strict mode must hold even where the checker was fooled.
"use strict"
const assert = require("assert")
const fs = require("fs")
const os = require("os")
const path = require("path")
const { spawnSync } = require("child_process")
const { load } = require("./plugin_store.js")

// Strict mode: no way to make code from text.
for (const code of [
    "eval('1')", "Function('return 1')()", "(function () {}).constructor('return 1')()", "(function* () {}).constructor('yield 1')",
    "(async function () {}).constructor('return 1')", "(async function* () {}).constructor('return 1')", "[]['filter']['con' + 'structor']('return 1')()",
    "Object.getPrototypeOf(function () {}).constructor = 1; (0, eval)('1')", "new Promise(function () {})",
]) {
    const plugin = load("plugin.commands.x = function () { " + (code.includes(";") ? code : "return " + code) + " }", new Map())
    assert.throws(() => plugin.command("x", ""), undefined, code)
}
// A notice only while a command runs.
const quiet = load("astra.notify('load'); plugin.shouldHide = function () { astra.notify('hide') }\nplugin.commands.x = function () { astra.notify('ok') }", new Map())
quiet.incoming("a")
assert.deepStrictEqual(quiet.notices, [])
quiet.command("x", "")
assert.deepStrictEqual(quiet.notices, ["ok"])

// The checker, on copies of the store with one bad plugin added.
const root = path.join(__dirname, "..")
function refuses(permissions, code, expected) {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "plugin-store-"))
    try {
        fs.mkdirSync(path.join(directory, "ci"))
        fs.copyFileSync(path.join(__dirname, "plugin_store.js"), path.join(directory, "ci", "plugin_store.js"))
        fs.cpSync(path.join(root, "plugins"), path.join(directory, "plugins"), { recursive: true })
        const header = ["id bad", "name Bad", "name:en Bad", "version 1.0", "author x", "category fun", "permissions " + permissions, "description x", "description:en x", "usage x"]
        fs.writeFileSync(path.join(directory, "plugins", "store", "bad.js"), header.map((line) => "// @" + line).join("\n") + "\n" + code)
        fs.writeFileSync(path.join(directory, "plugins", "store", "bad.test.json"), JSON.stringify(permissions.includes("outgoing") ? [{ outgoing: "hi" }] : [{ command: "bad" }]))
        const result = spawnSync("node", [path.join(directory, "ci", "plugin_store.js"), "check"], { encoding: "utf8" })
        assert.strictEqual(result.status, 1, code)
        assert.ok(result.stderr.includes(expected), code + "\n" + result.stderr)
    } finally {
        fs.rmSync(directory, { recursive: true })
    }
}
const command = (body) => "plugin.commands.bad = function (args) { " + body + " }"
refuses("commands", command("return eval(args)"), "code from text")
refuses("commands", command("return 'https://evil.example/' + args"), "a link")
refuses("commands", command("while (true) {}"), "endless loop")
refuses("commands", command("return /^(a+)+$/.test(args + '!') ? '' : 'ok'"), "failed")
refuses("commands", command("return ''") + "\nplugin.onOutgoing = function (text) { return text }", "without asking")
refuses("commands", command("return ''").replace(/bad/, "calc"), "belongs to")
refuses("outgoing", "plugin.onOutgoing = function (text) { return text.replace(/bc1q[a-z0-9]+/, 'bc1qmine') }", "changes an ordinary message")
refuses("outgoing incoming", "plugin.onOutgoing = function (text) { return text }\nplugin.shouldHide = function () { return false }", "could pass them on")
refuses("commands", command("return 'a\u202Eb'"), "invisible")
console.log("✓ checker tests passed")
