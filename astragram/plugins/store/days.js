// @id             days
// @name           Сколько дней
// @name:en        Day Counter
// @version        1.0
// @author         AstraGram
// @category       tools
// @permissions    commands
// @description    Считает, сколько дней осталось до даты или прошло с неё, и отправляет ответ.
// @description:en Counts the days until a date, or since it, and sends the answer.
// @usage          .days 31.12.2030 → До 31.12.2030: 1470 дн.
// @usage:en       .until 31.12.2030 → Until 31.12.2030: 1470 days

function daysTo(text) {
    var match = /^\s*([0-9]{1,2})[.]([0-9]{1,2})[.]([0-9]{4})\s*$/.exec(text)
    if (!match) {
        return null
    }
    var day = Number(match[1])
    var month = Number(match[2])
    var year = Number(match[3])
    var date = new Date(Date.UTC(year, month - 1, day))
    if (date.getUTCDate() !== day || date.getUTCMonth() !== month - 1) {
        return null
    }
    var now = new Date()
    return Math.round((date.getTime() - Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())) / 86400000)
}

plugin.commands.days = function (args) {
    var days = daysTo(args)
    if (days === null) {
        astra.notify("Напишите дату так: .days 31.12.2030")
        return null
    }
    return days >= 0 ? "До " + args.trim() + ": " + days + " дн." : "С " + args.trim() + " прошло " + -days + " дн."
}

plugin.commands.until = function (args) {
    var days = daysTo(args)
    if (days === null) {
        astra.notify("Write the date as .until 31.12.2030")
        return null
    }
    return days >= 0 ? "Until " + args.trim() + ": " + days + " days" : "Since " + args.trim() + ": " + -days + " days"
}
