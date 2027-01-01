package org.astragram;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.Emoji;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.R;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.Cells.UserCell;
import org.telegram.ui.Components.LayoutHelper;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;

/** The streak with one person: how it goes, restoring, the bot for people without AstraGram. */
public class AstraStreakActivity extends AstraPage {
    private final long friend;
    private final Runnable reload = this::changed;
    private AstraStreaks.State whole;
    private String wholeKey;

    public static final int ATTACH = 7208;

    /** A private chat with a real person has a button in the attachment menu. */
    public static boolean canOpen(org.telegram.ui.ChatActivity chat) {
        TLRPC.User user = chat.getCurrentUser();
        return user != null && !chat.isSecretChat() && chat.getChatMode() == org.telegram.ui.ChatActivity.MODE_DEFAULT && !UserObject.isUserSelf(user)
            && !user.bot && !user.support && !UserObject.isDeleted(user) && !UserObject.isService(user.id) && !UserObject.isReplyUser(user);
    }

    public static String title() {
        return AstraStrings.t("Огонёк", "Streak");
    }

    public static void open(org.telegram.ui.Components.ChatAttachAlert alert, org.telegram.ui.ChatActivity chat) {
        if (chat.getCurrentUser() != null) {
            alert.dismiss(true);
            open(chat, chat.getCurrentUser().id);
        }
    }

    public static void open(BaseFragment from, long friend) {
        from.presentFragment(new AstraStreakActivity(friend));
    }

    private AstraStreakActivity(long friend) {
        this.friend = friend;
    }

    @Override
    public boolean onFragmentCreate() {
        AstraStreaks.listeners.add(reload);
        changed();
        return super.onFragmentCreate();
    }

    /** The days before the streak are counted again when it does: it was started, moved or restored since. */
    private void changed() {
        AstraStreaks.Streak streak = AstraStreaks.get(currentAccount, friend);
        AstraStreaks.State state = streak == null ? null : streak.state;
        String key = streak == null ? "" : state == null || state.loading ? wholeKey : streak.startDay + " " + streak.restores + " " + state.count + " " + state.today;
        if (streak == null) {
            whole = null;
        } else if (key != null && !key.equals(wholeKey)) {
            AstraStreaks.whole(currentAccount, friend, result -> {
                if (key.equals(wholeKey)) {
                    whole = result;
                    update();
                }
            });
        }
        wholeKey = key;
        update();
    }

    @Override
    public void onFragmentDestroy() {
        AstraStreaks.listeners.remove(reload);
        super.onFragmentDestroy();
    }

    @Override
    protected CharSequence getTitle() {
        return title();
    }

    private static String name(int account, long friend) {
        TLRPC.User user = MessagesController.getInstance(account).getUser(friend);
        return user == null ? "" : UserObject.getFirstName(user);
    }

    private static String progress(int value) {
        int done = Math.min(value, AstraStreaks.PER_DAY);
        return done + AstraStrings.t(" из ", " of ") + AstraStreaks.PER_DAY + (done >= AstraStreaks.PER_DAY ? " ✓" : "");
    }

