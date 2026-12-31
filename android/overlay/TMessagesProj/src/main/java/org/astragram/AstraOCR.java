package org.astragram;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;

import com.googlecode.tesseract.android.TessBaseAPI;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;

import java.io.File;

/**
 * The text of a photo, read on this device. Google's reader knows no Cyrillic, so this is Tesseract; its
 * language files (Russian, Ukrainian and English) are downloaded the first time.
 */
public class AstraOCR {
    private static final String SOURCE = "https://github.com/tesseract-ocr/tessdata/raw/3.04.00/";
    private static final String[] LANGUAGES = {"rus", "eng", "ukr"};

    public static void recognize(File file, AstraAI.Callback callback) {
        if (file == null) {
            callback.run(null, AstraStrings.t("Не удалось загрузить файл", "The file could not be downloaded"));
            return;
        }
        File root = new File(ApplicationLoader.getFilesDirFixed(), "astragram_ocr");
        File data = new File(root, "tessdata");
        data.mkdirs();
        for (String language : LANGUAGES) {
            File target = new File(data, language + ".traineddata");
            if (!target.exists()) {
                AstraHttp.download(SOURCE + language + ".traineddata", target, null, loaded -> {
                    if (loaded == null && language.equals("ukr")) {
                        read(root, file, callback);
                    } else if (loaded == null) {
                        callback.run(null, AstraStrings.t("Не удалось загрузить словарь для распознавания. Нужен интернет, это делается один раз.", "The recognition data could not be downloaded. It needs the internet, once."));
                    } else {
                        recognize(file, callback);
                    }
                });
                return;
            }
        }
        read(root, file, callback);
    }

    private static void read(File root, File file, AstraAI.Callback callback) {
        AstraHttp.executor.execute(() -> {
            StringBuilder languages = new StringBuilder();
            for (String language : LANGUAGES) {
                if (new File(root, "tessdata/" + language + ".traineddata").exists()) {
                    languages.append(languages.length() == 0 ? "" : "+").append(language);
                }
            }
            String text = null;
            TessBaseAPI api = new TessBaseAPI();
            try {
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inPreferredConfig = Bitmap.Config.ARGB_8888;
                Bitmap bitmap = BitmapFactory.decodeFile(file.getPath(), options);
                if (bitmap != null && api.init(root.getPath(), languages.toString())) {
                    api.setImage(bitmap);
                    text = api.getUTF8Text().trim();
                }
            } catch (Throwable e) {
                FileLog.e(e);
            } finally {
                api.end();
            }
            final String result = text;
            AndroidUtilities.runOnUIThread(() -> {
                if (result == null || result.isEmpty()) {
                    callback.run(null, AstraStrings.t("Текст на фото не найден", "No text was found in the photo"));
                } else {
                    callback.run(result, null);
                }
            });
        });
    }
}
