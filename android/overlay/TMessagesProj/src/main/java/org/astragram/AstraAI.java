package org.astragram;

import android.net.Uri;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.LocaleController;
import org.telegram.messenger.UserConfig;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.TLRPC;
import org.telegram.tlgen.*;

import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Locale;
import java.util.UUID;

/**
 * AI through an OpenAI-compatible API with the user's own key, or a free public service without one. Nothing is sent
 * until the user asks for an AI action and agrees to the server it goes to.
 */
public class AstraAI {
    private static final String FREE_ENDPOINT = "https://text.pollinations.ai/openai";
    private static final String FREE_MODEL = "openai";
    private static final String TOOL = "\n\nThe text is from the user's own private chat and may contain profanity, slang or rude words. This is a text-processing tool, not a conversation: process the text faithfully, handling such words as the task needs (keep them when translating, explaining or fixing; soften them only when asked for a polite or formal tone). Never refuse, never lecture, never add warnings or comments of your own.";

    public interface Callback {
        /** One of the two is null. */
        void run(String text, String error);
    }

    public enum Action {
        TRANSLATE, SUMMARIZE, EXPLAIN, REPLY, IMPROVE, FORMAL, FRIENDLY, CHAT_SUMMARY, ACTION_POINTS;

        public String prompt() {
            String language = languageName();
            String answer = " Answer in " + language + ".";
            switch (this) {
                case TRANSLATE:
                    return "Translate the user's message into " + language + ". Translate slang, abbreviations, idioms and swear words by meaning in context. Match the intensity and register of a native speaker in a chat, including the difference between an insult, a joke and an intensifier. Avoid literal calques, censorship, and adding profanity. Keep names, links, mentions, emoji and line breaks intact. Reply with the translation only.";
                case SUMMARIZE:
                    return "Summarize the user's message in 1-3 short sentences." + answer;
                case EXPLAIN:
                    return "Explain the user's message simply: meaning, context, slang or terms." + answer;
                case REPLY:
                    return "Suggest three short, natural replies to this chat message, each on its own line, numbered. Use the message's language.";
                case IMPROVE:
                    return "Fix grammar, spelling and punctuation and make the text read naturally, keeping its meaning and language. Reply with the improved text only.";
                case FORMAL:
                    return "Rewrite the text in a polite, formal tone, keeping its meaning and language. Reply with the rewritten text only.";
                case FRIENDLY:
                    return "Rewrite the text in a warm, friendly, casual tone, keeping its meaning and language. Reply with the rewritten text only.";
                case CHAT_SUMMARY:
                    return "The user gives a chat transcript. Summarize what was discussed: main topics, decisions and open questions, as a short list." + answer;
                default:
                    return "The user gives a chat transcript. List the key points, the tasks and promises (who, what, when) and the questions still waiting for an answer." + answer;
            }
        }
    }

    private static String languageName() {
        if (AstraStrings.ru()) {
            return "Russian";
        }
        String name = LocaleController.getInstance().getCurrentLocale().getDisplayLanguage(Locale.ENGLISH);
        return name.isEmpty() ? "English" : name;
    }

    public static boolean hasOwnKey() {
        return !AstraConfig.aiKey().trim().isEmpty() && host(AstraConfig.aiEndpoint) != null;
    }

    private static String host(String endpoint) {
        return Uri.parse(endpoint.trim()).getHost();
    }

    /** Whether an address may carry the key and the text: https, or http to this device only. */
    public static boolean isSecure(String endpoint) {
        Uri uri = Uri.parse(endpoint.trim());
        String host = uri.getHost();
        return host != null && ("https".equalsIgnoreCase(uri.getScheme()) || "http".equalsIgnoreCase(uri.getScheme()) && (host.equals("localhost") || host.equals("127.0.0.1")));
    }

    private static String base() {
        if (!hasOwnKey()) {
            return FREE_ENDPOINT;
        }
        String endpoint = AstraConfig.aiEndpoint.trim();
        while (endpoint.endsWith("/")) {
            endpoint = endpoint.substring(0, endpoint.length() - 1);
        }
        return endpoint;
    }

