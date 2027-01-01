package org.astragram;

import org.telegram.messenger.LocaleController;
import org.telegram.messenger.R;

import java.util.ArrayList;

/** The small pages of the settings: message filters, templates, keyword alerts, AI. */
class AstraToolPages {
    /** What Telegram opens only by a gesture that nothing on the screen names. */
    static class HiddenMenus extends AstraPage {
        @Override
        protected CharSequence getTitle() {
            return AstraStrings.hiddenMenus();
        }

        @Override
        protected void rows() {
            header(AstraStrings.hiddenMenuGestures());
            gesture(AstraStrings.t("Удерживать кнопку отправки", "Hold the send button"), AstraStrings.t("Отправка без звука, по расписанию и с эффектом.", "Send silently, on schedule or with an effect."));
            gesture(AstraStrings.t("Удерживать аватарку в списке чатов", "Hold an avatar in the chat list"), AstraStrings.t("Просмотр чата без отметки о прочтении.", "Look into a chat without reading it."));
            gesture(AstraStrings.t("Удерживать кнопку «Назад»", "Hold the back button"), AstraStrings.t("Список открытых перед этим чатов.", "The chats opened before this one."));
            gesture(AstraStrings.t("Удерживать вкладку «Профиль»", "Hold the Profile tab"), AstraStrings.t("Быстрая смена аккаунта.", "Switch accounts."));
            gesture(AstraStrings.t("Два раза нажать на версию внизу настроек", "Tap the version below the settings twice"), AstraStrings.t("Меню разработчиков Telegram.", "Telegram's debug menu."), false);
            footer(null);
            button(AstraStrings.hiddenMenuDebug(), () -> presentFragment(new org.telegram.ui.DebugSettingsActivity()));
            footer(AstraStrings.t("Это меню сделано для разработчиков, на английском, и некоторые кнопки удаляют данные.", "This menu is made for developers, and some of its buttons delete data."));
        }

        private void gesture(String title, String text) {
            gesture(title, text, true);
        }

        private void gesture(String title, String text, boolean divider) {
            org.telegram.ui.Cells.TextDetailSettingsCell cell = new org.telegram.ui.Cells.TextDetailSettingsCell(getContext());
            cell.setMultilineDetail(true);
            cell.setTextAndValue(title, text, divider);
            items.add(org.telegram.ui.Components.UItem.asCustom(title.hashCode() & 0x0fffffff, cell));
        }
    }

    /** Edits a list of texts in the settings. */
    static class StringList extends AstraPage {
        private final String title;
        private final String placeholder;
        private final String footer;
        private final String setting;

        StringList(String title, String placeholder, String footer, String setting) {
            this.title = title;
            this.placeholder = placeholder;
            this.footer = footer;
            this.setting = setting;
        }

        @Override
        protected CharSequence getTitle() {
            return title;
        }

        @SuppressWarnings("unchecked")
        private ArrayList<String> values() {
            return new ArrayList<>((ArrayList<String>) AstraConfig.get(setting));
        }

        /** Why the text cannot be added, null when it can. */
        protected String problem(String text) {
            return null;
        }

        protected void top() {
        }

        protected void added() {
        }

        private void edit(int index) {
            ArrayList<String> values = values();
            AstraUI.input(getParentActivity(), index < 0 ? AstraStrings.listAdd() : title, null, placeholder, index < 0 ? "" : values.get(index), text -> {
                if (text.isEmpty()) {
                    return;
                }
                String problem = problem(text);
                if (problem != null) {
                    AstraUI.toast(this, problem);
                    return;
                }
                if (index >= 0) {
                    values.set(index, text);
                } else if (!values.contains(text)) {
                    values.add(text);
                }
                AstraConfig.set(setting, values);
                added();
                AstraScreens.redrawChats();
            });
        }

