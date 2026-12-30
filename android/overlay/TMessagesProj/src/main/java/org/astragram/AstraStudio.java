package org.astragram;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_update;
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

    private static boolean isDebug(Activity activity) {
        // Android Studio's emulator too, so that the release build can be looked at the same way.
        return (activity.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0 || "ranchu".equals(android.os.Build.HARDWARE);
    }

    static boolean isStudio(int account) {
        long user = UserConfig.getInstance(account).getClientUserId();
        return user >= 990000000L && user < 990001000L;
    }

    private static TLRPC.TL_user user(long id, String[] name) {
        TLRPC.TL_user user = new TLRPC.TL_user();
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
        user.status = new TLRPC.TL_userStatusRecently();
        user.flags = 1 | 2 | (user.last_name == null ? 0 : 4) | 8 | 16 | 64;
        return user;
    }

    private static TLRPC.TL_message message(int id, long dialog, long from, String text, int date) {
        TLRPC.TL_message message = new TLRPC.TL_message();
        message.id = id;
        message.message = text;
        message.date = date;
        message.dialog_id = dialog;
        message.out = from == SELF;
        message.from_id = new TLRPC.TL_peerUser();
        message.from_id.user_id = from;
        if (dialog > 0) {
            message.peer_id = new TLRPC.TL_peerUser();
            message.peer_id.user_id = dialog;
        } else {
            message.peer_id = new TLRPC.TL_peerChat();
            message.peer_id.chat_id = -dialog;
        }
        message.media = new TLRPC.TL_messageMediaEmpty();
        message.flags = 256 | 512;
        message.unread = !message.out;
        return message;
    }

    /** Before the client starts: the account and its chats. */
    public static void prepare(Activity activity) {
        Intent intent = activity.getIntent();
        if (!isDebug(activity) || intent == null || !intent.getBooleanExtra("astraStudio", false)) {
            return;
        }
        SharedPreferences.Editor proxy = MessagesController.getGlobalMainSettings().edit();
        proxy.putString("proxy_ip", "127.0.0.1").putInt("proxy_port", 1).putString("proxy_user", "").putString("proxy_pass", "").putString("proxy_secret", "").putBoolean("proxy_enabled", true).commit();
        UserConfig config = UserConfig.getInstance(0);
        if (config.isClientActivated()) {
            return;
        }
        TLRPC.TL_user self = user(SELF, new String[]{"Тест", "АстраГрам", "astra_demo"});
        config.setCurrentUser(self);
        config.syncContacts = false;
        config.setDialogsLoadOffset(0, Integer.MAX_VALUE, 0, 0, 0, 0, 0);
        config.setDialogsLoadOffset(1, Integer.MAX_VALUE, 0, 0, 0, 0, 0);
        config.saveConfig(true);
        MessagesStorage storage = MessagesStorage.getInstance(0);
        ArrayList<TLRPC.User> users = new ArrayList<>();
        users.add(self);
        for (int i = 0; i < PEOPLE.length; i++) {
            users.add(user(990000001L + i, PEOPLE[i]));
        }
        TLRPC.TL_chat group = new TLRPC.TL_chat();
        group.id = 990000500L;
        group.title = "Поход в горы";
        group.participants_count = 4;
        group.date = 1700000000;
        group.photo = new TLRPC.TL_chatPhotoEmpty();
        ArrayList<TLRPC.Chat> chats = new ArrayList<>();
        chats.add(group);
        storage.putUsersAndChats(users, chats, false, true);
        MessagesController.getInstance(0).putUsers(users, false);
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
        storage.putMessages(messages, false, true, false, 0, 0, 0);
    }

    private static void update(int account, TLRPC.Update update) {
        ArrayList<TLRPC.Update> updates = new ArrayList<>();
        updates.add(update);
        Utilities.stageQueue.postRunnable(() -> MessagesController.getInstance(account).processUpdateArray(updates, new ArrayList<>(), new ArrayList<>(), false, (int) (System.currentTimeMillis() / 1000)));
    }

    /** Opens what the intent asks for: a page's number of the settings, "chat:…", "profile:…", "sheet:…". */
    public static void open(LaunchActivity activity) {
        Intent intent = activity.getIntent();
        String what = intent == null || !isDebug(activity) ? null : intent.getStringExtra("astraOpen");
        if (what == null) {
            return;
        }
        intent.removeExtra("astraOpen");
        AndroidUtilities.runOnUIThread(() -> {
            BaseFragment last = LaunchActivity.getLastFragment();
            if (last == null) {
                return;
            }
            int account = last.getCurrentAccount();
            if (what.startsWith("chat:")) {
                last.presentFragment(ChatActivity.of(Long.parseLong(what.substring(5))));
            } else if (what.startsWith("profile:")) {
                long person = Long.parseLong(what.substring(8));
                last.presentFragment(ProfileActivity.of(person == 0 ? UserConfig.getInstance(account).getClientUserId() : person));
            } else if (what.equals("settings")) {
                AstraScreens.openSettings(last);
            } else if (what.equals("values")) {
                AstraOwn.set(account, "stars", 50000L, "wallet", 25_500_000_000L, "isChecked", true, "rating", 42L, "tag", "demo");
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
                TL_update.TL_updateDeleteMessages update = new TL_update.TL_updateDeleteMessages();
                for (String id : parts[2].split(",")) {
                    update.messages.add(Integer.parseInt(id));
                }
                update(account, update);
            } else if (what.startsWith("edit:")) {
                // edit:PERSON:MESSAGE:TEXT, as when the other side edits it
                String[] parts = what.split(":", 4);
                long person = Long.parseLong(parts[1]);
                TL_update.TL_updateEditMessage update = new TL_update.TL_updateEditMessage();
                update.message = message(Integer.parseInt(parts[2]), person, person, parts[3], MessagesStorage.getInstance(account).getMessage(person, Integer.parseInt(parts[2])).date);
                update.message.edit_date = (int) (System.currentTimeMillis() / 1000);
                update.message.flags |= TLRPC.MESSAGE_FLAG_EDITED;
                update(account, update);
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
            } else if (what.startsWith("page:")) {
                AstraSettingsActivity settings = new AstraSettingsActivity();
                settings.openLater(Integer.parseInt(what.substring(5)));
                last.presentFragment(settings);
            }
        }, 1200);
    }
}
