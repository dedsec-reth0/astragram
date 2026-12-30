package org.astragram;

import android.content.Intent;
import android.net.Uri;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MediaController;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.Utilities;
import org.telegram.messenger.VideoEditedInfo;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.ChatAttachAlert;

/** A video of the gallery sent as a round video message: the middle square, one minute at most. */
public class AstraVideoNote {
    public static final int REQUEST = 7206;
    private static final int SIDE = 384;
    private static final int SECONDS = 60;

    public static String title() {
        return AstraStrings.t("Кружок", "Video Note");
    }

    public static void pick(ChatAttachAlert alert, BaseFragment fragment) {
        if (!(fragment instanceof ChatActivity)) {
            return;
        }
        alert.dismiss(true);
        Intent intent = new Intent(Intent.ACTION_GET_CONTENT);
        intent.setType("video/*");
        try {
            fragment.startActivityForResult(intent, REQUEST);
        } catch (Exception e) {
            FileLog.e(e);
            AstraUI.toast(fragment, AstraStrings.t("На устройстве нет приложения с видео", "There is no app with videos on this device"));
        }
    }

    public static void send(ChatActivity chat, Uri uri) {
        Utilities.globalQueue.postRunnable(() -> {
            String path = MediaController.copyFileToCache(uri, "mp4");
            VideoEditedInfo info = path == null ? null : info(path);
            AndroidUtilities.runOnUIThread(() -> {
                if (info == null) {
                    AstraUI.toast(chat, AstraStrings.t("Это видео не получилось открыть", "This video could not be opened"));
                    return;
                }
                chat.astraSendVideoNote(path, info);
            });
        });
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
        if (info.estimatedDuration > SECONDS * 1000L) {
            info.startTime = 0;
            info.endTime = SECONDS * 1_000_000L;
            info.estimatedDuration = SECONDS * 1000L;
        }
        info.estimatedSize = Math.max(1, info.estimatedDuration * (info.bitrate + 64_000) / 8000);
        return info;
    }
}
