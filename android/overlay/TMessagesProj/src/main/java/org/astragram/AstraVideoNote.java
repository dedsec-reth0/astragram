package org.astragram;

import android.content.Intent;
import android.net.Uri;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.MediaController;
import org.telegram.messenger.R;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.Utilities;
import org.telegram.messenger.VideoEditedInfo;
import org.telegram.tgnet.TLRPC;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.ChatAttachAlert;

import java.io.File;

/** A video of the gallery sent as a round video message: the middle square, one minute at most, after a preview. */
public class AstraVideoNote {
    public static final int REQUEST = 7206;
    private static final int SIDE = 384;
    static final long LONGEST = 60_000;
    static final long SHORTEST = 1_000;

    public static String title() {
        return AstraStrings.t("Кружок", "Video Note");
    }

    public static boolean canSend(ChatActivity chat) {
        TLRPC.UserFull person = chat.getCurrentUserInfo();
        return chat.getChatMode() == ChatActivity.MODE_DEFAULT && (person == null || !person.voice_messages_forbidden)
            && (chat.getCurrentChat() == null || ChatObject.canSendRoundVideo(chat.getCurrentChat()));
    }

    /** Says why when it is not allowed now. */
    private static boolean check(ChatActivity chat) {
        if (!canSend(chat)) {
            AstraUI.message(chat.getParentActivity(), title(), AstraStrings.t("В этот чат нельзя отправить кружок.", "You can’t send video notes in this chat."));
            return false;
        }
        return chat.checkSlowModeAlert();
    }

    public static void pick(ChatAttachAlert alert, BaseFragment fragment) {
        if (!(fragment instanceof ChatActivity)) {
            return;
        }
        alert.dismiss(true);
        if (!check((ChatActivity) fragment)) {
            return;
        }
        Intent intent = new Intent(Intent.ACTION_GET_CONTENT);
        intent.setType("video/*");
        try {
            fragment.startActivityForResult(intent, REQUEST);
        } catch (Exception e) {
            FileLog.e(e);
            AstraUI.toast(fragment, AstraStrings.t("На устройстве нет приложения с видео", "There is no app with videos on this device"));
        }
    }

    /** Shows the chosen video as it will be sent; it goes out from there. */
    public static void send(ChatActivity chat, Uri uri) {
        if (chat.getParentActivity() == null) {
            return;
        }
        boolean[] cancelled = new boolean[1];
        AlertDialog progress = new AlertDialog.Builder(chat.getParentActivity(), chat.getResourceProvider())
            .setTitle(AstraStrings.t("Подготовка кружка…", "Preparing video note…"))
            .setNegativeButton(LocaleController.getString(R.string.Cancel), (dialog, which) -> cancelled[0] = true)
            .create();
        progress.setCanceledOnTouchOutside(false);
        progress.setOnCancelListener(dialog -> cancelled[0] = true);
        progress.showDelayed(300);
        Utilities.globalQueue.postRunnable(() -> {
            String path = MediaController.copyFileToCache(uri, "mp4");
            VideoEditedInfo info = path == null ? null : info(path);
            AndroidUtilities.runOnUIThread(() -> {
                progress.dismiss();
                if (cancelled[0] || chat.getParentActivity() == null || info == null || info.originalDuration < SHORTEST * 1000) {
                    if (path != null) {
                        new File(path).delete();
                    }
                    if (!cancelled[0]) {
                        AstraUI.message(chat.getParentActivity(), title(), AstraStrings.t("Не удалось подготовить кружок. Выберите видео длиной от одной секунды.", "Couldn’t prepare this video note. Choose a clip at least one second long."));
                    }
                    return;
                }
                AstraVideoNotePreview preview = new AstraVideoNotePreview(chat.getParentActivity(), path, info, () -> {
                    if (check(chat)) {
                        chat.astraSendVideoNote(path, info);
                    }
                });
                if (chat.showDialog(preview) == null) {
                    preview.dismiss();
                }
            });
        });
    }

    /** The part to send, in milliseconds. */
    static void trim(VideoEditedInfo info, long start, long end) {
        long duration = info.originalDuration / 1000;
        end = Math.min(end, start + LONGEST);
        info.startTime = start <= 0 ? -1 : start * 1000;
        info.endTime = end >= duration ? -1 : end * 1000;
        info.estimatedDuration = Math.min(end, duration) - Math.max(0, start);
        info.estimatedSize = Math.max(1, info.estimatedDuration * (info.bitrate + 64_000) / 8000);
    }

    private static VideoEditedInfo info(String path) {
        VideoEditedInfo info = SendMessagesHelper.createCompressionSettings(path, 0);
        if (info == null || info.originalWidth <= 0 || info.originalHeight <= 0) {
            return null;
        }
        int width = info.originalWidth;
        int height = info.originalHeight;
        int shorter = Math.min(width, height);
        int side = Math.max(96, Math.min(SIDE, shorter) / 16 * 16);
        float scale = side / (float) shorter;
        info.resultWidth = Math.round(width * scale / 2) * 2;
        info.resultHeight = Math.round(height * scale / 2) * 2;
        boolean turned = info.rotationValue == 90 || info.rotationValue == 270;
        MediaController.CropState crop = new MediaController.CropState();
        crop.cropPw = shorter / (float) (turned ? height : width);
        crop.cropPh = shorter / (float) (turned ? width : height);
        crop.transformWidth = side;
        crop.transformHeight = side;
        info.cropState = crop;
        info.roundVideo = true;
        info.bitrate = 1_000_000;
        info.framerate = Math.min(30, Math.max(1, info.framerate));
        trim(info, 0, LONGEST);
        return info;
    }
}