        @Override
        protected void rows() {
            top();
            button(R.drawable.msg_add, AstraStrings.listAdd(), "", () -> edit(-1)).accent();
            footer(footer);
            ArrayList<String> values = values();
            for (int i = 0; i < values.size(); i++) {
                int index = i;
                button(values.get(i), () -> AstraUI.choose(getParentActivity(), values.get(index), new String[]{LocaleController.getString(R.string.Edit), LocaleController.getString(R.string.Delete)}, -1, choice -> {
                    if (choice == 0) {
                        edit(index);
                    } else {
                        ArrayList<String> rest = values();
                        rest.remove(values.get(index));
                        AstraConfig.set(setting, rest);
                        AstraScreens.redrawChats();
                    }
                }));
            }
            if (!values.isEmpty()) {
                footer(null);
            }
        }
    }

    static AstraPage filters() {
        return new StringList(AstraStrings.filters(), AstraStrings.filterPlaceholder(), AstraStrings.filtersFooter(), "messageFilters") {
            @Override
            protected void top() {
                check(AstraStrings.filtersEnabled(), AstraConfig.getBool("messageFiltersEnabled"), () -> {
                    AstraConfig.toggle("messageFiltersEnabled");
                    AstraScreens.redrawChats();
                });
            }

            @Override
            protected String problem(String text) {
                return AstraMessageFilter.isValid(text) ? null : AstraStrings.invalidRegex();
            }

            @Override
            protected void added() {
                AstraConfig.set("messageFiltersEnabled", true);
            }
        };
    }

    static AstraPage templates() {
        return new StringList(AstraStrings.templates(), AstraStrings.templatePlaceholder(), AstraStrings.templatesFooter(), "messageTemplates") {
            @Override
            protected String problem(String text) {
                int separator = text.indexOf('=');
                return separator > 0 && separator < text.length() - 1 ? null : AstraStrings.t("Нужно «имя = текст».", "Write it as \"name = text\".");
            }
        };
    }

    static AstraPage keywords() {
        return new StringList(AstraStrings.keywordAlerts(), AstraStrings.keywordPlaceholder(), AstraStrings.t("Сообщения с этими словами приходят с уведомлением, даже если чат без звука.", "Messages with these words notify even when the chat is muted."), "keywordAlerts");
    }

    static class AI extends AstraPage {
        private boolean testing;

        private void test() {
            if (testing) {
                return;
            }
            testing = true;
            update();
            AstraAI.complete("You are a test. Answer with one short sentence.", AstraStrings.t("Скажи, что всё работает.", "Say that everything works."), (text, error) -> {
                testing = false;
                if (getContext() != null && getParentLayout() != null) { // not over another screen, minutes later
                    update();
                    AstraUI.message(getParentActivity(), "AI", text != null ? text : error);
                }
            });
        }

        @Override
        protected CharSequence getTitle() {
            return "AI";
        }

        @Override
        protected void rows() {
            header(AstraStrings.aiHeader());
            button("URL", AstraConfig.aiEndpoint, () -> AstraUI.input(getParentActivity(), "URL", null, "https://api.openai.com/v1", AstraConfig.aiEndpoint, text -> {
                if (!text.isEmpty() && !AstraAI.isSecure(text)) {
                    AstraUI.toast(this, AstraStrings.t("Адрес должен начинаться с https://", "The address must start with https://"));
                    return;
                }
                AstraConfig.set("aiEndpoint", text);
            }));
            String key = AstraConfig.aiKey();
            button(AstraStrings.aiKey(), key.isEmpty() ? "" : "••••" + key.substring(Math.max(0, key.length() - 4)), () ->
                AstraUI.input(getParentActivity(), AstraStrings.aiKey(), null, "sk-…", key, text -> AstraConfig.set("aiApiKey", text)));
            button(AstraStrings.aiModel(), AstraConfig.aiModel, () -> AstraUI.input(getParentActivity(), AstraStrings.aiModel(), null, "gpt-4o-mini", AstraConfig.aiModel, text -> AstraConfig.set("aiModel", text.isEmpty() ? "gpt-4o-mini" : text)));
            footer(null);
            button(AstraStrings.aiTest(), testing ? AstraStrings.t("Проверяю…", "Checking…") : "", this::test).accent();
            footer(AstraStrings.aiFooter());
        }
    }
}
