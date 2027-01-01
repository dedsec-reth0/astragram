package org.astragram;

import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;

import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.NotificationCenter;
import org.telegram.messenger.R;
import org.telegram.messenger.browser.Browser;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.Components.IconBackgroundColors;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.Components.UniversalAdapter;
import org.telegram.ui.LanguageSelectActivity;
import org.telegram.ui.PrivacySettingsActivity;
import org.telegram.ui.SettingsActivity;
import org.telegram.ui.ThemeActivity;
import org.telegram.ui.UsersSelectActivity;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashMap;

/** The AstraGram settings: a main page that lists the parts, as on the iPhone, and a page per part. Row ids are the iPhone's. */
public class AstraSettingsActivity extends AstraFragment {
    public enum Page { ROOT, GHOST, HISTORY, PRIVACY, SECURITY, APPEARANCE, CHATS, NOTIFICATIONS, TOOLS, ABOUT }

    private static final int REQUEST_IMPORT = 7301;

    private final Page page;
    private int found;
    /** Row id -> the setting it switches. */
    private final HashMap<Integer, String> flags = new HashMap<>();
    private int deletedCount = -1;
    private long historySize = -1;
    private final Runnable reload = this::update;

    public AstraSettingsActivity() {
        this(Page.ROOT);
    }

    public AstraSettingsActivity(Page page) {
        this.page = page;
    }

    /** From the search: the row `id` is scrolled to and highlighted. */
    AstraSettingsActivity(Page page, int id) {
        this.page = page;
        found = id;
    }

    @Override
    public View createView(android.content.Context context) {
        View view = super.createView(context);
        if (found != 0) {
            final int id = found;
            found = 0;
            listView.highlightRow(() -> {
                int position = listView.findPositionByItemId(id);
                if (position >= 0) {
                    listView.layoutManager.scrollToPositionWithOffset(position, AndroidUtilities.dp(60));
                }
                return position;
            });
        }
        return view;
    }

    @Override
    public boolean onFragmentCreate() {
        AstraConfig.addListener(reload);
        loadStatistics();
        return super.onFragmentCreate();
    }

    @Override
    public void onFragmentDestroy() {
        AstraConfig.removeListener(reload);
        super.onFragmentDestroy();
    }

    @Override
    public void onResume() {
        super.onResume();
        loadStatistics();
        update();
    }

    private void loadStatistics() {
        if (page == Page.ROOT || page == Page.HISTORY) {
            AstraDeleted.statistics(currentAccount, (deleted, edits, bytes) -> {
                deletedCount = deleted;
                historySize = bytes;
                update();
            });
        }
    }

    void update() {
        if (listView != null && listView.adapter != null && getContext() != null) {
            listView.adapter.update(true);
        }
    }

    @Override
    protected CharSequence getTitle() {
        switch (page) {
            case GHOST: return AstraStrings.pageGhost();
            case HISTORY: return AstraStrings.pageHistory();
            case PRIVACY: return AstraStrings.pagePrivacy();
            case SECURITY: return AstraStrings.pageSecurity();
            case APPEARANCE: return AstraStrings.pageAppearance();
            case CHATS: return AstraStrings.pageChats();
            case NOTIFICATIONS: return AstraStrings.pageNotifications();
            case TOOLS: return AstraStrings.pageTools();
            case ABOUT: return AstraStrings.pageAbout();
            default: return "AstraGram";
        }
    }

    // Rows.

    private static final HashMap<Integer, String> OTHER_FLAGS = new HashMap<>();

    static {
        OTHER_FLAGS.put(121, "monochromePlainBackground");
        OTHER_FLAGS.put(122, "astraBadge");
    }

    private void flag(ArrayList<UItem> items, int id, String title, String setting) {
        flag(items, id, title, setting, true);
    }

    private void flag(ArrayList<UItem> items, int id, String title, String setting, boolean enabled) {
        flags.put(id, setting);
        if (AstraRemoteConfig.isOff(setting)) {
            title += AstraStrings.remotelyOffSuffix();
            enabled = false;
        }
        items.add(UItem.asCheck(id, title).setChecked(AstraConfig.getBool(setting)).setEnabled(enabled));
    }

    private void button(ArrayList<UItem> items, int id, String title, String value) {
        items.add(UItem.asButton(id, title, value));
    }

    static UItem root(int id, IconBackgroundColors color, int icon, String title, String value) {
        return SettingsActivity.SettingCell.Factory.of(id, color.top, color.bottom, icon, title, null, value);
    }

    static String count(int count) {
        return count == 0 ? "" : "" + count;
    }

    @Override
    protected void fillItems(ArrayList<UItem> items, UniversalAdapter adapter) {
        switch (page) {
            case ROOT: fillRoot(items); break;
            case GHOST: fillGhost(items); break;
            case HISTORY: fillHistory(items); break;
            case PRIVACY: fillPrivacy(items); break;
            case SECURITY: fillSecurity(items); break;
            case APPEARANCE: fillAppearance(items); break;
            case CHATS: fillChats(items); break;
            case NOTIFICATIONS: fillNotifications(items); break;
            case TOOLS: fillTools(items); break;
            case ABOUT: fillAbout(items); break;
        }
    }

