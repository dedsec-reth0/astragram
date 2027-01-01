package org.astragram;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.TextUtils;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;

import java.lang.reflect.Field;
import java.lang.reflect.Modifier;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * AstraGram's settings. Every public volatile field is one setting; its name and default are the ones of the iPhone
 * app, so a backup made on one opens on the other. Fields are read directly from any thread and changed through
 * {@link #set(String, Object)} (or by assigning the field and calling {@link #save()}).
 */
public class AstraConfig {
    public static volatile boolean hideOnlineStatus = false;
    public static volatile boolean hideReadReceipts = false;
    public static volatile boolean hideStoryViews = false;
    public static volatile boolean hideTyping = false;
    public static volatile boolean hideMessageContentsRead = false;
    public static volatile boolean markReadAfterSend = true;
    public static volatile boolean saveDeletedMessages = true;
    public static volatile boolean keepDeletedMessagesInChat = true;
    public static volatile boolean saveEditHistory = true;
    public static volatile boolean showPreviousText = true;
    public static volatile boolean saveDeletedInChannels = true;
    public static volatile boolean keepSelfDestructingMedia = true;
    public static volatile boolean markReadAfterReaction = true;
    public static volatile boolean sendViaSchedule = true;
    public static volatile boolean hideBlockedUsersMessages = false;
    public static volatile boolean removeCopyRestrictions = true;
    /** Telegram 13.5.0 lets a person connect a model of their own provider to an agent bot: not in AstraGram. */
    public static final boolean AI_PROVIDERS = false;
    public static volatile boolean allowScreenshots = true;
    public static volatile boolean streamerMode = false;
    public static volatile boolean showServiceMessageTime = false;
    public static volatile boolean simpleReplies = false;
    public static volatile boolean hideSimilarChannels = false;
    public static volatile boolean hideFolderCounters = false;
    public static volatile boolean hideAllChatsFolder = false;
    public static volatile boolean foldersAtBottom = false;
    public static volatile boolean increaseRecentStickers = true;
    public static volatile boolean confirmMessageSend = false;
    public static volatile boolean localPremium = false;
    public static volatile boolean showRegistrationDate = true;
    public static volatile boolean wideMessages = false;
    public static volatile boolean channelBadge = true;
    public static volatile boolean checkForUpdates = true;
    public static volatile boolean backgroundNotifications = true;
    public static volatile boolean quietMentionsAndPins = true;
    public static volatile boolean keepAliveInBackground = true;
    public static volatile boolean dedsecSilence = false;
    public static volatile boolean roundProfileButtons = false;
    public static volatile boolean musicCapsule = true;
    public static volatile boolean contactsTab = true;
    public static volatile boolean callsTab = true;
    public static volatile boolean newsTabOptIn = false;
    public static volatile boolean iosLook = false;
    public static volatile boolean monochrome = false;
    public static volatile boolean hideInAppSwitcher = false;
    public static volatile boolean blockThirdPartyKeyboards = false;
    public static volatile boolean biometricForAstraGram = false;
    public static volatile ArrayList<Long> lockedChats = new ArrayList<>();
    public static volatile boolean warnSuspiciousLinks = true;
    public static volatile boolean stripLinkTrackers = true;
    public static volatile boolean clipboardExpire = false;
    public static volatile boolean clipboardLocalOnly = false;
    public static volatile String aiConsentEndpoint = "";
    public static volatile boolean monochromePlainBackground = false;
    public static volatile boolean astraBadge = false;
    public static volatile boolean astraBadgeAsked = false;
    public static volatile String streakBotUsername = "";
    public static volatile String streakBotURL = "";
    public static volatile int glassMaterial = 0;
    public static volatile boolean springPresses = false;
    public static volatile boolean showAstraGiftRibbon = false;
    public static volatile boolean showOwnVisualMarks = false;
    public static volatile boolean showOthersVisualMarks = true;
    public static volatile boolean hideShareButton = false;
    public static volatile boolean onDeviceTranscription = false;
    public static volatile int keptMediaLimitGB = 1;
    public static volatile ArrayList<Long> ghostExceptions = new ArrayList<>();
    public static volatile boolean ghostScheduleEnabled = false;
    public static volatile int ghostScheduleStart = 23 * 60;
    public static volatile int ghostScheduleEnd = 8 * 60;
    public static volatile ArrayList<Long> onlineAlertPeerIds = new ArrayList<>();
    public static volatile boolean disableGreetingSticker = false;
    public static volatile boolean hideKeyboardOnScroll = false;
    public static volatile boolean commaAfterMention = false;
    public static volatile boolean hideSendAsPeer = false;
    public static volatile boolean disableMarkdown = false;
    public static volatile int doubleTapAction = 0;
    public static volatile boolean showPollResultsBeforeVoting = false;
    public static volatile boolean hideStickerTime = false;
    public static volatile int stickerSizePercent = 100;
    public static volatile boolean filterZalgo = false;
    public static volatile boolean hideReactionsPrivate = false;
    public static volatile boolean hideReactionsGroups = false;
    public static volatile boolean hideReactionsChannels = false;
    public static volatile boolean removeBubbleTail = false;
    public static volatile boolean exactNumbers = false;
    public static volatile boolean hideComposeButton = false;
    public static volatile boolean alwaysSendHD = false;
    public static volatile boolean hideCameraTile = false;
    public static volatile int videoSeekSeconds = 10; // as in Telegram for Android; the iPhone's own is 15
    public static volatile boolean inlineCalculator = false;
    public static volatile boolean pauseMediaOnMinimize = false;
    public static volatile boolean relativeLastSeen = false;
    public static volatile boolean showObservedActivity = true;
    public static volatile boolean galleryVideoNoteButton = true;
    public static volatile boolean showAppStoreRestricted = true;
    public static volatile String chatListTitle = "";
    public static volatile boolean hideOwnPhone = false;
    public static volatile boolean showDataCenter = false;
    public static volatile boolean squareAvatars = false;
    public static volatile boolean confirmVoiceSend = false;
    public static volatile int voiceEffect = 0;
    public static volatile boolean voiceEffectInCalls = true;
    public static volatile boolean voiceEffectInRecordings = true;
    public static volatile boolean soundpadInCalls = true;
    public static volatile boolean dimDeletedMessages = false;
    public static volatile boolean chatReveal = true;
    public static volatile boolean revealSpoilers = false;
    public static volatile boolean sendSilentlyByDefault = false;
    public static volatile boolean hidePremiumStatuses = false;
    public static volatile boolean hideAppBadge = false;
    public static volatile int screenEffect = 0;
    public static volatile int screenEffectIntensity = 1;
    public static volatile int screenEffectSize = 100;
    public static volatile String customEffectSymbols = "❄️";
    public static volatile int customEffectSize = 100;
    public static volatile int customEffectSpeed = 100;
    public static volatile int customEffectWind = 0;
    public static volatile boolean customEffectRise = false;
    public static volatile boolean customEffectSpin = true;
    public static volatile int keyboardStyle = 0;
    public static volatile boolean customKeyboard = false;
    public static volatile String keyboardThemeId = "astra";
    public static volatile ArrayList<String> keyboardLanguages = new ArrayList<>(Arrays.asList("ru", "en"));
    public static volatile boolean keyboardSuggestions = true;
    public static volatile boolean serverConnection = true;
    public static volatile boolean botWidgets = true;
    public static volatile boolean doubleBottomMark = true;
    public static volatile boolean hideStickersFromOthers = false;
    public static volatile boolean hideGifsFromOthers = false;
    public static volatile ArrayList<String> messageTemplates = new ArrayList<>();
    public static volatile ArrayList<String> keywordAlerts = new ArrayList<>();
    public static volatile String aiEndpoint = "https://api.openai.com/v1";
    public static volatile String aiApiKey = "";
    public static volatile String aiModel = "gpt-4o-mini";
    public static volatile String deletedMark = "⌫";
    public static volatile String editedMark = "";
    public static volatile boolean showMessageSeconds = false;
    public static volatile boolean showPeerId = true;
    public static volatile boolean hideSponsoredMessages = false;
    public static volatile boolean hideStoriesInChatList = false;
    public static volatile boolean confirmStickerSend = false;
    public static volatile boolean hapticFeedback = true;
    public static volatile boolean messageFiltersEnabled = false;
    public static volatile ArrayList<String> messageFilters = new ArrayList<>();

    private static final HashMap<String, Field> fields = new HashMap<>();
    private static final HashMap<String, Object> defaults = new HashMap<>();
    /** What the user chose for a setting that is switched off remotely: kept, saved and exported instead of "off". */
    private static final HashMap<String, Object> chosen = new HashMap<>();
    private static final CopyOnWriteArrayList<Runnable> listeners = new CopyOnWriteArrayList<>();
    private static final java.util.List<String> LONG_LISTS = Arrays.asList("lockedChats", "ghostExceptions", "onlineAlertPeerIds");
    private static boolean loaded;

    static {
        for (Field field : AstraConfig.class.getDeclaredFields()) {
            int m = field.getModifiers();
            if (Modifier.isPublic(m) && Modifier.isStatic(m) && Modifier.isVolatile(m)) {
                fields.put(field.getName(), field);
                try {
                    defaults.put(field.getName(), copy(field.get(null)));
                } catch (Throwable e) {
                    FileLog.e(e);
                }
            }
        }
        load();
    }

    /** Touching the class loads the settings; called first thing at launch. */
    public static void init() {
        load();
    }

    private static Object copy(Object value) {
        return value instanceof ArrayList ? new ArrayList<>((ArrayList<?>) value) : value;
    }

    public static SharedPreferences prefs() {
        return ApplicationLoader.applicationContext.getSharedPreferences("astragram", Context.MODE_PRIVATE);
    }

    /** Reads the settings if that has not been done; false while the app itself has not started. */
    public static boolean ready() {
        load();
        return loaded;
    }

    private static synchronized void load() {
        if (loaded || ApplicationLoader.applicationContext == null) {
            return;
        }
        loaded = true;
        try {
            String json = prefs().getString("settings", null);
            JSONObject settings = json == null ? null : new JSONObject(json);
            if (!prefs().contains("androidSeek")) {
                // Until this version the step did nothing, and the iPhone's default was saved with the other settings.
                SharedPreferences.Editor editor = prefs().edit().putBoolean("androidSeek", true);
                if (settings != null && settings.optInt("videoSeekSeconds") == 15) {
                    settings.put("videoSeekSeconds", 10);
                    editor.putString("settings", settings.toString());
                }
                editor.apply();
            }
            if (settings != null) {
                apply(settings);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        applyRemote();
        if (!aiApiKey.isEmpty() || prefs().contains(AI_KEY)) {
            org.telegram.messenger.Utilities.globalQueue.postRunnable(() -> {
                String key = aiKey();
                if (!key.isEmpty() && !key.equals(sealedAiKey)) {
                    // Written by an older version, or while the Keystore did not work.
                    save();
                } else {
                    notifyChanged();
                }
            });
        }
    }

    // The AI key is kept apart from the other settings, encrypted. Where the Keystore does not work it stays among them.

    private static final String AI_KEY = "aiKeySealed";
    /** The key that the encrypted copy in the preferences holds; null while none was read or written. */
    private static String sealedAiKey;
    private static boolean aiKeyRead;
    private static boolean keystoreFailed;

    /** The AI key. The Keystore is too slow for the launch, so {@link #aiApiKey} is empty until the first call. */
    public static synchronized String aiKey() {
        if (!aiKeyRead) {
            aiKeyRead = true;
            String sealed = aiApiKey.isEmpty() ? prefs().getString(AI_KEY, null) : null;
            String key = sealed == null ? null : AstraSecret.open(sealed);
            if (key != null) {
                aiApiKey = sealedAiKey = key;
            }
        }
        return aiApiKey;
    }

    private static void storeAiKey(JSONObject settings, SharedPreferences.Editor editor) throws org.json.JSONException {
        String key = aiApiKey;
        if (key.equals(sealedAiKey)) {
            return;
        }
        if (key.isEmpty()) {
            // Without a key read before, the copy stays: it may be one that the Keystore could not open this time.
            if (sealedAiKey != null) {
                editor.remove(AI_KEY);
                sealedAiKey = null;
            }
            return;
        }
        String sealed = keystoreFailed ? null : AstraSecret.seal(key);
        if (sealed != null) {
            editor.putString(AI_KEY, sealed);
            sealedAiKey = key;
        } else {
            keystoreFailed = true;
            settings.put("aiApiKey", key);
            editor.remove(AI_KEY);
            sealedAiKey = null;
        }
    }

    private static void apply(JSONObject object) {
        for (HashMap.Entry<String, Field> entry : fields.entrySet()) {
            String name = entry.getKey();
            if (!object.has(name) || object.isNull(name)) {
                continue;
            }
            try {
                Object def = defaults.get(name);
                Object value;
                if (def instanceof Boolean) {
                    value = object.getBoolean(name);
                } else if (def instanceof Integer) {
                    value = object.getInt(name);
                } else if (def instanceof String) {
                    value = object.getString(name);
                } else {
                    JSONArray array = object.getJSONArray(name);
                    boolean longs = LONG_LISTS.contains(name);
                    ArrayList<Object> list = new ArrayList<>();
                    for (int i = 0; i < array.length(); i++) {
                        list.add(longs ? (Object) array.getLong(i) : array.getString(i));
                    }
                    value = list;
                }
                entry.getValue().set(null, value);
            } catch (Throwable e) {
                // A value of another kind (a newer or damaged backup): the default stays.
                FileLog.e(e);
            }
        }
    }

    /** Every setting but the AI key. */
    public static synchronized JSONObject toJson() {
        JSONObject object = new JSONObject();
        for (HashMap.Entry<String, Field> entry : fields.entrySet()) {
            String name = entry.getKey();
            if ("aiApiKey".equals(name)) {
                continue;
            }
            try {
                Object value = chosen.containsKey(name) ? chosen.get(name) : entry.getValue().get(null);
                if (value instanceof ArrayList) {
                    value = new JSONArray((ArrayList<?>) value);
                }
                object.put(name, value);
            } catch (Throwable e) {
                FileLog.e(e);
            }
        }
        return object;
    }

    public static synchronized void save() {
        JSONObject settings = toJson();
        SharedPreferences.Editor editor = prefs().edit();
        try {
            storeAiKey(settings, editor);
        } catch (Throwable e) {
            FileLog.e(e);
        }
        editor.putString("settings", settings.toString()).apply();
        notifyChanged();
    }

    public static void notifyChanged() {
        AndroidUtilities.runOnUIThread(() -> {
            for (Runnable listener : listeners) {
                listener.run();
            }
        });
    }

    /** Runs {@code listener} on the main thread after every change of the settings. */
    public static void addListener(Runnable listener) {
        listeners.addIfAbsent(listener);
    }

    public static void removeListener(Runnable listener) {
        listeners.remove(listener);
    }

    public static Object get(String name) {
        try {
            return fields.get(name).get(null);
        } catch (Throwable e) {
            FileLog.e(e);
            return null;
        }
    }

    public static boolean getBool(String name) {
        return Boolean.TRUE.equals(get(name));
    }

    public static synchronized void set(String name, Object value) {
        try {
            if (chosen.containsKey(name)) {
                chosen.put(name, value);
            } else {
                fields.get(name).set(null, value);
            }
        } catch (Throwable e) {
            FileLog.e(e);
        }
        save();
    }

    public static boolean toggle(String name) {
        boolean value = !getBool(name);
        set(name, value);
        return value;
    }

    /** What a reset leaves: the AI key with the server it belongs to, which the user would have to find again, and what protects the chats. */
    private static final java.util.List<String> KEPT = java.util.Arrays.asList("aiApiKey", "aiEndpoint", "aiModel", "aiConsentEndpoint", "lockedChats", "biometricForAstraGram", "serverConnection");

    /** Back to the defaults. */
    public static synchronized void reset() {
        for (HashMap.Entry<String, Field> entry : fields.entrySet()) {
            boolean kept = KEPT.contains(entry.getKey());
            if (kept && !chosen.containsKey(entry.getKey())) {
                continue;
            }
            try {
                if (kept) {
                    entry.getValue().set(null, chosen.get(entry.getKey()));
                    continue;
                }
                entry.getValue().set(null, copy(defaults.get(entry.getKey())));
            } catch (Throwable e) {
                FileLog.e(e);
            }
        }
        chosen.keySet().retainAll(KEPT);
        applyRemote();
        save();
    }

    public static synchronized void importJson(JSONObject object) {
        chosen.clear();
        apply(object);
        applyRemote();
        save();
    }

    static synchronized void applyRemote() {
        for (HashMap.Entry<String, Object> entry : chosen.entrySet()) {
            try {
                fields.get(entry.getKey()).set(null, entry.getValue());
            } catch (Throwable e) {
                FileLog.e(e);
            }
        }
        chosen.clear();
        for (String name : AstraRemoteConfig.offSettings()) {
            Field field = fields.get(name);
            if (field == null) {
                continue;
            }
            try {
                chosen.put(name, field.get(null));
                field.set(null, false);
            } catch (Throwable e) {
                FileLog.e(e);
            }
        }
    }

    // Ghost mode as a whole.

    public static final String[] GHOST_FLAGS = {"hideOnlineStatus", "hideReadReceipts", "hideStoryViews", "hideTyping", "hideMessageContentsRead"};

    public static boolean isGhostModeFullyEnabled() {
        return hideOnlineStatus && hideReadReceipts && hideStoryViews && hideTyping && hideMessageContentsRead;
    }

    public static boolean isGhostModePartlyEnabled() {
        return hideOnlineStatus || hideReadReceipts || hideStoryViews || hideTyping || hideMessageContentsRead;
    }

    public static void setGhostMode(boolean enabled) {
        hideOnlineStatus = hideReadReceipts = hideStoryViews = hideTyping = hideMessageContentsRead = enabled;
        save();
        AstraGhost.onSettingsChanged();
    }

    public static String deletedMark() {
        return deletedMark == null ? "" : deletedMark.trim();
    }

    public static boolean isSet(String value) {
        return !TextUtils.isEmpty(value);
    }
}
