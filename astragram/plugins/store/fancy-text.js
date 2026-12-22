// @id             fancy-text
// @name           Красивый текст
// @name:en        Fancy Text
// @version        1.0
// @author         AstraGram
// @category       text
// @permissions    commands
// @description    Буквы в кружках, широкие, вверх ногами. Кружки и перевороты — для латиницы.
// @description:en Letters in circles, wide or upside down. Circles and flips are for Latin letters.
// @usage          .bubble hello → ⓗⓔⓛⓛⓞ
// @usage          .wide привет → п р и в е т
// @usage          .flip hello → ollǝɥ

var plain = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
var bubble = "ⓐⓑⓒⓓⓔⓕⓖⓗⓘⓙⓚⓛⓜⓝⓞⓟⓠⓡⓢⓣⓤⓥⓦⓧⓨⓩⒶⒷⒸⒹⒺⒻⒼⒽⒾⒿⓀⓁⓂⓃⓄⓅⓆⓇⓈⓉⓊⓋⓌⓍⓎⓏ"
var flipFrom = "abcdefghijklmnopqrstuvwxyz.,!?'"
var flipTo = "ɐqɔpǝɟƃɥᴉɾʞlɯuodbɹsʇnʌʍxʎz˙'¡¿,"

function replaceLetters(text, from, to) {
    return Array.from(text).map(function (letter) {
        var index = from.indexOf(letter)
        return index < 0 ? letter : to[index]
    })
}

plugin.commands.bubble = function (args) {
    return replaceLetters(args, plain, bubble).join("")
}

plugin.commands.wide = function (args) {
    return Array.from(args).join(" ")
}

plugin.commands.flip = function (args) {
    return replaceLetters(args.toLowerCase(), flipFrom, flipTo).reverse().join("")
}