    private void fillRoot(ArrayList<UItem> items) {
        String ghost = AstraConfig.isGhostModeFullyEnabled() ? AstraStrings.valueOn() : AstraConfig.isGhostModePartlyEnabled() ? AstraStrings.valuePartial() : AstraStrings.valueOff();
        items.add(root(1000, IconBackgroundColors.PURPLE, R.drawable.msg_stories_stealth, AstraStrings.pageGhost(), ghost));
        items.add(root(1001, IconBackgroundColors.RED, R.drawable.msg_delete, AstraStrings.pageHistory(), deletedCount > 0 ? "" + deletedCount : ""));
        items.add(root(1002, IconBackgroundColors.GREEN, R.drawable.msg_secret, AstraStrings.pagePrivacy(), ""));
        items.add(root(1003, IconBackgroundColors.CYAN, R.drawable.msg_permissions, AstraStrings.pageSecurity(), ""));
        items.add(UItem.asShadow(null));
        items.add(root(1010, IconBackgroundColors.BLUE_DEEP, R.drawable.msg_palette, AstraStrings.pageAppearance(), ""));
        items.add(root(1011, IconBackgroundColors.BLUE, R.drawable.msg_msgbubble3, AstraStrings.pageChats(), ""));
        items.add(root(1012, IconBackgroundColors.RED, R.drawable.msg_notifications, AstraStrings.pageNotifications(), AstraConfig.backgroundNotifications ? AstraStrings.valueOn() : AstraStrings.valueOff()));
        items.add(UItem.asShadow(null));
        AstraScreens.fillRootExtras(items, currentAccount);
        items.add(root(1023, IconBackgroundColors.GRAY, R.drawable.msg_settings, AstraStrings.pageTools(), ""));
        items.add(UItem.asShadow(null));
        items.add(root(1030, IconBackgroundColors.BLUE_ALT, R.drawable.msg_discussion, AstraStrings.pageFeedback(), ""));
        items.add(root(1032, IconBackgroundColors.ORANGE, R.drawable.msg_premium_liststar, AstraStrings.pageDonate(), ""));
        items.add(root(1033, IconBackgroundColors.GRAY, R.drawable.msg_info, AstraStrings.pageAbout(), ""));
        items.add(root(1034, IconBackgroundColors.CYAN, R.drawable.msg_policy, AstraStrings.t("Конфиденциальность и данные", "Privacy & Data"), ""));
        items.add(root(1037, IconBackgroundColors.GREEN, R.drawable.msg_shareout, AstraStrings.pageShareApp(), ""));
        items.add(root(1038, IconBackgroundColors.BLUE, R.drawable.msg_channel, AstraStrings.pageNewsChannel(), ""));
        items.add(UItem.asShadow(AstraStrings.rootFooter()));
    }

    private void fillGhost(ArrayList<UItem> items) {
        items.add(UItem.asCheck(1, AstraStrings.ghostMode()).setChecked(AstraConfig.isGhostModeFullyEnabled()));
        items.add(UItem.asShadow(AstraStrings.ghostFooter()));
        flag(items, 10, AstraStrings.hideOnline(), "hideOnlineStatus");
        flag(items, 11, AstraStrings.hideRead(), "hideReadReceipts");
        flag(items, 12, AstraStrings.hideStories(), "hideStoryViews");
        flag(items, 13, AstraStrings.hideTyping(), "hideTyping");
        flag(items, 14, AstraStrings.hideContents(), "hideMessageContentsRead");
        boolean scheduled = AstraConfig.hideOnlineStatus && AstraConfig.sendViaSchedule;
        flag(items, 15, AstraStrings.markReadAfterSend(), "markReadAfterSend", AstraConfig.hideReadReceipts && !scheduled);
        items.add(UItem.asShadow(scheduled ? AstraStrings.markReadAfterSendScheduledFooter() : AstraStrings.markReadAfterSendFooter()));
        flag(items, 17, AstraStrings.markReadAfterReaction(), "markReadAfterReaction", AstraConfig.hideReadReceipts);
        flag(items, 18, AstraStrings.sendViaSchedule(), "sendViaSchedule", AstraConfig.hideOnlineStatus);
        items.add(UItem.asShadow(AstraStrings.sendViaScheduleFooter()));
        button(items, 187, AstraStrings.ghostExceptions(), countShown(AstraConfig.ghostExceptions));
        button(items, 188, AstraStrings.ghostSchedule(), AstraConfig.ghostScheduleEnabled ? AstraUI.minutes(AstraConfig.ghostScheduleStart) + "–" + AstraUI.minutes(AstraConfig.ghostScheduleEnd) : AstraStrings.valueOff());
        items.add(UItem.asShadow(AstraStrings.t("В чатах-исключениях прочтение и «печатает» отправляются как обычно.", "In exception chats, read receipts and typing are sent as usual.")));
    }

