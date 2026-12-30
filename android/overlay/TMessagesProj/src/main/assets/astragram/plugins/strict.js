// Runs after api.js for a plugin that declares @permissions (every plugin of the store does): code made from text
// while the plugin runs would be code nobody has reviewed, so every way to make it throws.
(function () {
    "use strict";
    var blocked = function () { throw new Error("code from text is not allowed in a plugin with @permissions") };
    var fixed = { value: blocked, writable: false, enumerable: false, configurable: false };
    [function () {}, function* () {}, async function () {}, async function* () {}].forEach(function (example) {
        Object.defineProperty(Object.getPrototypeOf(example), "constructor", fixed);
    });
    Object.defineProperty(globalThis, "eval", fixed);
    Object.defineProperty(globalThis, "Function", fixed);
    ["WebAssembly", "SharedArrayBuffer", "Atomics", "Promise"].forEach(function (name) {
        Object.defineProperty(globalThis, name, { value: undefined, writable: false, enumerable: false, configurable: false });
    });
})();
