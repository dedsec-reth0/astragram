// @id             units
// @name           Конвертер величин
// @name:en        Unit Converter
// @version        1.0
// @author         AstraGram
// @category       tools
// @permissions    commands
// @description    Переводит километры, мили, килограммы, фунты, градусы и другие единицы. Без интернета, поэтому валют нет.
// @description:en Converts kilometres, miles, kilograms, pounds, degrees and more. Works offline, so no currencies.
// @usage          .conv 10 km mi → 10 km = 6.21 mi
// @usage          .conv 25 c f → 25 °C = 77 °F
// @usage          .conv 5 фунт кг → 5 фунт = 2.27 кг

// The size of each unit in the base unit of its kind.
var kinds = [
    { "mm": 0.001, "мм": 0.001, "cm": 0.01, "см": 0.01, "m": 1, "м": 1, "km": 1000, "км": 1000, "in": 0.0254, "дюйм": 0.0254, "ft": 0.3048, "фут": 0.3048, "yd": 0.9144, "ярд": 0.9144, "mi": 1609.344, "миля": 1609.344 },
    { "g": 0.001, "г": 0.001, "kg": 1, "кг": 1, "t": 1000, "т": 1000, "oz": 0.028349523125, "унция": 0.028349523125, "lb": 0.45359237, "фунт": 0.45359237 },
    { "ml": 0.001, "мл": 0.001, "l": 1, "л": 1, "gal": 3.785411784, "галлон": 3.785411784 },
    { "kmh": 1, "кмч": 1, "ms": 3.6, "мс": 3.6, "mph": 1.609344, "милич": 1.609344 },
    { "mb": 1, "мб": 1, "gb": 1000, "гб": 1000, "tb": 1000000, "тб": 1000000 }
]
var degrees = { "c": "C", "с": "C", "f": "F", "ф": "F", "k": "K", "к": "K" }

function has(object, key) {
    return Object.keys(object).indexOf(key) >= 0
}

function convert(value, from, to) {
    if (has(degrees, from) && has(degrees, to)) {
        var scale = degrees[from]
        var celsius = scale === "C" ? value : scale === "F" ? (value - 32) / 1.8 : value - 273.15
        var target = degrees[to]
        return target === "C" ? celsius : target === "F" ? celsius * 1.8 + 32 : celsius + 273.15
    }
    for (var index = 0; index < kinds.length; index += 1) {
        if (has(kinds[index], from) && has(kinds[index], to)) {
            return value * kinds[index][from] / kinds[index][to]
        }
    }
    return null
}

function label(unit) {
    return has(degrees, unit) ? (degrees[unit] === "K" ? "K" : "°" + degrees[unit]) : unit
}

plugin.commands.conv = function (args) {
    var parts = args.toLowerCase().replace(/[/]/g, "").trim().split(/\s+/)
    var value = parts.length === 3 && /^-?[0-9]{1,15}([.,][0-9]{1,10})?$/.test(parts[0]) ? parseFloat(parts[0].replace(",", ".")) : null
    var result = value === null ? null : convert(value, parts[1], parts[2])
    if (result === null) {
        astra.notify("Пример: .conv 10 km mi\n\nДлина: мм см м км дюйм фут ярд миля\nВес: г кг т унция фунт\nОбъём: мл л галлон\nСкорость: км/ч м/с mph\nДанные: мб гб тб\nТемпература: c f k")
        return null
    }
    var rounded = Math.abs(result) >= 0.01 || result === 0 ? Math.round(result * 100) / 100 : parseFloat(result.toPrecision(3))
    return parts[0] + " " + label(parts[1]) + " = " + rounded + " " + label(parts[2])
}