    private void fillHistory(ArrayList<UItem> items) {
        items.add(UItem.asHeader(AstraStrings.antiDeleteHeader()));
        flag(items, 21, AstraStrings.saveDeleted(), "saveDeletedMessages");
        flag(items, 22, AstraStrings.keepDeletedInChat(), "keepDeletedMessagesInChat");
        flag(items, 23, AstraStrings.saveInChannels(), "saveDeletedInChannels", AstraConfig.saveDeletedMessages || AstraConfig.keepDeletedMessagesInChat);
        flag(items, 24, AstraStrings.saveEdits(), "saveEditHistory");
        flag(items, 27, AstraStrings.showPreviousText(), "showPreviousText");
        flag(items, 216, AstraStrings.chatReveal(), "chatReveal");
        flag(items, 25, AstraStrings.keepSelfDestructing(), "keepSelfDestructingMedia");
        items.add(UItem.asShadow(AstraStrings.t(
            "Удалённые собеседниками сообщения и одноразовые медиа остаются у вас. Хранятся только на этом устройстве. Фото и видео из удалённых сообщений хранятся отдельно от кэша Telegram: «Очистить кэш» их не удаляет. Сообщения, которые убрал таймер автоудаления чата, не сохраняются.",
            "Messages others delete and view-once media stay with you. Stored only on this device. Photos and videos from deleted messages are kept apart from Telegram's cache, so Clear Cache does not remove them. Messages removed by a chat's auto-delete timer are not kept.")));
        button(items, 30, AstraStrings.deletedMessages(), deletedCount < 0 ? "" : "" + deletedCount);
        button(items, 31, AstraStrings.storageUsage(), historySize < 0 ? "" : AndroidUtilities.formatFileSize(historySize));
        items.add(UItem.asButton(32, AstraStrings.clearHistory()).red());
        int limit = AstraConfig.keptMediaLimitGB;
        button(items, 39, AstraStrings.keptMediaLimit(), limit > 0 ? gigabytes(limit) : AstraStrings.keptMediaNoLimit());
        items.add(UItem.asShadow(limit > 0 ? AstraStrings.keptMediaLimitHint() : AstraStrings.keptMediaNoLimitNote()));
    }

    private void fillPrivacy(ArrayList<UItem> items) {
        items.add(UItem.asHeader(AstraStrings.privacyHeader()));
        flag(items, 34, AstraStrings.removeCopyRestrictions(), "removeCopyRestrictions");
        flag(items, 35, AstraStrings.allowScreenshots(), "allowScreenshots");
        flag(items, 36, AstraStrings.streamerMode(), "streamerMode");
        flag(items, 218, AstraStrings.doubleBottomMark(), "doubleBottomMark");
        items.add(UItem.asShadow(AstraStrings.privacyFooter()));
        items.add(UItem.asHeader(AstraStrings.dedsecHeader()));
        flag(items, 4, AstraStrings.dedsecSilence(), "dedsecSilence");
        items.add(UItem.asShadow(AstraStrings.dedsecFooter()));
    }

    private void fillSecurity(ArrayList<UItem> items) {
        AstraScreens.fillSecurity(items);
        flag(items, 133, AstraStrings.t("Отпечаток для настроек AstraGram", "Fingerprint for AstraGram Settings"), "biometricForAstraGram");
        flag(items, 131, AstraStrings.t("Скрывать в списке приложений", "Hide in Recent Apps"), "hideInAppSwitcher");
        items.add(UItem.asShadow(null));
        flag(items, 135, AstraStrings.warnSuspiciousLinks(), "warnSuspiciousLinks");
        flag(items, 136, AstraStrings.stripLinkTrackers(), "stripLinkTrackers");
        flag(items, 186, AstraStrings.botWidgets(), "botWidgets");
        flag(items, 137, AstraStrings.clipboardExpire(), "clipboardExpire");
        flag(items, 138, AstraStrings.t("Не показывать скопированное", "Hide Copied Text"), "clipboardLocalOnly");
        items.add(UItem.asShadow(null));
        button(items, 140, AstraStrings.telegramPrivacy(), "");
        items.add(UItem.asShadow(null));
    }

    private void fillAppearance(ArrayList<UItem> items) {
        items.add(UItem.asHeader(AstraStrings.appearanceHeader()));
        String mark = AstraConfig.deletedMark();
        button(items, 41, AstraStrings.deletedMark(), mark.isEmpty() ? AstraStrings.deletedMarkNone() : mark);
        button(items, 42, AstraStrings.editedMark(), AstraConfig.editedMark.isEmpty() ? AstraStrings.editedMarkPlaceholder() : AstraConfig.editedMark);
        flag(items, 43, AstraStrings.showSeconds(), "showMessageSeconds");
        flag(items, 44, AstraStrings.showPeerId(), "showPeerId");
        flag(items, 76, AstraStrings.showRegistrationDate(), "showRegistrationDate");
        flag(items, 45, AstraStrings.hideSponsored(), "hideSponsoredMessages");
        flag(items, 46, AstraStrings.hideStoriesInList(), "hideStoriesInChatList");
        flag(items, 47, AstraStrings.confirmSticker(), "confirmStickerSend");
        flag(items, 48, AstraStrings.haptics(), "hapticFeedback");
        button(items, 49, AstraStrings.openAppearance(), "");
        items.add(UItem.asShadow(null));
        items.add(UItem.asHeader(AstraStrings.viewHeader()));
        flag(items, 64, AstraStrings.wideMessages(), "wideMessages");
        flag(items, 65, AstraStrings.channelBadge(), "channelBadge");
        items.add(UItem.asShadow(null));
        items.add(UItem.asHeader(AstraStrings.lookHeader()));
        flag(items, 223, AstraStrings.iosLook(), "iosLook");
        flag(items, 111, AstraStrings.monochrome(), "monochrome");
        flag(items, 112, AstraStrings.roundProfileButtons(), "roundProfileButtons");
        flag(items, 113, AstraStrings.profileMusicCapsule(), "musicCapsule");
        flag(items, 114, AstraStrings.contactsTab(), "contactsTab");
        boolean noCalls = !AstraIOS.on() && AstraNews.isShown(currentAccount);
        flag(items, 115, noCalls ? AstraStrings.t("Звонки: на их месте «Новости»", "Calls Tab (News Has Its Place)") : AstraStrings.callsTab(), "callsTab", !noCalls);
        items.get(items.size() - 1).setChecked(getMessagesController().callsTabShown());
        flag(items, 202, AstraStrings.newsTab(), "newsTabOptIn");
        flag(items, 120, AstraStrings.springPresses(), "springPresses");
        AstraScreens.fillLook(items);
        flag(items, 213, AstraStrings.showOwnVisualMarks(), "showOwnVisualMarks");
        flag(items, 214, AstraStrings.showOthersVisualMarks(), "showOthersVisualMarks");
        flag(items, 142, AstraStrings.showAstraGiftRibbon(), "showAstraGiftRibbon");
        items.add(UItem.asShadow(null));
        flag(items, 77, AstraStrings.localPremium(), "localPremium");
        items.add(UItem.asShadow(AstraStrings.localPremiumFooter()));
    }

