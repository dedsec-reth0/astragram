package org.astragram;

import android.graphics.Bitmap;
import android.provider.MediaStore;
import android.text.TextUtils;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.ImageLoader;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessageSuggestionParams;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.SendMessagesHelper;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;

/**
 * "Remove copy restrictions". The server refuses to forward messages of a chat that forbids it, and has nothing left of a
 * message kept as deleted: such a forward goes out as a copy, the text with its formatting, the photo or file uploaded
 * again.
 */
public class AstraCopy {
    /** Whether the message may not be copied, saved or forwarded here. */
    public static boolean blocked(TLRPC.Message message) {
        return message != null && message.noforwards && !AstraConfig.removeCopyRestrictions;
    }

    /** Whether the chat itself forbids it, whatever the settings say. */
    public static boolean isProtected(int account, long dialogId) {
        MessagesController controller = MessagesController.getInstance(account);
        if (dialogId > 0) {
            TLGen_UserFull user = controller.getUserFull(dialogId);
            return user != null && (user.noforwards_peer_enabled || user.noforwards_my_enabled);
        }
        TLGen_Chat chat = controller.getChat(-dialogId);
        if (chat != null && chat.migrated_to != null) {
            TLGen_Chat migrated = controller.getChat(chat.migrated_to.channel_id);
            if (migrated != null) {
                chat = migrated;
            }
        }
        return chat != null && chat.noforwards;
    }

    private static boolean hasFile(MessageObject message) {
        return AstraMedia.isFile(message);
    }

    private static boolean needsCopy(int account, MessageObject message) {
        if (message == null || message.messageOwner == null || message.getId() <= 0) {
            return false;
        }
        boolean isProtected = message.messageOwner.noforwards || isProtected(account, message.getDialogId());
        if (isProtected ? !AstraConfig.removeCopyRestrictions : !AstraDeleted.isDeleted(message)) {
            return false;
        }
        TLRPC.MessageMedia media = message.messageOwner.media;
        if (hasFile(message)) {
            return !message.isSecretMedia();
        }
        return media instanceof TLRPC.TL_messageMediaGeo || media instanceof TLRPC.TL_messageMediaVenue || media instanceof TLRPC.TL_messageMediaContact
            || (media == null || media instanceof TLRPC.TL_messageMediaEmpty || media instanceof TLRPC.TL_messageMediaWebPage) && !TextUtils.isEmpty(message.messageOwner.message);
    }

    public static boolean needed(int account, ArrayList<MessageObject> messages, long peer) {
        if (DialogObject.isEncryptedDialog(peer)) {
            return false;
        }
        for (MessageObject message : messages) {
            if (needsCopy(account, message)) {
                return true;
            }
        }
        return false;
    }

    /** A message and what its copy is made of. */
    private static class Copy {
        final MessageObject message;
        TLRPC.TL_photo photo;
        TLRPC.TL_document document;
        String path;
        boolean failed;

        Copy(MessageObject message) {
            this.message = message;
        }
    }

    public static int forward(int account, ArrayList<MessageObject> messages, long peer, boolean fromMyName, boolean hideCaption, boolean notify, int scheduleDate, int scheduleRepeatPeriod, MessageObject replyToTop, int videoTimestamp, long payStars, long monoForumPeer, MessageSuggestionParams suggestion) {
        SendMessagesHelper helper = SendMessagesHelper.getInstance(account);
        TLGen_Chat chat = peer < 0 ? MessagesController.getInstance(account).getChat(-peer) : null;
        ArrayList<Copy> copies = new ArrayList<>();
        ArrayList<Object> parts = new ArrayList<>();
        int result = 0;
        for (MessageObject message : messages) {
            int refused = chat == null ? 0 : SendMessagesHelper.canSendMessageToChat(chat, message);
            if (refused != 0) {
                result = refused;
            } else if (needsCopy(account, message)) {
                Copy copy = new Copy(message);
                copies.add(copy);
                parts.add(copy);
            } else {
                parts.add(message);
            }
        }
        // Everything waits for the files, so that the messages keep their order.
        load(account, peer, copies, () -> {
            ArrayList<Copy> run = new ArrayList<>();
            ArrayList<MessageObject> rest = new ArrayList<>();
            for (int i = 0; i <= parts.size(); i++) {
                Object part = i == parts.size() ? null : parts.get(i);
                if (!(part instanceof Copy) && !run.isEmpty()) {
                    send(account, run, peer, hideCaption, notify, scheduleDate, scheduleRepeatPeriod, replyToTop, payStars, monoForumPeer, suggestion);
                    run = new ArrayList<>();
                }
                if (!(part instanceof MessageObject) && !rest.isEmpty()) {
                    helper.sendMessage(rest, peer, fromMyName, hideCaption, notify, scheduleDate, scheduleRepeatPeriod, replyToTop, videoTimestamp, payStars, monoForumPeer, suggestion);
                    rest = new ArrayList<>();
                }
                if (part instanceof Copy) {
                    run.add((Copy) part);
                } else if (part != null) {
                    rest.add((MessageObject) part);
                }
            }
        });
        return result;
    }

