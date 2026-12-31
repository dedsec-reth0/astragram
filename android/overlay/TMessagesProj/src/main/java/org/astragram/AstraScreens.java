package org.astragram;

import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Components.IconBackgroundColors;
import org.telegram.ui.Components.UItem;

import java.util.ArrayList;

/** Connects the settings pages to the features that have screens of their own. */
public class AstraScreens {
    public static void openSettings(BaseFragment from) {
        from.presentFragment(new AstraSettingsActivity());
    }

    static void fillRootExtras(ArrayList<UItem> items, int account) {
        if (AstraPlus.isOffered(account)) {
            items.add(AstraSettingsActivity.root(1019, IconBackgroundColors.PURPLE, R.drawable.msg_premium_liststar, "AstraGram Plus", AstraPlus.isActive(account) ? AstraStrings.t("Включён", "On") : ""));
        }
        items.add(AstraSettingsActivity.root(1020, IconBackgroundColors.GREEN, R.drawable.msg_search, AstraStrings.askChats(), ""));
        items.add(AstraSettingsActivity.root(1021, IconBackgroundColors.ORANGE, R.drawable.msg_reactions, AstraStrings.pageStreaks(), AstraSettingsActivity.count(shownStreaks(account))));
        items.add(AstraSettingsActivity.root(1022, IconBackgroundColors.PURPLE, R.drawable.msg_premium_liststar, AstraStrings.t("Магазин подарков", "Gift Shop"), "⭐️ " + AstraOwn.grouped(AstraOwn.stars(account))));
        items.add(AstraSettingsActivity.root(1025, IconBackgroundColors.BLUE, R.drawable.menu_cashtag, AstraStrings.t("Деньги", "Money"), AstraOwn.grams(AstraOwn.number(account, "wallet"))));
        items.add(AstraSettingsActivity.root(1024, IconBackgroundColors.CYAN, R.drawable.msg_addbot, AstraStrings.plugins(), AstraSettingsActivity.count(AstraPlugins.enabledCount())));
    }

    /** Without the hidden chats, as on the page itself. */
    private static int shownStreaks(int account) {
        int count = 0;
        for (AstraStreaks.Streak streak : AstraStreaks.all(account)) {
            if (!AstraHiddenChats.isHidden(account, streak.friend)) {
                count++;
            }
        }
        return count;
    }

    static void fillSecurity(ArrayList<UItem> items) {
        int account = UserConfig.selectedAccount;
        items.add(UItem.asButton(139, AstraStrings.securityCheck(), ""));
        items.add(UItem.asShadow(null));
        items.add(UItem.asButton(195, AstraStrings.hiddenChats(), AstraSettingsActivity.count(AstraHiddenChats.listed(account).size())));
        if (!AstraHiddenChats.isSecondActive()) {
            items.add(UItem.asButton(217, AstraStrings.secondPasscode(), AstraHiddenChats.hasSecondPasscode() ? AstraStrings.secondPasscodeOn() : AstraStrings.secondPasscodeOff()));
        }
        int locked = 0;
        for (long id : AstraConfig.lockedChats) {
            locked += AstraHiddenChats.isConcealed(account, id) ? 0 : 1;
        }
        items.add(UItem.asButton(134, AstraStrings.t("Чаты под замком", "Locked Chats"), AstraSettingsActivity.count(locked)));
    }

    static void fillLook(ArrayList<UItem> items) {
        if (AstraConfig.monochrome) {
            items.add(UItem.asCheck(121, AstraStrings.monochromePlainBackground()).setChecked(AstraConfig.monochromePlainBackground));
        }
        items.add(UItem.asCheck(122, AstraStrings.astraBadge()).setChecked(AstraConfig.astraBadge));
        items.add(UItem.asButton(123, AstraStrings.astraBadgeClear(), ""));
        items.add(UItem.asButton(184, AstraStrings.screenEffects(), AstraEffects.valueTitle()));
        items.add(UItem.asButton(185, AstraStrings.keyboardLook(), AstraKeyboardPage.value()));
    }

    static void fillChatList(ArrayList<UItem> items) {
        items.add(UItem.asButton(212, AstraStrings.pinHistory(), AstraSettingsActivity.count(AstraPins.lost(UserConfig.selectedAccount).size())));
    }

