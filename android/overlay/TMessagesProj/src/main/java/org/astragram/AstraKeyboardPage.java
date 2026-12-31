package org.astragram;

import static org.telegram.messenger.AndroidUtilities.dp;

import android.content.Context;
import android.util.TypedValue;
import android.view.Gravity;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.TextView;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.Theme;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.UItem;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;

/** "Keyboards": the keyboard on or off, its languages, the themes, and more of them from the store or a link. */
class AstraKeyboardPage extends AstraPage {
    private ArrayList<AstraKeyboardTheme> store;
    private final HashMap<String, Card> cards = new HashMap<>();

    @Override
    protected CharSequence getTitle() {
        return AstraStrings.keyboardLook();
    }

    static String value() {
        return AstraConfig.customKeyboard ? AstraKeyboardTheme.current().name : AstraStrings.t("Системная", "System");
    }

    @Override
    public boolean onFragmentCreate() {
        AstraHttp.get(AstraKeyboardTheme.STORE, null, (code, body) -> {
            store = code == 200 ? AstraKeyboardTheme.parseFile(body) : new ArrayList<>();
            update();
        });
        return super.onFragmentCreate();
    }

    private void use(AstraKeyboardTheme theme) {
        AstraConfig.keyboardThemeId = theme.id;
        AstraConfig.customKeyboard = true;
        AstraConfig.save();
        update();
    }

    @Override
    protected void rows() {
        flag(AstraStrings.t("Клавиатура AstraGram в чатах", "AstraGram Keyboard in Chats"), "customKeyboard");
        footer(AstraStrings.t("Своя клавиатура с темами в поле сообщения. Глобус меняет язык, удержание глобуса открывает обычную клавиатуру телефона. Удержание буквы открывает другие: е → ё.", "A themed keyboard of its own in the message field. The globe switches the language; hold it for the phone's keyboard. Hold a letter for its other forms: e → é."));
        flag(AstraStrings.t("Подсказки (T9)", "Predictive Text (T9)"), "keyboardSuggestions");
        footer(AstraStrings.t("Строка подсказок слов над клавишами. Слова подбираются на телефоне и никуда не отправляются.", "A strip of word suggestions above the keys. The words are picked on the phone and sent nowhere."));
        header(AstraStrings.t("Языки", "Languages"));
        StringBuilder chosen = new StringBuilder();
        for (String id : AstraConfig.keyboardLanguages) {
            chosen.append(chosen.length() == 0 ? "" : ", ").append(AstraKeyboardData.language(id).name);
        }
        button(AstraStrings.t("Выбранные", "Chosen"), chosen, () -> presentFragment(new Languages()));
        footer(AstraStrings.t("Глобус переключает их по очереди.", "The globe cycles through them."));

        header(AstraStrings.t("Мои темы", "My Themes"));
        HashSet<String> have = new HashSet<>();
        for (AstraKeyboardTheme theme : AstraKeyboardTheme.all()) {
            have.add(theme.id);
            card(theme, true);
        }
        items.add(UItem.asShadow(null));

        header(AstraStrings.t("Магазин", "Store"));
        button(R.drawable.msg_link2, AstraStrings.t("Добавить по ссылке", "Add from Link"), "", this::addFromLink);
        int count = 0;
        for (int i = 0; store != null && i < store.size(); i++) {
            if (!have.contains(store.get(i).id)) {
                card(store.get(i), false);
                count++;
            }
        }
        footer(store == null ? AstraStrings.t("Загрузка…", "Loading…")
            : store.isEmpty() ? AstraStrings.t("Магазин сейчас недоступен. Тему можно добавить по ссылке на её файл.", "The store is unavailable right now. A theme can be added from a link to its file.")
            : count == 0 ? AstraStrings.t("Все темы из магазина уже у вас.", "You have every theme from the store.")
            : AstraStrings.t("Новые темы появляются здесь без обновления приложения.", "New themes show up here without an app update."));
    }

    private void card(AstraKeyboardTheme theme, boolean installed) {
        Card card = cards.get(theme.id);
        if (card == null) {
            cards.put(theme.id, card = new Card(getContext(), theme));
        }
        card.update(installed);
        items.add(UItem.asCustom(("card" + theme.id).hashCode() & 0x0fffffff, card));
    }

    @Override
    public void clearViews() {
        cards.clear();
        super.clearViews();
    }

    private void addFromLink() {
        String copied = AstraClipboard.read();
        copied = copied == null ? "" : copied.trim();
        AstraUI.input(getContext(), AstraStrings.t("Тема по ссылке", "Theme from Link"), AstraStrings.t("Ссылка на файл темы (.json): из магазина, с сайта или от друга.", "A link to a theme file (.json): from the store, a site or a friend."), "https://…", copied.startsWith("http") && copied.length() < 2048 && copied.indexOf('\n') < 0 ? copied : "", text -> {
            String link = text.trim().replaceFirst("^(?i:http)://", "https://");
            if (!link.startsWith("https://")) {
                AstraUI.toast(this, AstraStrings.t("Нужна ссылка, которая начинается с https://", "The link has to start with https://"));
                return;
            }
            AstraHttp.get(link, null, (code, body) -> {
                ArrayList<AstraKeyboardTheme> themes = code == 200 ? AstraKeyboardTheme.parseFile(body) : new ArrayList<>();
                if (themes.isEmpty()) {
                    AstraUI.toast(this, AstraStrings.t("По этой ссылке нет темы клавиатуры.", "There is no keyboard theme at this link."));
                    return;
                }
                for (AstraKeyboardTheme theme : themes) {
                    AstraKeyboardTheme.install(theme);
                    cards.remove(theme.id);
                }
                use(themes.get(0));
            });
        });
    }

