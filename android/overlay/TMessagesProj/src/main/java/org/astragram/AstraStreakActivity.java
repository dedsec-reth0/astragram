package org.astragram;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Typeface;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.R;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.UserObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BackDrawable;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;

/** The streak with one person: how it goes, restoring, the bot for people without AstraGram. */
public class AstraStreakActivity extends AstraPage {
    private final long friend;
    private final Runnable reload = this::update;
    private AstraStreaks.State whole;

    public static void open(BaseFragment from, long friend) {
        from.presentFragment(new AstraStreakActivity(friend));
    }

    private AstraStreakActivity(long friend) {
        this.friend = friend;
    }

    @Override
    public boolean onFragmentCreate() {
        AstraStreaks.listeners.add(reload);
        AstraStreaks.whole(currentAccount, friend, state -> {
            whole = state;
            update();
        });
        return super.onFragmentCreate();
    }

    @Override
    public void onFragmentDestroy() {
        AstraStreaks.listeners.remove(reload);
        super.onFragmentDestroy();
    }

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.t("Огонёк", "Streak");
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
            button(R.drawable.msg_reactions, AstraStrings.t("Начать огонёк", "Start a Streak"), "", this::start);
            footer(AstraStrings.t("Пишите друг другу каждый день хотя бы по " + need + " сообщения — огонёк будет расти, а Серийчик в чате взрослеть. Работает и с теми, у кого нет AstraGram.",
                "Write at least " + need + " messages to each other every day: the streak grows, and so does the buddy in the chat. It also works with people without AstraGram."));
            return;
        }
        header(AstraStrings.t("ОГОНЁК С ", "STREAK WITH ") + name.toUpperCase());
        AstraStreaks.State state = streak.state;
        if (state == null) {
            footer(AstraStrings.t("Считаю…", "Counting…"));
        } else {
            button(AstraStrings.t("Огонёк", "Streak"), AstraStreaks.daysText(state.shown()), null);
            button(AstraStrings.t("Осталось восстановлений", "Restores Left"), state.restoresLeft + AstraStrings.t(" из ", " of ") + AstraStreaks.RESTORES, null);
            String note = null;
            if (state.loading) {
                note = AstraStrings.t("Загружаю историю чата: счёт ещё растёт.", "Loading the chat history: the count is still growing.");
            } else if (whole != null && whole.count > state.count && firstDay(whole) < streak.startDay) {
                button(AstraStrings.t("Вернуть прежний счёт", "Bring Back Earlier Count"), AstraStreaks.daysText(whole.count), this::countEarlier);
                note = AstraStrings.t("Перед началом этого огонька вы уже писали друг другу каждый день. Эти дни можно засчитать.", "You already wrote to each other every day before this streak started. Those days can count.");
            } else if (whole != null && state.restorableDay == 0 && whole.lastBreak != null && whole.lastBreak.before > 0) {
                AstraStreaks.Break last = whole.lastBreak;
                if (last.canRestore) {
                    button(AstraStrings.t("Вернуть прежний счёт", "Bring Back Earlier Count"), AstraStreaks.daysText(last.before + 1 + whole.count), this::restoreBreak);
                }
                note = AstraStrings.t("Огонёк прервался " + AstraStreaks.dayText(last.day) + ": сообщений от вас " + last.mine + ", от " + name + " " + last.theirs + ", а нужно по " + need + ". Один пропущенный день можно вернуть в течение недели.",
                    "The streak broke on " + AstraStreaks.dayText(last.day) + ": " + last.mine + " messages from you, " + last.theirs + " from " + name + ", " + need + " each are needed. One missed day can be brought back within a week.");
            }
            footer(note);

            header(AstraStrings.t("СЕГОДНЯ", "TODAY"));
            button(AstraStrings.t("Вы", "You"), progress(state.mine), null);
            button(name, progress(state.theirs), null);
            footer(state.todayDone ? AstraStrings.t("Сегодня засчитано — огонёк горит.", "Today counts — the streak is alive.")
                : state.restorableDay != 0 ? AstraStrings.t("Вчера не набралось по " + need + " сообщения. Восстановите вчерашний день, иначе огонёк начнётся заново.", "Yesterday didn't reach " + need + " messages each. Restore it, or the streak starts over.")
                : state.outOfRestores ? AstraStrings.t("Вчера не набралось по " + need + " сообщения, а восстановления на той неделе закончились: огонёк начинается заново.", "Yesterday didn't reach " + need + " messages each, and that week's restores are used up: the streak starts over.")
                : AstraStrings.t("Напишите друг другу хотя бы по " + need + " сообщения, чтобы день засчитался.", "Write at least " + need + " messages each for today to count."));

            button(AstraStrings.t("Серийчик", "Streak Buddy"), AstraStreakPet.stageName(AstraStreakPet.stage(state.shown())), () -> presentFragment(new Pet(friend)));
            if (state.restorableDay != 0) {
                button(AstraStrings.t("Восстановить вчера", "Restore Yesterday"), () -> restore(this, friend));
            } else if (state.outOfRestores) {
                button(AstraStrings.t("Восстановлений не осталось", "No Restores Left"), null);
            }
            footer(null);
        }
        if (AstraBot.isLinked(currentAccount)) {
            header(AstraStrings.t("БОТ ОГОНЬКОВ", "STREAK BOT"));
            button(AstraStrings.t("Пригласить " + name + " в бота", "Invite " + name + " to the Bot"), this::invite);
            footer(AstraStrings.t("Если у " + name + " нет AstraGram: счёт, напоминания и восстановление — в боте @" + AstraBot.username() + ". Боту уходят только числа.",
                "If " + name + " doesn't use AstraGram: the count, reminders and restores are in the bot @" + AstraBot.username() + ". Only numbers go to the bot."));
        } else {
            button(AstraStrings.t("Сохранить огонёк", "Save Streak"), () -> connect(this, null));
            footer(AstraStrings.t("Огонёк пока есть только на этом устройстве. Сохраните его, чтобы он был на всех ваших устройствах и не пропал при переустановке.",
                "This streak is only on this device. Save it to have it on all your devices and keep it when you reinstall."));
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
        String name = name(currentAccount, friend);
        AlertDialog.Builder builder = new AlertDialog.Builder(getParentActivity())
            .setTitle(AstraStrings.t("Начать огонёк с " + name + "?", "Start a streak with " + name + "?"))
            .setMessage(AstraStrings.t("Если у " + name + " обычный Telegram, счёт будет виден в боте @" + AstraBot.username() + ": AstraGram подключит бота с вашей стороны и отправит в чат ссылку на него. Боту уходят только числа, без текстов.",
                "If " + name + " uses plain Telegram, the count is seen in the bot @" + AstraBot.username() + ": AstraGram connects the bot on your side and sends a link to it to the chat. The bot gets only numbers, never texts."))
            .setPositiveButton(AstraStrings.t("Только начать", "Just Start"), (d, which) -> AstraStreaks.set(currentAccount, friend, true))
            .setNegativeButton(AstraStrings.t("Отмена", "Cancel"), null);
        if (AstraBot.isAvailable()) {
            builder.setNeutralButton(AstraStrings.t("Начать и пригласить", "Start and Invite"), (d, which) -> {
                AstraStreaks.set(currentAccount, friend, true);
                Runnable send = () -> send(this, friend, inviteText());
                if (AstraBot.isLinked(currentAccount)) {
                    send.run();
                } else {
                    AstraBot.link(currentAccount, ok -> {
                        if (ok) {
                            AstraBotGate.done(AstraBot.userId(currentAccount));
                        }
                        send.run();
                    });
                }
                AstraUI.done(this, AstraStrings.t("Огонёк начат, приглашение отправлено", "Streak started, invitation sent"));
            });
        }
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

    /** Connects the server and sends the streaks to it. */
    static void connect(BaseFragment fragment, Runnable done) {
        int account = fragment.getCurrentAccount();
        AstraUI.confirm(fragment.getParentActivity(), AstraStrings.t("Подключить бота огоньков?", "Connect the streak bot?"),
            AstraStrings.t("Огоньки будут на всех ваших устройствах, а бот @" + AstraBot.username() + " покажет их тем, у кого нет AstraGram. На сервер уходят ID собеседников с огоньком и числа: счёт и сколько сообщений написано за день. Тексты не уходят.",
                "Streaks will be on all your devices, and the bot @" + AstraBot.username() + " shows them to people without AstraGram. The server gets the IDs of the people you have streaks with and numbers: the count and how many messages were written that day. Never texts."),
            AstraStrings.t("Подключить", "Connect"), false, () -> {
                AstraConfig.set("serverConnection", true);
                AstraBot.link(account, ok -> {
                    if (ok) {
                        AstraBotGate.done(AstraBot.userId(account));
                        AstraStreaks.syncNow(account, saved -> AstraUI.toast(fragment, saved
                            ? AstraStrings.t("Огонёк сохранён: он будет на всех ваших устройствах", "Streak saved: it will be on all your devices")
                            : AstraStrings.t("Пока не сохранилось. AstraGram попробует снова через минуту", "Not saved yet. AstraGram tries again in a minute")));
                    } else {
                        AstraUI.toast(fragment, AstraStrings.t("Не удалось подключить бота огоньков", "Couldn't connect the streak bot"));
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

        @Override
        public boolean onFragmentCreate() {
            AstraStreaks.listeners.add(reload);
            AstraStreaks.refresh();
            return super.onFragmentCreate();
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

        private void section(String title, int kind) {
            boolean any = false;
            for (AstraStreaks.Streak streak : AstraStreaks.all(currentAccount)) {
                AstraStreaks.State state = streak.state;
                int own = state != null && state.restorableDay != 0 ? 0 : state != null && state.count > 0 ? 1 : 2;
                TLRPC.User user = MessagesController.getInstance(currentAccount).getUser(streak.friend);
                if (own != kind || user == null) {
                    continue;
                }
                if (!any) {
                    header(title);
                    any = true;
                }
                button(UserObject.getUserName(user), AstraStreaks.summary(currentAccount, streak.friend), () -> open(this, streak.friend));
            }
            if (any) {
                footer(null);
            }
        }

        @Override
        protected void rows() {
            section(AstraStrings.t("НУЖНО ВОССТАНОВИТЬ", "NEEDS A RESTORE"), 0);
            section(AstraStrings.t("ГОРЯТ", "BURNING"), 1);
            section(AstraStrings.t("НАЧАТЫ", "JUST STARTED"), 2);
            footer(AstraStreaks.all(currentAccount).isEmpty()
                ? AstraStrings.t("Огоньков пока нет. Откройте профиль собеседника → «Огонёк» → «Начать огонёк».", "No streaks yet. Open someone's profile → Streak → Start a Streak.")
                : AstraStrings.t("Огонёк растёт, когда вы оба пишете каждый день хотя бы по " + AstraStreaks.PER_DAY + " сообщения. Число видно у имени в списке чатов.", "A streak grows when both of you write at least " + AstraStreaks.PER_DAY + " messages every day. The number is beside the name in the chat list."));
            header(AstraStrings.t("НА ВСЕХ УСТРОЙСТВАХ", "ON ALL DEVICES"));
            if (AstraBot.isLinked(currentAccount)) {
                footer(AstraStrings.t("Огоньки этого аккаунта общие на всех устройствах, где подключён бот огоньков. Новое устройство получает их в течение нескольких минут.", "This account's streaks are shared by all devices with the streak bot connected. A new device gets them within a few minutes."));
            } else {
                button(AstraStrings.t("Синхронизировать огоньки", "Sync Streaks"), () -> connect(this, this::update));
                footer(AstraStrings.t("Огоньки хранятся на устройстве. Чтобы они были на всех ваших устройствах, подключите синхронизацию на каждом из них.", "Streaks are kept on the device. To have them on all your devices, connect the sync on each of them."));
            }
        }
    }

    /** The buddy itself, big, with its wardrobe. */
    static class Pet extends BaseFragment {
        private final long friend;
        private final Runnable reload = this::reload;
        private AstraStreakPet.PetView pet;
        private TextView name;
        private TextView text;
        private TextView restore;
        private LinearLayout wardrobe;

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

        @Override
        public View createView(Context context) {
            actionBar.setBackButtonDrawable(new BackDrawable(false));
            actionBar.setTitle(AstraStrings.t("Серийчик", "Streak Buddy"));
            actionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
                @Override
                public void onItemClick(int id) {
                    if (id == -1) {
                        finishFragment();
                    }
                }
            });
            ScrollView scroll = new ScrollView(context);
            scroll.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundGray));
            LinearLayout layout = new LinearLayout(context);
            layout.setOrientation(LinearLayout.VERTICAL);
            layout.setPadding(0, AndroidUtilities.dp(12), 0, AndroidUtilities.dp(32));
            scroll.addView(layout, LayoutHelper.createScroll(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, Gravity.TOP));
            pet = new AstraStreakPet.PetView(context);
            pet.setOnClickListener(v -> pet.hop());
            layout.addView(pet, LayoutHelper.createLinear(220, 230, Gravity.CENTER_HORIZONTAL));
            name = text(context, 24, Theme.key_windowBackgroundWhiteBlackText, true);
            name.setOnClickListener(v -> rename());
            layout.addView(name, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 8, 24, 0));
            text = text(context, 15, Theme.key_windowBackgroundWhiteGrayText, false);
            text.setLineSpacing(AndroidUtilities.dp(3), 1);
            layout.addView(text, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 24, 6, 24, 0));
            restore = text(context, 16, Theme.key_featuredStickers_buttonText, true);
            restore.setText(AstraStrings.t("🔥 Восстановить вчерашний день", "🔥 Restore Yesterday"));
            restore.setPadding(0, AndroidUtilities.dp(13), 0, AndroidUtilities.dp(13));
            restore.setBackground(Theme.AdaptiveRipple.filledRect(Theme.getColor(Theme.key_featuredStickers_addButton), 12));
            restore.setOnClickListener(v -> restore(this, friend));
            layout.addView(restore, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 16, 14, 16, 0));
            wardrobe = new LinearLayout(context);
            wardrobe.setOrientation(LinearLayout.VERTICAL);
            layout.addView(wardrobe, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 0, 16, 0, 0));
            TextView details = text(context, 16, Theme.key_windowBackgroundWhiteBlueText, false);
            details.setText(AstraStrings.t("Подробнее об огоньке", "Streak Details"));
            details.setPadding(0, AndroidUtilities.dp(14), 0, AndroidUtilities.dp(14));
            details.setOnClickListener(v -> open(this, friend));
            layout.addView(details, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 0, 12, 0, 0));
            reload();
            return fragmentView = scroll;
        }

        private void rename() {
            AstraStreakPet.Look look = AstraStreakPet.look(currentAccount, friend);
            AstraUI.input(getParentActivity(), AstraStrings.t("Имя серийчика", "Buddy's Name"), null, AstraStrings.t("Например, Искорка", "For example, Sparky"), look.name, value -> {
                look.name = value.length() > 24 ? value.substring(0, 24) : value;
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
            name.setText(TextUtils.isEmpty(look.name) ? AstraStreakPet.stageName(stage) : look.name);
            String[] moods = {
                AstraStrings.t("Сегодня день засчитан — серийчик счастлив!", "Today counts — your buddy is happy!"),
                AstraStrings.t("Серийчик ждёт сегодняшних сообщений", "Your buddy is waiting for today's messages"),
                AstraStrings.t("Вчера пропустили — серийчику грустно. Восстановите день, пока не поздно", "Yesterday was missed — your buddy is sad. Restore the day while you can"),
                AstraStrings.t("Серийчик спит. Напишите друг другу по " + AstraStreaks.PER_DAY + " сообщения, чтобы разбудить", "Your buddy is asleep. Write " + AstraStreaks.PER_DAY + " messages each to wake it up")};
            String next = stage + 1 < AstraStreakPet.STAGE_FROM.length
                ? AstraStrings.t("Стадия: " + AstraStreakPet.stageName(stage) + ". До «" + AstraStreakPet.stageName(stage + 1) + "» ещё " + AstraStreaks.daysText(AstraStreakPet.STAGE_FROM[stage + 1] - days),
                    "Stage: " + AstraStreakPet.stageName(stage) + ". " + AstraStreaks.daysText(AstraStreakPet.STAGE_FROM[stage + 1] - days) + " to " + AstraStreakPet.stageName(stage + 1))
                : AstraStrings.t("Стадия: " + AstraStreakPet.stageName(stage) + " — высшая!", "Stage: " + AstraStreakPet.stageName(stage) + " — the highest!");
            text.setText(AstraStreaks.daysText(days) + AstraStrings.t(" подряд · ", " in a row · ") + name(currentAccount, friend) + "\n" + moods[mood] + "\n" + next);
            restore.setVisibility(state != null && state.restorableDay != 0 ? View.VISIBLE : View.GONE);
            fillWardrobe(look, Math.max(look.best, days));
        }

        private void fillWardrobe(AstraStreakPet.Look look, int best) {
            Context context = getParentActivity();
            if (context == null) {
                return;
            }
            wardrobe.removeAllViews();
            for (int slot = 0; slot <= AstraStreakPet.EXTRA; slot++) {
                TextView title = text(context, 14, Theme.key_windowBackgroundWhiteGrayText, true);
                title.setGravity(Gravity.LEFT);
                title.setText(AstraStreakPet.slotTitle(slot));
                wardrobe.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 20, 12, 20, 6));
                HorizontalScrollView scroll = new HorizontalScrollView(context);
                scroll.setHorizontalScrollBarEnabled(false);
                LinearLayout row = new LinearLayout(context);
                row.setPadding(AndroidUtilities.dp(14), 0, AndroidUtilities.dp(14), 0);
                scroll.addView(row);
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
                wardrobe.addView(scroll, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
            }
        }

        private View cell(Context context, Bitmap image, String caption, boolean selected, boolean locked, Runnable tap) {
            LinearLayout cell = new LinearLayout(context);
            cell.setOrientation(LinearLayout.VERTICAL);
            cell.setGravity(Gravity.CENTER_HORIZONTAL);
            FrameLayout box = new FrameLayout(context);
            box.setBackground(Theme.createRoundRectDrawable(AndroidUtilities.dp(14), selected ? Theme.multAlpha(Theme.getColor(Theme.key_featuredStickers_addButton), 0.25f) : Theme.getColor(Theme.key_windowBackgroundWhite)));
            if (image != null) {
                ImageView view = new ImageView(context);
                view.setImageBitmap(image);
                view.setAlpha(locked ? 0.35f : 1f);
                box.addView(view, LayoutHelper.createFrame(48, 48, Gravity.CENTER));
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
            pet.hop();
        }
    }
}