    private void fillChats(ArrayList<UItem> items) {
        items.add(UItem.asHeader(AstraStrings.t("СПИСОК ЧАТОВ", "CHAT LIST")));
        AstraScreens.fillChatList(items);
        flag(items, 53, AstraStrings.hideSimilarChannels(), "hideSimilarChannels");
        flag(items, 54, AstraStrings.hideFolderCounters(), "hideFolderCounters");
        flag(items, 55, AstraStrings.hideAllChatsFolder(), "hideAllChatsFolder");
        flag(items, 201, AstraStrings.foldersAtBottom(), "foldersAtBottom");
        flag(items, 166, AstraStrings.hideComposeButton(), "hideComposeButton");
        flag(items, 183, AstraStrings.t("Без числа на значке приложения", "No Number on the App Icon"), "hideAppBadge");
        flag(items, 176, AstraStrings.squareAvatars(), "squareAvatars");
        flag(items, 182, AstraStrings.hidePremiumStatuses(), "hidePremiumStatuses");
        button(items, 173, AstraStrings.chatListTitle(), AstraConfig.chatListTitle.isEmpty() ? AstraStrings.chatListTitleDefault() : AstraConfig.chatListTitle);
        items.add(UItem.asShadow(AstraStrings.hideAllChatsFolderFooter()));

        items.add(UItem.asHeader(AstraStrings.t("СООБЩЕНИЯ", "MESSAGES")));
        flag(items, 52, AstraStrings.hideBlocked(), "hideBlockedUsersMessages");
        flag(items, 57, AstraStrings.showServiceTime(), "showServiceMessageTime");
        flag(items, 58, AstraStrings.simpleReplies(), "simpleReplies");
        button(items, 150, AstraStrings.doubleTapAction(), doubleTapNames()[Math.max(0, Math.min(6, AstraConfig.doubleTapAction))]);
        flag(items, 151, AstraStrings.hideShareButton(), "hideShareButton");
        flag(items, 157, AstraStrings.showPollResultsBeforeVoting(), "showPollResultsBeforeVoting");
        flag(items, 161, AstraStrings.hideReactionsPrivate(), "hideReactionsPrivate");
        flag(items, 162, AstraStrings.hideReactionsGroups(), "hideReactionsGroups");
        flag(items, 163, AstraStrings.hideReactionsChannels(), "hideReactionsChannels");
        flag(items, 164, AstraStrings.removeBubbleTail(), "removeBubbleTail");
        flag(items, 165, AstraStrings.exactNumbers(), "exactNumbers");
        flag(items, 160, AstraStrings.filterZalgo(), "filterZalgo");
        flag(items, 179, AstraStrings.dimDeletedMessages(), "dimDeletedMessages");
        flag(items, 180, AstraStrings.revealSpoilers(), "revealSpoilers");
        items.add(UItem.asShadow(null));

        items.add(UItem.asHeader(AstraStrings.t("ВВОД И ОТПРАВКА", "WRITING AND SENDING")));
        flag(items, 59, AstraStrings.confirmMessageSend(), "confirmMessageSend");
        flag(items, 178, AstraStrings.confirmVoiceSend(), "confirmVoiceSend");
        flag(items, 181, AstraStrings.sendSilentlyByDefault(), "sendSilentlyByDefault");
        flag(items, 152, AstraStrings.hideKeyboardOnScroll(), "hideKeyboardOnScroll");
        flag(items, 153, AstraStrings.commaAfterMention(), "commaAfterMention");
        flag(items, 154, AstraStrings.disableMarkdown(), "disableMarkdown");
        flag(items, 155, AstraStrings.hideSendAsPeer(), "hideSendAsPeer");
        flag(items, 156, AstraStrings.disableGreetingSticker(), "disableGreetingSticker");
        flag(items, 170, AstraStrings.inlineCalculator(), "inlineCalculator");
        flag(items, 167, AstraStrings.alwaysSendHD(), "alwaysSendHD");
        flag(items, 168, AstraStrings.hideCameraTile(), "hideCameraTile");
        flag(items, 206, AstraStrings.galleryVideoNoteButton(), "galleryVideoNoteButton");
        items.add(UItem.asShadow(null));

        items.add(UItem.asHeader(AstraStrings.mediaHeader()));
        flag(items, 56, AstraStrings.increaseRecentStickers(), "increaseRecentStickers");
        button(items, 158, AstraStrings.stickerSize(), AstraConfig.stickerSizePercent + "%");
        flag(items, 159, AstraStrings.hideStickerTime(), "hideStickerTime");
        flag(items, 91, AstraStrings.hideStickers(), "hideStickersFromOthers");
        flag(items, 92, AstraStrings.hideGifs(), "hideGifsFromOthers");
        button(items, 169, AstraStrings.videoSeek(), seconds(AstraConfig.videoSeekSeconds));
        flag(items, 171, AstraStrings.pauseMediaOnMinimize(), "pauseMediaOnMinimize");
        items.add(UItem.asShadow(null));

        items.add(UItem.asHeader(AstraStrings.t("ЛЮДИ И ПРОФИЛИ", "PEOPLE AND PROFILES")));
        flag(items, 203, AstraStrings.showObservedActivity(), "showObservedActivity");
        flag(items, 172, AstraStrings.relativeLastSeen(), "relativeLastSeen");
        flag(items, 174, AstraStrings.hideOwnPhone(), "hideOwnPhone");
        flag(items, 175, AstraStrings.showDataCenter(), "showDataCenter");
        flag(items, 207, AstraStrings.t("Каналы, скрытые на этой платформе", "Channels Hidden on This Platform"), "showAppStoreRestricted");
        items.add(UItem.asShadow(null));

        items.add(UItem.asHeader(AstraStrings.t("ГОЛОС", "VOICE")));
        boolean effect = AstraConfig.voiceEffect != 0;
        button(items, 209, AstraStrings.voiceEffect(), voiceEffectNames()[Math.max(0, Math.min(5, AstraConfig.voiceEffect))]);
        flag(items, 210, AstraStrings.voiceEffectInCalls(), "voiceEffectInCalls", effect);
        flag(items, 211, AstraStrings.voiceEffectInRecordings(), "voiceEffectInRecordings", effect);
        flag(items, 215, AstraStrings.soundpadInCalls(), "soundpadInCalls");
        items.add(UItem.asShadow(null));

        items.add(UItem.asHeader(AstraStrings.filtersHeader()));
        AstraScreens.fillFilters(items);
        items.add(UItem.asShadow(null));
    }

