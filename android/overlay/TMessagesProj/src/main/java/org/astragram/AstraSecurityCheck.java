package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.SharedConfig;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLMethod;
import org.telegram.tgnet.TLObject;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.BaseFragment;

import java.io.File;
import java.util.ArrayList;

/** AstraGram → Security Check: what protects the account and the app now, as a text report. */
class AstraSecurityCheck {
    private static String t(String ru, String en) {
        return AstraStrings.t(ru, en);
    }

    private static class Report {
        final ArrayList<String> good = new ArrayList<>();
        final ArrayList<String> attention = new ArrayList<>();
        int waiting;

        void add(boolean isGood, String text) {
            (isGood ? good : attention).add((isGood ? "✓ " : "! ") + text);
        }

        void unknown(String what) {
            attention.add("? " + what + ": " + t("не удалось узнать (нет сети?)", "could not be checked (no network?)"));
        }
    }

    private static void ask(int account, Report report, TLMethod<?> request, java.util.function.Consumer<TLObject> read, Runnable done) {
        report.waiting++;
        boolean[] answered = {false};
        java.util.function.Consumer<TLObject> finish = answer -> {
            if (answered[0]) {
                return;
            }
            answered[0] = true;
            read.accept(answer);
            if (--report.waiting == 0) {
                done.run();
            }
        };
        ConnectionsManager.getInstance(account).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> finish.accept(response)));
        AndroidUtilities.runOnUIThread(() -> finish.accept(null), 10000);
    }

    private static void privacy(int account, Report report, TLGen_InputPrivacyKey key, String title, Runnable done) {
        TLMethod_account_getPrivacy request = new TLMethod_account_getPrivacy();
        request.key = key;
        ask(account, report, request, response -> {
            if (!(response instanceof TLGen_account_PrivacyRules)) {
                report.unknown(title);
                return;
            }
            boolean everyone = false;
            boolean contacts = false;
            for (TLGen_PrivacyRule rule : ((TLGen_account_PrivacyRules) response).rules) {
                everyone |= rule instanceof TLGen_PrivacyRule_privacyValueAllowAll;
                contacts |= rule instanceof TLGen_PrivacyRule_privacyValueAllowContacts;
            }
            report.add(!everyone, title + ": " + (everyone ? t("все", "everybody") : contacts ? t("контакты", "contacts") : t("никто", "nobody")) + ".");
        }, done);
    }

    private static boolean isRooted() {
        for (String path : new String[]{"/system/bin/su", "/system/xbin/su", "/sbin/su", "/system/app/Superuser.apk", "/data/adb/magisk", "/vendor/bin/su"}) {
            if (new File(path).exists()) {
                return true;
            }
        }
        return false;
    }

    static void show(BaseFragment from) {
        int account = from.getCurrentAccount();
        AstraTextActivity.load(from, AstraStrings.securityCheck(), callback -> {
            Report report = new Report();
            Runnable done = () -> {
                local(report, account);
                StringBuilder text = new StringBuilder();
                if (!report.attention.isEmpty()) {
                    text.append(t("СТОИТ ПОПРАВИТЬ", "WORTH FIXING")).append("\n\n").append(android.text.TextUtils.join("\n\n", report.attention)).append("\n\n\n");
                }
                text.append(t("В ПОРЯДКЕ", "IN ORDER")).append("\n\n").append(report.good.isEmpty() ? "—" : android.text.TextUtils.join("\n\n", report.good));
                text.append("\n\n\n").append(t("Пароль, код-пароль, сеансы и приватность меняются в Настройки → Конфиденциальность. Остальное в Настройки → AstraGram → Безопасность.", "The password, the passcode, sessions and privacy are changed in Settings → Privacy and Security. The rest is in Settings → AstraGram → Security."));
                callback.run(text.toString(), null);
            };
            report.waiting = 1;
            ask(account, report, new TLMethod_account_getPassword(), response -> {
                if (!(response instanceof TLGen_account_Password)) {
                    report.unknown(t("Облачный пароль", "Cloud password"));
                    return;
                }
                boolean on = ((TLGen_account_Password) response).has_password;
                report.add(on, on ? t("Облачный пароль включён.", "The cloud password is on.") : t("Облачный пароль не включён. Без него в аккаунт можно войти, перехватив код из SMS.", "The cloud password is off. Without it, whoever intercepts the SMS code can log in."));
            }, done);
            ask(account, report, new TLMethod_account_getAuthorizations(), response -> {
                if (!(response instanceof TLGen_account_Authorizations)) {
                    report.unknown(t("Активные сеансы", "Active sessions"));
                    return;
                }
                int count = ((TLGen_account_Authorizations) response).authorizations.size();
                report.add(count <= 1, t("Активных сеансов: ", "Active sessions: ") + count + "." + (count > 1 ? " " + t("Проверьте, что все устройства ваши.", "Check that every device is yours.") : ""));
            }, done);
            privacy(account, report, TLGen_InputPrivacyKey.inputPrivacyKeyPhoneNumber, t("Номер телефона видят", "Phone number is seen by"), done);
            privacy(account, report, TLGen_InputPrivacyKey.inputPrivacyKeyAddedByPhone, t("Найти вас по номеру могут", "You can be found by your number by"), done);
            privacy(account, report, TLGen_InputPrivacyKey.inputPrivacyKeyPhoneP2P, t("Прямое соединение в звонках (раскрывает IP-адрес)", "Peer-to-peer in calls (reveals the IP address)"), done);
            privacy(account, report, TLGen_InputPrivacyKey.inputPrivacyKeyChatInvite, t("Добавлять вас в группы могут", "You can be added to groups by"), done);
            if (--report.waiting == 0) {
                done.run();
            }
        });
    }

    private static void local(Report report, int account) {
        boolean passcode = !SharedConfig.passcodeHash.isEmpty();
        report.add(passcode, passcode ? t("Код-пароль приложения задан.", "The app passcode is set.") : t("Код-пароль приложения не задан: кто взял разблокированный телефон, тот читает переписку.", "The app passcode is not set: whoever holds the unlocked phone reads the chats."));
        boolean device = AstraLock.isAvailable();
        report.add(device, device ? t("На телефоне включена блокировка экрана.", "The phone has a screen lock.") : t("На телефоне нет блокировки экрана: защита чатов AstraGram не работает.", "The phone has no screen lock: AstraGram's protection of chats does not work."));
        boolean rooted = isRooted();
        report.add(!rooted, rooted ? t("Найдены признаки root: другие программы могут читать данные приложения.", "Signs of root: other software may read the app's data.") : t("Признаков root нет.", "No signs of root."));
        report.add(AstraConfig.hideInAppSwitcher, AstraConfig.hideInAppSwitcher ? t("Экран скрыт в списке недавних приложений.", "The screen is hidden in recent apps.") : t("Экран виден в списке недавних приложений.", "The screen is visible in recent apps."));
        report.add(true, AstraConfig.botWidgets ? t("Интерактивные сообщения ботов работают в отдельном изолированном процессе. Их можно выключить.", "Interactive bot messages run in a separate isolated process. They can be turned off.") : t("Интерактивные сообщения ботов выключены: код ботов на телефоне не запускается.", "Interactive bot messages are off: no bot code runs on the phone."));
        report.add(AstraConfig.warnSuspiciousLinks, AstraConfig.warnSuspiciousLinks ? t("Подозрительные ссылки открываются с предупреждением.", "Suspicious links open with a warning.") : t("Предупреждение о подозрительных ссылках выключено.", "The warning about suspicious links is off."));
        report.add(AstraConfig.stripLinkTrackers, AstraConfig.stripLinkTrackers ? t("Трекеры из ссылок убираются.", "Trackers are removed from links.") : t("Трекеры из ссылок не убираются.", "Trackers are not removed from links."));
        report.add(AstraConfig.clipboardExpire, AstraConfig.clipboardExpire ? t("Скопированное очищается через минуту.", "What is copied is cleared in a minute.") : t("Скопированное остаётся в буфере обмена.", "What is copied stays on the clipboard."));
        int locked = 0;
        for (long id : AstraConfig.lockedChats) {
            locked += AstraHiddenChats.isConcealed(account, id) ? 0 : 1;
        }
        report.add(locked != 0, locked == 0 ? t("Нет чатов под замком.", "No chats are locked.") : t("Чатов под замком: ", "Chats locked: ") + locked + ".");
    }
}
