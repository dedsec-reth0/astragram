// @id             calculator
// @name           Калькулятор
// @name:en        Calculator
// @version        1.0
// @author         AstraGram
// @category       tools
// @permissions    commands
// @description    Считает пример и отправляет его вместе с ответом: + - * / ^ %, скобки.
// @description:en Works out an expression and sends it with the answer: + - * / ^ %, brackets.
// @usage          .calc (2+3)*4 → (2+3)*4 = 20

function calculate(text) {
    var position = 0
    var depth = 0

    function peek() {
        return text.charAt(position)
    }

    function number() {
        var match = /^[0-9]+(\.[0-9]+)?/.exec(text.slice(position, position + 40))
        if (!match) {
            throw new Error("number")
        }
        position += match[0].length
        return parseFloat(match[0])
    }

    function atom() {
        depth += 1
        if (depth > 50) {
            throw new Error("depth")
        }
        var value
        if (peek() === "(") {
            position += 1
            value = sum()
            if (peek() !== ")") {
                throw new Error("bracket")
            }
            position += 1
        } else if (peek() === "-") {
            position += 1
            value = -power()
        } else {
            value = number()
        }
        depth -= 1
        return value
    }

    function power() {
        var base = atom()
        if (peek() === "^") {
            position += 1
            depth += 1
            if (depth > 50) {
                throw new Error("depth")
            }
            var result = Math.pow(base, power())
            depth -= 1
            return result
        }
        return base
    }

    function product() {
        var value = power()
        while (peek() === "*" || peek() === "/" || peek() === "%") {
            var sign = peek()
            position += 1
            var next = power()
            value = sign === "*" ? value * next : sign === "/" ? value / next : value % next
        }
        return value
    }

    function sum() {
        var value = product()
        while (peek() === "+" || peek() === "-") {
            var sign = peek()
            position += 1
            var next = product()
            value = sign === "+" ? value + next : value - next
        }
        return value
    }

    var result = sum()
    if (position !== text.length || !isFinite(result)) {
        throw new Error("rest")
    }
    return parseFloat(result.toPrecision(12))
}

plugin.commands.calc = function (args) {
    var text = args.replace(/\s/g, "").replace(/,/g, ".").replace(/×/g, "*").replace(/[÷:]/g, "/").replace(/−/g, "-")
    try {
        return args.trim() + " = " + String(calculate(text.slice(0, 500))).replace(".", args.indexOf(",") >= 0 ? "," : ".")
    } catch (error) {
        astra.notify("Не получилось посчитать. Пример: .calc (2+3)*4\n\nCould not work it out. Example: .calc (2+3)*4")
        return null
    }
}
