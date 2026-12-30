package org.astragram;

import android.content.Intent;
import android.net.Uri;

import org.telegram.messenger.FileLog;
import org.telegram.messenger.R;
import org.telegram.ui.ActionBar.BaseFragment;

import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.Map;

/** The plugins, their store and a plugin's page. */
public class AstraPluginPages {
    private static final int REQUEST_FILE = 7311;

    private static String named(AstraPlugins.Info info) {
        return "«" + info.title() + "»" + (info.get("author").isEmpty() ? "" : " (" + info.get("author") + ")");
    }

    private static void installDone(BaseFragment from, AstraPlugins.Info info) {
        if (info == null) {
            AstraUI.message(from.getParentActivity(), AstraStrings.plugins(), AstraStrings.pluginsInvalid());
        } else if (info.error != null) {
            AstraUI.message(from.getParentActivity(), info.title(), info.error);
        } else {
            AstraUI.done(from, AstraStrings.pluginsInstalledDone());
        }
    }

    /** A plugin is code that sees messages: it is installed after a clear yes. */
    private static void askAndInstall(BaseFragment from, String source) {
        AstraPlugins.Info info = source == null ? null : AstraPlugins.info(source);
        if (info == null) {
            AstraUI.message(from.getParentActivity(), AstraStrings.plugins(), source == null || source.trim().isEmpty()
                ? AstraStrings.t("Буфер обмена пуст. Скопируйте код плагина.", "The clipboard is empty. Copy the plugin's code.")
                : source.contains("@id") ? AstraStrings.pluginsInvalid() : AstraStrings.pluginsNoHeader());
            return;
        }
        String warning = AstraStrings.pluginInstallWarning();
        AstraPlugins.Info existing = AstraPlugins.installed(info.id);
        if (existing != null) {
            boolean sameAuthor = existing.get("author").equals(info.get("author"));
            warning = AstraStrings.t("Этот плагин заменит установленный " + named(existing) + " на " + named(info) + "." + (sameAuthor ? "" : " Автор другой: данные старого плагина будут удалены."),
                "This plugin replaces the installed " + named(existing) + " with " + named(info) + "." + (sameAuthor ? "" : " The author is different: what the old plugin kept is deleted.")) + "\n\n" + warning;
        }
        AstraUI.confirm(from.getParentActivity(), AstraStrings.pluginInstallTitle(), warning, AstraStrings.pluginInstallConfirm(), false, () ->
            AstraPlugins.install(source, true, result -> installDone(from, result)));
    }

    public static class Installed extends AstraPage {
        @Override
        protected CharSequence getTitle() {
            return AstraStrings.plugins();
        }

        @Override
        protected void rows() {
            button(R.drawable.msg_addbot, AstraStrings.pluginStore(), "" + AstraPluginStore.current().items.size(), () -> presentFragment(new Store()));
            button(R.drawable.msg_openin, AstraStrings.pluginsInstall(), "", () -> {
                try {
                    startActivityForResult(new Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), REQUEST_FILE);
                } catch (Throwable e) {
                    FileLog.e(e);
                }
            });
            button(R.drawable.msg_copy, AstraStrings.pluginsInstallFromClipboard(), "", () -> askAndInstall(this, AstraClipboard.read()));
            footer(AstraStrings.pluginsFooter());
            ArrayList<AstraPlugins.Info> plugins = AstraPlugins.all();
            if (plugins.isEmpty()) {
                footer(AstraStrings.pluginsEmpty());
            }
            for (AstraPlugins.Info info : plugins) {
                check(info.title() + " " + info.get("version"), info.enabled, () -> AstraPlugins.setEnabled(info.id, !info.enabled));
                button(AstraStrings.pluginsDelete(), () -> AstraUI.confirm(getParentActivity(), info.title(), AstraStrings.t("Удалить плагин и всё, что он хранит?", "Delete the plugin and what it keeps?"), AstraStrings.pluginsDelete(), true, () -> AstraPlugins.remove(info.id))).red();
                footer((info.get("author").isEmpty() ? "" : AstraStrings.pluginStoreAuthor() + ": " + info.get("author") + "\n")
                    + (info.description().isEmpty() ? "" : info.description() + "\n")
                    + (AstraPluginStore.isVerified(info) ? AstraStrings.pluginVerified() : AstraStrings.pluginNotVerified())
                    + (info.error == null ? "" : "\n" + info.error));
            }
        }

        @Override
        public void onActivityResultFragment(int requestCode, int resultCode, Intent data) {
            if (requestCode != REQUEST_FILE || data == null || data.getData() == null) {
                return;
            }
            Uri uri = data.getData();
            String source = "";
            try (InputStream input = getParentActivity().getContentResolver().openInputStream(uri)) {
                byte[] buffer = new byte[1024 * 1024];
                int size = 0;
                int read;
                while (size < buffer.length && (read = input.read(buffer, size, buffer.length - size)) > 0) {
                    size += read;
                }
                source = new String(buffer, 0, size, java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable e) {
                FileLog.e(e);
            }
            askAndInstall(this, source.isEmpty() ? " " : source);
        }
    }

    static class Store extends AstraPage {
        private boolean offline;

        @Override
        public boolean onFragmentCreate() {
            AstraPluginStore.refresh(true, ok -> {
                offline = !ok;
                update();
            });
            return super.onFragmentCreate();
        }

        @Override
        protected CharSequence getTitle() {
            return AstraStrings.pluginStore();
        }

