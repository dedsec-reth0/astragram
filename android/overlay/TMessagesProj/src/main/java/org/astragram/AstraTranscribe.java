package org.astragram;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesStorage;
import org.telegram.messenger.NotificationCenter;
import org.telegram.ui.Components.TranscribeButton;

/** The words of a voice or round video message, by Telegram's own recognizer on this device, or by Telegram with real Premium. */
class AstraTranscribe {
    static void text(MessageObject message, AstraAskReader.Ready ready) {
        if (message.messageOwner.voiceTranscription != null && message.messageOwner.voiceTranscriptionFinal) {
            ready.run(message.messageOwner.voiceTranscription);
            return;
        }
        NotificationCenter center = NotificationCenter.getInstance(message.currentAccount);
        NotificationCenter.NotificationCenterDelegate[] observer = new NotificationCenter.NotificationCenterDelegate[1];
        Runnable stop = () -> center.removeObserver(observer[0], NotificationCenter.voiceTranscriptionUpdate);
        observer[0] = (id, account, args) -> {
            if (args[0] != message) {
                return;
            }
            boolean done = message.messageOwner.voiceTranscriptionFinal && message.messageOwner.voiceTranscription != null;
            if (!done && TranscribeButton.isTranscribing(message)) {
                return;
            }
            AndroidUtilities.runOnUIThread(stop);
            if (done) {
                // It was read for the search: in the chat it stays folded.
                message.messageOwner.voiceTranscriptionOpen = false;
                MessagesStorage.getInstance(account).updateMessageVoiceTranscriptionOpen(message.getDialogId(), message.getId(), message.messageOwner);
            }
            ready.run(done ? message.messageOwner.voiceTranscription : null);
        };
        center.addObserver(observer[0], NotificationCenter.voiceTranscriptionUpdate);
        if (!TranscribeButton.transcribe(message)) {
            stop.run();
            ready.run(null);
        }
    }
}
