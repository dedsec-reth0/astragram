// @id             morse
// @name           Азбука Морзе
// @name:en        Morse Code
// @version        1.0
// @author         AstraGram
// @category       fun
// @permissions    commands
// @description    Переводит текст в азбуку Морзе и обратно, русский и английский.
// @description:en Turns text into Morse code and back, English and Russian.
// @usage          .morse sos → ... --- ...
// @usage          .unmorse ... --- ... — расшифровка, её видите только вы
// @usage:en       .morse sos → ... --- ...
// @usage:en       .unmorse ... --- ... shows the text, only to you

var latin = {
    a: ".-", b: "-...", c: "-.-.", d: "-..", e: ".", f: "..-.", g: "--.", h: "....", i: "..", j: ".---", k: "-.-", l: ".-..", m: "--",
    n: "-.", o: "---", p: ".--.", q: "--.-", r: ".-.", s: "...", t: "-", u: "..-", v: "...-", w: ".--", x: "-..-", y: "-.--", z: "--..",
    "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-", "5": ".....", "6": "-....", "7": "--...", "8": "---..", "9": "----.",
    "?": "..--..", "!": "-.-.--", ",": "--..--", ".": ".-.-.-"
}
var cyrillic = {
    "а": ".-", "б": "-...", "в": ".--", "г": "--.", "д": "-..", "е": ".", "ё": ".", "ж": "...-", "з": "--..", "и": "..", "й": ".---",
    "к": "-.-", "л": ".-..", "м": "--", "н": "-.", "о": "---", "п": ".--.", "р": ".-.", "с": "...", "т": "-", "у": "..-", "ф": "..-.",
    "х": "....", "ц": "-.-.", "ч": "---.", "ш": "----", "щ": "--.-", "ъ": "--.--", "ы": "-.--", "ь": "-..-", "э": "..-..", "ю": "..--", "я": ".-.-"
}

function encode(letter) {
    var alphabet = Object.keys(latin).indexOf(letter) >= 0 ? latin : cyrillic
    return Object.keys(alphabet).indexOf(letter) >= 0 ? alphabet[letter] : ""
}

function decode(code, alphabet) {
    return code.split("/").map(function (word) {
        return word.trim().split(/\s+/).map(function (sign) {
            var letter = Object.keys(alphabet).filter(function (key) { return alphabet[key] === sign })[0]
            return letter || (alphabet === cyrillic && decodeSign(sign)) || "?"
        }).join("")
    }).join(" ")
}

// Digits and punctuation are the same in both alphabets.
function decodeSign(sign) {
    return Object.keys(latin).filter(function (key) { return latin[key] === sign && !/[a-z]/.test(key) })[0]
}

plugin.commands.morse = function (args) {
    return args.trim().toLowerCase().split(/\s+/).map(function (word) {
        return Array.from(word).map(encode).filter(function (sign) { return sign.length > 0 }).join(" ")
    }).filter(function (word) { return word.length > 0 }).join(" / ")
}

plugin.commands.unmorse = function (args) {
    var code = args.replace(/[—–]/g, "--").replace(/…/g, "...").slice(0, 1000)
    astra.notify("EN: " + decode(code, latin) + "\nRU: " + decode(code, cyrillic))
    return null
}
