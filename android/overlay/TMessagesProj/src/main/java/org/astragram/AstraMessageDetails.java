package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessageObject;
import org.telegram.tgnet.TLRPC;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

public class AstraMessageDetails {
    /** The ID in the form the Bot API and other clients show it. */
    public static long botApiId(TLRPC.Peer peer) {
        if (peer == null) {
            return 0;
        }
        return peer.channel_id != 0 ? -1000000000000L - peer.channel_id : peer.chat_id != 0 ? -peer.chat_id : peer.user_id;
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
                    if (attribute.stickerset instanceof TLRPC.TL_inputStickerSetID) {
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
}