    static void fillFilters(ArrayList<UItem> items) {
        items.add(UItem.asButton(61, AstraStrings.filters(), AstraConfig.getBool("messageFiltersEnabled") ? AstraSettingsActivity.count(AstraConfig.messageFilters.size()) : ""));
        items.add(UItem.asButton(62, AstraStrings.unhideMessages(), AstraSettingsActivity.count(AstraMessageFilter.hiddenCount())).setEnabled(AstraMessageFilter.hasHidden()));
    }

    static void fillTools(ArrayList<UItem> items) {
        items.add(UItem.asHeader(AstraStrings.toolsHeader()));
        items.add(UItem.asButton(101, AstraStrings.aiSettings(), AstraAI.hasOwnKey() ? AstraConfig.aiModel : AstraStrings.aiFree()));
        items.add(UItem.asButton(102, AstraStrings.templates(), AstraSettingsActivity.count(AstraConfig.messageTemplates.size())));
        items.add(UItem.asButton(103, AstraStrings.keywordAlerts(), AstraSettingsActivity.count(AstraConfig.keywordAlerts.size())));
        items.add(UItem.asButton(194, AstraStrings.bulkSave(), ""));
        items.add(UItem.asButton(7010, AstraStrings.t("Саундпад", "Soundpad"), ""));
        items.add(UItem.asShadow(null));
    }

    static void fillAbout(ArrayList<UItem> items) {
        items.add(UItem.asButton(79, AstraStrings.hiddenMenus(), ""));
        String id = "" + org.telegram.messenger.BuildVars.APP_ID;
        items.add(UItem.asButton(81, AstraStrings.t("API ID и Hash", "API ID and Hash"), "••••" + id.substring(id.length() - Math.min(4, id.length() / 2))));
        items.add(UItem.asShadow(null));
    }

    /** Ask This Chat, from a chat's menu or its profile. */
    public static void askChat(BaseFragment from, long dialog) {
        from.presentFragment(new AstraAskPage(dialog));
    }

    public static void bulkSave(BaseFragment from, long dialog) {
        if (!isBulkSaveOff(from)) {
            from.presentFragment(new AstraBulkSave(dialog));
        }
    }

    private static boolean isBulkSaveOff(BaseFragment from) {
        if (!AstraRemoteConfig.isOff("bulkSave")) {
            return false;
        }
        AstraUI.message(from.getParentActivity(), AstraRemoteConfig.text("bulkSave.off.title", AstraStrings.t("Временно недоступно", "Temporarily Unavailable")),
            AstraRemoteConfig.text("bulkSave.off.text", AstraStrings.t("Сохранение медиа ненадолго выключено, пока мы исправляем ошибку. Включится само, обновлять AstraGram не нужно.", "Saving media is turned off for a while as we fix a bug. It comes back on its own, no update needed.")));
        return true;
    }

    public static void giftPlus(BaseFragment from, long user) {
        org.telegram.tgnet.TLRPC.User person = from.getMessagesController().getUser(user);
        if (person != null) {
            AstraPlusGift.open(from, person);
        }
    }

    public static boolean isPlusOffered(int account) {
        return AstraPlus.isOffered(account);
    }

    interface DialogCallback {
        void run(long dialog);
    }

    static void pickChat(BaseFragment from, DialogCallback callback) {
        pickChat(from, false, callback);
    }

    /** {@code files}: the chat's files are wanted, which a secret, a hidden and a locked chat keep to themselves. */
    private static void pickChat(BaseFragment from, boolean files, DialogCallback callback) {
        android.os.Bundle args = new android.os.Bundle();
        args.putBoolean("onlySelect", true);
        args.putBoolean("checkCanWrite", false);
        args.putInt("dialogsType", org.telegram.ui.DialogsActivity.DIALOGS_TYPE_DEFAULT);
        org.telegram.ui.DialogsActivity picker = new org.telegram.ui.DialogsActivity(args);
        picker.setDelegate((fragment, dids, message, param, notify, scheduleDate, repeat, topics) -> {
            if (dids.isEmpty()) {
                return false;
            }
            long dialog = dids.get(0).dialogId;
            if (files && (org.telegram.messenger.DialogObject.isEncryptedDialog(dialog) || AstraAskSearch.isExcluded(fragment.getCurrentAccount(), dialog))) {
                AstraUI.toast(fragment, AstraStrings.t("Сохранение из этого чата недоступно.", "Saving from this chat is unavailable."));
                return false;
            }
            fragment.finishFragment();
            org.telegram.messenger.AndroidUtilities.runOnUIThread(() -> callback.run(dialog), 300);
            return true;
        });
        from.presentFragment(picker);
    }

