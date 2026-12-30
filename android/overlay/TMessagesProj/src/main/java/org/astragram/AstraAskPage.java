package org.astragram;

import android.content.Context;
import android.graphics.Typeface;
import android.os.Bundle;
import android.text.Editable;
import android.text.InputType;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.DialogObject;
import org.telegram.messenger.LocaleController;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.ChatActivity;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.UItem;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.Locale;

/** "Ask Your Chats": a question in one's own words, answered with the messages that answer it. */
class AstraAskPage extends AstraPage {
    private static final int FREE = 3;
    private final long dialog;
    private AstraAskReader reader;
    private AstraAskSearch search;
    private ArrayList<View> results;
    private boolean searching;
    private EditText field;
    private String question = "";

    /** {@code dialog} 0: about every chat. */
    AstraAskPage(long dialog) {
        this.dialog = dialog;
    }

    private String trialKey() {
        return "askTrial" + AstraBot.userId(currentAccount);
    }

    private int trialLeft() {
        return Math.max(0, FREE - AstraBot.prefs().getInt(trialKey(), 0));
    }

    @Override
    protected CharSequence getTitle() {
        return dialog == 0 ? AstraStrings.askChats() : AstraStrings.askThisChat();
    }

    @Override
    public void onFragmentDestroy() {
        if (search != null) {
            search.cancel();
        }
        if (reader != null) {
            reader.stop();
        }
        super.onFragmentDestroy();
    }