    /** Messages that only this device has, a quick reply of Local Premium: the server gets them as new ones. */
    static void send(int account, ArrayList<MessageObject> messages, long peer) {
        ArrayList<Copy> copies = new ArrayList<>();
        for (MessageObject message : messages) {
            copies.add(new Copy(message));
        }
        load(account, peer, copies, () -> send(account, copies, peer, false, true, AstraSend.forwardDate(account, peer, 0, 0, 0), 0, null, 0, 0, null));
    }

    private static void load(int account, long peer, ArrayList<Copy> copies, Runnable done) {
        final String unsent = copies.isEmpty() ? null : AstraUnsent.add(account, peer, copies.size());
        final Runnable slow = () -> AstraUI.toast(AstraStrings.t("Загружаю файлы. Сообщения отправятся, когда они загрузятся.", "Loading the files. The messages go out once they are here."));
        if (!copies.isEmpty()) {
            AndroidUtilities.runOnUIThread(slow, 1500);
        }
        load(account, copies, 0, () -> {
            AndroidUtilities.cancelRunOnUIThread(slow);
            AstraUnsent.done(unsent);
            done.run();
        });
    }

    /** Loads the files one after another, then runs `done`. */
    private static void load(int account, ArrayList<Copy> copies, int index, Runnable done) {
        if (index == copies.size()) {
            done.run();
            return;
        }
        Copy copy = copies.get(index);
        if (!hasFile(copy.message) || copy.message.isAnyKindOfSticker()) {
            load(account, copies, index + 1, done);
            return;
        }
        AstraMedia.file(copy.message, 600000, file -> Utilities.globalQueue.postRunnable(() -> {
            try {
                copy.failed = file == null || !prepare(account, copy, file);
            } catch (Throwable e) {
                FileLog.e(e);
                copy.failed = true;
            }
            AndroidUtilities.runOnUIThread(() -> load(account, copies, index + 1, done));
        }));
    }

    private static boolean prepare(int account, Copy copy, File file) throws Exception {
        TLRPC.Document original = copy.message.getDocument();
        if (original == null) {
            copy.photo = SendMessagesHelper.getInstance(account).generatePhotoSizes(file.getAbsolutePath(), null);
            return copy.photo != null;
        }
        // Telegram moves the file of a sent message to its new name: the original keeps its own.
        String name = file.getName();
        int dot = name.lastIndexOf('.');
        File own = new File(FileLoader.getDirectory(FileLoader.MEDIA_DIR_CACHE), "astra_copy_" + Math.abs(Utilities.random.nextLong()) + (dot > 0 ? name.substring(dot) : ""));
        if (!AndroidUtilities.copyFile(file, own)) {
            return false;
        }
        TLRPC.TL_document document = new TLRPC.TL_document();
        document.file_reference = new byte[0];
        document.date = ConnectionsManager.getInstance(account).getCurrentTime();
        document.mime_type = original.mime_type;
        document.size = own.length();
        document.dc_id = 0;
        document.attributes = new ArrayList<>(original.attributes);
        if (MessageObject.isVideoDocument(original) || MessageObject.isRoundVideoDocument(original) || MessageObject.isGifDocument(original)) {
            Bitmap frame = SendMessagesHelper.createVideoThumbnail(own.getAbsolutePath(), MediaStore.Video.Thumbnails.MINI_KIND);
            TLRPC.PhotoSize thumb = frame == null ? null : ImageLoader.scaleAndSaveImage(frame, 320, 320, 80, false);
            if (thumb != null) {
                document.thumbs.add(thumb);
                document.flags |= 1;
            }
        }
        copy.document = document;
        copy.path = own.getAbsolutePath();
        return true;
    }

