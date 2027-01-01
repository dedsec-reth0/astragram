package org.astragram;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashSet;
import org.telegram.tlgen.*;

/** The backup file, in the iPhone app's format: a file made on one opens on the other. */
public class AstraBackup {
    private static final String FORMAT = "ayugram-ios-backup";

    /** Protection a file from someone else must not switch off. */
    private static final String[] PROTECTION = {"biometricForAstraGram", "hideInAppSwitcher", "blockThirdPartyKeyboards", "warnSuspiciousLinks",
        "stripLinkTrackers", "clipboardExpire", "clipboardLocalOnly", "hideOwnPhone", "showOthersVisualMarks"};
    private static final String[] TURNED_OFF = {"serverConnection", "botWidgets"};
    /** Addresses the user's key and messages go to, and the badge that changes the account's name: this device's own. */
    private static final String[] OWN = {"aiEndpoint", "aiConsentEndpoint", "aiApiKey", "streakBotUsername", "streakBotURL", "astraBadge", "astraBadgeAsked"};

    private static final String[] CHATS = {"lockedChats", "ghostExceptions", "onlineAlertPeerIds"};

    public static JSONObject export() throws Exception {
        return export(-1);
    }

    /** With an account: a file that stays in a chat of the user's, where no hidden chat may be named. */
    static JSONObject export(int withoutHiddenOf) throws Exception {
        JSONObject object = new JSONObject();
        object.put("format", FORMAT);
        object.put("version", 1);
        JSONObject settings = AstraConfig.toJson();
        settings.put("aiApiKey", "");
        AstraGhostSchedule.putOwn(settings);
        for (String name : CHATS) {
            JSONArray ids = settings.optJSONArray(name), result = new JSONArray();
            for (int i = 0; ids != null && i < ids.length(); i++) {
                long id = ids.getLong(i);
                if (withoutHiddenOf < 0 || !isHidden(id)) {
                    addPeer(result, id);
                }
            }
            settings.put(name, result);
        }
        object.put("peerIds", "ios");
        object.put("settings", settings);
        object.put("plugins", new JSONArray(AstraScreens.pluginSources()));
        return object;
    }

    /** These lists are common to all accounts: a chat hidden in any of them counts. */
    private static boolean isHidden(long id) {
        for (int account = 0; account < org.telegram.messenger.UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (org.telegram.messenger.UserConfig.getInstance(account).isClientActivated() && AstraHiddenChats.isHiddenByAny(account, id)) {
                return true;
            }
        }
        return false;
    }

    /** The iPhone app's number of a chat: the low 32 bits of its ID, three bits of its kind, the rest of the ID. */
    private static long peer(long kind, long id) {
        return id >>> 32 << 35 | kind << 32 | id & 0xffffffffL;
    }

    private static void addPeer(JSONArray to, long dialogId) {
        if (dialogId > 0) {
            to.put(peer(0, dialogId));
            return;
        }
        if (org.telegram.messenger.DialogObject.isEncryptedDialog(dialogId)) {
            return; // a secret chat is only on this device
        }
        TLGen_Chat chat = null;
        for (int account = 0; chat == null && account < org.telegram.messenger.UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (org.telegram.messenger.UserConfig.getInstance(account).isClientActivated()) {
                chat = org.telegram.messenger.MessagesController.getInstance(account).getChat(-dialogId);
            }
        }
        // Of a chat that is not loaded the kind is not known: one of the two numbers is nobody's.
        if (chat == null || !org.telegram.messenger.ChatObject.isChannel(chat)) {
            to.put(peer(1, -dialogId));
        }
        if (chat == null || org.telegram.messenger.ChatObject.isChannel(chat)) {
            to.put(peer(2, -dialogId));
        }
    }

    /** 0 for a chat that cannot be here. */
    private static long dialogId(long peer) {
        long id = peer >>> 35 << 32 | peer & 0xffffffffL;
        long kind = peer >>> 32 & 7;
        return kind == 0 ? id : kind == 1 || kind == 2 ? -id : 0;
    }

    static boolean isBackup(JSONObject object) {
        return FORMAT.equals(object.optString("format")) && (object.optJSONObject("settings") != null || object.optJSONArray("plugins") != null);
    }

    public static boolean importFrom(JSONObject object) throws Exception {
        if (!FORMAT.equals(object.optString("format"))) {
            return false;
        }
        JSONObject settings = object.optJSONObject("settings");
        if (settings != null) {
            AstraGhostSchedule.restoreOwn();
            // Android's own files up to 1.0.134 had its own numbers; only they have this setting and not the mark.
            if (object.has("peerIds") || !settings.has("iosLook")) {
                for (String name : CHATS) {
                    JSONArray ids = settings.optJSONArray(name), result = new JSONArray();
                    HashSet<Long> known = new HashSet<>();
                    for (int i = 0; ids != null && i < ids.length(); i++) {
                        long id = dialogId(ids.getLong(i));
                        if (id != 0 && known.add(id)) {
                            result.put(id);
                        }
                    }
                    if (ids != null) {
                        settings.put(name, result);
                    }
                }
            }
            for (String name : OWN) {
                settings.remove(name);
            }
            for (String name : PROTECTION) {
                if (AstraConfig.getBool(name)) {
                    settings.put(name, true);
                }
            }
            for (String name : TURNED_OFF) {
                if (!AstraConfig.getBool(name)) {
                    settings.put(name, false);
                }
            }
            ArrayList<Long> locked = new ArrayList<>(AstraConfig.lockedChats);
            HashSet<Long> known = new HashSet<>(locked);
            JSONArray added = settings.optJSONArray("lockedChats");
            for (int i = 0; added != null && i < added.length(); i++) {
                if (known.add(added.getLong(i))) {
                    locked.add(added.getLong(i));
                }
            }
            settings.put("lockedChats", new JSONArray(locked));
            settings.put("keptMediaLimitGB", Math.max(0, Math.min(1000, settings.optInt("keptMediaLimitGB", 1))));
            boolean premium = AstraConfig.localPremium;
            AstraConfig.importJson(settings);
            if (premium != AstraConfig.localPremium) {
                AstraScreens.premiumChanged();
            }
            AstraHiddenChats.closedChanged();
        }
        JSONArray plugins = object.optJSONArray("plugins");
        if (plugins != null) {
            ArrayList<String> sources = new ArrayList<>();
            for (int i = 0; i < plugins.length(); i++) {
                sources.add(plugins.getString(i));
            }
            AstraScreens.importPlugins(sources);
        }
        return true;
    }
}
