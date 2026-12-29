package org.astragram;

import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.R;
import org.telegram.messenger.UserConfig;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Components.UItem;

import java.util.ArrayList;

/** Connects the settings pages to the features that have screens of their own. */
public class AstraScreens {
    public static void openSettings(BaseFragment from) {
        from.presentFragment(new AstraSettingsActivity());
    }

    static void fillRootExtras(ArrayList<UItem> items, int account) {
    }

    static void fillSecurity(ArrayList<UItem> items) {
    }

    static void fillLook(ArrayList<UItem> items) {
    }

    static void fillChatList(ArrayList<UItem> items) {
    }

    static void fillFilters(ArrayList<UItem> items) {
    }

    static void fillTools(ArrayList<UItem> items) {
    }

    static void fillAbout(ArrayList<UItem> items) {
    }

    static void open(BaseFragment from, int id) {
    }

    /** A switch was tapped. Some need more than the new value. */
    static void toggle(AstraSettingsActivity from, String setting) {
        boolean value = AstraConfig.toggle(setting);
        switch (setting) {
            case "hideOnlineStatus":
                AstraGhost.onSettingsChanged();
                break;
            case "dedsecSilence":
                AstraDedsecSilence.sync();
                break;
            case "backgroundNotifications":
                org.telegram.messenger.ApplicationLoader.startPushService();
                break;
            default:
                redrawChats();
        }
    }

    /** Every setting may be different now: a backup was imported or the settings were reset. */
    static void settingsReplaced() {
        AstraGhost.onSettingsChanged();
        AstraGhostSchedule.check();
        AstraDedsecSilence.sync();
        org.telegram.messenger.ApplicationLoader.startPushService();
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
        return new ArrayList<>();
    }

    static void importPlugins(ArrayList<String> sources) {
    }

    /** Whether the chat must not be named outside its lock: hidden, or locked and not opened yet. */
    static boolean isConcealed(int account, long dialogId) {
        return AstraConfig.lockedChats.contains(dialogId);
    }
}