    static void open(BaseFragment from, int id) {
        switch (id) {
            case 1019: from.presentFragment(new AstraPlusPage()); break;
            case 1020: from.presentFragment(new AstraAskPage(0)); break;
            case 194:
                if (!isBulkSaveOff(from)) {
                    pickChat(from, true, dialog -> from.presentFragment(new AstraBulkSave(dialog)));
                }
                break;
            case 79: from.presentFragment(new AstraToolPages.HiddenMenus()); break;
            case 212: from.presentFragment(new AstraPins.Page()); break;
            case 184: from.presentFragment(new AstraEffects.Picker()); break;
            case 185: from.presentFragment(new AstraKeyboardPage()); break;
            case 1022: AstraGiftShop.open(from, 0); break;
            case 1025: from.presentFragment(new org.telegram.ui.Wallet.WalletActivity().own()); break;
            case 81: AstraApiKeysActivity.open(from.getParentActivity()); break;
            case 85: AstraUpdates.checkNow(from); break;
            case 123: AstraBadges.clearName(from); break;
            case 61: from.presentFragment(AstraToolPages.filters()); break;
            case 62:
                AstraMessageFilter.unhideAll();
                AstraUI.done(from, AstraStrings.unhideMessagesDone());
                break;
            case 101: from.presentFragment(new AstraToolPages.AI()); break;
            case 102: from.presentFragment(AstraToolPages.templates()); break;
            case 103: from.presentFragment(AstraToolPages.keywords()); break;
            case 134: AstraHiddenChatsActivity.editLocked(from); break;
            case 139: AstraSecurityCheck.show(from); break;
            case 195: AstraHiddenChatsActivity.open(from); break;
            case 217: AstraHiddenChatsActivity.openSecondPasscode(from); break;
            case 1024: from.presentFragment(new AstraPluginPages.Installed()); break;
            case 7010: AstraSoundpadSheet.open(from.getParentActivity()); break;
        }
    }

