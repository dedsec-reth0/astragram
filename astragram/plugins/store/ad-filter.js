// @id             ad-filter
// @name           Антиспам
// @name:en        Spam Filter
// @version        1.0
// @author         AstraGram
// @category       filters
// @permissions    incoming
// @description    Скрывает у вас явный спам в чатах: казино и ставки, «лёгкий заработок», раздачи криптовалют. Нужны сразу два признака, поэтому обычный разговор о казино не пропадёт.
// @description:en Hides obvious spam in your chats: casinos and betting, "easy money", crypto giveaways. It takes two signs at once, so ordinary talk about a casino stays.
// @usage          Включите, и он работает сам
// @usage:en       Turn it on and it works by itself

var topics = [
    /казино|букмекер|фриспин|1xbet|1win|casino|free ?spins/i,
    /(л[её]гк|быстр|пассивн)[а-яё]{1,5} (заработ|доход|деньг)|доход от [0-9]|easy money|passive income/i,
    /airdrop|раздач[а-яё]{1,3} (крипт|токен|usdt|btc|ton)|crypto giveaway/i
]
var calls = [
    /пиши(те)? (мне )?(в )?(лс|личк|личные|директ|\+)|жми|переходи(те)? по|успей|промокод|регистрир/i,
    /(dm|write|text|message) me|sign up|promo ?code|click|join now|hurry/i,
    /https?:|[@][a-z0-9_]{4}|t[.]me/i
]

plugin.shouldHide = function (message) {
    var text = message.text.slice(0, 4096)
    var matches = function (pattern) { return pattern.test(text) }
    return topics.some(matches) && calls.some(matches)
}
