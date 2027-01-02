package org.astragram;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.LaunchActivity;
import org.telegram.ui.ProfileActivity;

import java.util.ArrayList;

/**
 * Debug builds only: a made-up account with made-up chats that never reaches a server, to look at every screen in the
 * emulator. `am start … --ez astraStudio true` makes it, `--es astraOpen …` opens a screen of it.
 */
public class AstraStudio {
    private static final long SELF = 990000100L;
    private static final String[][] PEOPLE = {
        {"Алиса", "Орлова", "alisa_demo"}, {"Марк", "Белов", "mark_demo"}, {"Соня", "Ким", "sonya_demo"}, {"Лев", "Громов", "lev_demo"}, {"Ника", "", "nika_demo"}
    };

    private static final String[][] NEWS = {
        {"Телескоп показал новую туманность: снимок собрали из сорока кадров.", "Сегодня ночью пик звёздного потока. Лучше всего видно после полуночи.", "Как устроен завтрак на орбите: рассказывает космонавт."},
        {"В центре открыли новый парк у реки.", "Маршрут на выходные: пять кофеен за один час пешком.", "Фонари на набережной включат в 18:30."}
    };

    /** The emulator always reports a real keyboard, a phone does not: a walk that needs the keyboards on the screen sets this. */
    public static boolean touch;
    /** No made-up face for the round video's masks. */
    public static volatile boolean noFace;