    @Override
    protected void rows() {
        String name = name(currentAccount, friend);
        int need = AstraStreaks.PER_DAY;
        AstraStreaks.Streak streak = AstraStreaks.get(currentAccount, friend);
        if (streak == null) {
            header(AstraStrings.t("ОГОНЁК: ", "STREAK WITH ") + name.toUpperCase());
            button(R.drawable.msg_reactions, AstraStrings.t("Начать огонёк", "Start a Streak"), "", this::start);
            footer(AstraStrings.t("Пишите друг другу каждый день хотя бы по " + need + " сообщения — огонёк будет расти, а Серийчик в чате взрослеть. Работает и с теми, у кого нет AstraGram.",
                "Write at least " + need + " messages to each other every day: the streak grows, and so does the buddy in the chat. It also works with people without AstraGram."));
            return;
        }
        header(AstraStrings.t("ОГОНЁК: ", "STREAK WITH ") + name.toUpperCase());
        AstraStreaks.State state = streak.state;
        if (state == null) {
            footer(AstraStrings.t("Считаю…", "Counting…"));
        } else {
            button(R.drawable.msg_reactions, AstraStrings.t("Огонёк", "Streak"), AstraStreaks.daysText(state.shown()), null);
            button(R.drawable.msg_calendar2, AstraStrings.t("Осталось восстановлений", "Restores Left"), state.restoresLeft + AstraStrings.t(" из ", " of ") + AstraStreaks.RESTORES, null);
            String note = null;
            if (state.loading) {
                note = AstraStrings.t("Загружаю историю чата: счёт ещё растёт.", "Loading the chat history: the count is still growing.");
            } else if (whole != null && whole.count > state.count && firstDay(whole) < streak.startDay) {
                button(R.drawable.msg_reset, AstraStrings.t("Вернуть прежний счёт", "Bring Back Earlier Count"), AstraStreaks.daysText(whole.count), this::countEarlier);
                note = AstraStrings.t("Перед началом этого огонька вы уже писали друг другу каждый день. Эти дни можно засчитать.", "You already wrote to each other every day before this streak started. Those days can count.");
            } else if (whole != null && state.restorableDay == 0 && whole.lastBreak != null && whole.lastBreak.before > 0) {
                AstraStreaks.Break last = whole.lastBreak;
                if (last.canRestore) {
                    button(R.drawable.msg_reset, AstraStrings.t("Вернуть прежний счёт", "Bring Back Earlier Count"), AstraStreaks.daysText(last.before + 1 + whole.count), this::restoreBreak);
                }
                note = AstraStrings.t("Огонёк прервался " + AstraStreaks.dayText(last.day) + ": сообщений от вас " + last.mine + ", от собеседника " + last.theirs + ", а нужно по " + need + ". Один пропущенный день можно вернуть в течение недели.",
                    "The streak broke on " + AstraStreaks.dayText(last.day) + ": " + last.mine + " messages from you, " + last.theirs + " from " + name + ", " + need + " each are needed. One missed day can be brought back within a week.");
            }
            footer(note);

            header(AstraStrings.t("СЕГОДНЯ", "TODAY"));
            button(R.drawable.msg_openprofile, AstraStrings.t("Вы", "You"), progress(state.mine), null);
            button(R.drawable.msg_contacts, name, progress(state.theirs), null);
            footer(state.todayDone ? AstraStrings.t("Сегодня засчитано — огонёк горит.", "Today counts — the streak is alive.")
                : state.restorableDay != 0 ? AstraStrings.t("Вчера не набралось по " + need + " сообщения. Восстановите вчерашний день, иначе огонёк начнётся заново.", "Yesterday didn't reach " + need + " messages each. Restore it, or the streak starts over.")
                : state.outOfRestores ? AstraStrings.t("Вчера не набралось по " + need + " сообщения, а восстановления на той неделе закончились: огонёк начинается заново.", "Yesterday didn't reach " + need + " messages each, and that week's restores are used up: the streak starts over.")
                : AstraStrings.t("Напишите друг другу хотя бы по " + need + " сообщения, чтобы день засчитался.", "Write at least " + need + " messages each for today to count."));

            button(R.drawable.msg_emoji_smiles, AstraStrings.t("Серийчик", "Streak Buddy"), AstraStreakPet.stageName(AstraStreakPet.stage(state.shown())), () -> presentFragment(new Pet(friend)));
            if (state.restorableDay != 0) {
                button(R.drawable.msg_reset, AstraStrings.t("Восстановить вчера", "Restore Yesterday"), "", () -> restore(this, friend));
            } else if (state.outOfRestores) {
                button(R.drawable.msg_reset, AstraStrings.t("Восстановлений не осталось", "No Restores Left"), "", null);
            }
            footer(null);
        }
        boolean linked = AstraBot.isLinked(currentAccount);
        if (AstraBot.isAvailable() && (!linked || !AstraStreaks.isSaved(currentAccount, friend))) {
            button(R.drawable.msg_download, AstraStrings.t("Сохранить огонёк", "Save Streak"), "", this::save);
            footer(AstraStrings.t("Огонёк пока есть только на этом устройстве. Сохраните его, чтобы он был на всех ваших устройствах и не пропал при переустановке.",
                "This streak is only on this device. Save it to have it on all your devices and keep it when you reinstall."));
        }
        if (AstraBot.isAvailable() && !AstraBadges.uses(friend)) {
            header(AstraStrings.t("БОТ ОГОНЬКОВ", "STREAK BOT"));
            button(AstraStrings.t("Пригласить в бота", "Invite " + name + " to the Bot"), this::invite);
            if (linked) {
                button(AstraStrings.t("Отключить бота", "Disconnect Bot"), this::disconnect).red();
            } else {
                button(AstraStrings.t("Подключить бота", "Connect Bot"), () -> connect(this, null)).accent();
            }
            footer(AstraStrings.t("У собеседника нет AstraGram: счёт, напоминания и восстановление — в боте @" + AstraBot.username() + ". Боту уходят только числа.",
                name + " doesn't use AstraGram: the count, reminders and restores are in the bot @" + AstraBot.username() + ". The bot gets only numbers."));
        }
        button(AstraStrings.t("Выключить огонёк", "Turn Off Streak"), () -> AstraUI.confirm(getParentActivity(), AstraStrings.t("Выключить огонёк?", "Turn off the streak?"),
            AstraStrings.t("Счёт и восстановления этого огонька пропадут. Начать можно заново, но с нуля.", "The count and restores of this streak are lost. You can start again, from zero."),
            AstraStrings.t("Выключить", "Turn Off"), true, () -> AstraStreaks.set(currentAccount, friend, false))).red();
        footer(AstraStrings.t("Пропущенный день можно восстановить на следующий день — до " + AstraStreaks.RESTORES + " раз в неделю.", "A missed day can be restored the next day — up to " + AstraStreaks.RESTORES + " times a week."));
    }