    private void fillNotifications(ArrayList<UItem> items) {
        flag(items, 67, AstraStrings.backgroundNotifications(), "backgroundNotifications");
        flag(items, 205, AstraStrings.quietMentionsAndPins(), "quietMentionsAndPins");
        items.add(UItem.asShadow(AstraStrings.t(
            "AstraGram сама держит связь с Telegram в фоне: в шторке видно тихое уведомление. Если телефон усыпляет приложения, разрешите AstraGram работать в фоне без ограничений.",
            "AstraGram keeps its own connection to Telegram in the background, with a silent notification in the shade. If your phone puts apps to sleep, allow AstraGram to run in the background without restrictions.")));
        button(items, 7003, AstraStrings.t("Работа в фоне без ограничений", "Unrestricted Background Work"), AstraBackground.isUnrestricted() ? AstraStrings.valueOn() : AstraStrings.valueOff());
        items.add(UItem.asShadow(null));
        button(items, 190, AstraStrings.onlineAlerts(), countShown(AstraConfig.onlineAlertPeerIds));
        items.add(UItem.asShadow(AstraStrings.onlineAlertsFooter()));
    }

    private void fillTools(ArrayList<UItem> items) {
        AstraScreens.fillTools(items);
        button(items, 192, AstraStrings.activityStats(), "");
        items.add(UItem.asShadow(AstraStrings.activityStatsFooter()));
        items.add(UItem.asHeader(AstraStrings.translatorHeader()));
        button(items, 70, AstraStrings.translatorSettings(), "");
        items.add(UItem.asShadow(AstraStrings.translatorFooter()));
    }

    private void fillAbout(ArrayList<UItem> items) {
        AstraScreens.fillAbout(items);
        flag(items, 82, AstraStrings.checkForUpdates(), "checkForUpdates");
        button(items, 85, AstraStrings.checkUpdatesNow(), "");
        items.add(UItem.asShadow(null));
        button(items, 107, AstraStrings.t("Перенести на другое устройство", "Transfer to Another Device"), "");
        button(items, 108, AstraStrings.t("Забрать с другого устройства", "Get from Another Device"), "");
        items.add(UItem.asShadow(AstraStrings.t("Настройки, свой номер, балансы и другие свои значения. Файл проходит только через ваши «Избранные».", "Settings, your own number, balances and other values. The file goes only through your Saved Messages.")));
        button(items, 105, AstraStrings.backupExport(), "");
        button(items, 106, AstraStrings.backupImport(), "");
        items.add(UItem.asShadow(AstraStrings.t("Файл подходит и для AstraGram на iPhone.", "The file also works in AstraGram on iPhone.")));
        button(items, 117, AstraStrings.restartApp(), "");
        items.add(UItem.asButton(88, AstraStrings.resetSettings()).red());
        items.add(UItem.asShadow("AstraGram " + AstraVersion.NAME + " Alpha (" + AstraVersion.CODE + ")"));
    }

    static String gigabytes(int value) {
        return value + AstraStrings.t(" ГБ", " GB");
    }

    static String seconds(int value) {
        return value + AstraStrings.t(" сек", " s");
    }

    static String[] doubleTapNames() {
        return AstraStrings.ru()
            ? new String[]{"Реакция", "Ответить", "Копировать", "Переслать", "В Избранное", "Изменить", "Ничего"}
            : new String[]{"Reaction", "Reply", "Copy", "Forward", "Save", "Edit", "Nothing"};
    }

    static String[] voiceEffectNames() {
        return AstraStrings.ru()
            ? new String[]{"Выключено", "Выше", "Ниже", "Гелий", "Монстр", "Робот"}
            : new String[]{"Off", "Higher", "Lower", "Helium", "Monster", "Robot"};
    }

    // Actions.

