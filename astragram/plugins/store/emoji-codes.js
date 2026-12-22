// @id             emoji-codes
// @name           Эмодзи по словам
// @name:en        Emoji Codes
// @version        1.0
// @author         AstraGram
// @category       text
// @permissions    commands outgoing
// @description    Меняет слова в двоеточиях на эмодзи, когда вы отправляете сообщение. Остальной текст не трогает.
// @description:en Turns words between colons into emoji when you send a message. Leaves other text alone.
// @usage          Это :огонь: → Это 🔥
// @usage          .emoji — список слов, его видите только вы
// @usage:en       It's :fire: → It's 🔥
// @usage:en       .emoji shows the list of words, only to you

var codes = {
    "огонь": "🔥", "fire": "🔥",
    "сердце": "❤️", "heart": "❤️",
    "смех": "😂", "joy": "😂",
    "палец": "👍", "thumbsup": "👍",
    "привет": "👋", "wave": "👋",
    "праздник": "🎉", "tada": "🎉",
    "глаза": "👀", "eyes": "👀",
    "слёзы": "😭", "sob": "😭",
    "думаю": "🤔", "thinking": "🤔",
    "спасибо": "🙏", "pray": "🙏",
    "сто": "💯", "100": "💯",
    "ракета": "🚀", "rocket": "🚀",
    "череп": "💀", "skull": "💀",
    "звезда": "⭐️", "star": "⭐️",
    "да": "✅", "check": "✅",
    "нет": "❌", "x": "❌",
    "кофе": "☕️", "coffee": "☕️",
    "сон": "😴", "sleeping": "😴"
}

plugin.onOutgoing = function (text) {
    return text.replace(/:([a-zа-яё0-9]{1,12}):/gi, function (whole, word, offset) {
        // "10:100:20" is a time or a score, not an emoji.
        if (/[0-9]/.test(text.charAt(offset - 1)) || /[0-9]/.test(text.charAt(offset + whole.length))) {
            return whole
        }
        var key = word.toLowerCase()
        return Object.keys(codes).indexOf(key) < 0 ? whole : codes[key]
    })
}

plugin.commands.emoji = function () {
    astra.notify(Object.keys(codes).map(function (word) { return codes[word] + " :" + word + ":" }).join("\n"))
    return null
}