    private static int firstDay(AstraStreaks.State state) {
        return (state.todayDone ? state.today : state.today - 1) - state.count + 1;
    }

    private void start() {
        if (!AstraBot.isAvailable() || AstraBadges.uses(friend)) {
            // Both on AstraGram: each phone counts the streak by itself, no bot is needed.
            AstraUI.haptic(fragmentView);
            AstraStreaks.set(currentAccount, friend, true);
            return;
        }
        String name = name(currentAccount, friend);
        AlertDialog.Builder builder = new AlertDialog.Builder(getParentActivity())
            .setTitle(AstraStrings.t("Начать огонёк?", "Start a streak with " + name + "?"))
            .setMessage(AstraStrings.t("Если у собеседника обычный Telegram, счёт будет виден в боте @" + AstraBot.username() + ": AstraGram подключит бота с вашей стороны и отправит в чат ссылку на него. Боту уходят только числа, без текстов.",
                "If " + name + " uses plain Telegram, the count is seen in the bot @" + AstraBot.username() + ": AstraGram connects the bot on your side and sends a link to it to the chat. The bot gets only numbers, never texts."))
            .setPositiveButton(AstraStrings.t("Только начать", "Just Start"), (d, which) -> AstraStreaks.set(currentAccount, friend, true))
            .setNegativeButton(AstraStrings.t("Отмена", "Cancel"), null)
            .setNeutralButton(AstraStrings.t("Начать и пригласить", "Start and Invite"), (d, which) -> {
                AstraStreaks.set(currentAccount, friend, true);
                Runnable send = () -> send(this, friend, inviteText());
                if (AstraBot.isLinked(currentAccount)) {
                    send.run();
                    AstraUI.done(this, AstraStrings.t("Огонёк начат, приглашение отправлено", "Streak started, invitation sent"));
                } else {
                    AstraUI.done(this, AstraStrings.t("Огонёк начат", "Streak started"));
                    AstraBot.link(currentAccount, ok -> {
                        if (ok) {
                            AstraBotGate.done(AstraBot.userId(currentAccount));
                        }
                        send.run();
                        AstraUI.done(this, AstraStrings.t("Приглашение отправлено", "Invitation sent"));
                    });
                }
            });
        showDialog(builder.create());
    }

    private String inviteText() {
        return AstraStrings.t("Давай держать огонёк 🔥 Каждый день по " + AstraStreaks.PER_DAY + " сообщения друг другу. Счёт и напоминания — в боте, нажми «Старт»: ",
            "Let's keep a streak 🔥 " + AstraStreaks.PER_DAY + " messages to each other every day. The count and reminders are in the bot, press Start: ")
            + "https://t.me/" + AstraBot.username() + "?start=f" + AstraBot.userId(currentAccount);
    }

    private static void send(BaseFragment fragment, long friend, String text) {
        SendMessagesHelper.getInstance(fragment.getCurrentAccount()).sendMessage(SendMessagesHelper.SendMessageParams.of(text, friend));
    }

    private void invite() {
        String text = inviteText();
        AstraUI.confirm(getParentActivity(), AstraStrings.t("Пригласить в бота?", "Invite to the bot?"), AstraStrings.t("В чат уйдёт сообщение:\n\n", "This message goes to the chat:\n\n") + text,
            AstraStrings.t("Отправить", "Send"), false, () -> {
                send(this, friend, text);
                AstraUI.done(this, AstraStrings.t("Приглашение отправлено", "Invitation sent"));
            });
    }

    private void countEarlier() {
        int day = firstDay(whole);
        AstraUI.confirm(getParentActivity(), AstraStrings.t("Вернуть прежний счёт?", "Bring back the earlier count?"),
            AstraStrings.t("Огонёк будет считаться с более раннего дня: " + AstraStreaks.daysText(whole.count) + ". Так будет на всех ваших устройствах.", "The streak will be counted from an earlier day: " + AstraStreaks.daysText(whole.count) + ". This applies to all your devices."),
            AstraStrings.t("Вернуть", "Bring Back"), false, () -> AstraStreaks.moveStart(currentAccount, friend, day));
    }

    private void restoreBreak() {
        AstraStreaks.Break last = whole.lastBreak;
        int count = last.before + 1 + whole.count;
        AstraUI.confirm(getParentActivity(), AstraStrings.t("Вернуть прежний счёт?", "Bring back the earlier count?"),
            AstraStrings.t("Пропущенный день засчитается, и счёт станет: " + AstraStreaks.daysText(count) + ". В чат уйдёт сообщение, чтобы восстановление увидел и собеседник.",
                "The missed day will count, and the streak becomes: " + AstraStreaks.daysText(count) + ". A message goes to the chat, so the other side sees the restore too."),
            AstraStrings.t("Вернуть", "Bring Back"), false, () -> {
                AstraStreaks.Streak streak = AstraStreaks.get(currentAccount, friend);
                if (streak != null && streak.startDay > last.day - last.before) {
                    AstraStreaks.moveStart(currentAccount, friend, last.day - last.before);
                }
                AstraStreaks.restore(currentAccount, friend, last.day);
            });
    }

