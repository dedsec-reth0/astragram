// @id             faces
// @name           Каомодзи
// @name:en        Text Faces
// @version        1.0
// @author         AstraGram
// @category       fun
// @permissions    commands
// @description    Рожицы из символов. Можно дописать текст перед рожицей.
// @description:en Faces made of characters. Text after the command goes before the face.
// @usage          .shrug → ¯\_(ツ)_/¯
// @usage          .table → (╯°□°)╯︵ ┻━┻
// @usage          .unflip, .lenny, .bear, .cry, .hug, .sparkle

var faces = {
    shrug: "¯\\_(ツ)_/¯",
    table: "(╯°□°)╯︵ ┻━┻",
    unflip: "┬─┬ ノ( ゜-゜ノ)",
    lenny: "( ͡° ͜ʖ ͡°)",
    bear: "ʕ•ᴥ•ʔ",
    cry: "(╥﹏╥)",
    hug: "(づ｡◕‿‿◕｡)づ",
    sparkle: "(ﾉ◕ヮ◕)ﾉ*:･ﾟ✧"
}

Object.keys(faces).forEach(function (name) {
    plugin.commands[name] = function (args) {
        return (args.trim() + " " + faces[name]).trim()
    }
})