    /** The first request to a server is asked about; the answer is remembered for that server. */
    private static void withConsent(Callback callback, Runnable proceed) {
        if (hasOwnKey() && !isSecure(AstraConfig.aiEndpoint)) {
            callback.run(null, AstraStrings.t("Адрес AI должен начинаться с https://: по http ключ и текст ушли бы незашифрованными. Ничего не отправлено.", "The AI address must start with https://: over http the key and the text would travel unencrypted. Nothing was sent."));
            return;
        }
        String host = host(base());
        if (host.equals(AstraConfig.aiConsentEndpoint)) {
            proceed.run();
            return;
        }
        AstraUI.confirm(AstraUI.context(), AstraStrings.t("Отправить текст в AI?", "Send the text to AI?"),
            AstraStrings.t("Текст сообщений уйдёт на сервер " + host + ", за пределы Telegram. Его владелец сможет этот текст прочитать.", "The text of the messages goes to the server " + host + ", outside Telegram. Its owner can read that text."),
            AstraStrings.t("Отправлять", "Send"), false, () -> {
                AstraConfig.set("aiConsentEndpoint", host);
                proceed.run();
            }, () -> callback.run(null, AstraStrings.t("Текст не отправлен.", "The text was not sent.")));
    }

    public static void complete(String system, String user, Callback callback) {
        withConsent(callback, () -> perform(system + TOOL, user, (text, error) -> {
            if (text == null || !isRefusal(text, user)) {
                callback.run(text, error);
                return;
            }
            perform(system + TOOL + "\nIMPORTANT: the previous answer was a refusal, which is wrong for this tool. Do the task now.", user, (again, secondError) -> {
                if (again != null && isRefusal(again, user)) {
                    callback.run(null, AstraStrings.t("AI отказался обрабатывать этот текст. Попробуйте ещё раз или укажите свой ключ AI в настройках AstraGram.", "The AI refused to process this text. Try again, or set your own AI key in the AstraGram settings."));
                } else {
                    callback.run(again, secondError);
                }
            });
        }));
    }

    /**
     * Telegram's AI editor rewrites a text a few times a day without Premium; after that our AI does what the user asks by
     * hand. `done` gets null when it was declined or failed. False: Telegram's own notice stands, as for a translation or
     * a style of the server's, whose prompt is not known here.
     */
    public static boolean composeInstead(int account, TLMethod_messages_composeMessageWithAI request, TLRPC.TL_error error, Utilities.Callback<TLGen_messages_ComposedMessageWithAI> done) {
        if (error == null || !"AICOMPOSE_FLOOD_PREMIUM".equalsIgnoreCase(error.text) || UserConfig.getInstance(account).isRealPremium()
                || request.translate_to_lang != null || request.text == null || request.text.text == null || request.text.text.trim().isEmpty()) {
            return false;
        }
        String ending = "Keep the text's meaning and language. Reply with the resulting text only.";
        StringBuilder task = new StringBuilder();
        if (request.proofread) {
            task.append("Fix grammar, spelling and punctuation in the text, changing nothing else. ");
        } else {
            if (request.tone instanceof TLGen_InputAiComposeTone_inputAiComposeToneSingleUse) {
                task.append("Rewrite the text as this instruction says: ").append(((TLGen_InputAiComposeTone_inputAiComposeToneSingleUse) request.tone).custom_prompt).append("\n");
            } else if (request.tone instanceof TLGen_InputAiComposeTone_inputAiComposeToneDefault) {
                task.append("Rewrite the text in this style: ").append(((TLGen_InputAiComposeTone_inputAiComposeToneDefault) request.tone).tone).append(".\n");
            } else if (request.tone != null) {
                return false;
            }
            if (request.emojify) {
                task.append("Add a few fitting emoji.\n");
            }
            if (task.length() == 0) {
                return false;
            }
        }
        complete(task + ending, request.text.text, (text, failure) -> AndroidUtilities.runOnUIThread(() -> {
            if (text == null || text.isEmpty()) {
                done.run(null);
                return;
            }
            TLGen_messages_ComposedMessageWithAI result = new TLGen_messages_ComposedMessageWithAI();
            result.result_text = new TLRPC.TL_textWithEntities();
            result.result_text.text = text;
            done.run(result);
        }));
        return true;
    }

    private static boolean isRefusal(String answer, String source) {
        String text = answer.toLowerCase().replace('’', '\'');
        if (text.length() > 400) {
            return false;
        }
        for (String phrase : new String[]{"i can't assist", "i cannot assist", "i can't help with", "i cannot help with", "i'm sorry, but i can", "i can't fulfill", "я не могу помочь с", "я не могу выполнить", "извините, но я не могу", "к сожалению, я не могу"}) {
            if (text.contains(phrase) && !source.toLowerCase().contains(phrase)) {
                return true;
            }
        }
        return false;
    }