    static void restore(BaseFragment fragment, long friend) {
        int account = fragment.getCurrentAccount();
        AstraStreaks.Streak streak = AstraStreaks.get(account, friend);
        AstraStreaks.State state = streak == null ? null : streak.state;
        if (state == null || state.restorableDay == 0 || state.restoresLeft <= 0) {
            return;
        }
        int day = state.restorableDay;
        AstraUI.confirm(fragment.getParentActivity(), AstraStrings.t("Восстановить огонёк?", "Restore the streak?"),
            AstraStrings.t("Вчерашний день засчитается. В чат уйдёт сообщение «🔥 Восстанавливаю наш огонёк за " + AstraStreaks.dayText(day) + "», чтобы восстановление увидел и собеседник. Останется восстановлений на этой неделе: " + (state.restoresLeft - 1) + ".",
                "Yesterday will count. The message “🔥 Restoring our streak for " + AstraStreaks.dayText(day) + "” goes to the chat, so the other side sees the restore too. Restores left this week: " + (state.restoresLeft - 1) + "."),
            AstraStrings.t("Восстановить", "Restore"), false, () -> AstraStreaks.restore(account, friend, day));
    }

    private void save() {
        if (AstraBot.isLinked(currentAccount)) {
            syncNow(this);
            return;
        }
        connect(this, AstraStrings.t("Сохранить огонёк?", "Save the streak?"), AstraStrings.t("Сохранить", "Save"), null);
    }

    private static void syncNow(BaseFragment fragment) {
        AstraStreaks.syncNow(fragment.getCurrentAccount(), saved -> AstraUI.toast(fragment, saved
            ? AstraStrings.t("Огонёк сохранён: он будет на всех ваших устройствах", "Streak saved: it will be on all your devices")
            : AstraStrings.t("Пока не сохранилось. AstraGram попробует снова через минуту", "Not saved yet. AstraGram tries again in a minute")));
    }

    private void disconnect() {
        AstraUI.confirm(getParentActivity(), AstraStrings.t("Отключить бота?", "Disconnect the bot?"),
            AstraStrings.t("Подключение к серверу AstraGram выключится: сервер удалит ваши огоньки, значок, подарки и оформление, и приложение больше ничего туда не отправит — аккаунт сам не подключится снова. Подарки AstraGram и значок тоже перестанут работать, а подарки, которые вы дарили друзьям, пропадут и у них. Удалить всё, включая имя: «Конфиденциальность и данные».",
                "The AstraGram server connection turns off: the server deletes your streaks, badge, gifts and look, and the app sends it nothing more — the account won't connect again by itself. AstraGram gifts and the badge stop working too, and the gifts you gave friends disappear from their profiles. To delete everything, including your name: Privacy & Data.") + AstraPlus.staysNote(),
            AstraStrings.t("Отключить", "Disconnect"), true, () -> {
                AstraConfig.set("astraBadge", false); // it needs the bot: left on, it would connect it again
                AstraBot.unlinkAll();
                AstraConfig.set("serverConnection", false);
                update();
            });
    }

    /** Connects the server and sends the streaks to it. */
    static void connect(BaseFragment fragment, Runnable done) {
        connect(fragment, AstraStrings.t("Подключить бота огоньков?", "Connect the streak bot?"), AstraStrings.t("Подключить", "Connect"), done);
    }

    private static void connect(BaseFragment fragment, String title, String action, Runnable done) {
        int account = fragment.getCurrentAccount();
        AstraUI.confirm(fragment.getParentActivity(), title,
            AstraStrings.t("Огоньки будут на всех ваших устройствах, а бот @" + AstraBot.username() + " покажет их тем, у кого нет AstraGram. На сервер уходят ID собеседников с огоньком и числа: счёт и сколько сообщений написано за день. Тексты не уходят.",
                "Streaks will be on all your devices, and the bot @" + AstraBot.username() + " shows them to people without AstraGram. The server gets the IDs of the people you have streaks with and numbers: the count and how many messages were written that day. Never texts."),
            action, false, () -> {
                AstraConfig.set("serverConnection", true);
                AstraBot.link(account, ok -> {
                    if (ok) {
                        AstraBotGate.done(AstraBot.userId(account));
                        syncNow(fragment);
                    } else {
                        AstraBot.tellNotLinked(fragment, AstraStrings.t("Не удалось подключить бота огоньков", "Couldn't connect the streak bot"));
                    }
                    if (done != null) {
                        done.run();
                    }
                });
            });
    }

    /** All streaks of the account. */
    static class All extends AstraPage {
        private final Runnable reload = this::update;
        private final HashMap<Long, UserCell> cells = new HashMap<>();
        private final HashSet<Long> looked = new HashSet<>();

