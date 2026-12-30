package org.astragram;

/** AstraGram's public addresses, in one place. */
public class AstraLinks {
    public static final String NEWS_CHANNEL = "https://t.me/astragram_news";

    public static String installPage() {
        return "https://dedsec-reth0.github.io/astragram/install/?lang=" + (AstraStrings.ru() ? "ru" : "en");
    }
}
