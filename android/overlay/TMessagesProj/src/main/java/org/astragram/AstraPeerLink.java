package org.astragram;

import android.net.Uri;

import java.util.ArrayList;

/** A pasted link to a person or a chat finds them where people are searched. */
public class AstraPeerLink {
    /** The username the link names; the query itself when it is no such link (one to a message, an invitation, a sticker set). */
    public static String query(String query) {
        String name = query == null || query.indexOf('.') < 0 && query.indexOf(':') < 0 ? null : username(query);
        return name == null ? query : name;
    }

    private static String username(String query) {
        String text = query.trim();
        String lower = text.toLowerCase();
        if (lower.startsWith("tg://resolve?")) {
            try {
                return valid(Uri.parse(text.replaceFirst("(?i)^tg://", "https://")).getQueryParameter("domain"));
            } catch (Exception e) {
                return null;
            }
        }
        for (String scheme : new String[]{"https://", "http://"}) {
            if (lower.startsWith(scheme)) {
                text = text.substring(scheme.length());
                break;
            }
        }
        ArrayList<String> parts = new ArrayList<>();
        for (String part : text.split("[?#]", 2)[0].split("/")) {
            if (!part.isEmpty()) {
                parts.add(part);
            }
        }
        if (parts.isEmpty()) {
            return null;
        }
        String host = parts.get(0).toLowerCase();
        if (host.equals("t.me") || host.equals("www.t.me") || host.equals("telegram.me") || host.equals("telegram.dog")) {
            return parts.size() == 2 ? valid(parts.get(1)) : null;
        }
        return parts.size() == 1 && host.endsWith(".t.me") ? valid(parts.get(0).substring(0, host.length() - 5)) : null;
    }

    private static String valid(String name) {
        return name != null && name.matches("[A-Za-z][A-Za-z0-9_]{3,31}") ? name : null;
    }
}