        @Override
        public boolean onFragmentCreate() {
            AstraStreaks.listeners.add(reload);
            AstraStreaks.refresh();
            return super.onFragmentCreate();
        }

        @Override
        public void clearViews() {
            cells.clear();
            super.clearViews();
        }

        /** People the app has not met since it started are in its database. */
        private void load(ArrayList<Long> missing) {
            if (missing.isEmpty()) {
                return;
            }
            looked.addAll(missing);
            MessagesStorage storage = MessagesStorage.getInstance(currentAccount);
            storage.getStorageQueue().postRunnable(() -> {
                ArrayList<TLRPC.User> users = new ArrayList<>();
                try {
                    storage.getUsersInternal(missing, users);
                } catch (Exception e) {
                    FileLog.e(e);
                }
                AndroidUtilities.runOnUIThread(() -> {
                    MessagesController.getInstance(currentAccount).putUsers(users, true);
                    update();
                });
            });
        }

        private UserCell cell(TLRPC.User user, boolean divider) {
            UserCell cell = cells.get(user.id);
            if (cell == null) {
                cell = new UserCell(getContext(), 6, 0, false);
                cell.setBackground(Theme.getSelectorDrawable(false));
                cell.setOnClickListener(v -> open(this, user.id));
                cells.put(user.id, cell);
            }
            cell.setData(user, UserObject.getUserName(user), AstraStreaks.summary(currentAccount, user.id), 0, divider);
            return cell;
        }

        @Override
        public void onFragmentDestroy() {
            AstraStreaks.listeners.remove(reload);
            super.onFragmentDestroy();
        }

        @Override
        protected CharSequence getTitle() {
            return AstraStrings.t("Огоньки", "Streaks");
        }

        private void section(String title, ArrayList<TLRPC.User> people) {
            if (people.isEmpty()) {
                return;
            }
            header(title);
            for (int i = 0; i < people.size(); i++) {
                TLRPC.User user = people.get(i);
                items.add(UItem.asCustom(("user" + user.id).hashCode() & 0x0fffffff, cell(user, i < people.size() - 1)));
            }
            footer(null);
        }

        @Override
        protected void rows() {
            ArrayList<TLRPC.User> missed = new ArrayList<>(), burning = new ArrayList<>(), begun = new ArrayList<>();
            ArrayList<Long> missing = new ArrayList<>(), unknown = new ArrayList<>();
            for (AstraStreaks.Streak streak : AstraStreaks.all(currentAccount)) {
                if (AstraHiddenChats.isHidden(currentAccount, streak.friend)) {
                    continue;
                }
                TLRPC.User user = MessagesController.getInstance(currentAccount).getUser(streak.friend);
                if (user == null) {
                    if (!looked.contains(streak.friend)) {
                        missing.add(streak.friend);
                    } else {
                        unknown.add(streak.friend);
                    }
                    continue;
                }
                AstraStreaks.State state = streak.state;
                (state != null && state.restorableDay != 0 ? missed : state != null && state.count > 0 ? burning : begun).add(user);
            }
            load(missing);
            section(AstraStrings.t("НУЖНО ВОССТАНОВИТЬ", "NEEDS A RESTORE"), missed);
            section(AstraStrings.t("ГОРЯТ", "BURNING"), burning);
            section(AstraStrings.t("НАЧАТЫ", "JUST STARTED"), begun);
            for (long id : unknown) { // not in Telegram's database any more, but the streak is there
                button("ID " + id, AstraStreaks.summary(currentAccount, id), () -> open(this, id));
            }
            if (!unknown.isEmpty()) {
                footer(null);
            }
            footer(unknown.isEmpty() && missed.isEmpty() && burning.isEmpty() && begun.isEmpty()
                ? AstraStrings.t("Огоньков пока нет. Откройте профиль собеседника → «Огонёк» → «Начать огонёк».", "No streaks yet. Open someone's profile → Streak → Start a Streak.")
                : AstraStrings.t("Огонёк растёт, когда вы оба пишете каждый день хотя бы по " + AstraStreaks.PER_DAY + " сообщения. Число видно у имени в списке чатов.", "A streak grows when both of you write at least " + AstraStreaks.PER_DAY + " messages every day. The number is beside the name in the chat list."));
            if (!AstraBot.isAvailable()) {
                return;
            }
            header(AstraStrings.t("НА ВСЕХ УСТРОЙСТВАХ", "ON ALL DEVICES"));
            if (AstraBot.isLinked(currentAccount)) {
                footer(AstraStrings.t("Огоньки этого аккаунта общие на всех устройствах, где подключён бот огоньков. Новое устройство получает их в течение нескольких минут.", "This account's streaks are shared by all devices with the streak bot connected. A new device gets them within a few minutes."));
            } else {
                button(AstraStrings.t("Синхронизировать огоньки", "Sync Streaks"), () -> connect(this, this::update));
                footer(AstraStrings.t("Огоньки хранятся на устройстве. Чтобы они были на всех ваших устройствах, подключите синхронизацию на каждом из них.", "Streaks are kept on the device. To have them on all your devices, connect the sync on each of them."));
            }
        }
    }