        @Override
        protected void rows() {
            footer(offline ? AstraStrings.pluginStoreOffline() : AstraStrings.pluginStoreIntro());
            AstraPluginStore.Catalog catalog = AstraPluginStore.current();
            for (Map.Entry<String, String> category : catalog.categories.entrySet()) {
                boolean any = false;
                for (AstraPluginStore.Item item : catalog.items) {
                    if (!item.category.equals(category.getKey())) {
                        continue;
                    }
                    if (!any) {
                        header(category.getValue());
                        any = true;
                    }
                    AstraPlugins.Info installed = AstraPlugins.installed(item.info.id);
                    String state = installed == null ? "" : installed.hash.equals(item.info.hash) ? AstraStrings.pluginStoreInstalled()
                        : installed.get("author").equals(item.info.get("author")) ? AstraStrings.pluginStoreUpdateAvailable() : "";
                    button(item.info.title(), state, () -> presentFragment(new Details(item.info.id)));
                    footer(item.info.description());
                }
            }
        }
    }

    static class Details extends AstraPage {
        private final String id;

        Details(String id) {
            this.id = id;
        }

        @Override
        protected CharSequence getTitle() {
            AstraPluginStore.Item item = AstraPluginStore.item(id);
            return item == null ? AstraStrings.pluginStore() : item.info.title();
        }

        private static String permission(String permission, boolean allowed) {
            switch (permission) {
                case "commands": return allowed ? AstraStrings.t("Видит текст своих команд", "Sees the text of its own commands") : AstraStrings.t("Не добавляет команд", "Adds no commands");
                case "outgoing": return allowed ? AstraStrings.t("Видит и может менять сообщения, которые вы отправляете", "Sees and can change the messages you send") : AstraStrings.t("Не видит обычные сообщения, которые вы отправляете", "Does not see the ordinary messages you send");
                default: return allowed ? AstraStrings.t("Видит чужие сообщения в открытых чатах и может их скрывать", "Sees other people's messages in open chats and can hide them") : AstraStrings.t("Не видит чужие сообщения", "Does not see other people's messages");
            }
        }

        private void install(AstraPluginStore.Item item) {
            AstraPlugins.Info installed = AstraPlugins.installed(id);
            StringBuilder text = new StringBuilder();
            if (installed != null && !installed.get("author").equals(item.info.get("author"))) {
                text.append(AstraStrings.t("Плагин из магазина заменит установленный из файла " + named(installed) + ". Данные старого плагина будут удалены.", "The store's plugin replaces " + named(installed) + ", installed from a file. What the old plugin kept is deleted.")).append("\n\n");
            }
            text.append(AstraStrings.t("Этот плагин:", "This plugin:"));
            for (String permission : item.info.permissions()) {
                text.append("\n• ").append(permission(permission, true));
            }
            text.append("\n\n").append(AstraStrings.t("Выхода в интернет у него нет.", "It cannot go online."));
            AstraUI.confirm(getParentActivity(), AstraStrings.pluginInstallTitle(), text, AstraStrings.pluginInstallConfirm(), false, () ->
                AstraPlugins.install(item.source, true, result -> installDone(this, result)));
        }

        @Override
        protected void rows() {
            AstraPluginStore.Item item = AstraPluginStore.item(id);
            if (item == null) {
                footer(AstraStrings.pluginStoreGone());
                return;
            }
            footer(item.info.description());
            AstraPlugins.Info installed = AstraPlugins.installed(id);
            boolean current = installed != null && installed.hash.equals(item.info.hash);
            if (installed == null) {
                button(R.drawable.msg_download, AstraStrings.pluginInstallConfirm(), "", () -> install(item)).accent();
            } else if (!current) {
                button(R.drawable.msg_download, AstraStrings.t("Обновить до ", "Update to ") + item.info.get("version"), "", () -> install(item)).accent();
            }
            if (installed != null) {
                check(AstraStrings.pluginStoreEnabled(), installed.enabled, () -> AstraPlugins.setEnabled(id, !installed.enabled));
                button(AstraStrings.pluginsDelete(), () -> AstraPlugins.remove(id)).red();
            }
            footer(installed == null ? null : installed.error);
            HashSet<String> permissions = item.info.permissions();
            header(AstraStrings.pluginStoreUsage());
            for (String line : item.usage) {
                button(line, () -> AstraUI.copy(this, line.split(" ")[0]));
            }
            footer(permissions.contains("commands")
                ? AstraStrings.t("Поставьте точку в начале сообщения и выберите команду из списка. Сама команда в чат не попадёт, уйдёт только её результат, если он есть.", "Type a dot at the start of a message and pick a command from the list. The command itself is not sent, only its result, if it has one.")
                : AstraStrings.t("Команд нет, плагин работает сам, пока включён.", "There are no commands; the plugin works by itself while it is on."));
            header(AstraStrings.pluginStoreAccess());
            for (String permission : new String[]{"commands", "outgoing", "incoming"}) {
                button(permissions.contains(permission) ? R.drawable.msg_view_file : R.drawable.msg_block2, permission(permission, permissions.contains(permission)), "", null);
            }
            button(R.drawable.msg_block2, AstraStrings.pluginStoreNoNetwork(), "", null);
            footer(AstraStrings.pluginStoreAccessFooter());
            button(AstraStrings.pluginStoreVersion(), item.info.get("version"), null);
            button(AstraStrings.pluginStoreAuthor(), item.info.get("author"), null);
            button(AstraStrings.pluginStoreSource(), () -> AstraUI.showText(this, item.info.title(), item.source));
            footer(null);
        }
    }
}