    /** The languages, in the order they were chosen. */
    private static class Languages extends AstraPage {
        @Override
        protected CharSequence getTitle() {
            return AstraStrings.t("Языки клавиатуры", "Keyboard Languages");
        }

        @Override
        protected void rows() {
            for (AstraKeyboardData language : AstraKeyboardData.ALL) {
                int place = AstraConfig.keyboardLanguages.indexOf(language.id);
                UItem row = check(language.name, place >= 0, () -> {
                    ArrayList<String> list = new ArrayList<>(AstraConfig.keyboardLanguages);
                    if (!list.remove(language.id)) {
                        list.add(language.id);
                    }
                    if (list.isEmpty()) {
                        AstraUI.toast(this, AstraStrings.t("Хотя бы один язык остаётся.", "At least one language stays."));
                        return;
                    }
                    AstraConfig.keyboardLanguages = list;
                    AstraConfig.save();
                });
                if (place >= 0) {
                    row.text = (place + 1) + ". " + language.name;
                }
            }
            footer(AstraStrings.t("Глобус переключает языки в том порядке, в котором вы их включили.", "The globe goes through the languages in the order you turned them on."));
        }
    }

    /** A theme: its keyboard drawn for real, its name and author, and a button. */
    private class Card extends FrameLayout {
        private final AstraKeyboardTheme theme;
        private final TextView action;
        private final ImageView remove;
        private boolean installed;

        Card(Context context, AstraKeyboardTheme theme) {
            super(context);
            this.theme = theme;
            AstraKeyboardView picture = new AstraKeyboardView(context, theme, null);
            addView(picture, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 190, Gravity.TOP, 14, 10, 14, 0));

            TextView name = text(context, 16, Theme.key_windowBackgroundWhiteBlackText);
            name.setTypeface(AndroidUtilities.bold());
            name.setText(theme.name);
            addView(name, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 22, Gravity.TOP, 18, 208, 170, 0));
            TextView author = text(context, 13, Theme.key_windowBackgroundWhiteGrayText2);
            author.setText(theme.author.isEmpty() ? "" : AstraStrings.t("от ", "by ") + theme.author);
            addView(author, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, 18, Gravity.TOP, 18, 230, 170, 12));

            action = new TextView(context);
            action.setGravity(Gravity.CENTER);
            action.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 14);
            action.setTypeface(AndroidUtilities.bold());
            action.setPadding(dp(16), 0, dp(16), 0);
            action.setOnClickListener(v -> {
                if (!installed) {
                    AstraKeyboardTheme.install(theme);
                }
                use(theme);
            });
            addView(action, LayoutHelper.createFrame(LayoutHelper.WRAP_CONTENT, 34, Gravity.TOP | Gravity.RIGHT, 0, 211, 14, 0));

            remove = new ImageView(context);
            remove.setScaleType(ImageView.ScaleType.CENTER);
            remove.setImageResource(R.drawable.msg_delete);
            remove.setColorFilter(Theme.getColor(Theme.key_windowBackgroundWhiteGrayIcon, getResourceProvider()));
            remove.setContentDescription(AstraStrings.t("Удалить тему", "Remove Theme"));
            remove.setOnClickListener(v -> {
                AstraKeyboardTheme.remove(theme.id);
                if (theme.id.equals(AstraConfig.keyboardThemeId)) {
                    AstraConfig.keyboardThemeId = AstraKeyboardTheme.builtIn().get(0).id;
                    AstraConfig.save();
                }
                AstraKeyboardPage.this.update();
            });
            addView(remove, LayoutHelper.createFrame(40, 40, Gravity.TOP | Gravity.RIGHT, 0, 208, 122, 0));
        }

        private TextView text(Context context, int size, int color) {
            TextView view = new TextView(context);
            view.setTextSize(TypedValue.COMPLEX_UNIT_DIP, size);
            view.setTextColor(Theme.getColor(color, getResourceProvider()));
            view.setSingleLine();
            return view;
        }

        void update(boolean installed) {
            this.installed = installed;
            boolean current = installed && AstraConfig.customKeyboard && theme.id.equals(AstraConfig.keyboardThemeId);
            action.setText(current ? AstraStrings.t("Выбрана", "In Use") : installed ? AstraStrings.t("Выбрать", "Use") : AstraStrings.t("Установить", "Install"));
            int accent = Theme.getColor(Theme.key_featuredStickers_addButton, getResourceProvider());
            action.setTextColor(current ? accent : Theme.getColor(Theme.key_featuredStickers_buttonText, getResourceProvider()));
            action.setBackground(Theme.createSimpleSelectorRoundRectDrawable(dp(17), current ? Theme.multAlpha(accent, .12f) : accent, Theme.multAlpha(accent, .3f)));
            action.setEnabled(!current);
            remove.setVisibility(installed && !AstraKeyboardTheme.isBuiltIn(theme.id) ? VISIBLE : GONE);
        }
    }
}