    /** How much of something is done. */
    private static class Bar extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private float value;
        private int color;

        Bar(Context context) {
            super(context);
        }

        void set(float value, int color) {
            this.value = Math.max(0, Math.min(1, value));
            this.color = color;
            invalidate();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float radius = getHeight() / 2f;
            paint.setColor(Theme.multAlpha(Theme.getColor(Theme.key_windowBackgroundWhiteGrayText), 0.25f));
            canvas.drawRoundRect(0, 0, getWidth(), getHeight(), radius, radius, paint);
            if (value > 0) {
                float width = Math.max(getHeight(), getWidth() * value), from = LocaleController.isRTL ? getWidth() - width : 0;
                paint.setColor(color);
                canvas.drawRoundRect(from, 0, from + width, getHeight(), radius, radius, paint);
            }
        }
    }

    /** The buddy itself, big, with how the streak goes and its wardrobe. */
    static class Pet extends AstraPage {
        private static final int ORANGE = 0xFFFF8A1F, GREEN = 0xFF3DDC84;
        private final long friend;
        private final Runnable reload = this::reload;
        private AstraStreakPet.PetView pet;
        private TextView name;
        private TextView count;
        private TextView text;
        private TextView stageText;
        private TextView mine;
        private TextView theirs;
        private Bar stageBar;
        private Bar mineBar;
        private Bar theirsBar;
        private LinearLayout layout;
        private LinearLayout stageCard;
        private LinearLayout todayCard;
        private FrameLayout restore;
        private LinearLayout wardrobe;
        private final LinearLayout[] shelves = new LinearLayout[AstraStreakPet.EXTRA + 1];

        Pet(long friend) {
            this.friend = friend;
        }

        @Override
        public boolean onFragmentCreate() {
            AstraStreaks.listeners.add(reload);
            return super.onFragmentCreate();
        }

        @Override
        public void onFragmentDestroy() {
            AstraStreaks.listeners.remove(reload);
            super.onFragmentDestroy();
        }

        private TextView text(Context context, int size, int color, boolean bold) {
            TextView view = new TextView(context);
            view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
            view.setTextColor(Theme.getColor(color));
            view.setGravity(Gravity.CENTER);
            view.setTypeface(bold ? AndroidUtilities.bold() : Typeface.DEFAULT);
            return view;
        }

        private static TextView left(TextView view) {
            view.setGravity(LocaleController.isRTL ? Gravity.RIGHT : Gravity.LEFT);
            return view;
        }

        private static LinearLayout column(Context context, int top, int bottom) {
            LinearLayout view = new LinearLayout(context);
            view.setOrientation(LinearLayout.VERTICAL);
            view.setPadding(0, AndroidUtilities.dp(top), 0, AndroidUtilities.dp(bottom));
            return view;
        }

        private static Bar bar(Context context, LinearLayout parent, int bottom) {
            Bar bar = new Bar(context);
            parent.addView(bar, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 4, 21, 0, 21, bottom));
            return bar;
        }

        @Override
        public View createView(Context context) {
            layout = bare(column(context, 0, 12));
            pet = new AstraStreakPet.PetView(context);
            pet.setOnClickListener(v -> {
                AstraUI.haptic(v);
                pet.hop();
            });
            layout.addView(pet, LayoutHelper.createLinear(190, 190, Gravity.CENTER_HORIZONTAL));
            name = text(context, 22, Theme.key_windowBackgroundWhiteBlackText, true);
            name.setOnClickListener(v -> rename());
            layout.addView(name, LayoutHelper.createLinear(LayoutHelper.WRAP_CONTENT, LayoutHelper.WRAP_CONTENT, Gravity.CENTER_HORIZONTAL, 24, 8, 24, 0));
            count = text(context, 44, Theme.key_windowBackgroundWhiteBlackText, true);
            count.setTextColor(ORANGE);
            layout.addView(count, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 6, 24, 0));
            text = text(context, 15, Theme.key_windowBackgroundWhiteGrayText, false);
            text.setLineSpacing(AndroidUtilities.dp(3), 1);
            layout.addView(text, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 6, 24, 0));

            stageCard = column(context, 14, 16);
            stageText = left(text(context, 15, Theme.key_windowBackgroundWhiteBlackText, true));
            stageCard.addView(stageText, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 21, 0, 21, 10));
            stageBar = bar(context, stageCard, 0);

            todayCard = column(context, 6, 16);
            mine = left(text(context, 15, Theme.key_windowBackgroundWhiteBlackText, false));
            todayCard.addView(mine, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 21, 0, 21, 8));
            mineBar = bar(context, todayCard, 14);
            theirs = left(text(context, 15, Theme.key_windowBackgroundWhiteBlackText, false));
            todayCard.addView(theirs, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 21, 0, 21, 8));
            theirsBar = bar(context, todayCard, 0);

            restore = bare(new FrameLayout(context));
            TextView button = text(context, 16, Theme.key_featuredStickers_buttonText, true);
            button.setText(AstraStrings.t("🔥 Восстановить вчерашний день", "🔥 Restore Yesterday"));
            button.setPadding(0, AndroidUtilities.dp(13), 0, AndroidUtilities.dp(13));
            button.setBackground(Theme.AdaptiveRipple.filledRect(Theme.getColor(Theme.key_featuredStickers_addButton), 12));
            button.setOnClickListener(v -> restore(this, friend));
            restore.addView(button, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, Gravity.TOP, 16, 0, 16, 14));

            wardrobe = column(context, 0, 14);
            for (int slot = 0; slot <= AstraStreakPet.EXTRA; slot++) {
                TextView title = left(text(context, 14, Theme.key_windowBackgroundWhiteGrayText, true));
                title.setText(AstraStreakPet.slotTitle(slot));
                wardrobe.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 21, 10, 21, 6));
                HorizontalScrollView scroll = new HorizontalScrollView(context);
                scroll.setHorizontalScrollBarEnabled(false);
                shelves[slot] = new LinearLayout(context);
                shelves[slot].setPadding(AndroidUtilities.dp(15), 0, AndroidUtilities.dp(15), 0);
                scroll.addView(shelves[slot]);
                wardrobe.addView(scroll, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
            }
            reload();
            return super.createView(context);
        }

        @Override
        protected CharSequence getTitle() {
            return AstraStrings.t("Серийчик", "Streak Buddy");
        }

        @Override
        protected void rows() {
            AstraStreaks.Streak streak = AstraStreaks.get(currentAccount, friend);
            AstraStreaks.State state = streak == null ? null : streak.state;
            items.add(UItem.asCustomShadow(1, layout));
            items.add(UItem.asCustom(2, stageCard));
            footer(null);
            header(AstraStrings.t("СЕГОДНЯ", "TODAY"));
            items.add(UItem.asCustom(3, todayCard));
            int left = state == null ? AstraStreaks.RESTORES : state.restoresLeft;
            footer(AstraStrings.t("Восстановлений на неделе: " + left + " из " + AstraStreaks.RESTORES, "Restores this week: " + left + " of " + AstraStreaks.RESTORES));
            if (state != null && state.restorableDay != 0) {
                items.add(UItem.asCustomShadow(4, restore));
            }
            header(AstraStrings.t("ГАРДЕРОБ", "WARDROBE"));
            items.add(UItem.asCustom(5, wardrobe));
            footer(null);
            button(AstraStrings.t("Подробнее об огоньке", "Streak Details"), () -> open(this, friend)).accent();
            footer(null);
        }

        private void rename() {
            AstraStreakPet.Look look = AstraStreakPet.look(currentAccount, friend);
            AstraUI.input(getParentActivity(), AstraStrings.t("Имя серийчика", "Buddy's Name"), null, AstraStrings.t("Например, Искорка", "For example, Sparky"), look.name, value -> {
                look.name = AstraUI.cut(value, 24);
                AstraStreakPet.saveLook(currentAccount, friend, look);
            });
        }

        private void reload() {
            if (pet == null) {
                return;
            }
            AstraStreaks.Streak streak = AstraStreaks.get(currentAccount, friend);
            AstraStreaks.State state = streak == null ? null : streak.state;
            AstraStreakPet.Look look = AstraStreakPet.look(currentAccount, friend);
            int days = state == null ? 0 : state.shown();
            int mood = AstraStreakPet.mood(state);
            int stage = AstraStreakPet.stage(days);
            pet.update(days, mood, look);
            name.setText((TextUtils.isEmpty(look.name) ? AstraStreakPet.stageName(stage) : look.name) + " ✎");
            count.setText(Emoji.replaceEmoji("🔥 " + days, count.getPaint().getFontMetricsInt(), false));
            String[] moods = {
                AstraStrings.t("Сегодня день засчитан — серийчик счастлив!", "Today counts — your buddy is happy!"),
                AstraStrings.t("Серийчик ждёт сегодняшних сообщений", "Your buddy is waiting for today's messages"),
                AstraStrings.t("Вчера пропустили — серийчику грустно. Восстановите день, пока не поздно", "Yesterday was missed — your buddy is sad. Restore the day while you can"),
                AstraStrings.t("Серийчик спит. Напишите друг другу по " + AstraStreaks.PER_DAY + " сообщения, чтобы разбудить", "Your buddy is asleep. Write " + AstraStreaks.PER_DAY + " messages each to wake it up")};
            String next = stage + 1 < AstraStreakPet.STAGE_FROM.length
                ? AstraStrings.t("Стадия: " + AstraStreakPet.stageName(stage) + ". До стадии «" + AstraStreakPet.stageName(stage + 1) + "»: " + AstraStreaks.daysText(AstraStreakPet.STAGE_FROM[stage + 1] - days),
                    "Stage: " + AstraStreakPet.stageName(stage) + ". " + AstraStreaks.daysText(AstraStreakPet.STAGE_FROM[stage + 1] - days) + " to " + AstraStreakPet.stageName(stage + 1))
                : AstraStrings.t("Стадия: " + AstraStreakPet.stageName(stage) + " — высшая!", "Stage: " + AstraStreakPet.stageName(stage) + " — the highest!");
            String friendName = name(currentAccount, friend);
            text.setText(AstraUI.plural(days, "день", "дня", "дней", "day", "days") + AstraStrings.t(" подряд · ", " in a row · ") + friendName + "\n" + moods[mood]);
            stageText.setText(next);
            int from = AstraStreakPet.STAGE_FROM[stage];
            stageBar.set(stage + 1 < AstraStreakPet.STAGE_FROM.length ? (float) (days - from) / (AstraStreakPet.STAGE_FROM[stage + 1] - from) : 1, ORANGE);
            today(mine, mineBar, AstraStrings.t("Вы", "You"), state == null ? 0 : state.mine);
            today(theirs, theirsBar, friendName, state == null ? 0 : state.theirs);
            fillWardrobe(look, Math.max(look.best, days));
            update();
        }

        private static void today(TextView text, Bar bar, String name, int value) {
            int need = AstraStreaks.PER_DAY;
            text.setText(name + "  " + Math.min(value, need) + "/" + need + (value >= need ? " ✅" : ""));
            bar.set((float) value / need, value >= need ? GREEN : ORANGE);
        }

        private void fillWardrobe(AstraStreakPet.Look look, int best) {
            Context context = getParentActivity();
            if (context == null) {
                return;
            }
            for (int slot = 0; slot <= AstraStreakPet.EXTRA; slot++) {
                LinearLayout row = shelves[slot];
                row.removeAllViews();
                final int current = slot;
                row.addView(cell(context, null, AstraStrings.t("Нет", "None"), look.items[slot] == null, false, () -> wear(current, null)));
                for (AstraStreakPet.Item item : AstraStreakPet.wardrobe()) {
                    if (item.slot != slot) {
                        continue;
                    }
                    boolean locked = best < item.days;
                    row.addView(cell(context, AstraStreakPet.bitmap(item.image), locked ? "🔒 " + item.days : item.title, item.id.equals(look.items[slot]), locked, () -> {
                        if (locked) {
                            AstraUI.toast(this, AstraStrings.t("«" + item.title + "» откроется, когда огонёк дойдёт до " + item.days + (item.days % 10 == 1 && item.days % 100 != 11 ? " дня" : " дней"), item.title + " unlocks when the streak reaches " + AstraStreaks.daysText(item.days)));
                        } else {
                            wear(current, item.id);
                        }
                    }));
                }
            }
        }

        private View cell(Context context, Bitmap image, String caption, boolean selected, boolean locked, Runnable tap) {
            LinearLayout cell = new LinearLayout(context);
            cell.setOrientation(LinearLayout.VERTICAL);
            cell.setGravity(Gravity.CENTER_HORIZONTAL);
            FrameLayout box = new FrameLayout(context);
            GradientDrawable background = new GradientDrawable();
            background.setCornerRadius(AndroidUtilities.dp(14));
            background.setColor(selected ? Theme.multAlpha(ORANGE, 0.3f) : Theme.getColor(Theme.key_windowBackgroundGray));
            if (selected) {
                background.setStroke(AndroidUtilities.dp(1.5f), ORANGE);
            }
            box.setBackground(background);
            if (image != null) {
                ImageView view = new ImageView(context);
                view.setImageBitmap(image);
                view.setAlpha(locked ? 0.35f : 1f);
                box.addView(view, LayoutHelper.createFrame(48, 48, Gravity.CENTER));
            } else {
                TextView none = text(context, 24, Theme.key_windowBackgroundWhiteGrayText, false);
                none.setText("∅");
                box.addView(none, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
            }
            cell.addView(box, LayoutHelper.createLinear(68, 68));
            TextView label = text(context, 12, Theme.key_windowBackgroundWhiteGrayText, false);
            label.setText(caption);
            label.setSingleLine(true);
            label.setEllipsize(TextUtils.TruncateAt.END);
            cell.addView(label, LayoutHelper.createLinear(72, LayoutHelper.WRAP_CONTENT, 0, 4, 0, 0));
            cell.setContentDescription(caption);
            cell.setOnClickListener(v -> tap.run());
            cell.setPadding(AndroidUtilities.dp(4), 0, AndroidUtilities.dp(4), 0);
            return cell;
        }

        private void wear(int slot, String id) {
            AstraStreakPet.Look look = AstraStreakPet.look(currentAccount, friend);
            look.items[slot] = id;
            AstraStreakPet.saveLook(currentAccount, friend, look);
            AstraUI.haptic(pet);
            pet.hop();
        }
    }
}
