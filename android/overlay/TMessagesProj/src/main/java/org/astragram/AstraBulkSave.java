package org.astragram;

import android.app.Activity;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.DocumentsContract;
import android.provider.MediaStore;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.webkit.MimeTypeMap;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.ChatObject;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.FileLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.MessagesController;
import org.telegram.messenger.R;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.LineProgressView;
import org.telegram.ui.Components.UItem;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.HashSet;

/** Saves every photo, video and document of a chat, one after another. Protected ones are left out. */
class AstraBulkSave extends AstraPage {
    private static final int FOLDER = 7301;
    private final long dialog;
    private boolean combined;
    private boolean documents;
    private Uri folder;
    private boolean running;
    private boolean finished;
    private String status;
    private int saved, skipped, failed, total, before;
    private int offset;
    private int refused;
    private boolean lastPage;
    private final ArrayList<MessageObject> page = new ArrayList<>();
    private final HashSet<Integer> seen = new HashSet<>();
    private LinearLayout card;
    private TextView count;
    private LineProgressView progress;
    private final TextView[] numbers = new TextView[3];

    AstraBulkSave(long dialog) {
        this.dialog = dialog;
    }

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.bulkSave();
    }

    @Override
    public View createView(Context context) {
        super.createView(context);
        simpleActionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1 && onBackPressed(true)) {
                    finishFragment();
                }
            }
        });
        return fragmentView;
    }

    private boolean isProtected() {
        return DialogObject.isEncryptedDialog(dialog) || MessagesController.getInstance(currentAccount).isPeerNoForwards(dialog) || AstraAskSearch.isExcluded(currentAccount, dialog);
    }

    @Override
    public void onFragmentDestroy() {
        running = false;
        super.onFragmentDestroy();
    }

    @Override
    public boolean onBackPressed(boolean invoked) {
        if (!running) {
            return super.onBackPressed(invoked);
        }
        if (invoked) {
            AstraUI.confirm(getParentActivity(), AstraStrings.t("Прервать сохранение?", "Stop saving?"), AstraStrings.t("Уже сохранённые файлы останутся.", "The files already saved stay."), AstraStrings.t("Прервать", "Stop"), true, () -> {
                running = false;
                finishFragment();
            });
        }
        return false;
    }

    @Override
    public boolean isSwipeBackEnabled(MotionEvent event) {
        return !running && super.isSwipeBackEnabled(event);
    }

    @Override
    protected void rows() {
        header(DialogObject.getName(currentAccount, dialog));
        if (running || finished) {
            items.add(UItem.asCustom(1, card(getContext())));
            showCounts();
            footer(status);
            if (running) {
                button(AstraStrings.t("Отменить", "Cancel"), () -> stop(AstraStrings.t("Отменено.", "Cancelled."))).red();
            } else {
                button(AstraStrings.t("Готово", "Done"), this::finishFragment).accent();
            }
            return;
        }
        if (isProtected()) {
            footer(AstraStrings.t("Сохранение из этого чата недоступно.", "Saving from this chat is unavailable."));
            return;
        }
        button(R.drawable.msg_folders, AstraStrings.t("Всё в одну папку", "All in One Folder"), "", () -> chooseFolder(true));
        button(R.drawable.msg_gallery, AstraStrings.t("Фото и видео в галерею", "Photos and Videos to the Gallery"), "", () -> {
            combined = documents = false;
            start();
        });
        button(R.drawable.msg_sendfile, AstraStrings.t("Документы в папку", "Documents to a Folder"), "", () -> chooseFolder(false));
        footer(AstraStrings.t("Сохраните фото, видео и документы из чата. Защищённые вложения будут пропущены.", "Save photos, videos and documents from this chat. Protected attachments will be skipped."));
    }

    private View card(Context context) {
        if (card != null) {
            return card;
        }
        card = new LinearLayout(context);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(AndroidUtilities.dp(20), AndroidUtilities.dp(16), AndroidUtilities.dp(20), AndroidUtilities.dp(16));
        count = label(context, 28, Theme.key_windowBackgroundWhiteBlackText);
        card.addView(count, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
        progress = new LineProgressView(context);
        progress.setProgressColor(Theme.getColor(Theme.key_featuredStickers_addButton));
        progress.setBackColor(Theme.getColor(Theme.key_divider));
        card.addView(progress, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, 4, 0, 14, 0, 14));
        LinearLayout row = new LinearLayout(context);
        String[] titles = {AstraStrings.t("Сохранено", "Saved"), AstraStrings.t("Пропущено", "Skipped"), AstraStrings.t("Ошибок", "Failed")};
        for (int i = 0; i < 3; i++) {
            LinearLayout column = new LinearLayout(context);
            column.setOrientation(LinearLayout.VERTICAL);
            numbers[i] = label(context, 20, i == 2 ? Theme.key_text_RedRegular : Theme.key_windowBackgroundWhiteBlackText);
            column.addView(numbers[i], LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
            TextView title = label(context, 12, Theme.key_windowBackgroundWhiteGrayText);
            title.setText(titles[i]);
            column.addView(title, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
            row.addView(column, LayoutHelper.createLinear(0, LayoutHelper.WRAP_CONTENT, 1f));
        }
        card.addView(row, LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT));
        return card;
    }

    private static TextView label(Context context, int size, int color) {
        TextView view = new TextView(context);
        view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
        view.setTextColor(Theme.getColor(color));
        view.setGravity(Gravity.CENTER);
        view.setTypeface(size > 12 ? AndroidUtilities.bold() : null);
        return view;
    }

    private int processed() {
        return saved + skipped + failed;
    }

    private void showCounts() {
        if (card == null) {
            return;
        }
        int all = Math.max(total, processed());
        count.setText(AstraStrings.t(processed() + " из " + all, processed() + " of " + all));
        numbers[0].setText(String.valueOf(saved));
        numbers[1].setText(String.valueOf(skipped));
        numbers[2].setText(String.valueOf(failed));
        float part = (float) (processed() - before) / Math.max(1, total - before);
        progress.setProgress(finished ? 1f : combined ? ((documents ? 1 : 0) + part) / 2f : part, true);
    }

    private void chooseFolder(boolean all) {
        combined = all;
        documents = !all;
        try {
            startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION | Intent.FLAG_GRANT_READ_URI_PERMISSION), FOLDER);
        } catch (Exception e) {
            AstraUI.toast(this, AstraStrings.t("На этом устройстве нет приложения «Файлы»", "This device has no Files app"));
        }
    }

    @Override
    public void onActivityResultFragment(int requestCode, int resultCode, Intent data) {
        if (requestCode == FOLDER && resultCode == Activity.RESULT_OK && data != null && data.getData() != null) {
            folder = data.getData();
            start();
        }
    }

    @Override
    public void onRequestPermissionsResultFragment(int requestCode, String[] permissions, int[] grantResults) {
        if (requestCode == 4 && !running && !finished && folder == null && grantResults != null && grantResults.length > 0 && grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED) {
            start();
        }
    }

    private void start() {
        if (folder == null && Build.VERSION.SDK_INT >= 23 && Build.VERSION.SDK_INT < 29 && getParentActivity().checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            getParentActivity().requestPermissions(new String[]{android.Manifest.permission.WRITE_EXTERNAL_STORAGE}, 4);
            return;
        }
        running = true;
        update();
        load();
    }

    private void load() {
        status = AstraStrings.t("Ищу вложения…", "Finding attachments…");
        update();
        TLMethod_messages_search request = new TLMethod_messages_search();
        request.peer = MessagesController.getInstance(currentAccount).getInputPeer(dialog);
        request.q = "";
        request.filter = documents ? new TLGen_MessagesFilter_inputMessagesFilterDocument() : new TLGen_MessagesFilter_inputMessagesFilterPhotoVideo();
        request.limit = 100;
        request.offset_id = offset;
        ConnectionsManager.getInstance(currentAccount).sendRequest(request, (response, error) -> AndroidUtilities.runOnUIThread(() -> {
            if (!running) {
                return;
            }
            if (!(response instanceof TLGen_messages_Messages)) {
                if (refused++ < 3) {
                    int wait = error == null || error.text == null || !error.text.startsWith("FLOOD_WAIT_") ? 0 : org.telegram.messenger.Utilities.parseInt(error.text);
                    AndroidUtilities.runOnUIThread(() -> {
                        if (running) {
                            load();
                        }
                    }, (wait > 0 ? Math.min(wait, 120) + 1 : 2 * refused) * 1000L);
                    return;
                }
                stop(AstraStrings.t("Не удалось загрузить список вложений.", "Could not load attachments."));
                return;
            }
            refused = 0;
            TLGen_messages_Messages result = (TLGen_messages_Messages) response;
            MessagesController.getInstance(currentAccount).putUsers(result.users, false);
            MessagesController.getInstance(currentAccount).putChats(result.chats, false);
            for (TLRPC.Message each : result.messages) {
                offset = each.id;
                if (seen.add(each.id)) {
                    page.add(new MessageObject(currentAccount, each, false, false));
                }
            }
            lastPage = result.messages.isEmpty() || result instanceof TLGen_messages_Messages_messages || result.messages.size() < request.limit && seen.size() - before >= result.count;
            total = Math.max(before + Math.max(result.count, result.messages.size()), seen.size());
            next();
        }));
    }

    private void next() {
        if (!running) {
            return;
        }
        if (isProtected()) {
            stop(AstraStrings.t("Сохранение из этого чата недоступно.", "Saving from this chat is unavailable."));
            return;
        }
        if (page.isEmpty()) {
            if (!lastPage) {
                load();
            } else if (combined && !documents) {
                documents = true;
                before = processed();
                offset = 0;
                load();
            } else {
                stop(seen.isEmpty() ? AstraStrings.t("Вложения не найдены или чат недоступен.", "No attachments found or chat unavailable.") : AstraStrings.t("Сохранение завершено", "Export Complete"));
            }
            return;
        }
        MessageObject message = page.remove(0);
        if (message.messageOwner.noforwards || message.messageOwner.media == null || message.messageOwner.media.ttl_seconds != 0 || !AstraMedia.has(message) || message.isSticker() || message.isVoice() || message.isRoundVideo()) {
            skipped++;
            showCounts();
            AndroidUtilities.runOnUIThread(this::next);
            return;
        }
        String now = AstraStrings.t("Сохраняю…", "Saving…");
        if (!now.equals(status)) {
            status = now;
            update();
        }
        AstraMedia.file(message, 600000, file -> { // a long video takes its time
            if (!running) {
                return;
            }
            if (file == null) {
                record(false);
                return;
            }
            AstraHttp.executor.execute(() -> {
                boolean done = write(message, file);
                AndroidUtilities.runOnUIThread(() -> record(done));
            });
        });
    }

    private void record(boolean done) {
        if (done) {
            saved++;
        } else {
            failed++;
        }
        showCounts();
        next();
    }

    /** Never over a file that is already there: Android gives the second one another name. */
    private boolean write(MessageObject message, File file) {
        boolean photo = message.isPhoto(), video = message.isVideo();
        String name = message.getDocument() == null ? null : FileLoader.getDocumentFileName(message.getDocument());
        if (name == null || name.isEmpty()) {
            name = photo ? "Photo-" + message.getId() + ".jpg" : video ? "Video-" + message.getId() + ".mp4" : "Document-" + message.getId();
        }
        name = name.replaceAll("[/\\\\\\x00-\\x1f]", "_").replaceAll("^\\.+", "_");
        String type = photo ? "image/jpeg" : message.getMimeType();
        if (type == null || type.isEmpty()) {
            int dot = name.lastIndexOf('.');
            String known = dot < 0 ? null : MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase());
            type = known == null ? "application/octet-stream" : known;
        }
        Context context = ApplicationLoader.applicationContext;
        Uri target = null;
        try {
            if (folder != null) {
                Uri parent = DocumentsContract.buildDocumentUriUsingTree(folder, DocumentsContract.getTreeDocumentId(folder));
                target = DocumentsContract.createDocument(context.getContentResolver(), parent, type, name);
            } else if (Build.VERSION.SDK_INT >= 29) {
                ContentValues values = new ContentValues();
                values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
                values.put(MediaStore.MediaColumns.MIME_TYPE, type);
                values.put(MediaStore.MediaColumns.RELATIVE_PATH, (video ? Environment.DIRECTORY_MOVIES : Environment.DIRECTORY_PICTURES) + "/AstraGram");
                values.put(MediaStore.MediaColumns.IS_PENDING, 1);
                target = context.getContentResolver().insert(video ? MediaStore.Video.Media.EXTERNAL_CONTENT_URI : MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values);
            } else {
                File directory = new File(Environment.getExternalStoragePublicDirectory(video ? Environment.DIRECTORY_MOVIES : Environment.DIRECTORY_PICTURES), "AstraGram");
                directory.mkdirs();
                File copy = new File(directory, message.getId() + "_" + name);
                boolean copied = false;
                try {
                    copied = AndroidUtilities.copyFile(file, copy);
                } finally {
                    if (!copied) {
                        copy.delete();
                    }
                }
                if (!copied) {
                    return false;
                }
                AndroidUtilities.addMediaToGallery(copy);
                return true;
            }
            if (target == null) {
                return false;
            }
            try (InputStream in = new FileInputStream(file); OutputStream out = context.getContentResolver().openOutputStream(target)) {
                byte[] buffer = new byte[65536];
                for (int read; (read = in.read(buffer)) > 0; ) {
                    out.write(buffer, 0, read);
                }
            }
            if (folder == null) {
                ContentValues values = new ContentValues();
                values.put(MediaStore.MediaColumns.IS_PENDING, 0);
                context.getContentResolver().update(target, values, null, null);
            }
            return true;
        } catch (Throwable e) {
            FileLog.e(e);
            // Not a file cut off half way.
            try {
                if (target != null && folder != null) {
                    DocumentsContract.deleteDocument(context.getContentResolver(), target);
                } else if (target != null) {
                    context.getContentResolver().delete(target, null, null);
                }
            } catch (Throwable again) {
                FileLog.e(again);
            }
            return false;
        }
    }

    private void stop(String reason) {
        running = false;
        finished = true;
        status = reason;
        page.clear();
        update();
    }
}
