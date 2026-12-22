// @id             clean-links
// @name           Чистые ссылки
// @name:en        Clean Links
// @version        1.0
// @author         AstraGram
// @category       privacy
// @permissions    outgoing
// @description    Убирает из ссылок, которые вы отправляете, рекламные метки: utm, fbclid, gclid, igsh, метку «поделиться» YouTube и Spotify. Сама ссылка остаётся прежней.
// @description:en Removes tracking tags from the links you send: utm, fbclid, gclid, igsh, the YouTube and Spotify share tags. The link itself stays the same.
// @usage          site.com/page?utm_source=ads&id=5 → site.com/page?id=5

var trackers = ["fbclid", "gclid", "dclid", "yclid", "ysclid", "msclkid", "twclid", "ttclid", "igshid", "igsh", "mc_cid", "mc_eid", "_openstat"]
// "si" is a share tag only on these sites; elsewhere it may mean something.
var shareSites = ["youtu.be", "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "open.spotify.com"]

function isTracker(parameter, site) {
    var name = parameter.split("=")[0].toLowerCase()
    return name.indexOf("utm_") === 0 || trackers.indexOf(name) >= 0 || (name === "si" && shareSites.indexOf(site) >= 0)
}

plugin.onOutgoing = function (text) {
    return text.replace(/(https?:[/][/])([^\s/?#]+)([^\s?#]*)[?]([^\s#]+)/gi, function (whole, scheme, site, path, query) {
        var parameters = query.split("&")
        var kept = parameters.filter(function (parameter) { return !isTracker(parameter, site.toLowerCase()) })
        if (kept.length === parameters.length) {
            return whole
        }
        return scheme + site + path + (kept.length > 0 ? "?" + kept.join("&") : "")
    })
}