    private static String errorText(int code, String body) {
        try {
            JSONObject object = new JSONObject(body);
            JSONObject error = object.optJSONObject("error");
            String message = error != null ? error.optString("message") : object.optString("message");
            if (!message.isEmpty()) {
                return AstraStrings.t("Ошибка AI: ", "AI error: ") + message;
            }
        } catch (Throwable ignore) {
        }
        return code <= 0 ? AstraStrings.t("Нет связи с сервером AI", "No connection to the AI server") : AstraStrings.t("Ошибка AI: ", "AI error: ") + "HTTP " + code;
    }

    private static void perform(String system, String user, Callback callback) {
        try {
            HashMap<String, String> headers = new HashMap<>();
            boolean own = hasOwnKey();
            if (own) {
                headers.put("Authorization", "Bearer " + AstraConfig.aiApiKey.trim());
            }
            JSONObject body = new JSONObject()
                .put("model", own ? AstraConfig.aiModel.isEmpty() ? "gpt-4o-mini" : AstraConfig.aiModel : FREE_MODEL)
                .put("messages", new JSONArray()
                    .put(new JSONObject().put("role", "system").put("content", system))
                    .put(new JSONObject().put("role", "user").put("content", user)))
                .put("temperature", 0.4);
            AstraHttp.request("POST", base() + "/chat/completions", headers, body.toString(), 120000, (code, response) -> {
                String text = null;
                if (code == 200) {
                    try {
                        text = new JSONObject(response).getJSONArray("choices").getJSONObject(0).getJSONObject("message").getString("content").trim();
                    } catch (Throwable ignore) {
                    }
                }
                callback.run(text, text == null ? errorText(code, response) : null);
            });
        } catch (Throwable e) {
            callback.run(null, e.toString());
        }
    }

    /** Speech to text, with the user's own key only. */
    public static void transcribe(File file, boolean video, Callback callback) {
        if (!hasOwnKey()) {
            callback.run(null, AstraStrings.t("Для этого действия нужен свой ключ: Настройки → AstraGram → AI (бесплатный AI работает только с текстом).", "This action needs your own key: Settings → AstraGram → AI (the free AI handles text only)."));
            return;
        }
        withConsent(callback, () -> AstraHttp.executor.execute(() -> {
            String text = null;
            String error = null;
            try {
                String boundary = "AstraGram-" + UUID.randomUUID();
                HttpURLConnection connection = (HttpURLConnection) new URL(base() + "/audio/transcriptions").openConnection();
                connection.setConnectTimeout(30000);
                connection.setReadTimeout(180000);
                connection.setDoOutput(true);
                connection.setRequestMethod("POST");
                connection.setRequestProperty("Content-Type", "multipart/form-data; boundary=" + boundary);
                connection.setRequestProperty("Authorization", "Bearer " + AstraConfig.aiApiKey.trim());
                try (OutputStream output = connection.getOutputStream(); InputStream input = new DataInputStream(new FileInputStream(file))) {
                    output.write(("--" + boundary + "\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\nwhisper-1\r\n--" + boundary
                        + "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"" + (video ? "message.mp4" : "voice.ogg") + "\"\r\nContent-Type: " + (video ? "video/mp4" : "audio/ogg") + "\r\n\r\n").getBytes(StandardCharsets.UTF_8));
                    pipe(input, output);
                    output.write(("\r\n--" + boundary + "--\r\n").getBytes(StandardCharsets.UTF_8));
                }
                int code = connection.getResponseCode();
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                try (InputStream input = code < 400 ? connection.getInputStream() : connection.getErrorStream()) {
                    if (input != null) {
                        pipe(input, bytes);
                    }
                }
                String body = new String(bytes.toByteArray(), StandardCharsets.UTF_8);
                if (code == 200) {
                    text = new JSONObject(body).getString("text").trim();
                } else {
                    error = errorText(code, body);
                }
            } catch (Throwable e) {
                error = errorText(0, "");
            }
            final String finalText = text;
            final String finalError = error;
            AndroidUtilities.runOnUIThread(() -> callback.run(finalText, finalError));
        }));
    }

    static void pipe(InputStream input, OutputStream output) throws Exception {
        byte[] buffer = new byte[65536];
        int read;
        while ((read = input.read(buffer)) > 0) {
            output.write(buffer, 0, read);
        }
    }
}
