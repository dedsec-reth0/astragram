// @id             layout-fix
// @name           Другая раскладка
// @name:en        Layout Fixer
// @version        1.0
// @author         AstraGram
// @category       text
// @permissions    commands
// @description    Исправляет текст, набранный не в той раскладке.
// @description:en Fixes text typed in the wrong keyboard layout (English and Russian).
// @usage          .layout ghbdtn → привет
// @usage          .layout руддщ → hello

var english = "`qwertyuiop[]asdfghjkl;'zxcvbnm,.~QWERTYUIOP{}ASDFGHJKL:\"ZXCVBNM<>"
var russian = "ёйцукенгшщзхъфывапролджэячсмитьбюЁЙЦУКЕНГШЩЗХЪФЫВАПРОЛДЖЭЯЧСМИТЬБЮ"

plugin.commands.layout = function (args) {
    var isRussian = /[а-яё]/i.test(args)
    var from = isRussian ? russian : english
    var to = isRussian ? english : russian
    return args.split("").map(function (letter) {
        var index = from.indexOf(letter)
        return index < 0 ? letter : to[index]
    }).join("")
}
