package org.astragram;

import android.os.Bundle;

import org.telegram.messenger.DialogObject;
import org.telegram.messenger.SharedConfig;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.PasscodeActivity;

import java.util.ArrayList;

/** The hidden chats, the locked chats and the second passcode. */
public class AstraHiddenChatsActivity extends AstraPage {
    static boolean unlocked;

    static void open(BaseFragment from) {
        if (!AstraLock.isAvailable()) {
            AstraUI.message(from.getParentActivity(), AstraStrings.hiddenChats(), AstraStrings.t("Сначала включите блокировку экрана в настройках телефона. Она понадобится для доступа к скрытым чатам.", "Set a screen lock in your phone's settings first. You'll need it to open hidden chats."));
            return;
        }
        AstraLock.authenticate(AstraStrings.hiddenChatsReason(), true, ok -> {
            if (ok) {
                unlocked = true;
                AstraLock.applyRecents(from.getParentActivity());
                from.presentFragment(new AstraHiddenChatsActivity());
            }
        });
    }

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.hiddenChats();
    }

    @Override
    public void onResume() {
        super.onResume();
        if (!unlocked) {
            finishFragment(false);
        }
    }

    @Override
    protected void rows() {
        if (!unlocked) {
            return;
        }
        ArrayList<Long> ids = AstraHiddenChats.listed(currentAccount);
        button(R.drawable.msg_edit, AstraStrings.hiddenChatsEdit(), "", () -> AstraSettingsActivity.pickChats(this, AstraStrings.hiddenChats(), ids, true, picked -> {
            picked.remove(getUserConfig().getClientUserId());
            AstraHiddenChats.set(currentAccount, picked);
            update();
        })).accent();
        footer(AstraStrings.t("Скрытые чаты не видны в списке и поиске, уведомления от них не приходят. Открыть их можно только здесь, отпечатком, лицом или кодом телефона.",
            "Hidden chats are not in the list or search, and do not notify. They open only from here, with your fingerprint, face or the phone's code."));
        if (ids.isEmpty()) {
            footer(AstraStrings.hiddenChatsEmpty());
        }
        for (long id : ids) {
            hold(button(DialogObject.getName(currentAccount, id), () -> {
                Bundle arguments = new Bundle();
                if (DialogObject.isEncryptedDialog(id)) {
                    arguments.putInt("enc_id", DialogObject.getEncryptedChatId(id));
                } else if (id > 0) {
                    arguments.putLong("user_id", id);
                } else {
                    arguments.putLong("chat_id", -id);
                }
                AstraLock.openFromHidden(currentAccount, id);
                presentFragment(new ChatActivity(arguments));
            }), () -> AstraUI.confirm(getParentActivity(), AstraStrings.unhideChat(), AstraStrings.unhideChatConfirm(), AstraStrings.unhideChat(), false, () -> {
                ArrayList<Long> rest = AstraHiddenChats.listed(currentAccount);
                rest.remove(id);
                AstraHiddenChats.set(currentAccount, rest);
                update();
            }));
        }
        if (!ids.isEmpty()) {
            footer(AstraStrings.t("Удерживайте чат, чтобы вернуть его в список.", "Touch and hold a chat to bring it back to the list."));
        }
    }

    static void editLocked(BaseFragment from) {
        AstraLock.authenticate(AstraStrings.lockedChatsReason(), false, ok -> {
            if (ok) {
                AstraSettingsActivity.pickChats(from, AstraStrings.t("Чаты под замком", "Locked Chats"), AstraConfig.lockedChats, ids -> {
                    AstraConfig.set("lockedChats", AstraHiddenChats.withoutUpgraded(ids));
                    AstraHiddenChats.closedChanged();
                    AstraScreens.redrawChats();
                });
            }
        });
    }

    static void openSecondPasscode(BaseFragment from) {
        if (SharedConfig.passcodeHash.isEmpty()) {
            AstraUI.message(from.getParentActivity(), AstraStrings.secondPasscode(), AstraStrings.secondPasscodeNeedsMain());
            return;
        }
        AstraUI.input(from.getParentActivity(), AstraStrings.secondPasscode(), AstraStrings.t("Введите обычный код-пароль.", "Enter the ordinary passcode."), "", "", SecondPasscode.inputType(), 0, code -> {
            if (AstraHiddenChats.mustWait()) {
                AstraUI.toast(from, AstraStrings.t("Слишком много попыток. Подождите полминуты.", "Too many tries. Wait half a minute."));
                return;
            }
            if (!SharedConfig.checkPasscode(code)) {
                SharedConfig.increaseBadPasscodeTries();
                AstraUI.toast(from, AstraStrings.t("Код неверный", "Wrong passcode"));
                return;
            }
            SharedConfig.badPasscodeTries = 0;
            SharedConfig.saveConfig();
            from.presentFragment(new SecondPasscode());
        });
    }

    static class SecondPasscode extends AstraPage {
        static int inputType() {
            return SharedConfig.passcodeType == SharedConfig.PASSCODE_TYPE_PIN
                ? android.text.InputType.TYPE_CLASS_NUMBER | android.text.InputType.TYPE_NUMBER_VARIATION_PASSWORD
                : android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD;
        }

        @Override
        protected CharSequence getTitle() {
            return AstraStrings.secondPasscode();
        }

        private void setUp() {
            boolean pin = SharedConfig.passcodeType == SharedConfig.PASSCODE_TYPE_PIN;
            AstraUI.input(getParentActivity(), AstraStrings.secondPasscode(), pin ? AstraStrings.t("Четыре цифры.", "Four digits.") : null, "", "", inputType(), pin ? 4 : 0, code -> {
                if (code.isEmpty() || pin && code.length() != 4) {
                    AstraUI.toast(this, pin ? AstraStrings.t("Нужны четыре цифры", "Four digits are needed") : AstraStrings.t("Код-пароль не введён", "No passcode was entered"));
                    return;
                }
                if (SharedConfig.checkPasscode(code)) {
                    AstraUI.toast(this, AstraStrings.secondPasscodeSame());
                    return;
                }
                AstraUI.input(getParentActivity(), AstraStrings.secondPasscode(), AstraStrings.t("Повторите его.", "Enter it again."), "", "", inputType(), pin ? 4 : 0, again -> {
                    if (!again.equals(code)) {
                        AstraUI.toast(this, AstraStrings.t("Коды не совпали", "The passcodes do not match"));
                        return;
                    }
                    if (!AstraHiddenChats.setSecondPasscode(code)) {
                        AstraUI.toast(this, AstraStrings.secondPasscodeFailed());
                    } else if (AstraHiddenChats.secondChats(currentAccount).isEmpty()) {
                        selectChats();
                    }
                    update();
                });
            });
        }

        private void selectChats() {
            AstraSettingsActivity.pickChats(this, AstraStrings.secondPasscodeChats(), AstraHiddenChats.secondChats(currentAccount), ids -> {
                AstraHiddenChats.setSecondChats(currentAccount, ids);
                update();
            });
        }

        @Override
        protected void rows() {
            boolean on = AstraHiddenChats.hasSecondPasscode();
            check(AstraStrings.secondPasscode(), on, () -> {
                if (!on) {
                    setUp();
                    return;
                }
                AstraUI.confirm(getParentActivity(), AstraStrings.secondPasscodeTurnOff(), AstraStrings.secondPasscodeTurnOffText(), AstraStrings.secondPasscodeTurnOff(), true, () -> {
                    AstraHiddenChats.removeSecondPasscode();
                    update();
                });
            });
            if (on) {
                button(AstraStrings.secondPasscodeChange(), this::setUp);
            }
            String rules = "\n\n" + AstraStrings.secondPasscodeRules();
            footer(AstraStrings.secondPasscodeNote() + (on ? "" : rules));
            if (on) {
                int count = AstraHiddenChats.secondChats(currentAccount).size();
                button(AstraStrings.secondPasscodeChats(), count == 0 ? AstraStrings.lockedChatsNone() : "" + count, this::selectChats);
                footer(AstraStrings.t("С обычным кодом они остаются на своих местах. У каждого аккаунта свой список: выберите чаты и в остальных.", "With the ordinary passcode they stay where they are. Each account has a list of its own, so choose chats in the others too.") + rules);
            }
        }
    }
}