    /** The part of the settings that a row of the main page opens, null for another row. */
    static Page page(int id) {
        switch (id) {
            case 1000: return Page.GHOST;
            case 1001: return Page.HISTORY;
            case 1002: return Page.PRIVACY;
            case 1003: return Page.SECURITY;
            case 1010: return Page.APPEARANCE;
            case 1011: return Page.CHATS;
            case 1012: return Page.NOTIFICATIONS;
            case 1023: return Page.TOOLS;
            case 1033: return Page.ABOUT;
            default: return null;
        }
    }

    /** Taps the row `id` once the page is shown (AstraStudio). */
    void openLater(int id) {
        org.telegram.messenger.AndroidUtilities.runOnUIThread(() -> {
            if (getParentLayout() == null || getParentLayout().isTransitionAnimationInProgress()) {
                openLater(id);
                return;
            }
            UItem item = new UItem(0, false);
            item.id = id;
            onClick(item, fragmentView, 0, 0, 0);
        }, 900);
    }

    @Override
    protected void onClick(UItem item, View view, int position, float x, float y) {
        String setting = flags.containsKey(item.id) ? flags.get(item.id) : OTHER_FLAGS.get(item.id);
        if (setting != null) {
            if (item.enabled) {
                AstraScreens.toggle(this, setting);
            }
            return;
        }
        Page opened = page(item.id);
        if (opened != null) {
            presentFragment(new AstraSettingsActivity(opened));
            return;
        }
        switch (item.id) {
            case 1:
                AstraConfig.setGhostMode(!AstraConfig.isGhostModeFullyEnabled());
                AstraUI.haptic(view);
                break;
            case 1021: presentFragment(new AstraStreakActivity.All()); break;
            case 1030: presentFragment(new AstraFeedbackPage(false)); break;
            case 1032: AstraFeedbackPage.donate(this); break;
            case 1034: presentFragment(new AstraPrivacyPage()); break;
            case 1037: {
                Intent intent = new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, AstraStrings.shareAppText() + "\n" + AstraLinks.installPage());
                getParentActivity().startActivity(Intent.createChooser(intent, AstraStrings.pageShareApp()));
                break;
            }
            case 1038: Browser.openUrl(getParentActivity(), AstraLinks.NEWS_CHANNEL); break;
            case 187:
                pickChats(AstraStrings.ghostExceptions(), AstraConfig.ghostExceptions, false, ids -> AstraConfig.set("ghostExceptions", AstraHiddenChats.withoutUpgraded(ids)));
                break;
            case 188: chooseSchedule(); break;
            case 30: presentFragment(new AstraDeletedChatsPage()); break;
            case 32:
                AstraUI.confirm(getParentActivity(), AstraStrings.clearHistory(), AstraStrings.clearHistoryConfirm(), AstraStrings.clearChatHistory(), true, () ->
                    AstraDeleted.clearAll(currentAccount, () -> {
                        loadStatistics();
                        AstraUI.done(this, AstraStrings.clearHistoryDone());
                    }));
                break;
            case 39: chooseLimit(); break;
            case 140: presentFragment(new PrivacySettingsActivity()); break;
            case 41: chooseDeletedMark(); break;
            case 42:
                AstraUI.input(getParentActivity(), AstraStrings.editedMark(), null, AstraStrings.editedMarkPlaceholder(), AstraConfig.editedMark, text -> setMark("editedMark", text));
                break;
            case 49: presentFragment(new ThemeActivity(ThemeActivity.THEME_TYPE_BASIC)); break;
            case 150:
                AstraUI.choose(getParentActivity(), AstraStrings.doubleTapAction(), doubleTapNames(), AstraConfig.doubleTapAction, index -> AstraConfig.set("doubleTapAction", index));
                break;
            case 158: {
                final int[] values = {60, 80, 100, 120, 140};
                chooseNumber(AstraStrings.stickerSize(), values, "%", "stickerSizePercent");
                break;
            }
            case 169: {
                final int[] values = {5, 10, 15, 30};
                chooseNumber(AstraStrings.videoSeek(), values, AstraStrings.t(" сек", " s"), "videoSeekSeconds");
                break;
            }
            case 173:
                AstraUI.input(getParentActivity(), AstraStrings.chatListTitle(), AstraStrings.chatListTitleHint(), AstraStrings.chatListTitleDefault(), AstraConfig.chatListTitle,
                    text -> {
                        AstraConfig.set("chatListTitle", AstraUI.cut(text, 32));
                        AstraScreens.redrawChats();
                    });
                break;
            case 209:
                AstraUI.choose(getParentActivity(), AstraStrings.voiceEffect(), voiceEffectNames(), AstraConfig.voiceEffect, index -> AstraConfig.set("voiceEffect", index));
                break;
            case 7003: AstraBackground.requestUnrestricted(getParentActivity()); break;
            case 190:
                pickChats(AstraStrings.onlineAlerts(), AstraConfig.onlineAlertPeerIds, true, ids -> {
                    ArrayList<Long> people = new ArrayList<>();
                    for (Long id : ids) {
                        if (id > 0 && id != getUserConfig().getClientUserId()) {
                            people.add(id);
                        }
                    }
                    AstraConfig.set("onlineAlertPeerIds", people);
                });
                break;
            case 192: AstraUI.showText(this, AstraStrings.activityStats(), AstraActivityStats.text(currentAccount)); break;
            case 70: presentFragment(new LanguageSelectActivity()); break;
            case 105: exportBackup(); break;
            case 107: AstraTransfer.send(this); break;
            case 108: AstraTransfer.take(this); break;
            case 106:
                try {
                    startActivityForResult(new Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), REQUEST_IMPORT);
                } catch (Throwable e) {
                    FileLog.e(e);
                }
                break;
            case 117: AstraGram.restart(getParentActivity()); break;
            case 88:
                AstraUI.confirm(getParentActivity(), AstraStrings.resetSettings(), AstraStrings.resetConfirm(), LocaleController.getString(R.string.Reset), true, () -> {
                    boolean premium = AstraConfig.localPremium;
                    AstraConfig.reset();
                    if (premium != AstraConfig.localPremium) {
                        AstraScreens.premiumChanged();
                    }
                    AstraScreens.settingsReplaced();
                    AstraUI.done(this, AstraStrings.resetDone());
                });
                break;
            default:
                AstraScreens.open(this, item.id);
        }
    }

    @Override
    protected boolean onLongClick(UItem item, View view, int position, float x, float y) {
        String description = AstraStrings.describe(item.id);
        if (description == null || description.isEmpty()) {
            return false;
        }
        AstraUI.message(getParentActivity(), item.text, description);
        return true;
    }

    private void setMark(String setting, String text) {
        AstraConfig.set(setting, AstraUI.cut(text, 24));
        AstraScreens.redrawChats();
    }

    private void chooseNumber(String title, int[] values, String suffix, String setting) {
        String[] names = new String[values.length];
        int selected = -1;
        for (int i = 0; i < values.length; i++) {
            names[i] = values[i] + suffix;
            if (values[i] == (Integer) AstraConfig.get(setting)) {
                selected = i;
            }
        }
        AstraUI.choose(getParentActivity(), title, names, selected, index -> AstraConfig.set(setting, values[index]));
    }

    private void chooseSchedule() {
        final int[][] presets = {{23 * 60, 8 * 60}, {22 * 60, 7 * 60}, {0, 7 * 60}, {60, 9 * 60}, {9 * 60, 18 * 60}};
        String[] names = new String[presets.length + 1];
        int selected = AstraConfig.ghostScheduleEnabled ? -1 : presets.length;
        for (int i = 0; i < presets.length; i++) {
            names[i] = AstraUI.minutes(presets[i][0]) + "–" + AstraUI.minutes(presets[i][1]);
            if (AstraConfig.ghostScheduleEnabled && AstraConfig.ghostScheduleStart == presets[i][0] && AstraConfig.ghostScheduleEnd == presets[i][1]) {
                selected = i;
            }
        }
        names[presets.length] = AstraStrings.valueOff();
        AstraUI.choose(getParentActivity(), AstraStrings.ghostSchedule(), names, selected, index -> {
            if (index < presets.length) {
                AstraConfig.ghostScheduleStart = presets[index][0];
                AstraConfig.ghostScheduleEnd = presets[index][1];
            }
            AstraConfig.set("ghostScheduleEnabled", index < presets.length);
            AstraGhostSchedule.check();
        });
    }

    private void chooseLimit() {
        final int[] presets = {1, 2, 5, 10, 20, 50};
        String[] names = new String[presets.length + 2];
        int selected = AstraConfig.keptMediaLimitGB <= 0 ? presets.length + 1 : presets.length;
        for (int i = 0; i < presets.length; i++) {
            names[i] = gigabytes(presets[i]);
            if (presets[i] == AstraConfig.keptMediaLimitGB) {
                selected = i;
            }
        }
        names[presets.length] = selected == presets.length ? AstraStrings.keptMediaCustom() + " " + gigabytes(AstraConfig.keptMediaLimitGB) : AstraStrings.keptMediaCustom();
        names[presets.length + 1] = AstraStrings.keptMediaNoLimit();
        AstraUI.choose(getParentActivity(), AstraStrings.keptMediaLimit(), names, selected, index -> {
            if (index < presets.length) {
                AstraConfig.set("keptMediaLimitGB", presets[index]);
            } else if (index == presets.length + 1) {
                AstraConfig.set("keptMediaLimitGB", 0);
            } else {
                AstraUI.inputNumber(getParentActivity(), AstraStrings.keptMediaLimit(), AstraStrings.keptMediaCustomHint(), AstraConfig.keptMediaLimitGB, text -> {
                    int value = org.telegram.messenger.Utilities.parseInt(text);
                    if (value > 0) {
                        AstraConfig.set("keptMediaLimitGB", Math.min(1000, value));
                    }
                });
            }
        });
    }

    private void chooseDeletedMark() {
        final String[] marks = {"⌫", "❌", "🗑️", "🚫", "👻"};
        String current = AstraConfig.deletedMark();
        String[] names = new String[marks.length + 2];
        int selected = current.isEmpty() ? marks.length + 1 : marks.length;
        for (int i = 0; i < marks.length; i++) {
            names[i] = i == 0 ? marks[i] + " (" + AstraStrings.deletedMarkDefault() + ")" : marks[i];
            if (marks[i].equals(current)) {
                selected = i;
            }
        }
        final boolean custom = selected == marks.length;
        names[marks.length] = custom ? AstraStrings.deletedMarkCustom() + " " + current : AstraStrings.deletedMarkCustom();
        names[marks.length + 1] = AstraStrings.deletedMarkNone();
        AstraUI.choose(getParentActivity(), AstraStrings.deletedMark(), names, selected, index -> {
            if (index < marks.length) {
                setMark("deletedMark", marks[index]);
            } else if (index == marks.length + 1) {
                setMark("deletedMark", "");
            } else {
                AstraUI.input(getParentActivity(), AstraStrings.deletedMark(), AstraStrings.deletedMarkHint(), current, custom ? current : "", text -> {
                    if (!text.isEmpty()) {
                        setMark("deletedMark", text);
                    }
                });
            }
        });
    }

    interface IdsCallback {
        void run(ArrayList<Long> ids);
    }

    private String countShown(ArrayList<Long> ids) {
        int count = 0;
        for (Long id : ids) {
            count += AstraHiddenChats.isConcealed(currentAccount, id) ? 0 : 1;
        }
        return count(count);
    }

    /** The concealed chats among the current ones are not shown, but they stay. */
    private void pickChats(String title, ArrayList<Long> current, boolean onlyPeople, IdsCallback callback) {
        ArrayList<Long> shown = new ArrayList<>(), kept = new ArrayList<>();
        for (Long id : current) {
            (AstraHiddenChats.isConcealed(currentAccount, id) ? kept : shown).add(id);
        }
        picker(title, shown, onlyPeople, true, false, ids -> {
            for (Long id : kept) {
                if (!ids.contains(id)) {
                    ids.add(id);
                }
            }
            callback.run(ids);
        }, this);
    }

    static void pickChats(org.telegram.ui.ActionBar.BaseFragment from, String title, ArrayList<Long> current, IdsCallback callback) {
        pickChats(from, title, current, false, callback);
    }

    static void pickChats(org.telegram.ui.ActionBar.BaseFragment from, String title, ArrayList<Long> current, boolean showsHidden, IdsCallback callback) {
        picker(title, current, false, false, showsHidden, callback, from);
    }

    private static void picker(String title, ArrayList<Long> current, boolean onlyPeople, boolean noChannels, boolean showsHidden, IdsCallback callback, org.telegram.ui.ActionBar.BaseFragment from) {
        UsersSelectActivity activity = new UsersSelectActivity(true, new ArrayList<>(current), 0);
        activity.astraShowsHidden = showsHidden;
        activity.astraTitle = title;
        activity.astraOnlyPeople = onlyPeople;
        activity.astraPeopleAndGroups = noChannels;
        activity.allowSelf = !onlyPeople && !noChannels;
        activity.noChatTypes = true;
        // The picker drops the chats this account does not know: another account's, just imported ones, secret chats.
        ArrayList<Long> unknown = new ArrayList<>(current);
        unknown.removeIf(id -> from.getMessagesController().getUserOrChat(id) != null);
        activity.setDelegate((ids, types) -> {
            ArrayList<Long> result = new ArrayList<>(ids);
            for (Long id : unknown) {
                if (!result.contains(id)) {
                    result.add(id);
                }
            }
            callback.run(result);
        });
        from.presentFragment(activity);
    }

    private void exportBackup() {
        try {
            File file = new File(AndroidUtilities.getCacheDir(), "AstraGram-backup.json");
            JSONObject json = AstraBackup.export();
            try (java.io.FileOutputStream out = new java.io.FileOutputStream(file)) {
                out.write(json.toString(2).getBytes(java.nio.charset.StandardCharsets.UTF_8));
            }
            Uri uri = androidx.core.content.FileProvider.getUriForFile(getParentActivity(), ApplicationLoader.getApplicationId() + ".provider", file);
            Intent intent = new Intent(Intent.ACTION_SEND).setType("application/json").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            getParentActivity().startActivity(Intent.createChooser(intent, AstraStrings.backupExport()));
        } catch (Throwable e) {
            FileLog.e(e);
        }
    }

    @Override
    public void onActivityResultFragment(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_IMPORT || data == null || data.getData() == null) {
            return;
        }
        JSONObject json = null;
        try (InputStream input = getParentActivity().getContentResolver().openInputStream(data.getData())) {
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            byte[] buffer = new byte[16384];
            int read;
            while ((read = input.read(buffer)) > 0) {
                bytes.write(buffer, 0, read);
                if (bytes.size() > 32 * 1024 * 1024) {
                    AstraUI.toast(this, AstraStrings.t("Файл слишком большой: копия AstraGram занимает меньше 32 МБ.", "The file is too large: an AstraGram backup is under 32 MB."));
                    return;
                }
            }
            json = new JSONObject(new String(bytes.toByteArray(), java.nio.charset.StandardCharsets.UTF_8));
        } catch (Throwable e) {
            FileLog.e(e);
        }
        if (json == null || !AstraBackup.isBackup(json)) {
            AstraUI.toast(this, AstraStrings.backupInvalid());
            return;
        }
        JSONObject backup = json;
        AstraUI.confirm(getParentActivity(), AstraStrings.t("Восстановить настройки?", "Restore the settings?"),
            AstraStrings.t("Все настройки AstraGram заменятся теми, что в файле. Плагины из него будут выключены.", "All AstraGram settings are replaced with those in the file. Plugins from it arrive switched off."),
            AstraStrings.t("Восстановить", "Restore"), false, () -> restore(backup));
    }

    private void restore(JSONObject json) {
        boolean ok = false, bookmarks = false;
        try {
            ok = AstraBackup.importFrom(json);
            bookmarks = ok && json.optJSONArray("bookmarks") != null && json.optJSONArray("bookmarks").length() > 0;
        } catch (Throwable e) {
            FileLog.e(e);
        }
        AstraScreens.settingsReplaced();
        if (bookmarks) {
            AstraUI.message(getParentActivity(), AstraStrings.backupDone(), noBookmarks());
            return;
        }
        AstraUI.toast(this, ok ? AstraStrings.backupDone() : AstraStrings.backupInvalid());
    }

    static String noBookmarks() {
        return AstraStrings.t("Закладки из копии не перенесены: на Android их нет, сообщения можно хранить в «Избранном».", "The backup's bookmarks were not brought over: there are none on Android, messages can be kept in Saved Messages.");
    }
}
