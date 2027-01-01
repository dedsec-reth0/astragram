package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessageObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

public class AstraMessageDetails {
    /** The ID in the form the Bot API and other clients show it. */
    public static long botApiId(TLGen_Peer peer) {
        if (peer == null) {
            return 0;
        }
        return peer.channel_id != 0 ? -1000000000000L - peer.channel_id : peer.chat_id != 0 ? -peer.chat_id : peer.user_id;
    }

    static long botApiId(int account, long dialogId) {
        if (org.telegram.messenger.DialogObject.isEncryptedDialog(dialogId)) {
            return org.telegram.messenger.DialogObject.getEncryptedChatId(dialogId);
        }
        if (dialogId >= 0) {
            return dialogId;
        }
        return org.telegram.messenger.ChatObject.isChannel(-dialogId, account) ? -1000000000000L + dialogId : dialogId;
    }

    /** The user who created a sticker pack, as its ID tells. */
    static long packOwner(long packId) {
        long owner = packId >> 32;
        if ((packId >> 16 & 0xff) == 0x3f) {
            owner |= 0x80000000L;
        }
        if ((packId >> 24 & 0xff) != 0) {
            owner += 0x100000000L;
        }
        return owner;
    }

    private static String date(int time) {
        return new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(new Date(time * 1000L));
    }

    public static String text(MessageObject object) {
        TLRPC.Message message = object.messageOwner;
        StringBuilder text = new StringBuilder();
        line(text, AstraStrings.detailsMessageId(), message.id);
        line(text, AstraStrings.detailsChatId(), botApiId(message.peer_id));
        if (message.from_id != null) {
            line(text, AstraStrings.detailsAuthorId(), botApiId(message.from_id));
        }
        line(text, AstraStrings.detailsDate(), date(message.date));
        if (message.edit_date != 0 && !message.edit_hide) {
            line(text, AstraStrings.detailsEdited(), date(message.edit_date));
        }
        int deleted = AstraDeleted.deletedAt(object.currentAccount, object.getDialogId(), message.id);
        if (deleted != 0) {
            line(text, AstraStrings.deletedAt(), date(deleted));
        }
        if (message.views != 0) {
            line(text, AstraStrings.detailsViews(), message.views);
        }
        if (message.forwards != 0) {
            line(text, AstraStrings.detailsForwards(), message.forwards);
        }
        if (message.fwd_from != null) {
            if (message.fwd_from.from_id != null) {
                line(text, AstraStrings.detailsForwardedFrom(), botApiId(message.fwd_from.from_id));
            } else if (message.fwd_from.from_name != null) {
                line(text, AstraStrings.detailsForwardedFrom(), message.fwd_from.from_name);
            }
            line(text, AstraStrings.detailsOriginalDate(), date(message.fwd_from.date));
        }
        TLRPC.Document document = object.getDocument();
        if (document != null) {
            for (TLRPC.DocumentAttribute attribute : document.attributes) {
                if (attribute instanceof TLRPC.TL_documentAttributeFilename) {
                    line(text, AstraStrings.detailsFile(), attribute.file_name);
                }
            }
            line(text, "MIME", document.mime_type);
            line(text, AstraStrings.detailsSize(), AndroidUtilities.formatFileSize(document.size));
            line(text, "DC", document.dc_id);
            for (TLRPC.DocumentAttribute attribute : document.attributes) {
                if (attribute instanceof TLRPC.TL_documentAttributeSticker || attribute instanceof TLRPC.TL_documentAttributeCustomEmoji) {
                    if (attribute.alt != null && !attribute.alt.isEmpty()) {
                        line(text, "Emoji", attribute.alt);
                    }
                    if (attribute.stickerset instanceof TLGen_InputStickerSet_inputStickerSetID) {
                        line(text, AstraStrings.detailsPackId(), attribute.stickerset.id);
                        line(text, AstraStrings.detailsPackOwner(), packOwner(attribute.stickerset.id));
                    } else if (attribute.stickerset != null && attribute.stickerset.short_name != null) {
                        line(text, AstraStrings.detailsPack(), "t.me/addstickers/" + attribute.stickerset.short_name);
                    }
                }
            }
        } else if (message.media != null && message.media.photo != null && !message.media.photo.sizes.isEmpty()) {
            TLRPC.PhotoSize size = message.media.photo.sizes.get(message.media.photo.sizes.size() - 1);
            line(text, AstraStrings.detailsPhoto(), size.w + "×" + size.h);
            line(text, "DC", message.media.photo.dc_id);
        }
        return text.toString();
    }

    private static void line(StringBuilder text, String name, Object value) {
        text.append(text.length() == 0 ? "" : "\n").append(name).append(": ").append(value);
    }

    /** Known (user id, registration time) points; the date of other ids is interpolated between them. */
    private static final long[][] REGISTRATIONS = {
        {1000000L, 1380326400L},
        {2768409L, 1383264000L},
        {7679610L, 1388448000L},
        {11538514L, 1391212000L},
        {15835244L, 1392940000L},
        {23646077L, 1393459000L},
        {38015510L, 1393632000L},
        {44634663L, 1399334000L},
        {46145305L, 1400198000L},
        {54845238L, 1411257000L},
        {63263518L, 1414454000L},
        {101260938L, 1425600000L},
        {111220210L, 1429574000L},
        {116812045L, 1437696000L},
        {122600695L, 1437782000L},
        {124872445L, 1439856000L},
        {130029930L, 1441324000L},
        {133909606L, 1444176000L},
        {157242073L, 1446768000L},
        {171295414L, 1457481000L},
        {181783990L, 1460246000L},
        {222021233L, 1465344000L},
        {225034354L, 1466208000L},
        {278941742L, 1473465000L},
        {285253072L, 1476835000L},
        {294851037L, 1479600000L},
        {328594461L, 1482969000L},
        {369669043L, 1490918000L},
        {400169472L, 1501459000L},
        {805158066L, 1563208000L},
        {1974255900L, 1634000000L},
        {5000000000L, 1640995200L},
        {6000000000L, 1675209600L},
        {7000000000L, 1709251200L},
        {8000000000L, 1743465600L},
    };

    /** The approximate time a user registered, from the id. */
    static long registrationDate(long userId) {
        if (userId <= 0) {
            return 0;
        }
        int last = REGISTRATIONS.length - 1;
        if (userId <= REGISTRATIONS[0][0]) {
            return REGISTRATIONS[0][1];
        }
        for (int i = 1; i <= last; i++) {
            long[] lower = REGISTRATIONS[i - 1], upper = REGISTRATIONS[i];
            if (userId <= upper[0]) {
                return lower[1] + (long) ((double) (upper[1] - lower[1]) * (userId - lower[0]) / (upper[0] - lower[0]));
            }
        }
        return REGISTRATIONS[last][1];
    }
}
