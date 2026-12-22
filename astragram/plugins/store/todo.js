// @id             todo
// @name           Список дел
// @name:en        Checklist
// @version        1.0
// @author         AstraGram
// @category       tools
// @permissions    commands
// @description    Делает из слов через запятую аккуратный список.
// @description:en Turns words separated by commas into a neat list.
// @usage          .todo молоко, хлеб, сыр → ☐ молоко ☐ хлеб ☐ сыр (каждый пункт с новой строки)
// @usage          .list раз, два → 1. раз 2. два
// @usage:en       .todo milk, bread → ☐ milk ☐ bread (each on its own line)
// @usage:en       .list one, two → 1. one 2. two

function items(args) {
    return args.split(/[,\n]/).map(function (item) { return item.trim() }).filter(function (item) { return item.length > 0 })
}

plugin.commands.todo = function (args) {
    return items(args).map(function (item) { return "☐ " + item }).join("\n")
}

plugin.commands.list = function (args) {
    return items(args).map(function (item, index) { return (index + 1) + ". " + item }).join("\n")
}