    private View field(Context context) {
        if (field == null) {
            field = new EditText(context);
            field.setText(question);
            field.setHint(AstraStrings.askPlaceholder());
            field.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 17);
            field.setTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteBlackText));
            field.setHintTextColor(Theme.getColor(Theme.key_windowBackgroundWhiteHintText));
            field.setBackgroundColor(Theme.getColor(Theme.key_windowBackgroundWhite));
            field.setSingleLine(true);
            field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
            field.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
            field.setPadding(AndroidUtilities.dp(20), 0, AndroidUtilities.dp(20), 0);
            field.setMinHeight(AndroidUtilities.dp(52));
            field.setOnEditorActionListener((view, action, event) -> {
                ask();
                return true;
            });
            field.addTextChangedListener(new TextWatcher() {
                @Override
                public void beforeTextChanged(CharSequence text, int start, int count, int after) {
                }

                @Override
                public void onTextChanged(CharSequence text, int start, int before, int count) {
                }

                @Override
                public void afterTextChanged(Editable text) {
                    question = text.toString();
                    if (question.isEmpty() && results != null) {
                        if (search != null) {
                            search.cancel();
                        }
                        results = null;
                        searching = false;
                        update();
                    }
                }
            });
        }
        return field;
    }

    @Override
    protected void rows() {
        Context context = getContext();
        if (reader == null) {
            reader = new AstraAskReader(currentAccount, dialog, this::update);
        }
        items.add(UItem.asCustom(1, field(context)));
        button(AstraStrings.askFind(), this::ask).accent();
        boolean plus = AstraPlus.isActive(currentAccount);
        footer(AstraStrings.askAbout() + (plus || !AstraPlus.isOffered(currentAccount) ? "" : "\n\n" + AstraStrings.t("Бесплатных вопросов осталось: " + trialLeft() + ". Дальше с AstraGram Plus.", "Free questions left: " + trialLeft() + ". After that, with AstraGram Plus.")));
        if (results == null) {
            header(AstraStrings.askExamplesHeader());
            String[] examples = dialog != 0
                ? new String[]{AstraStrings.t("Какой адрес?", "What is the address?"), AstraStrings.t("Когда день рождения?", "When is the birthday?"), AstraStrings.t("Какой пароль от вайфая?", "What is the wifi password?")}
                : new String[]{AstraStrings.t("Когда у Маши день рождения?", "When is Anna's birthday?"), AstraStrings.t("Где тот адрес?", "Where is that address?"), AstraStrings.t("Какой пароль от вайфая?", "What is the wifi password?")};
            for (String each : examples) {
                button(each, () -> {
                    field.setText(each);
                    field.setSelection(each.length());
                    ask();
                });
            }
            items.add(UItem.asShadow(null));
        } else {
            header(searching ? AstraStrings.askSearching() : AstraStrings.askResultsHeader());
            for (int i = 0; i < results.size(); i++) {
                items.add(UItem.asCustom(100 + i, results.get(i)));
            }
            items.add(UItem.asShadow(results.isEmpty() && !searching ? AstraStrings.askNothing() : null));
        }
        header(AstraStrings.askReadHeader());
        String read;
        if (reader.running) {
            read = reader.total == 0 ? AstraStrings.askCounting() : AstraStrings.t("Прочитано " + reader.done + " из " + reader.total + ". Остановить", reader.done + " of " + reader.total + " read. Stop");
        } else if (reader.done < reader.total) {
            read = AstraStrings.t("Продолжить, осталось " + (reader.total - reader.done), "Continue, " + (reader.total - reader.done) + " left");
        } else {
            read = reader.readBefore > 0 ? AstraStrings.askReadAll() : AstraStrings.askRead();
        }
        items.add(UItem.asButton(2, read, ""));
        if (reader.readBefore > 0 && !reader.running) {
            button(AstraStrings.askForget(), () -> AstraUI.confirm(getContext(), AstraStrings.askForget(), AstraStrings.askForgetConfirm(), AstraStrings.askForget(), true, () -> {
                reader.forget();
                results = null;
                searching = false;
                update();
            })).red();
        }
        String scope = dialog != 0 ? AstraStrings.t("Последние голосовые и фото этого чата.", "The latest voice messages and photos of this chat.")
            : AstraStrings.t("Последние голосовые и фото из 20 недавних личных чатов. Чтобы прочитать больше в одном чате, откройте профиль человека, меню и «Спросить этот чат».", "The latest voice messages and photos of 20 recent private chats. To read more of one chat, open the person's profile, its menu and Ask This Chat.");
        footer(scope + (reader.readBefore > 0 ? AstraStrings.t(" Уже прочитано: " + reader.readBefore + ".", " Read so far: " + reader.readBefore + ".") : "")
            + AstraStrings.t(" Прочитанное хранится только на этом устройстве.", " What is read stays on this device."));
    }

    @Override
    protected void onClick(UItem item, View view, int position, float x, float y) {
        if (item.id == 2) {
            reader.toggle();
        } else {
            super.onClick(item, view, position, x, y);
        }
    }

    private void ask() {
        AstraAsk ask = new AstraAsk(question.trim());
        if (ask.isEmpty()) {
            AstraUI.toast(this, AstraStrings.askTooShort());
            return;
        }
        AndroidUtilities.hideKeyboard(field);
        // A question without an answer does not use up a free one.
        if (AstraPlus.isActive(currentAccount) || !AstraPlus.isOffered(currentAccount)) {
            search(ask, false);
        } else if (trialLeft() > 0) {
            search(ask, true);
        } else {
            AstraPlus.require(this, AstraStrings.askChats(), AstraStrings.askNeedsPlus(), () -> search(ask, false));
        }
    }

    private void search(AstraAsk ask, boolean trial) {
        if (search != null) {
            search.cancel();
        }
        boolean[] used = {!trial};
        results = new ArrayList<>();
        searching = true;
        update();
        search = new AstraAskSearch(currentAccount, dialog, ask, (found, last) -> {
            if (!used[0] && !found.isEmpty()) {
                used[0] = true;
                AstraBot.prefs().edit().putInt(trialKey(), AstraBot.prefs().getInt(trialKey(), 0) + 1).apply();
            }
            if (getContext() == null) {
                return;
            }
            results = new ArrayList<>();
            for (AstraAskSearch.Result each : found) {
                results.add(row(getContext(), each));
            }
            searching = !last;
            update();
        });
        search.start();
    }

    private static String snippet(AstraAskSearch.Result result) {
        String text = result.text.trim().replaceAll("\\s+", " ");
        if (text.length() <= 160) {
            return text;
        }
        int at = result.span == null ? -1 : text.indexOf(result.span);
        int start = Math.max(0, at - 60), end = Math.min(text.length(), start + 160);
        return (start == 0 ? "" : "…") + text.substring(start, end) + (end == text.length() ? "" : "…");
    }

    private View row(Context context, AstraAskSearch.Result result) {
        String snippet = snippet(result);
        // Without a date or a number of its own, a short message is the answer itself.
        boolean isShort = !snippet.isEmpty() && snippet.length() <= 40 && result.span == null && !result.wish;
        String chat = DialogObject.getName(currentAccount, result.dialog), author = result.out ? AstraStrings.t("Вы", "You") : DialogObject.getName(currentAccount, result.author);
        String title = chat;
        if (result.wish) {
            String day = new SimpleDateFormat(AstraStrings.t("d MMMM", "MMMM d"), AstraStrings.t("ru", "en").equals("ru") ? new Locale("ru") : Locale.ENGLISH).format(new Date(result.date * 1000L));
            title = AstraStrings.t("Поздравляли " + day, "Congratulated on " + day);
        } else if (result.span != null) {
            title = result.span;
        } else if (isShort) {
            title = snippet;
        }
        ArrayList<String> about = new ArrayList<>();
        about.add(author);
        if (!chat.equals(author)) {
            about.add(chat);
        }
        if (result.source != AstraAskSearch.TEXT) {
            about.add(result.source == AstraAskSearch.VOICE ? AstraStrings.askVoice() : AstraStrings.askPhoto());
        }
        about.add(LocaleController.formatDateAudio(result.date, true));
        LinearLayout row = new LinearLayout(context);
        row.setOrientation(LinearLayout.VERTICAL);
        row.setPadding(AndroidUtilities.dp(20), AndroidUtilities.dp(10), AndroidUtilities.dp(20), AndroidUtilities.dp(10));
        row.setBackground(Theme.getSelectorDrawable(false));
        row.addView(line(context, title, 16, Theme.key_windowBackgroundWhiteBlackText, true, 2));
        row.addView(line(context, TextUtils.join(" · ", about), 13, Theme.key_windowBackgroundWhiteGrayText2, false, 1), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 0, 2, 0, 0));
        if (!isShort) {
            row.addView(line(context, snippet, 14, Theme.key_windowBackgroundWhiteGrayText2, false, 4), LayoutHelper.createLinear(LayoutHelper.MATCH_PARENT, LayoutHelper.WRAP_CONTENT, 0, 2, 0, 0));
        }
        row.setOnClickListener(v -> {
            Bundle args = new Bundle();
            if (DialogObject.isEncryptedDialog(result.dialog)) {
                args.putInt("enc_id", DialogObject.getEncryptedChatId(result.dialog));
            } else if (result.dialog > 0) {
                args.putLong("user_id", result.dialog);
            } else {
                args.putLong("chat_id", -result.dialog);
            }
            args.putInt("message_id", result.mid);
            presentFragment(new ChatActivity(args));
        });
        return row;
    }

    private static TextView line(Context context, String text, int size, int color, boolean bold, int lines) {
        TextView view = new TextView(context);
        view.setText(text);
        view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
        view.setTextColor(Theme.getColor(color));
        view.setTypeface(bold ? AndroidUtilities.bold() : Typeface.DEFAULT);
        view.setMaxLines(lines);
        view.setEllipsize(TextUtils.TruncateAt.END);
        return view;
    }
}
