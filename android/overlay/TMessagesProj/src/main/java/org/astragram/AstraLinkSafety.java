package org.astragram;

import android.content.Context;
import android.net.Uri;

import java.util.Arrays;
import java.util.HashSet;
import java.util.Locale;

/** What is checked about an external link before it opens: trackers are taken out, a suspicious one is asked about. */
public class AstraLinkSafety {
    private static final String[] OTHER_APPS = {"googlechrome", "firefox", "opera-http", "microsoft-edge", "brave", "duckduckgo", "intent", "market"};
    private static final HashSet<String> TRACKERS = new HashSet<>(Arrays.asList(
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "ysclid", "twclid", "ttclid",
        "igshid", "igsh", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "vero_id", "oly_anon_id", "oly_enc_id",
        "s_cid", "li_fat_id", "_openstat", "rb_clickid", "wickedid", "srsltid"));
    private static final String[] TELEGRAM = {
        "telegram.org", "t.me", "telegram.me", "telegram.dog", "telegra.ph", "telesco.pe", "tg.dev", "fragment.com",
        "tdesktop.com", "telegram.space", "contest.com", "graph.org"};
    private static final HashSet<String> DANGEROUS = new HashSet<>(Arrays.asList(
        "apk", "apks", "xapk", "exe", "scr", "bat", "cmd", "msi", "pif", "vbs", "jar", "ps1", "lnk", "dmg", "pkg", "ipa",
        "mobileconfig", "deb", "sh", "hta", "reg"));

    private static String confirmed;

    private static Uri web(String link) {
        Uri uri = Uri.parse(link);
        String scheme = uri.getScheme();
        if (scheme == null) {
            uri = Uri.parse("http://" + link);
            return uri.getHost() == null ? null : uri;
        }
        return scheme.equalsIgnoreCase("http") || scheme.equalsIgnoreCase("https") ? uri : null;
    }

    static String removingTrackers(String link) {
        Uri uri = web(link);
        String query = uri == null ? null : uri.getEncodedQuery();
        if (query == null || query.isEmpty()) {
            return link;
        }
        String host = uri.getHost() == null ? "" : uri.getHost().toLowerCase(Locale.ROOT);
        boolean media = host.endsWith("youtube.com") || host.endsWith("youtu.be") || host.endsWith("spotify.com");
        StringBuilder kept = new StringBuilder();
        boolean removed = false;
        for (String item : query.split("&")) {
            String name = item.split("=", 2)[0].toLowerCase(Locale.ROOT);
            if (name.startsWith("utm_") || TRACKERS.contains(name) || name.equals("si") && media) {
                removed = true;
                continue;
            }
            kept.append(kept.length() == 0 ? "" : "&").append(item);
        }
        if (!removed) {
            return link;
        }
        int start = link.indexOf('?');
        int end = link.indexOf('#', start);
        return link.substring(0, start) + (kept.length() == 0 ? "" : "?" + kept) + (end < 0 ? "" : link.substring(end));
    }

    /** What is suspicious about the link, null when nothing is. */
    static String warning(String link) {
        String scheme = Uri.parse(link).getScheme();
        if (scheme != null) {
            for (String other : OTHER_APPS) {
                if (scheme.toLowerCase(Locale.ROOT).startsWith(other)) {
                    return AstraStrings.t("Ссылка открывает другое приложение в обход проверки адреса.", "The link opens another app, past the check of its address.");
                }
            }
        }
        Uri uri = web(link);
        String host = uri == null ? null : uri.getHost();
        if (host == null || host.isEmpty()) {
            return null;
        }
        // A capital I reads as a small l ("teIegram"): compared before lowercasing.
        host = host.replace('I', 'l').toLowerCase(Locale.ROOT);
        boolean ascii = true;
        for (int i = 0; i < host.length(); i++) { // chars() is not there on Android 6
            ascii &= host.charAt(i) < 128;
        }
        if (host.contains("xn--") || !ascii) {
            return AstraStrings.t("В адресе сайта буквы из другого алфавита. Так подделывают известные сайты.", "The site's address has letters of another alphabet. Known sites are imitated this way.");
        }
        if (host.contains(":") || host.matches("(0x[0-9a-f]+|[0-9]+)(\\.(0x[0-9a-f]+|[0-9]+)){0,3}")) {
            return AstraStrings.t("Вместо имени сайта в ссылке только IP-адрес.", "The link has an IP address instead of a site's name.");
        }
        boolean telegram = false;
        for (String known : TELEGRAM) {
            telegram |= host.equals(known) || host.endsWith("." + known);
        }
        if (!telegram && host.replace("-", "").replace('1', 'l').replace('0', 'o').replace("rn", "m").replace('q', 'g').contains("telegram")) {
            return AstraStrings.t("Сайт выдаёт себя за Telegram, но Telegram не принадлежит. Не вводите на нём номер и код.", "The site poses as Telegram but is not Telegram's. Do not enter your number or code there.");
        }
        String path = uri.getPath() == null ? "" : uri.getPath().toLowerCase(Locale.ROOT);
        int dot = path.lastIndexOf('.');
        if (dot >= 0 && DANGEROUS.contains(path.substring(dot + 1))) {
            return AstraStrings.t("Ссылка скачивает файл, который может установить программу.", "The link downloads a file that can install a program.");
        }
        return null;
    }

    /** Checks a link that is about to open: the link to open, or null when the user is asked first. */
    public static Uri check(Context context, Uri uri, Runnable open) {
        String link = uri.toString();
        if (AstraConfig.stripLinkTrackers) {
            String clean = removingTrackers(link);
            if (!clean.equals(link)) {
                link = clean;
                uri = Uri.parse(clean);
            }
        }
        if (!AstraConfig.warnSuspiciousLinks) {
            return uri;
        }
        if (link.equals(confirmed)) {
            confirmed = null;
            return uri;
        }
        String warning = warning(link);
        Context activity = org.telegram.messenger.AndroidUtilities.findActivity(context);
        if (warning == null || activity == null) {
            return uri;
        }
        String shown = link;
        AstraUI.confirm(activity, AstraStrings.t("Подозрительная ссылка", "Suspicious Link"), warning + "\n\n" + (link.length() > 300 ? link.substring(0, 300) + "…" : link),
            AstraStrings.t("Всё равно открыть", "Open Anyway"), true, () -> {
                confirmed = shown;
                open.run();
            });
        return null;
    }
}
