package org.astragram;

import org.telegram.messenger.browser.Browser;

/** Privacy & data: what AstraGram's server gets, turning the connection off, deleting everything. */
class AstraPrivacyPage extends AstraPage {
    static final String URL = "https://dedsec-reth0.github.io/astragram/privacy/";
    private boolean deleting;

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.t("Конфиденциальность", "Privacy");
    }

    private static String[][] sections() {
        return new String[][]{
            {AstraStrings.t("Коротко", "In short"), AstraStrings.t("AstraGram — неофициальный клиент Telegram с открытым кодом. Ваши сообщения идут только через серверы Telegram, у AstraGram к ним доступа нет.\n\nДля огоньков, подарков, значка и поддержки у AstraGram есть свой сервер — бот @infoastragram_bot на Cloudflare. Ниже перечислено всё, что он получает. Подключение к нему можно выключить, а данные — удалить кнопками выше.\n\nНет рекламы, аналитики и трекеров. Данные не продаются и никому не передаются. Номер телефона никуда не отправляется.",
                "AstraGram is an unofficial, open-source Telegram client. Your messages go only through Telegram's servers; AstraGram has no access to them.\n\nFor streaks, gifts, the badge and support AstraGram has its own server — the @infoastragram_bot bot on Cloudflare. Everything it gets is listed below. You can turn the connection off and delete your data with the buttons above.\n\nNo ads, analytics or trackers. Data is never sold or handed to anyone. Your phone number is never sent anywhere.")},
            {AstraStrings.t("Только на устройстве", "Only on your device"), AstraStrings.t("Удалённые сообщения, история правок, убранные реакции и прошлые имена собеседников (в базе внутри приложения: другим приложениям она недоступна, но не зашифрована), исчезающие медиа, шаблоны, темы и настройки клавиатуры, режим призрака, чаты под замком, распознавание текста, плагины и их данные и настройки. Всё это не покидает телефон, если вы сами не нажмёте «Перенести на другое устройство»: тогда настройки, плагины и значения своего профиля (номер, балансы, операции) уходят файлом в ваши «Избранные» в Telegram. Сервер AstraGram его не получает; удалить файл можно там же. Ключа ИИ, кодов-паролей и скрытых чатов в нём нет. Сохранённое можно очистить в «История и удалённые».",
                "Deleted messages, edit history, reactions taken back and former names of the people you chat with (in a database inside the app: other apps cannot open it, but it is not encrypted), self-destructing media, templates, keyboard themes and settings, ghost mode, locked chats, text recognition, plugins and their data and settings. None of it leaves the phone unless you tap Transfer to Another Device yourself: then the settings, plugins and the values of your own profile (number, balances, operations) go as a file to your Saved Messages in Telegram. AstraGram's server does not get it, and you can delete the file there. The AI key, passcodes and hidden chats are not in it. Saved data can be cleared in History & Deleted.")},
            {AstraStrings.t("Подключение к серверу", "Connection to the server"), AstraStrings.t("Пока подключение включено, аккаунт подключается к серверу AstraGram по подписанным данным Telegram. Сервер хранит Telegram ID, имя, фамилию, username, дату подключения и время последней активности (приложение сообщает о себе при открытии, не чаще раза в час). На этом работают огоньки и подарки. Выключите подключение — и приложение перестанет отправлять на сервер что-либо. При открытии оно только спрашивает, работает ли AstraGram: в этом запросе нет ничего о вас.",
                "While the connection is on, the account connects to the AstraGram server using Telegram's signed login data. The server keeps the Telegram ID, first and last name, username, when you connected and when you were last active (the app checks in when opened, at most once an hour). Streaks and gifts run on this. Turn the connection off and the app stops sending the server anything.")},
            {AstraStrings.t("Бот AstraGram", "The AstraGram bot"), AstraStrings.t("При первом входе приложение предлагает запустить @infoastragram_bot — можно согласиться или нажать «Не подключать». Если запустить, Telegram передаёт боту ваш ID, имя, username и язык, а бот присылает новости и обновления AstraGram. /stop выключает и напоминания, и рассылку.\n\nСообщения от бота: тексты и номера того, что прислал вам бот, сервер хранит 48 часов, чтобы удалить ошибочные.",
                "On first login the app offers to start @infoastragram_bot — you can agree or tap Don't Connect. If you start it, Telegram gives the bot your ID, name, username and language, and the bot sends AstraGram news and updates. /stop turns off both reminders and announcements.\n\nMessages from the bot: the server keeps the texts and numbers of what the bot sent you for 48 hours, to delete ones sent by mistake.")},
            {AstraStrings.t("Подарки и оформление", "Gifts and profile look"), AstraStrings.t("Чтобы показать подарки и оформление AstraGram у людей, приложение раз в 30 минут и при открытии профиля отправляет на сервер ID ваших чатов, контактов и открытых профилей (до 1000). Сервер отвечает только про тех, кто пользуется AstraGram, и сам список не сохраняет. Число проверок ограничено, чтобы никто не мог перебрать всех подряд.\n\nВаши подарки, оформление (эмодзи-статус, цвета) и рейтинг, который вы поставили себе сами, видят другие пользователи AstraGram. Так же им видны кошелёк AstraGram, галочка и её значок, свободные юзернеймы, уровень бустов, место в аукционе и метка участника, если вы добавили их в профиль. Для подаренного подарка сервер хранит, кому, какой и подпись; получатель видит отправителя, если подарок не анонимный. Если вы отправляете игровые Gram, сервер хранит, от кого они, кому, сколько и когда: по этому приложение получателя узнаёт, что перевод настоящий. Цены, прогресс рейтинга, канал в профиле и список операций остаются на вашем устройстве.",
                "To show people's AstraGram gifts and look, every 30 minutes and when you open a profile the app sends the server the IDs of your chats, contacts and opened profiles (up to 1000). The server answers only about people who use AstraGram and doesn't keep the list. Lookups are limited so nobody can sweep through everyone.\n\nOther AstraGram users see your gifts, your look (emoji status, colours) and a rating you set for yourself, as well as a wallet, a check mark and its badge, free usernames, a boost level, an auction place and a member tag if you added them to your profile. For a gift you send, the server keeps who it's for, which gift and the caption; the recipient sees the sender unless the gift is anonymous. When you send play Gram, the server keeps who sent it, to whom, how much and when, so the recipient's app knows the transfer is real. Prices, rating progress, the channel in your profile and your list of operations stay on your device.")},
            {AstraStrings.t("Огоньки", "Streaks"), AstraStrings.t("Только для огоньков, которые вы начали сами: ID собеседника, сколько сообщений за день написали вы и он, длина серии, восстановления и часовой пояс. Тексты сообщений не отправляются никогда. Собеседник, запустивший бота, видит ваше имя и ваш общий огонёк.",
                "Only for streaks you started: the other person's ID, how many messages each of you wrote that day, the streak length, restores and your time zone. Message texts are never sent. The other person, if they started the bot, sees your name and your shared streak.")},
            {AstraStrings.t("Значок AstraGram", "AstraGram badge"), AstraStrings.t("Только если он включён: ваш ID, ID ваших чатов и контактов и ID людей, чьи имена вы видите в группах, списках участников и поиске, — чтобы узнать, у кого из них тоже есть значок. Из каких они чатов, сервер не узнаёт и сам список не сохраняет.",
                "Only when it's on: your ID, the IDs of your chats and contacts, and the IDs of people whose names you see in groups, member lists and search, to find out which of them have the badge too. The server is not told which chats they are from and doesn't keep the list.")},
            {AstraStrings.t("Отзывы, поддержка, донаты", "Feedback, support, donations"), AstraStrings.t("Отзыв: текст, версия приложения, модель устройства и IP-адрес (только против спама, стирается через 7 дней); ID, имя и username — если вы сами включите «Указать аккаунт». Всё, что вы пишете боту, читает разработчик: копия остаётся в чате разработчика с ботом. На частые вопросы отвечает ИИ-помощник. Донаты идут через Telegram Stars; разработчик видит имя, username и ID отправителя.",
                "Feedback: the text, app version, device model and IP address (only against spam, wiped after 7 days); your ID, name and username only if you turn on “Include my account”. The developer reads everything you write to the bot: a copy stays in the developer's chat with it. An AI helper answers common questions. Donations go through Telegram Stars; the developer sees the sender's name, username and ID.")},
            {AstraStrings.t("AstraGram Plus", "AstraGram Plus"), AstraStrings.t("Если вы купили Plus, сервер хранит номер платежа Telegram, сколько звёзд, когда и до какого дня он действует: по этому он включает Plus и возвращает звёзды. У подарка — ещё ID того, кто подарил, и того, кому. Карту и другие платёжные данные видит только Telegram. Оформление и личный номер AstraGram, которые вы выбрали, видят другие пользователи AstraGram. Фото или видео для фона профиля, без звука, хранится в Telegram: его видят другие пользователи AstraGram и разработчик, который может снять такой фон. Для тех, кто подключился до начала продаж, хранится отметка «Один из первых».\n\nТекст, спрятанный через «Двойное дно», идёт внутри самого сообщения в Telegram, на сервер AstraGram он не попадает. Это не шифрование: кто знает способ, сможет его прочитать.\n\n«Спроси свои чаты» ищет через обычный поиск Telegram: ему уходят слова из вашего вопроса. Голосовые и фото читает само устройство, а если у вас Telegram Premium и расшифровка на сервере, то голосовые расшифровывает Telegram. Прочитанное хранится только на этом устройстве, стереть его можно там же. На сервер AstraGram ничего из этого не попадает.",
                "If you bought Plus, the server keeps the Telegram payment number, how many Stars, when, and the day it runs until: that is how it turns Plus on and gives the Stars back. For a gift, also the IDs of the giver and the recipient. Your card and other payment details are seen by Telegram only. Other AstraGram users see the look and the personal AstraGram number you picked. A photo or video for the profile's background, without sound, is kept in Telegram: other AstraGram users see it, and so does the developer, who can take it down. For those who connected before sales began, a “One of the First” mark is kept.\n\nA text hidden with Double Bottom travels inside the Telegram message itself and never reaches the AstraGram server. It is not encryption: someone who knows the method can read it.\n\nAsk Your Chats looks through Telegram's own search, which gets the words of your question. The device itself reads voice messages and photos; with Telegram Premium and transcription on the server, Telegram transcribes the voice messages. What was read is kept only on this device and can be erased on the same screen. None of it reaches the AstraGram server.")},
            {AstraStrings.t("Кто видит данные", "Who sees the data"), AstraStrings.t("Разработчик AstraGram — в панели администратора: список пользователей (ID, имя, username, дата подключения, последняя активность, значок), общая статистика, сообщения поддержки и отзывы. Кроме него — только хостинг (Cloudflare) и Telegram, через который работает бот.",
                "The AstraGram developer, in the admin panel: the user list (ID, name, username, when connected, last active, badge), overall statistics, support messages and feedback. Besides them, only the host (Cloudflare) and Telegram, which the bot runs on.")},
            {AstraStrings.t("Другие сервисы", "Other services"), AstraStrings.t("Telegram — вся переписка и перевод сообщений. Cloudflare — хостинг сервера и ИИ-помощник поддержки в боте; если он недоступен, вопрос поддержке (только текст, без имени и ID) обрабатывает Groq. GitHub — проверка обновлений и магазин плагинов (какой плагин вы ставите, GitHub не узнаёт). ИИ — Pollinations.ai или ваш собственный сервис; текст отправляется только после вашего согласия.",
                "Telegram — all messaging and message translation. Cloudflare — server hosting and the support bot's AI helper; when it is unavailable, Groq handles the support question (text only, no name or ID). GitHub — update checks and the plugin store (GitHub does not learn which plugin you install). AI — Pollinations.ai or your own service; text is sent only after you agree.")},
            {AstraStrings.t("Сколько хранится", "How long it's kept"), AstraStrings.t("Огоньки — 30 дней без обновлений. Переводы игровых Gram — год. Подключение — 30 дней без активности. Значок — 45 дней. Подарки, поставленный себе рейтинг, кошелёк AstraGram, галочка, юзернеймы, уровень бустов, место в аукционе и метка — 90 дней. Сообщения боту и поддержке — 30 дней. Отзывы — 180 дней, их IP — 7 дней. Платежи Plus за месяц и за год — год после окончания. История восстановлений огоньков — около года. Имя и username — полгода после отключения. Если вас ограничили за нарушение правил бота (/rules): Telegram ID, вид ограничения, срок и причина — до конца срока или до снятия.\n\nКнопка выше удаляет всё сразу, кроме действующего ограничения, записей о платежах Plus, копии ваших сообщений и фонов Plus в чате разработчика и огоньков, которые с вами ведут другие. После удаления год хранятся хеши ключей ваших устройств, без ID, — чтобы они не подключились снова сами. Сообщения, которые прислал вам бот — 48 часов.",
                "Streaks — 30 days without updates. Play Gram transfers — a year. Connection — 30 days without activity. Badge — 45 days. Gifts, a rating you set for yourself, a wallet, check mark, usernames, boost level, auction place and tag — 90 days. Messages to the bot and support — 30 days. Feedback — 180 days, its IP — 7 days. Monthly and yearly Plus payments — a year after they end. Streak restore history — about a year. Name and username — half a year after disconnecting. If you were restricted for breaking the bot's rules (/rules): your Telegram ID, the kind of restriction, its end and the reason, until it ends or is lifted.\n\nThe button above deletes everything at once except a restriction in force, the records of Plus payments, the copy of your messages and Plus backgrounds in the developer's chat and the streaks other people keep with you. After that the hashes of your devices' keys, without your ID, are kept for a year so they don't connect again by themselves. Messages the bot sent you: 48 hours.")},
            {AstraStrings.t("Изменения", "Changes"), AstraStrings.t("Об изменениях политики будет написано в «Что нового» и на сайте. Редакция от 31.12.2026.",
                "Changes to this policy will be announced in What's New and on the site. Version of 31.12.2026.")}
        };
    }

    @Override
    protected void rows() {
        header(AstraStrings.t("СЕРВЕР ASTRAGRAM", "ASTRAGRAM SERVER"));
        check(AstraStrings.t("Подключение к серверу", "Server Connection"), AstraConfig.serverConnection, this::toggleConnection);
        button(deleting ? AstraStrings.t("Удаление…", "Deleting…") : AstraStrings.t("Удалить мои данные с сервера", "Delete My Data from the Server"), this::delete).red();
        footer(AstraConfig.serverConnection
            ? AstraStrings.t("На сервере работают огоньки, подарки AstraGram, значок и новости бота. Выключите — и приложение ничего о вас не будет туда отправлять.", "Streaks, AstraGram gifts, the badge and the bot's news run on the server. Turn it off and the app sends it nothing about you.")
            : AstraStrings.t("Выключено: приложение ничего о вас не отправляет на сервер AstraGram. Огоньки, подарки AstraGram, значок и новости бота не работают.", "Off: the app sends the AstraGram server nothing about you. Streaks, AstraGram gifts, the badge and the bot's news don't work."));
        header(AstraStrings.t("ПОЛИТИКА", "POLICY"));
        for (String[] section : sections()) {
            button(section[0], () -> AstraUI.showText(this, section[0], section[1]));
        }
        footer(null);
        button(AstraStrings.t("Полная политика на сайте", "Full policy on the site"), () -> Browser.openUrl(getParentActivity(), URL));
        button(AstraStrings.t("Задать вопрос в боте", "Ask in the bot"), () -> Browser.openUrl(getParentActivity(), "https://t.me/" + AstraBot.username() + "?text=/privacy"));
        footer(AstraStrings.t("Откроется бот @infoastragram_bot: /privacy покажет, что он хранит, а /support — связь с разработчиком.", "Opens @infoastragram_bot: /privacy shows what it keeps, /support reaches the developer."));
    }

    private void toggleConnection() {
        if (!AstraConfig.serverConnection) {
            AstraConfig.set("serverConnection", true);
            AstraBotGate.askAgain(AstraBot.userId(currentAccount));
            AstraBotGate.showIfNeeded(currentAccount);
            for (int account = 0; account < org.telegram.messenger.UserConfig.MAX_ACCOUNT_COUNT; account++) {
                AstraBot.register(account); // the other accounts that agreed before come back
            }
            return;
        }
        update();
        AstraUI.confirm(getParentActivity(), AstraStrings.t("Выключить подключение?", "Turn the connection off?"),
            AstraStrings.t("Огоньки, подарки AstraGram, значок и новости бота перестанут работать. Приложение больше ничего не будет отправлять на сервер, а огоньки, подарки и оформление этого устройства удалятся с сервера. Подарки, которые вы дарили друзьям, пропадут и у них.",
                "Streaks, AstraGram gifts, the badge and the bot's news will stop working. The app will send the server nothing more, and the streaks, gifts and look from this device will be deleted from the server. The gifts you gave friends disappear from their profiles too."),
            AstraStrings.t("Выключить", "Turn Off"), true, () -> {
                AstraBot.unlinkAll();
                AstraConfig.set("serverConnection", false);
            });
    }

    private void delete() {
        if (deleting) {
            return;
        }
        AstraUI.confirm(getParentActivity(), AstraStrings.t("Удалить данные с сервера?", "Delete data from the server?"),
            AstraStrings.t("С сервера AstraGram удалится всё об этом аккаунте: имя и username, огоньки, подарки, оформление, значок, отзывы и переписка поддержки. Это нельзя отменить. Подключение к серверу выключится, чтобы аккаунт не подключился снова, — и на других ваших устройствах тоже.\n\nДругие аккаунты на этом устройстве — удалите, переключившись на них.",
                "Everything the AstraGram server keeps about this account will be deleted: name and username, streaks, gifts, look, badge, feedback and support chats. This can't be undone. The server connection turns off so the account doesn't connect again, on your other devices too.\n\nFor other accounts on this device, switch to them and delete there."),
            AstraStrings.t("Удалить", "Delete"), true, () -> {
                deleting = true;
                update();
                long user = AstraBot.userId(currentAccount);
                AstraBot.deleteData(currentAccount, ok -> {
                    deleting = false;
                    if (ok) {
                        AstraBotGate.decline(user);
                        if (!AstraBot.anotherLinked(user)) {
                            AstraConfig.set("serverConnection", false);
                        }
                    }
                    update();
                    AstraUI.toast(this, ok
                        ? AstraStrings.t("Готово: данные этого аккаунта удалены с сервера AstraGram. Огоньки, которые с вами ведут другие, остаются у них.", "Done: this account's data is deleted from the AstraGram server. Streaks other people keep with you stay with them.")
                        : AstraStrings.t("Не получилось связаться с сервером. Проверьте интернет и попробуйте ещё раз.", "Couldn't reach the server. Check the connection and try again."));
                });
            });
    }
}
