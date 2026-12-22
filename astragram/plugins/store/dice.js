// @id             dice
// @name           Кубики и жребий
// @name:en        Dice and Lots
// @version        1.0
// @author         AstraGram
// @category       fun
// @permissions    commands
// @description    Кубики, монетка, случайный выбор и шар предсказаний. Результат случайный, но собеседник не может это проверить.
// @description:en Dice, a coin, a random pick and a magic ball. The result is random, but the other person cannot check that.
// @usage          .roll 2d6 → 🎲 2d6: 3 + 5 = 8
// @usage          .coin → 🪙 Орёл
// @usage          .pick пицца, суши → 👉 суши
// @usage          .ball Сдам экзамен? → 🎱 Сдам экзамен? Скорее да
// @usage:en       .roll 2d6 → 🎲 2d6: 3 + 5 = 8
// @usage:en       .flipcoin → 🪙 Heads
// @usage:en       .pick pizza, sushi → 👉 sushi

function random(count) {
    return Math.floor(Math.random() * count)
}

plugin.commands.roll = function (args) {
    var match = /^\s*([0-9]{0,2})[dд]([0-9]{1,4})\s*$/i.exec(args) || ["", "1", "6"]
    var count = Math.min(Math.max(Number(match[1] || "1"), 1), 20)
    var sides = Math.max(Number(match[2]), 2)
    var rolls = []
    for (var index = 0; index < count; index += 1) {
        rolls.push(random(sides) + 1)
    }
    var total = rolls.reduce(function (sum, roll) { return sum + roll }, 0)
    return "🎲 " + count + "d" + sides + ": " + (count > 1 ? rolls.join(" + ") + " = " : "") + total
}

plugin.commands.coin = function () {
    return "🪙 " + ["Орёл", "Решка"][random(2)]
}

plugin.commands.flipcoin = function () {
    return "🪙 " + ["Heads", "Tails"][random(2)]
}

plugin.commands.pick = function (args) {
    var options = args.split(",").map(function (option) { return option.trim() }).filter(function (option) { return option.length > 0 })
    if (options.length < 2) {
        astra.notify("Напишите варианты через запятую: .pick пицца, суши\n\nSeparate the options with commas: .pick pizza, sushi")
        return null
    }
    return "👉 " + options[random(options.length)]
}

plugin.commands.ball = function (args) {
    var answers = ["Да", "Нет", "Скорее да", "Скорее нет", "Спроси позже", "Без сомнений", "Даже не думай", "Звёзды говорят «да»"]
    return ("🎱 " + args.trim()).trim() + " " + answers[random(answers.length)]
}
