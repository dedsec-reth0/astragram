// @id             word-mute
// @name           Стоп-слова
// @name:en        Word Mute
// @version        1.0
// @author         AstraGram
// @category       filters
// @permissions    commands incoming
// @description    Скрывает у вас чужие сообщения с выбранными словами. Команды никому не отправляются. Уже открытый чат обновится, когда вы зайдёте в него снова.
// @description:en Hides other people's messages with the words you choose, only for you. The commands are not sent to anyone. A chat that is already open updates when you enter it again.
// @usage          .mute спойлер — скрывать сообщения с этим словом
// @usage          .unmute спойлер — снова показывать
// @usage          .mutes — ваш список
// @usage:en       .mute spoiler hides messages with this word
// @usage:en       .unmute spoiler shows them again
// @usage:en       .mutes shows your list

function words() {
    return astra.storage.get("words") || []
}

function showList() {
    var list = words()
    astra.notify(list.length > 0 ? "Скрываются сообщения со словами / Hidden words:\n" + list.join("\n") : "Список пуст / The list is empty")
}

plugin.commands.mute = function (args) {
    var word = args.trim().toLowerCase().slice(0, 100)
    var list = words()
    if (word.length > 0 && list.indexOf(word) < 0 && list.length < 200) {
        list.push(word)
        astra.storage.set("words", list)
    }
    showList()
    return null
}

plugin.commands.unmute = function (args) {
    var word = args.trim().toLowerCase()
    astra.storage.set("words", words().filter(function (item) { return item !== word }))
    showList()
    return null
}

plugin.commands.mutes = function () {
    showList()
    return null
}

plugin.shouldHide = function (message) {
    var text = message.text.toLowerCase()
    return words().some(function (word) { return text.indexOf(word) >= 0 })
}