    private static boolean isDebug(Activity activity) {
        // Android Studio's emulator too, so that the release build can be looked at the same way.
        return (activity.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0 || "ranchu".equals(android.os.Build.HARDWARE);
    }

    public static boolean isStudio(int account) {
        long user = UserConfig.getInstance(account).getClientUserId();
        return user >= 990000000L && user < 990001000L;
    }

    private static TLGen_User_user user(long id, String[] name) {
        TLGen_User_user user = new TLGen_User_user();
        user.id = id;
        user.first_name = name[0];
        user.last_name = name[1].isEmpty() ? null : name[1];
        user.username = name[2];
        user.access_hash = 1;
        user.contact = id != SELF;
        user.mutual_contact = user.contact;
        user.self = id == SELF;
        user.phone = "99966" + (id % 100000);
        user.photo = new TLRPC.TL_userProfilePhotoEmpty();
        user.status = new TLGen_UserStatus_userStatusRecently();
        user.flags = 1 | 2 | (user.last_name == null ? 0 : 4) | 8 | 16 | 64;
        return user;
    }

    static TLRPC.TL_message message(int id, long dialog, long from, String text, int date) {
        TLRPC.TL_message message = new TLRPC.TL_message();
        message.id = id;
        message.message = text;
        message.date = date;
        message.dialog_id = dialog;
        message.out = from == SELF;
        message.from_id = new TLGen_Peer_peerUser();
        message.from_id.user_id = from;
        if (dialog > 0) {
            message.peer_id = new TLGen_Peer_peerUser();
            message.peer_id.user_id = dialog;
        } else {
            message.peer_id = new TLGen_Peer_peerChat();
            message.peer_id.chat_id = -dialog;
        }
        message.media = new TLRPC.TL_messageMediaEmpty();
        message.flags = 256 | 512;
        message.unread = !message.out;
        return message;
    }

    /** Only the emulator checks set it. */
    public static boolean call;

    /** Before the client starts: the account and its chats. */
    public static void prepare(Activity activity) {
        Intent intent = activity.getIntent();
        if (!isDebug(activity) || intent == null || !intent.getBooleanExtra("astraStudio", false)) {
            return;
        }
        if ((activity.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            // Never in a build for people: there the address cannot be changed.
            String gate = AstraConfig.prefs().getString("studioGate", null);
            AstraGate.address = gate == null ? AstraGate.address : gate;
        }
        SharedPreferences.Editor proxy = MessagesController.getGlobalMainSettings().edit();
        proxy.putString("proxy_ip", "127.0.0.1").putInt("proxy_port", 1).putString("proxy_user", "").putString("proxy_pass", "").putString("proxy_secret", "").putBoolean("proxy_enabled", true).commit();
        UserConfig config = UserConfig.getInstance(0);
        config.loadConfig();
        if (config.isClientActivated()) {
            return;
        }
        TLGen_User_user self = user(SELF, new String[]{"Тест", "АстраГрам", "astra_demo"});
        config.setCurrentUser(self);
        config.syncContacts = false;
        config.setDialogsLoadOffset(0, Integer.MAX_VALUE, 0, 0, 0, 0, 0);
        config.setDialogsLoadOffset(1, Integer.MAX_VALUE, 0, 0, 0, 0, 0);
        config.saveConfig(true);
        MessagesStorage storage = MessagesStorage.getInstance(0);
        ArrayList<TLGen_User> users = new ArrayList<>();
        users.add(self);
        for (int i = 0; i < PEOPLE.length; i++) {
            users.add(user(990000001L + i, PEOPLE[i]));
        }
        TLGen_Chat_chat group = new TLGen_Chat_chat();
        group.id = 990000500L;
        group.title = "Поход в горы";
        group.participants_count = 4;
        group.date = 1700000000;
        group.photo = new TLRPC.TL_chatPhotoEmpty();
        ArrayList<TLGen_Chat> chats = new ArrayList<>();
        chats.add(group);
        TLGen_Chat_channel[] channels = new TLGen_Chat_channel[2];
        for (int i = 0; i < channels.length; i++) { // for the News tab
            TLGen_Chat_channel channel = channels[i] = new TLGen_Chat_channel();
            channel.id = 990000600L + i;
            channel.access_hash = 1;
            channel.title = i == 0 ? "Космос каждый день" : "Город и люди";
            channel.broadcast = true;
            channel.date = 1700000000;
            channel.photo = new TLRPC.TL_chatPhotoEmpty();
            channel.flags = 32 | 8192;
            chats.add(channel);
        }
        storage.putUsersAndChats(users, chats, false, true);
        MessagesController.getInstance(0).putUsers(users, false);
        for (int i = 1; i < users.size(); i++) { // the people can be called
            TLGen_UserFull_userFull full = new TLGen_UserFull_userFull();
            full.id = users.get(i).id;
            full.user = users.get(i);
            full.settings = new TLGen_PeerSettings_peerSettings();
            full.notify_settings = new TLGen_PeerNotifySettings_peerNotifySettings();
            full.phone_calls_available = full.video_calls_available = true;
            storage.updateUserInfo(full, false);
        }
        MessagesController.getInstance(0).putChats(chats, false);

        int now = (int) (System.currentTimeMillis() / 1000);
        String[][] lines = {
            {"Привет! Как дела?", "Привет, всё отлично", "Встречаемся 14 февраля в 19:30 у метро Парк культуры", "Хорошо, буду", "Мой адрес: улица Мира, дом 12, квартира 5", "Спасибо, записал"},
            {"Код от подъезда 4821#", "Понял", "Скинь номер мастера", "+7 900 123-45-67", "Ты где?", "Уже еду"},
            {"Смотри, какой закат 🌅", "Красота!", "Завтра в 9:00 созвон", "Ок"},
            {"Отправил документы на почту lev@example.com", "Получил, посмотрю вечером", "Ссылка на билеты: https://example.com/tickets"},
            {"С днём рождения! 🎉", "Спасибо большое ❤️"}
        };
        ArrayList<TLRPC.Message> messages = new ArrayList<>();
        int id = 100;
        for (int person = 0; person < lines.length; person++) {
            long dialog = 990000001L + person;
            for (int day = 4; day >= 0; day--) {
                for (int i = 0; i < lines[person].length; i++) {
                    if (day > 0 && i > 1) {
                        break;
                    }
                    messages.add(message(id++, dialog, i % 2 == 0 ? dialog : SELF, day > 0 ? (i == 0 ? "Доброе утро! День " + (5 - day) : "Доброе!") : lines[person][i], now - day * 86400 - 3600 * (person + 1) + i * 60));
                }
            }
        }
        String[] talk = {"Кто берёт палатку?", "Я возьму", "Тогда с меня горелка", "Выезжаем в субботу в 7:00"};
        for (int i = 0; i < talk.length; i++) {
            messages.add(message(id++, -group.id, 990000001L + i, talk[i], now - 1800 + i * 60));
        }
        messages.add(message(id++, SELF, SELF, "Пароль от вайфая: astra2026", now - 7200));
        for (int channel = 0; channel < 2; channel++) {
            for (int i = 0; i < NEWS[channel].length + 18; i++) {
                String text = i < 18 ? "Выпуск №" + (i + 1) + ". Короткая сводка за день." : NEWS[channel][i - 18];
                TLRPC.TL_message post = message(10 + i, -channels[channel].id, SELF, text, now - 86400 * 3 - 3600 * 5 * (17 + NEWS[channel].length - i) - 1800 * channel);
                post.out = post.unread = false;
                post.post = true;
                post.peer_id = new TLGen_Peer_peerChannel();
                post.from_id = post.peer_id;
                post.peer_id.channel_id = channels[channel].id;
                if (i == NEWS[channel].length + 17) { // the newest has a paid reaction
                    post.reactions = new TLGen_MessageReactions_messageReactions();
                    TLRPC.TL_reactionCount paid = new TLRPC.TL_reactionCount();
                    paid.reaction = new TLRPC.TL_reactionPaid();
                    paid.count = 5;
                    post.reactions.results.add(paid);
                    post.flags |= 1048576;
                }
                messages.add(post);
            }
        }
        storage.putMessages(messages, false, true, false, 0, 0, 0);
    }

    private static final long[] GIFTS = {5922558454332916696L, 5992502615223568003L, 5956217000635139069L, 5935895822435615975L, 5866352046986232958L, 5969796561943660080L};
    private static final Object[] BACKDROPS = {"Deep Cyan", 0x31B5AA, 0x189681, 0x005F4E, "Amber", 0xDAB345, 0xB1802A, 0x7A4C00, "Grape", 0x9D74C1, 0x7E4DA6, 0x4A1D6E};

    private static JSONObject look(int number, String model, String backdrop) {
        return AstraBot.json("n", number, "m", model, "p", "Star", "b", backdrop);
    }

    /** Gifts, histories and what other people set for themselves, as a server would say. */
    private static void seed(int account) {
        JSONObject state = AstraGifts.state(account);
        if (state.has("mine")) {
            return;
        }
        try {
            long alice = 990000001L;
            int now = (int) (System.currentTimeMillis() / 1000);
            state.put("mine", new JSONArray().put("" + GIFTS[0]).put("" + GIFTS[1]).put("" + GIFTS[2]).put("" + GIFTS[3]).put("" + GIFTS[5]));
            state.put("dates", AstraBot.json("" + GIFTS[0], now - 60, "" + GIFTS[1], now - 86400, "" + GIFTS[2], now - 2 * 86400, "" + GIFTS[3], now - 3 * 86400, "" + GIFTS[5], now - 4 * 86400));
            state.put("mineMeta", AstraBot.json("" + GIFTS[1], AstraBot.json("u", look(7, "Sapphire", "Deep Cyan"), "pin", 1), "" + GIFTS[3], AstraBot.json("u", look(3112, "Gold", "Grape")), "" + GIFTS[5], AstraBot.json("u", look(58, "Ruby", "Amber"))));
            state.put("collections", AstraBot.json("1", new JSONArray().put("o" + GIFTS[0])));
            state.put("original", new JSONArray().put("o" + GIFTS[1]));
            state.put("mineReceived", new JSONArray().put(AstraBot.json("id", 11, "gift", "" + GIFTS[4], "from", alice, "date", now - 3600, "text", "Держи мишку")).put(AstraBot.json("id", 13, "gift", "" + GIFTS[0], "from", 990000002L, "date", now - 6 * 86400, "u", look(404, "Gold", "Deep Cyan"))));
            state.put("users", AstraBot.json("" + alice, new JSONArray().put("" + GIFTS[5]).put("" + GIFTS[0])));
            state.put("usersMeta", AstraBot.json("" + alice, AstraBot.json("" + GIFTS[0], AstraBot.json("u", look(21, "Ruby", "Amber")))));
            state.put("usersDate", AstraBot.json("" + alice, now - 5 * 86400));
            state.put("received", AstraBot.json("" + alice, new JSONArray().put(AstraBot.json("id", 12, "gift", "" + GIFTS[2], "from", SELF, "date", now - 1800, "text", "С днём рождения!", "back", true))));
            AstraOwn.storeOthers(account, "profiles", AstraBot.json("" + alice, AstraBot.json("wallet", 12_300_000_000L, "names", new JSONArray().put("alisa"))), new long[]{alice});
            AstraOwn.storeOthers(account, "ratings", AstraBot.json("" + alice, 17), new long[]{alice});
            AstraOwn.noteGram(account, "sent", 2_000_000_000L, alice, "За билеты в кино");
            AstraOwn.noteGram(account, "received", 5_500_000_000L, 990000002L, null);
            AstraOwn.noteStars(account, "bought", 50, 0, "Football Bear");
            AstraOwn.noteStars(account, "given", 50, alice, "New Year's Bear");
        } catch (Exception e) {
            org.telegram.messenger.FileLog.e(e);
        }
        AstraGifts.save(account);
    }

    /** Patterns and backdrops, which only Telegram's server has. */
    static ArrayList<TLGen_StarGiftAttribute> looks(TLRPC.Document sticker) {
        ArrayList<TLGen_StarGiftAttribute> result = new ArrayList<>();
        TLGen_StarGiftAttributeRarity_starGiftAttributeRarity rarity = new TLGen_StarGiftAttributeRarity_starGiftAttributeRarity();
        rarity.permille = 20;
        TLGen_StarGiftAttribute_starGiftAttributePattern pattern = new TLGen_StarGiftAttribute_starGiftAttributePattern();
        pattern.name = "Star";
        pattern.document = sticker;
        pattern.rarity = rarity;
        result.add(pattern);
        for (int i = 0; i < BACKDROPS.length; i += 4) {
            TLGen_StarGiftAttribute_starGiftAttributeBackdrop backdrop = new TLGen_StarGiftAttribute_starGiftAttributeBackdrop();
            backdrop.name = (String) BACKDROPS[i];
            backdrop.backdrop_id = i;
            backdrop.center_color = (Integer) BACKDROPS[i + 1];
            backdrop.edge_color = (Integer) BACKDROPS[i + 2];
            backdrop.pattern_color = (Integer) BACKDROPS[i + 3];
            backdrop.text_color = 0xFFFFFF;
            backdrop.rarity = rarity;
            result.add(backdrop);
        }
        return result;
    }

    /** The studio's collections of gifts, which only Telegram's server makes. */
    public static ArrayList<TLGen_StarGiftCollection> collections(int account, long dialog) {
        ArrayList<TLGen_StarGiftCollection> result = new ArrayList<>();
        if (dialog == SELF) {
            TLGen_StarGiftCollection collection = new TLGen_StarGiftCollection();
            collection.collection_id = 1;
            collection.title = "Любимые";
            collection.gifts_count = 1;
            result.add(collection);
        }
        return result;
    }

    private static JSONObject row(JSONObject state, String ref) throws Exception {
        if (ref.startsWith("r")) {
            JSONArray list = state.getJSONArray("mineReceived");
            for (int i = 0; i < list.length(); i++) {
                if (ref.equals("r" + list.getJSONObject(i).optLong("id"))) {
                    return list.getJSONObject(i);
                }
            }
        }
        JSONObject metas = state.optJSONObject("mineMeta");
        if (metas == null) {
            state.put("mineMeta", metas = new JSONObject());
        }
        if (!metas.has(ref.substring(1))) {
            metas.put(ref.substring(1), new JSONObject());
        }
        return metas.getJSONObject(ref.substring(1));
    }

    private static void without(JSONArray list, long id) throws Exception {
        for (int i = list.length() - 1; i >= 0; i--) {
            if (list.getJSONObject(i).optLong("id") == id) {
                list.remove(i);
            }
        }
    }

    private static void drop(JSONObject state, String ref) throws Exception {
        if (ref.startsWith("r")) {
            without(state.getJSONArray("mineReceived"), Long.parseLong(ref.substring(1)));
            return;
        }
        JSONArray mine = state.getJSONArray("mine");
        for (int i = mine.length() - 1; i >= 0; i--) {
            if (mine.getString(i).equals(ref.substring(1))) {
                mine.remove(i);
            }
        }
        state.getJSONObject("mineMeta").remove(ref.substring(1));
    }

    /** What the server would do with a change of the gifts and the play Gram. */
    static JSONObject change(int account, JSONObject state, JSONObject body) {
        JSONObject answer = AstraBot.json("gramReaches", true);
        try {
            JSONObject send = body.optJSONObject("send");
            if (send != null) {
                String to = send.optString("to");
                JSONObject all = to.equals("" + SELF) ? state : state.optJSONObject("received") == null ? new JSONObject() : state.getJSONObject("received");
                String key = all == state ? "mineReceived" : to;
                JSONArray list = all.optJSONArray(key) == null ? new JSONArray() : all.getJSONArray(key);
                list.put(AstraBot.json("id", System.currentTimeMillis() % 1000000, "gift", send.optString("gift"), "from", SELF, "date", AstraOwn.now(), "text", send.optString("text"), "anon", send.optBoolean("anonymous"), "back", all != state));
                all.put(key, list);
                if (all != state) {
                    state.put("received", all);
                }
            }
            if (body.has("gram")) {
                answer.put("gram", 78);
            }
            JSONArray metas = body.optJSONArray("meta");
            for (int i = 0; metas != null && i < metas.length(); i++) {
                JSONObject meta = metas.getJSONObject(i);
                JSONObject row = row(state, meta.getString("ref"));
                if (meta.has("pinned")) {
                    row.put("pin", meta.getBoolean("pinned") ? 2 : 0);
                }
                if (meta.has("hidden")) {
                    row.put("hidden", meta.getBoolean("hidden"));
                }
            }
            JSONObject upgrade = body.optJSONObject("upgrade");
            if (upgrade != null) {
                JSONObject look = look(101, upgrade.getString("model"), upgrade.getString("backdrop"));
                row(state, upgrade.getString("ref")).put("u", look);
                answer.put("upgraded", look);
            }
            JSONObject craft = body.optJSONObject("craft");
            if (craft != null) {
                // The studio's luck: three gifts always fail, four always work, to see both.
                JSONArray refs = craft.getJSONArray("refs");
                boolean lucky = refs.length() == 4;
                for (int i = lucky ? 1 : 0; i < refs.length(); i++) {
                    drop(state, refs.getString(i));
                }
                if (lucky) {
                    JSONObject row = row(state, refs.getString(0));
                    row.put("u", look(row.getJSONObject("u").getInt("n"), craft.getString("model"), craft.getString("backdrop")));
                }
                answer.put("crafted", AstraBot.json("success", lucky));
            }
            JSONObject number = body.optJSONObject("number");
            if (number != null) {
                row(state, number.getString("ref")).getJSONObject("u").put("n", number.getInt("n"));
            }
            JSONObject transfer = body.optJSONObject("transfer");
            if (transfer != null) {
                drop(state, transfer.getString("ref"));
            }
            JSONArray hide = body.optJSONArray("hide");
            for (int i = 0; hide != null && i < hide.length(); i++) {
                drop(state, "r" + hide.getLong(i));
            }
            if (body.has("takeBack")) {
                JSONObject received = state.getJSONObject("received");
                for (java.util.Iterator<String> i = received.keys(); i.hasNext(); ) {
                    without(received.getJSONArray(i.next()), body.getLong("takeBack"));
                }
            }
            JSONArray order = body.optJSONArray("pinOrder");
            for (int i = 0; order != null && i < order.length(); i++) {
                row(state, order.getString(i)).put("pin", i + 1);
            }
            if (body.has("wear")) {
                JSONObject wear = body.optJSONObject("wear");
                JSONObject worn = new JSONObject();
                if (wear != null) {
                    for (AstraGifts.Entry entry : AstraGifts.entries(account, SELF)) {
                        if (entry.ref().equals(wear.getString("ref"))) {
                            worn.put("" + SELF, AstraBot.json("ref", entry.ref(), "gift", "" + entry.gift, "u", entry.look));
                        }
                    }
                }
                AstraOwn.storeOthers(account, "worn", worn, new long[]{SELF});
            }
        } catch (Exception e) {
            org.telegram.messenger.FileLog.e(e);
        }
        return answer;
    }

    /** As the server sends one: with a data centre and the places of its files, which are asked for and never come. */
    static TLRPC.TL_photo photo(int id, int date) {
        TLRPC.TL_photo photo = new TLRPC.TL_photo();
        photo.id = id;
        photo.dc_id = 2;
        photo.file_reference = new byte[0];
        photo.date = date;
        photo.sizes.add(stripped());
        TLRPC.TL_photoSize big = new TLRPC.TL_photoSize();
        big.type = "x";
        big.w = 800;
        big.h = 560;
        big.size = 100000;
        big.location = new TLRPC.TL_fileLocationToBeDeprecated();
        big.location.volume_id = -photo.id;
        big.location.local_id = 'x';
        photo.sizes.add(big);
        return photo;
    }

    /** A small blurred picture, as the server gives before a purchase. */
    static TLRPC.PhotoSize stripped() {
        TLRPC.TL_photoStrippedSize size = new TLRPC.TL_photoStrippedSize();
        size.type = "i";
        size.bytes = android.util.Base64.decode("ARwor7aNtPkZYx8x59O9JbuJnCH5STT5nuVyobto21ri3iCbdgPuRzWfKiRztEGyR271KqXDlINtFTbaKrnDlM8kk5JJPvQCVIIJBHIIpKKokuyanO8KoMK38TDqf8KpUUUkktgJVuJVGN2frRUVFFkO7A==", android.util.Base64.DEFAULT);
        return size;
    }

    /** Messages of the kinds that need a server: a protected one, a lost self-destructing photo, a paid photo, a video. */
    private static void special(int account, String video) {
        long person = 990000003L;
        int now = (int) (System.currentTimeMillis() / 1000);
        ArrayList<TLRPC.Message> messages = new ArrayList<>();
        TLRPC.TL_message closed = message(920, person, person, "Этот текст нельзя копировать", now - 5);
        closed.noforwards = true;
        closed.flags |= 1 << 26;
        messages.add(closed);

        TLRPC.TL_message lost = message(921, person, person, "", now - 4);
        TLRPC.TL_messageMediaPhoto photo = new TLRPC.TL_messageMediaPhoto();
        photo.photo = photo(921, now);
        photo.ttl_seconds = 10;
        photo.flags = 1 | 4;
        lost.media = photo;
        messages.add(lost);
        AstraLostMedia.note(account, person + "_921");

        TLRPC.TL_message paid = message(922, person, person, "Платное фото", now - 3);
        TLRPC.TL_messageMediaPaidMedia media = new TLRPC.TL_messageMediaPaidMedia();
        media.stars_amount = 25;
        TLGen_MessageExtendedMedia_messageExtendedMediaPreview preview = new TLGen_MessageExtendedMedia_messageExtendedMediaPreview();
        preview.flags = 1 | 2;
        preview.w = 800;
        preview.h = 560;
        preview.thumb = stripped();
        media.extended_media.add(preview);
        paid.media = media;
        messages.add(paid);

        if (!video.isEmpty()) {
            TLRPC.TL_message film = message(923, person, SELF, "", now - 2); // the path of a received one is not kept
            TLRPC.TL_messageMediaDocument document = new TLRPC.TL_messageMediaDocument();
            document.flags = 1;
            document.document = new TLRPC.TL_document();
            document.document.id = 923;
            document.document.file_reference = new byte[0];
            document.document.mime_type = "video/mp4";
            document.document.size = new java.io.File(video).length();
            document.document.date = now;
            TLRPC.TL_documentAttributeVideo attribute = new TLRPC.TL_documentAttributeVideo();
            attribute.supports_streaming = true;
            attribute.duration = 60;
            attribute.w = 480;
            attribute.h = 320;
            document.document.attributes.add(attribute);
            film.media = document;
            film.attachPath = video;
            messages.add(film);
        }
        for (TLRPC.Message message : messages) {
            if (!(message.media instanceof TLRPC.TL_messageMediaEmpty)) {
                message.flags |= 512;
            }
            TLGen_Update_updateNewMessage update = new TLGen_Update_updateNewMessage();
            update.message = message;
            update(account, update);
        }
    }

    /** The made-up account has no server to translate its messages: the answer names the language, as in AstraTranslate. */
    static boolean translate(int account, org.telegram.tgnet.TLObject object, org.telegram.tgnet.RequestDelegate onComplete, org.telegram.tgnet.RequestDelegateTimestamp onCompleteTimestamp) {
        if (object instanceof TLMethod_messages_transcribeAudio && isStudio(account)) {
            android.util.Log.i("AstraGram", "asked transcribeAudio " + ((TLMethod_messages_transcribeAudio) object).msg_id);
        }
        if (!(object instanceof TLMethod_messages_translateText) || !isStudio(account)) {
            return false;
        }
        TLMethod_messages_translateText request = (TLMethod_messages_translateText) object;
        ArrayList<Integer> ids = new ArrayList<>(request.id);
        long dialog = request.peer == null ? 0 : org.telegram.messenger.DialogObject.getPeerDialogId(request.peer);
        Utilities.globalQueue.postRunnable(() -> {
            ArrayList<String> texts = new ArrayList<>();
            for (TLRPC.TL_textWithEntities text : request.text) {
                texts.add(text.text);
            }
            for (int id : ids) {
                TLRPC.Message message = MessagesStorage.getInstance(account).getMessage(dialog, id);
                texts.add(message == null ? "" : message.message);
            }
            TLGen_messages_TranslatedText result = new TLGen_messages_TranslatedText();
            for (String text : texts) {
                TLRPC.TL_textWithEntities translated = new TLRPC.TL_textWithEntities();
                translated.text = "[" + request.to_lang + "] " + text;
                result.result.add(translated);
            }
            AstraGhost.answer(onComplete, onCompleteTimestamp, result, null);
        });
        return true;
    }

    static void update(int account, TLGen_Update update) {
        ArrayList<TLGen_Update> updates = new ArrayList<>();
        updates.add(update);
        Utilities.stageQueue.postRunnable(() -> MessagesController.getInstance(account).processUpdateArray(updates, new ArrayList<>(), new ArrayList<>(), false, (int) (System.currentTimeMillis() / 1000)));
    }

    /** Opens what the intent asks for: a page's number of the settings, "chat:…", "profile:…", "sheet:…". */
    private static boolean press(android.view.View view, String name) {
        if (!view.isShown()) {
            return false;
        }
        boolean named = name.contentEquals(view.getContentDescription() == null ? "" : view.getContentDescription())
                || view instanceof android.widget.TextView && name.contentEquals(((android.widget.TextView) view).getText());
        if (named && view.performClick()) {
            return true;
        }
        if (view instanceof android.view.ViewGroup) {
            android.view.ViewGroup group = (android.view.ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) {
                if (press(group.getChildAt(i), name)) {
                    return true;
                }
            }
        }
        return false;
    }

    public static void open(LaunchActivity activity) {
        Intent intent = activity.getIntent();
        String what = intent == null || !isDebug(activity) ? null : intent.getStringExtra("astraOpen");
        if (what == null) {
            return;
        }
        intent.removeExtra("astraOpen");
        AndroidUtilities.runOnUIThread(() -> run(activity, what, 0), 1200);
    }

    /** The transfer file without Telegram's server: written to the app's files, or offered from there as one that came from another device. */
    private static void transfer(Activity activity, int account, boolean offer) {
        java.io.File folder = ApplicationLoader.applicationContext.getFilesDir();
        java.io.File path = new java.io.File(folder, offer ? "transfer-in.json" : "transfer-out.json");
        try {
            if (offer) {
                byte[] bytes = new byte[(int) path.length()];
                try (java.io.DataInputStream in = new java.io.DataInputStream(new java.io.FileInputStream(path))) {
                    in.readFully(bytes);
                }
                AstraTransfer.offer(activity, account, new JSONObject(new String(bytes, java.nio.charset.StandardCharsets.UTF_8)));
            } else {
                try (java.io.FileOutputStream out = new java.io.FileOutputStream(path)) {
                    out.write(AstraTransfer.export(account).toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));
                }
            }
        } catch (Exception e) {
            org.telegram.messenger.FileLog.e(e);
        }
    }

    /** Three messages from each side on every day from DAYS ago to today, and the streak that counts them. */
    private static void streak(int account, long person, int days, boolean missed) {
        AstraStreaks.set(account, person, false);
        ArrayList<TLRPC.Message> messages = new ArrayList<>();
        int now = (int) (System.currentTimeMillis() / 1000), today = AstraStreaks.today();
        java.util.Calendar noon = java.util.Calendar.getInstance();
        noon.set(java.util.Calendar.HOUR_OF_DAY, 12);
        for (int day = days; day >= 0; day--) {
            java.util.Calendar date = (java.util.Calendar) noon.clone();
            date.add(java.util.Calendar.DAY_OF_YEAR, -day);
            for (int i = 0; i < 6 && !(missed && day == 1); i++) {
                TLRPC.TL_message message = message(200000 + (int) (person % 10) * 1000 + (days - day) * 10 + i, person, i % 2 == 0 ? person : SELF, i % 2 == 0 ? "Доброе утро!" : "И тебе!",
                    day == 0 ? now - 6 + i : (int) (date.getTimeInMillis() / 1000) + i);
                message.unread = false;
                messages.add(message);
            }
        }
        MessagesStorage.getInstance(account).putMessages(messages, false, true, false, 0, 0, 0);
        AstraStreaks.set(account, person, true);
        AstraStreaks.moveStart(account, person, today - days);
    }

    private static void run(LaunchActivity activity, String what, int tries) {
            BaseFragment last = LaunchActivity.getLastFragment();
            if (last == null) {
                return;
            }
            int account = last.getCurrentAccount();
            if (AstraStudioChats.run(last, account, what)) {
                return;
            }
            if (what.equals("russian")) { // the pictures are in Russian: Telegram's own texts come from its server, later than the first screen
                org.telegram.messenger.LocaleController locale = org.telegram.messenger.LocaleController.getInstance();
                org.telegram.messenger.LocaleController.LocaleInfo russian = locale.getLanguageFromDict("ru");
                java.io.File texts = new java.io.File(ApplicationLoader.applicationContext.getFilesDir(), "astra_ru.xml"); // put there by the emulator's script
                if (texts.exists()) {
                    if (russian == null) {
                        russian = new org.telegram.messenger.LocaleController.LocaleInfo();
                        russian.name = "Русский";
                        russian.nameEnglish = "Russian";
                        russian.shortName = russian.pluralLangCode = "ru";
                        russian.baseLangCode = "";
                        russian.pathToFile = "remote";
                    }
                    try {
                        AndroidUtilities.copyFile(texts, russian.getPathToFile());
                    } catch (Exception e) {
                        org.telegram.messenger.FileLog.e(e);
                    }
                    locale.applyLanguage(russian, true, false, false, false, account, null);
                    return;
                }
                if (russian != null) {
                    locale.applyLanguage(russian, true, false, false, true, account, null);
                } else if (tries < 20) {
                    locale.loadRemoteLanguages(account, false);
                    AndroidUtilities.runOnUIThread(() -> run(activity, what, tries + 1), 1500);
                }
                return;
            }
            if (what.startsWith("craft:") && tries == 0) {
                AstraGifts.state(account).remove("mine");
                seed(account);
            }
            if ((what.startsWith("craft:") || what.startsWith("theme") && !what.equals("theme:day") && !what.equals("theme:night") && !what.equals("theme:blue")) && AstraGiftSheet.craftable(account).size() < 4 && tries < 40) {
                AndroidUtilities.runOnUIThread(() -> run(activity, what, tries + 1), 500);
                return;
            }
            if (what.equals("theme:day") || what.equals("theme:night") || what.equals("theme:blue")) {
                org.telegram.ui.ActionBar.Theme.ThemeInfo theme = org.telegram.ui.ActionBar.Theme.getTheme(what.equals("theme:day") ? "Blue" : what.equals("theme:night") ? "Night" : "Dark Blue");
                org.telegram.ui.ActionBar.Theme.selectedAutoNightType = org.telegram.ui.ActionBar.Theme.AUTO_NIGHT_TYPE_NONE;
                org.telegram.ui.ActionBar.Theme.saveAutoNightThemeConfig();
                org.telegram.ui.ActionBar.Theme.applyTheme(theme); // kept for the next starts
                return;
            }
            if (what.startsWith("chat:")) {
                last.presentFragment(ChatActivity.of(Long.parseLong(what.substring(5))));
            } else if (what.startsWith("profile:")) {
                long person = Long.parseLong(what.substring(8));
                last.presentFragment(ProfileActivity.of(person == 0 ? UserConfig.getInstance(account).getClientUserId() : person));
            } else if (what.equals("settings")) {
                AstraScreens.openSettings(last);
            } else if (what.equals("look:ios") || what.equals("look:android")) {
                AstraConfig.iosLook = what.equals("look:ios");
                AstraConfig.save(); // the next start of the app has the look
            } else if (what.equals("values")) {
                AstraOwn.set(account, "stars", 50000L, "wallet", 25_500_000_000L, "isChecked", true, "rating", 42L, "tag", "demo", "usernames", new JSONArray().put("astra_star"), "phone", "+888 0123 4567");
                seed(account);
            } else if (what.startsWith("gate:")) {
                // gate:ADDRESS of a server on the computer that runs the emulator; only a debug build can be told it
                if ((activity.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
                    AstraConfig.prefs().edit().putString("studioGate", what.substring(5)).commit();
                    AstraGate.address = what.substring(5);
                    AstraGate.check();
                }
            } else if (what.startsWith("craft:")) {
                // craft:COUNT, with that many gifts already chosen; the gifts an earlier craft took are back
                ArrayList<TLGen_SavedStarGift> gifts = AstraGiftSheet.craftable(account);
                org.telegram.ui.Stars.StarGiftSheet sheet = new org.telegram.ui.Stars.StarGiftSheet(last.getParentActivity(), account, SELF, null).set(gifts.get(0), null);
                sheet.show();
                AndroidUtilities.runOnUIThread(() -> {
                    sheet.openOwnCrafting();
                    for (int i = 1; i < Integer.parseInt(what.substring(6)) && i < gifts.size(); i++) {
                        sheet.addToCraft(gifts.get(i).gift);
                    }
                }, 1000);
            } else if (what.startsWith("giveaway:")) {
                org.telegram.messenger.ContactsController contacts = org.telegram.messenger.ContactsController.getInstance(account);
                if (contacts.contacts.isEmpty()) {
                    for (int i = 0; i < PEOPLE.length; i++) {
                        TLGen_Contact contact = new TLGen_Contact();
                        contact.user_id = 990000001L + i;
                        contacts.contacts.add(contact);
                        String letter = PEOPLE[i][0].substring(0, 1);
                        contacts.usersSectionsDict.computeIfAbsent(letter, key -> new ArrayList<>()).add(contact);
                        if (!contacts.sortedUsersSectionsArray.contains(letter)) {
                            contacts.sortedUsersSectionsArray.add(letter);
                        }
                    }
                }
                AstraGiftSheet.giveAway(last, AstraGifts.saved(account, SELF, AstraGifts.entries(account, SELF).get(Integer.parseInt(what.substring(9)))));
            } else if (what.startsWith("unpin:")) {
                // As many pinned as fit, and one more
                for (AstraGifts.Entry entry : AstraGifts.entries(account, SELF)) {
                    if (entry.pinned == 0) {
                        new org.telegram.ui.Gifts.ProfileGiftsContainer.UnpinSheet(last.getParentActivity(), SELF, AstraGifts.saved(account, SELF, entry), last.getResourceProvider(), () -> org.telegram.ui.Components.BulletinFactory.of(last)).show();
                        break;
                    }
                }
            } else if (what.startsWith("theme:")) {
                // theme:PERSON, the first upgraded gift as the theme of the chat
                long person = Long.parseLong(what.substring(6));
                TLGen_SavedStarGift gift = AstraGiftSheet.craftable(account).get(0);
                org.telegram.messenger.ChatThemeController.getInstance(account).setDialogTheme(person, org.telegram.ui.ActionBar.theme.ThemeKey.ofGiftSlug(AstraChatTheme.slug((AstraGifts.Saved) gift)));
                last.presentFragment(ChatActivity.of(person));
            } else if (what.startsWith("themeof:")) {
                new org.telegram.ui.Stars.StarGiftSheet(last.getParentActivity(), account, SELF, null).set(AstraGiftSheet.craftable(account).get(0), null).openSetAsTheme();
            } else if (what.equals("qr")) {
                android.os.Bundle args = new android.os.Bundle();
                args.putLong("user_id", SELF);
                last.presentFragment(new org.telegram.ui.QrShare.QrShareActivity(args));
            } else if (what.equals("stats")) {
                last.presentFragment(new AstraStarsStats(account));
            } else if (what.equals("pending")) {
                AstraOwn.startGram(account, 700_000_000L, 990000001L, "Ещё в пути");
                AstraOwn.endGram(account, AstraOwn.startGram(account, 300_000_000L, 990000002L, "Не дошло"), "failed");
                last.presentFragment(new org.telegram.ui.Wallet.WalletActivity().own());
            } else if (what.equals("find")) {
                last.presentFragment(new org.telegram.ui.Wallet.WalletSendSelectSender().own());
            } else if (what.startsWith("wears:")) {
                // wears:PERSON, the person's first gift beside the name
                long person = Long.parseLong(what.substring(6));
                AstraGifts.Entry entry = AstraGifts.entries(account, person).get(0);
                try {
                    AstraOwn.storeOthers(account, "worn", new JSONObject().put("" + person, AstraBot.json("ref", entry.ref(), "gift", "" + entry.gift, "u", entry.look)), new long[]{person});
                } catch (Exception e) {
                    org.telegram.messenger.FileLog.e(e);
                }
                last.presentFragment(ChatActivity.of(person));
            } else if (what.startsWith("worn:")) {
                AstraGiftSheet.openWorn(last, Long.parseLong(what.substring(5)));
            } else if (what.equals("own")) {
                last.presentFragment(new AstraMoney.Own());
            } else if (what.startsWith("ownset:")) {
                // ownset:JSON, own values by their names; null takes one away
                try {
                    JSONObject values = new JSONObject(what.substring(7));
                    ArrayList<Object> pairs = new ArrayList<>();
                    for (java.util.Iterator<String> i = values.keys(); i.hasNext(); ) {
                        String key = i.next();
                        Object value = values.get(key);
                        pairs.add(key);
                        pairs.add(value == JSONObject.NULL ? null : value instanceof Integer ? (Object) ((Integer) value).longValue() : value);
                    }
                    AstraOwn.set(account, pairs.toArray());
                    AstraGifts.changed();
                } catch (Exception e) {
                    org.telegram.messenger.FileLog.e(e);
                }
            } else if (what.equals("earnings")) {
                last.presentFragment(new AstraEarnings());
            } else if (what.equals("transfer:save") || what.equals("transfer:offer")) {
                transfer(activity, account, what.endsWith("offer"));
            } else if (what.startsWith("streak:")) {
                // streak:PERSON:DAYS, with :missed yesterday has no messages
                String[] parts = what.split(":");
                streak(account, Long.parseLong(parts[1]), Integer.parseInt(parts[2]), parts.length > 3);
            } else if (what.startsWith("streakof:")) {
                AstraStreakActivity.open(last, Long.parseLong(what.substring(9)));
            } else if (what.startsWith("petof:")) {
                last.presentFragment(new AstraStreakActivity.Pet(Long.parseLong(what.substring(6))));
            } else if (what.equals("settings0")) {
                last.presentFragment(new org.telegram.ui.SettingsActivity());
            } else if (what.equals("nophone")) {
                AstraOwn.set(account, "phone", "");
                AstraConfig.set("hideOwnPhone", true);
            } else if (what.equals("stars")) {
                last.presentFragment(new AstraStars());
            } else if (what.equals("ostars")) {
                last.presentFragment(new org.telegram.ui.Stars.StarsIntroActivity());
            } else if (what.equals("gram")) {
                last.presentFragment(new org.telegram.ui.Wallet.WalletActivity().own());
            } else if (what.equals("ogram")) {
                last.presentFragment(new org.telegram.ui.Wallet.WalletActivity());
            } else if (what.startsWith("send:")) {
                AstraMoney.send(last, last.getMessagesController().getUser(Long.parseLong(what.substring(5))));
            } else if (what.startsWith("shop:")) {
                AstraGiftShop.open(last, Long.parseLong(what.substring(5)));
            } else if (what.startsWith("oshop:")) {
                ArrayList<TL_stars.StarGift> shown = org.telegram.ui.Stars.StarsController.getInstance(account).gifts;
                shown.clear();
                shown.addAll(AstraGiftCatalog.gifts(account));
                new org.telegram.ui.Gifts.GiftSheet(last.getParentActivity(), account, Long.parseLong(what.substring(6)), null, null).show();
            } else if (what.startsWith("osend:")) {
                new org.telegram.ui.Gifts.SendGiftSheet(last.getParentActivity(), account, AstraGiftCatalog.gifts(account).get(0), Long.parseLong(what.substring(6)), null, false, false).show();
            } else if (what.startsWith("gift:") || what.startsWith("ogift:")) {
                // gift:PERSON:INDEX, Telegram's own screen of the same gift with an o
                String[] parts = what.split(":");
                long person = Long.parseLong(parts[1]);
                AstraGifts.Entry entry = AstraGifts.entries(account, person).get(Integer.parseInt(parts[2]));
                if (what.startsWith("g")) {
                    AstraGiftSheet.open(last, person, entry.ref());
                } else {
                    TLGen_SavedStarGift_savedStarGift gift = new TLGen_SavedStarGift_savedStarGift();
                    AstraGifts.Saved saved = AstraGifts.saved(account, person, entry);
                    gift.gift = saved.gift;
                    gift.date = saved.date;
                    gift.from_id = saved.from_id;
                    gift.message = saved.message;
                    gift.flags = saved.flags;
                    gift.name_hidden = saved.name_hidden;
                    new org.telegram.ui.Stars.StarGiftSheet(last.getParentActivity(), account, person, null).set(gift, null).show();
                }
            } else if (what.startsWith("special:")) {
                special(account, what.substring(8));
            } else if (what.equals("keys")) {
                android.util.Log.i("AstraGram", "keys\t" + AstraKeyboardView.places());
            } else if (what.startsWith("mine:") || what.startsWith("theirs:")) {
                // mine:PERSON:LANGUAGE, theirs:PERSON:LANGUAGE
                String[] parts = what.split(":");
                if (what.startsWith("m")) {
                    AstraTranslate.setOutgoing(Long.parseLong(parts[1]), parts[2]);
                } else {
                    AstraTranslate.setIncoming(account, Long.parseLong(parts[1]), parts[2]);
                }
            } else if (what.equals("placed")) {
                // The first upgraded gift stands on the card of the own balance and of the other person's
                try {
                    for (long person : new long[]{SELF, 990000001L}) {
                        for (AstraGifts.Entry entry : AstraGifts.entries(account, person)) {
                            if (entry.look == null) {
                                continue;
                            }
                            if (person == SELF) {
                                ApplicationLoader.applicationContext.getSharedPreferences("wallet_card_stickers_" + account + "_astra_" + SELF, 0).edit().putBoolean("touched", true)
                                    .putString(entry.ref(), new JSONObject().put("x", .7).put("y", .4).put("s", 1).put("r", 12).toString()).commit();
                            } else {
                                JSONObject profile = AstraOwn.profile(account, person);
                                profile.put("card", new JSONArray().put(AstraBot.json("ref", entry.ref(), "x", .7, "y", .4, "scale", 1, "angle", .2, "color", true)));
                                AstraOwn.storeOthers(account, "profiles", new JSONObject().put("" + person, profile), new long[]{person});
                            }
                            break;
                        }
                    }
                } catch (Exception e) {
                    org.telegram.messenger.FileLog.e(e);
                }
                AstraGifts.changed();
            } else if (what.startsWith("hide:")) {
                AstraHiddenChats.set(account, new ArrayList<>(java.util.Collections.singletonList(Long.parseLong(what.substring(5)))));
            } else if (what.equals("cards")) {
                long alice = 990000001L;
                AstraGiftMessages.sendGift(account, alice, GIFTS[2], "С днём рождения!");
                AstraGiftMessages.sendGram(account, alice, 77, 1_500_000_000L, "За кофе");
                TLGen_Update_updateNewMessage update = new TLGen_Update_updateNewMessage();
                update.message = message(900, alice, alice, AstraGiftMessages.giftText(account, GIFTS[4], "Держи мишку"), (int) (System.currentTimeMillis() / 1000));
                update(account, update);
            } else if (what.startsWith("look:")) {
                // look:PERSON:JSON, what a server would say of a person's Plus
                String[] parts = what.split(":", 3);
                try {
                    org.json.JSONObject looks = new org.json.JSONObject().put(parts[1], new org.json.JSONObject(parts[2]));
                    AstraOwn.storeOthers(account, "plus", looks, new long[]{Long.parseLong(parts[1])});
                    AstraGifts.changed();
                } catch (Exception e) {
                    org.telegram.messenger.FileLog.e(e);
                }
            } else if (what.equals("plus")) {
                AstraBot.prefs().edit().putLong("plusUntil" + AstraBot.userId(account), System.currentTimeMillis() / 1000 + 86400 * 30).apply();
                AstraGifts.changed();
            } else if (what.startsWith("remove:")) {
                // remove:PERSON:MESSAGES, as when the other side deletes them
                String[] parts = what.split(":", 3);
                TLGen_Update_updateDeleteMessages update = new TLGen_Update_updateDeleteMessages();
                for (String id : parts[2].split(",")) {
                    update.messages.add(Integer.parseInt(id));
                }
                update(account, update);
            } else if (what.startsWith("edit:")) {
                // edit:PERSON:MESSAGE:TEXT, as when the other side edits it
                String[] parts = what.split(":", 4);
                long person = Long.parseLong(parts[1]);
                TLGen_Update_updateEditMessage update = new TLGen_Update_updateEditMessage();
                update.message = message(Integer.parseInt(parts[2]), person, person, parts[3], MessagesStorage.getInstance(account).getMessage(person, Integer.parseInt(parts[2])).date);
                update.message.edit_date = (int) (System.currentTimeMillis() / 1000);
                update.message.flags |= TLRPC.MESSAGE_FLAG_EDITED;
                update(account, update);
            } else if (what.startsWith("mask:")) {
                org.telegram.messenger.MessagesController.getGlobalMainSettings().edit().putInt("vm_last_mask", Integer.parseInt(what.substring(5, 6))).apply();
                noFace = what.endsWith(":noface");
            } else if (what.startsWith("faces:")) {
                org.telegram.messenger.Utilities.globalQueue.postRunnable(() -> android.util.Log.i("AstraGram", "faces " + org.telegram.utils.recorder.round.RoundVideoFaceMask.searchFile(what.substring(6))));
            } else if (what.startsWith("press:")) {
                // the recording screen never rests, so the emulator's own tools cannot find its buttons
                android.util.Log.i("AstraGram", "press " + press(activity.getWindow().getDecorView(), what.substring(6)));
            } else if (what.startsWith("note:")) {
                if (last instanceof ChatActivity) {
                    AstraVideoNote.send((ChatActivity) last, android.net.Uri.fromFile(new java.io.File(what.substring(5))));
                }
            } else if (what.startsWith("int:")) {
                String[] pair = what.substring(4).split("=");
                AstraConfig.set(pair[0], Integer.parseInt(pair[1]));
            } else if (what.startsWith("set:")) {
                String[] pair = what.substring(4).split("=");
                AstraConfig.set(pair[0], pair[1].equals("true"));
                AstraScreens.callsTabChanged(); // as the switches of the settings do
            } else if (what.equals("touch")) {
                touch = true;
                AndroidUtilities.usingHardwareInput = false;
            } else if (what.startsWith("page:")) {
                AstraSettingsActivity settings = new AstraSettingsActivity();
                settings.openLater(Integer.parseInt(what.substring(5)));
                last.presentFragment(settings);
            }
    }
}