    private static void send(int account, ArrayList<Copy> copies, long peer, boolean hideCaption, boolean notify, int scheduleDate, int scheduleRepeatPeriod, MessageObject replyToTop, long payStars, long monoForumPeer, MessageSuggestionParams suggestion) {
        SendMessagesHelper helper = SendMessagesHelper.getInstance(account);
        ArrayList<Copy> ready = new ArrayList<>();
        int failed = 0;
        for (Copy copy : copies) {
            if (copy.failed) {
                failed++;
            } else {
                ready.add(copy);
            }
        }
        long album = 0;
        for (int i = 0; i < ready.size(); i++) {
            Copy copy = ready.get(i);
            TLRPC.Message message = copy.message.messageOwner;
            long group = copy.message.getGroupId();
            boolean media = hasFile(copy.message);
            boolean first = i == 0 || ready.get(i - 1).message.getGroupId() != group;
            boolean last = i == ready.size() - 1 || ready.get(i + 1).message.getGroupId() != group;
            HashMap<String, String> params = new HashMap<>();
            if (group != 0 && media && !(first && last)) {
                if (first) {
                    album = Utilities.random.nextLong();
                }
                params.put("groupId", "" + album);
                if (last) {
                    params.put("final", "1");
                }
            }
            String text = hideCaption && media ? "" : message.message;
            ArrayList<TLRPC.MessageEntity> entities = TextUtils.isEmpty(text) || message.entities == null ? null : new ArrayList<>(message.entities);
            SendMessagesHelper.SendMessageParams request;
            if (copy.photo != null) {
                request = SendMessagesHelper.SendMessageParams.of(copy.photo, null, peer, null, replyToTop, text, entities, null, params, notify, scheduleDate, scheduleRepeatPeriod, 0, null, false, message.media.spoiler);
            } else if (copy.document != null) {
                request = SendMessagesHelper.SendMessageParams.of(copy.document, null, copy.path, peer, null, replyToTop, text, entities, null, params, notify, scheduleDate, scheduleRepeatPeriod, 0, null, null, false, message.media.spoiler);
            } else if (media) {
                // A sticker belongs to its set, not to the chat: it is sent as it is.
                if (!(copy.message.getDocument() instanceof TLRPC.TL_document)) {
                    continue;
                }
                request = SendMessagesHelper.SendMessageParams.of((TLRPC.TL_document) copy.message.getDocument(), null, null, peer, null, replyToTop, null, null, null, params, notify, scheduleDate, scheduleRepeatPeriod, 0, copy.message, null, false);
            } else if (message.media instanceof TLRPC.TL_messageMediaContact) {
                TLGen_User user = new TLRPC.TL_userContact_old2();
                user.phone = message.media.phone_number;
                user.first_name = message.media.first_name;
                user.last_name = message.media.last_name;
                user.id = message.media.user_id;
                request = SendMessagesHelper.SendMessageParams.of(user, peer, null, replyToTop, null, params, notify, scheduleDate, scheduleRepeatPeriod);
            } else if (message.media instanceof TLRPC.TL_messageMediaGeo || message.media instanceof TLRPC.TL_messageMediaVenue) {
                request = SendMessagesHelper.SendMessageParams.of(message.media, peer, null, replyToTop, null, params, notify, scheduleDate, scheduleRepeatPeriod);
            } else {
                TLGen_WebPage page = message.media == null ? null : message.media.webpage;
                request = SendMessagesHelper.SendMessageParams.of(text, peer, null, replyToTop, page, page != null, entities, null, params, notify, scheduleDate, scheduleRepeatPeriod, null, false);
            }
            request.payStars = payStars;
            request.monoForumPeer = monoForumPeer;
            request.suggestionParams = suggestion;
            request.astraReady = true;
            helper.sendMessage(request);
        }
        if (failed > 0) {
            AstraUI.toast(AstraStrings.t("Не получилось скачать файлы: " + failed + ". Эти сообщения не пересланы.", "Could not download files: " + failed + ". These messages were not forwarded."));
        }
    }
}
