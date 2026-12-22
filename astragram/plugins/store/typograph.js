// @id             typograph
// @name           Типограф
// @name:en        Typographer
// @version        1.0
// @author         AstraGram
// @category       text
// @permissions    commands
// @description    Ставит кавычки «ёлочки», длинное тире и многоточие, убирает лишние пробелы.
// @description:en Sets proper quotes, em dashes and ellipses and removes extra spaces.
// @usage          .typo Он сказал: "да" - и ушёл... → Он сказал: «да» — и ушёл…

plugin.commands.typo = function (args) {
    var isRussian = /[а-яё]/i.test(args)
    return args
        .replace(/[ \t]+/g, " ")
        .replace(/ ([,.!?;:])/g, "$1")
        .replace(/\.{3}/g, "…")
        .replace(/(^|\n| )(?:-|--) /g, "$1— ")
        .replace(/"([^"\n]*)"/g, isRussian ? "«$1»" : "“$1”")
        .trim()
}