    static void callsTabChanged() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.callTabsVisibleToggled);
            }
        }
    }

    /** Telegram's own "Show in Main Tabs" and "Hide": per account, but the tabs of the iPhone look are the same for all. */
    public static void showCallsTab(int account, boolean show) {
        UserConfig.getInstance(account).setShowCallsTab(show);
        if ((show || AstraIOS.on()) && AstraConfig.callsTab != show) {
            AstraConfig.set("callsTab", show);
        }
        callsTabChanged();
    }

    /** A switch was tapped. Some need more than the new value. */
    static void toggle(AstraSettingsActivity from, String setting) {
        boolean value;
        if ("callsTab".equals(setting)) {
            // Telegram has a switch of its own for each account: both are needed.
            value = !from.getMessagesController().callsTabShown();
            for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
                if (UserConfig.getInstance(account).isClientActivated()) {
                    UserConfig.getInstance(account).setShowCallsTab(value);
                }
            }
            AstraConfig.set(setting, value);
        } else {
            value = AstraConfig.toggle(setting);
        }
        AstraUI.haptic(from.getFragmentView());
        switch (setting) {
            case "hideBlockedUsersMessages":
                AstraBlocked.refresh();
                redrawChats();
                break;
            case "hideOnlineStatus":
                AstraGhost.onSettingsChanged();
                break;
            case "dedsecSilence":
                AstraDedsecSilence.sync();
                break;
            case "astraBadge":
                AstraBadges.onSwitch(from, () -> {
                    from.update();
                    redrawChats();
                });
                redrawChats();
                break;
            case "localPremium":
                AstraGifts.changed();
                for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
                    if (UserConfig.getInstance(account).isClientActivated()) {
                        AstraGifts.sendProfile(account);
                    }
                }
                NotificationCenter.getGlobalInstance().postNotificationName(NotificationCenter.premiumStatusChangedGlobal);
                NotificationCenter.getInstance(from.getCurrentAccount()).postNotificationName(NotificationCenter.currentUserPremiumStatusChanged);
                redrawChats();
                if (value) {
                    welcomePremium(from);
                }
                break;
            case "iosLook":
                new org.telegram.ui.ActionBar.AlertDialog.Builder(from.getParentActivity(), from.getResourceProvider())
                    .setTitle(AstraStrings.iosLook())
                    .setMessage(AstraStrings.iosLookRestart())
                    .setPositiveButton(org.telegram.messenger.LocaleController.getString(org.telegram.messenger.R.string.OK), (dialog, which) -> AstraGram.restart(from.getParentActivity()))
                    .setNegativeButton(org.telegram.messenger.LocaleController.getString(org.telegram.messenger.R.string.Cancel), null)
                    .show();
                break;
            case "hideAppBadge":
                badgeChanged();
                break;
            case "backgroundNotifications":
                org.telegram.messenger.ApplicationLoader.startPushService();
                break;
            case "contactsTab":
            case "newsTabOptIn":
            case "callsTab":
                callsTabChanged();
                redrawChats();
                break;
            default:
                redrawChats();
        }
    }

    /** As on iPhone: the Premium screen of somebody who has just got it. */
    private static void welcomePremium(BaseFragment from) {
        if (UserConfig.getInstance(from.getCurrentAccount()).isRealPremium()) {
            return;
        }
        org.telegram.messenger.AndroidUtilities.runOnUIThread(() -> {
            if (!AstraConfig.localPremium || from.getParentLayout() == null || from.getParentLayout().getLastFragment() != from) {
                return;
            }
            from.presentFragment(new org.telegram.ui.PremiumPreviewFragment("settings").setForcePremium());
            org.telegram.ui.LaunchActivity activity = org.telegram.ui.LaunchActivity.instance;
            if (activity != null && activity.getFireworksOverlay() != null) {
                activity.getFireworksOverlay().start();
            }
        }, 400);
    }

    /** Every setting may be different now: a backup was imported or the settings were reset. */
    static void premiumChanged() {
        NotificationCenter.getGlobalInstance().postNotificationName(NotificationCenter.premiumStatusChangedGlobal);
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.currentUserPremiumStatusChanged);
            }
        }
    }

    private static void badgeChanged() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                org.telegram.messenger.NotificationsController.getInstance(account).updateBadge();
            }
        }
    }

    static void settingsReplaced() {
        badgeChanged();
        AstraGhost.onSettingsChanged();
        AstraGhostSchedule.check();
        AstraDedsecSilence.sync();
        AstraBadges.sync();
        org.telegram.messenger.ApplicationLoader.startPushService();
        AstraBlocked.refresh();
        callsTabChanged();
        redrawChats();
    }

    /** Rebuilds the chats and lists that are open, so that a change of their look shows at once. */
    static void redrawChats() {
        for (int account = 0; account < UserConfig.MAX_ACCOUNT_COUNT; account++) {
            if (UserConfig.getInstance(account).isClientActivated()) {
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.updateInterfaces, 0);
                NotificationCenter.getInstance(account).postNotificationName(NotificationCenter.dialogsNeedReload);
            }
        }
        NotificationCenter.getGlobalInstance().postNotificationName(NotificationCenter.reloadInterface);
    }

    static ArrayList<String> pluginSources() {
        return AstraPlugins.sources();
    }

    static void importPlugins(ArrayList<String> sources) {
        // Switched off: a backup is a file, and what is in it was not checked.
        for (String source : sources) {
            AstraPlugins.Info info = AstraPlugins.info(source);
            if (info != null && AstraPlugins.installed(info.id) == null) {
                AstraPlugins.install(source, false, null);
            }
        }
    }

    /** Whether the chat must not be named outside its lock: hidden, or locked and not opened yet. */
    static boolean isConcealed(int account, long dialogId) {
        return AstraLock.isLocked(account, dialogId);
    }
}
