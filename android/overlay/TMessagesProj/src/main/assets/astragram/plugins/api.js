// What every AstraGram plugin gets before its own code runs. The app embeds this file (AstraGramUI/BUILD) and
// astragram/plugins/tests/check.js runs the same one, so a plugin is checked against the API it will really have.
var astra = {
    version: __astraVersion,
    log: function (text) { __astraLog(String(text)) },
    // A window with the plugin's name, seen only by the user. Works only while one of the plugin's commands runs.
    notify: function (text) { __astraNotify(String(text)) },
    storage: {
        get: function (key) { var value = __astraStorageGet(String(key)); return value == null ? null : JSON.parse(value) },
        set: function (key, value) { __astraStorageSet(String(key), value === undefined || value === null ? null : JSON.stringify(value)) }
    }
};
var ayu = astra;
var plugin = { commands: {} };
