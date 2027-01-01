package org.astragram;

import android.util.LongSparseArray;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLoader;
import org.telegram.messenger.FileLog;
import org.telegram.messenger.MessageObject;
import org.telegram.messenger.Utilities;
import org.telegram.tgnet.ConnectionsManager;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.tlgen.*;
import org.telegram.ui.Stars.StarsController;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.zip.GZIPInputStream;
import java.util.zip.GZIPOutputStream;

/**
 * Telegram's gifts as AstraGram shows them: with the seasonal ones Telegram dropped from its catalog, a name for each,
 * and an upgraded look for all of them (Telegram's own variants, or the gift's animation in other colours). Copies are
 * made: Telegram's own screens keep Telegram's objects. The colours must be the iPhone app's: only their names travel.
 */
public class AstraGiftCatalog {
    private static final Object[] DROPPED = {
        5992502615223568003L, "Bear Zombie", 6046178578163303744L, "Bear Terrorist", 5974210632977745012L, "Football Bear", 6026193266406327981L, "May Bear",
        5969796561943660080L, "Easter Bear", 5935895822435615975L, "Clown Bear", 5893356958802511476L, "Irish Bear", 5866352046986232958L, "Pink Bear",
        5800655655995968830L, "Polar Bear", 5801108895304779062L, "I love you", 5956217000635139069L, "New Year's Bear", 5922558454332916696L, "Christmas Tree"
    };
    private static final Object[] UNNAMED = {
        5933770397739647689L, "Roses", 5834918435477259676L, "Sandcastle", 5773791997064119815L, "Easter Cake", 5807641025165919973L, "1 May",
        5830323722413671504L, "Red Star", 5832325860073407546L, "Dove of Peace", 5897607679345427347L, "Ice Cream Scoops", 5832371318007268701L, "Coconut",
        5776227780391864916L, "Coffin", 5884080014126745057L, "Case", 5775955135867913556L, "Gravestone", 6003477390536213997L, "Durov's Figurine",
        6001229799790478558L, "Durov's Boots", 6001425315291727333L, "Durov's Coat"
    };
    private static final String[] BY_EMOJI = {"🧸", "Teddy Bear", "💝", "Love Heart", "🎁", "Gift Box", "🌹", "Red Rose", "🎂", "Birthday Cake", "💐", "Bouquet",
        "🚀", "Rocket", "🍾", "Champagne", "🏆", "Trophy", "💍", "Diamond Ring", "💎", "Gem"};

    /** Permille, hue, saturation, gamma (above 1 darker), whether the greys are coloured too. */
    private static final String[] MODELS = {"Classic", "Rose", "Aqua", "Lime", "Sunset", "Sapphire", "Emerald", "Ruby", "Amethyst", "Silver", "Gold", "Onyx"};
    private static final double[][] COLORS = {
        {200, 0, 0, 0, 0}, {120, 0.92, 0.7, 0.8, 0}, {120, 0.50, 0.7, 0.9, 0}, {110, 0.25, 0.75, 0.9, 0}, {100, 0.05, 0.9, 0.95, 0}, {90, 0.60, 0.8, 1, 0},
        {80, 0.40, 0.75, 1, 0}, {70, 0.98, 0.85, 1, 0}, {50, 0.76, 0.65, 1, 0}, {30, 0.60, 0.08, 0.8, 1}, {20, 0.125, 0.9, 0.75, 1}, {10, 0.70, 0.12, 1.9, 1}
    };

    private static final LongSparseArray<TL_stars.StarGift>[] caches = new LongSparseArray[org.telegram.messenger.UserConfig.MAX_ACCOUNT_COUNT];
    private static final int[] sizes = new int[org.telegram.messenger.UserConfig.MAX_ACCOUNT_COUNT];
    /** The upgrade variants by account and gift. */
    private static final HashMap<String, ArrayList<TLGen_StarGiftAttribute>> attributes = new HashMap<>();
    private static final HashMap<String, ArrayList<Attributes>> waiting = new HashMap<>();
    private static final HashMap<String, Long> failed = new HashMap<>();

    public interface Attributes {
        /** Empty when they could not be loaded. */
        void run(ArrayList<TLGen_StarGiftAttribute> list);
    }

    /** Null until Telegram's catalog has loaded; the catalog's gifts first, then the dropped ones. */
    static ArrayList<TL_stars.StarGift> gifts(int account) {
        StarsController controller = StarsController.getInstance(account);
        controller.loadStarGifts();
        ArrayList<TL_stars.StarGift> source = controller.gifts;
        if (AstraStudio.isStudio(account)) {
            source = new ArrayList<>();
        } else if (source == null || source.isEmpty()) {
            return null;
        }
        // Messages with a gift's card ask from other threads than the main one.
        synchronized (caches) {
            return gifts(account, source);
        }
    }

    private static ArrayList<TL_stars.StarGift> gifts(int account, ArrayList<TL_stars.StarGift> source) {
        if (caches[account] == null || sizes[account] != source.size()) {
            caches[account] = new LongSparseArray<>();
            sizes[account] = source.size();
        }
        ArrayList<TL_stars.StarGift> result = new ArrayList<>();
        HashSet<Long> ids = new HashSet<>();
        for (TL_stars.StarGift gift : new ArrayList<>(source)) {
            if (gift instanceof TL_stars.TL_starGift && gift.sticker != null && ids.add(gift.id)) {
                TL_stars.StarGift known = caches[account].get(gift.id);
                if (known == null) {
                    caches[account].put(gift.id, known = named(gift));
                }
                result.add(known);
            }
        }
        for (int i = 0; i < DROPPED.length; i += 2) {
            long id = (Long) DROPPED[i];
            if (ids.add(id)) {
                TL_stars.StarGift known = caches[account].get(id);
                if (known == null) {
                    known = new TL_stars.TL_starGift();
                    known.id = id;
                    known.title = (String) DROPPED[i + 1];
                    known.stars = 50;
                    known.sticker = document(account, id, "gifts/AstraGift" + id + ".tgs", null);
                    caches[account].put(id, known);
                }
                result.add(known);
            }
        }
        return result;
    }

    static TL_stars.StarGift gift(int account, long id) {
        synchronized (caches) {
            if (caches[account] != null && caches[account].size() != 0) {
                return caches[account].get(id);
            }
        }
        gifts(account);
        synchronized (caches) {
            return caches[account] == null ? null : caches[account].get(id);
        }
    }

    private static TL_stars.StarGift named(TL_stars.StarGift gift) {
        TL_stars.TL_starGift copy = new TL_stars.TL_starGift();
        copy.id = gift.id;
        copy.sticker = gift.sticker;
        copy.stars = gift.stars;
        copy.limited = gift.limited;
        copy.sold_out = gift.sold_out;
        copy.availability_total = gift.availability_total;
        copy.availability_remains = gift.availability_remains;
        copy.first_sale_date = gift.first_sale_date;
        copy.last_sale_date = gift.last_sale_date;
        copy.upgrade_stars = gift.upgrade_stars;
        copy.convert_stars = gift.convert_stars;
        copy.background = gift.background;
        copy.birthday = gift.birthday;
        copy.title = gift.title;
        for (int i = 0; i < UNNAMED.length; i += 2) {
            if (gift.id == (Long) UNNAMED[i]) {
                copy.title = (String) UNNAMED[i + 1];
            }
        }
        if (copy.title == null) {
            String emoji = MessageObject.findAnimatedEmojiEmoticon(gift.sticker, "");
            for (int i = 0; i < BY_EMOJI.length && emoji != null; i += 2) {
                if (emoji.startsWith(BY_EMOJI[i])) {
                    copy.title = BY_EMOJI[i + 1];
                }
            }
        }
        if (copy.title == null) {
            copy.title = AstraStrings.t("Подарок", "Gift");
        }
        return copy;
    }

    static boolean hasNoUniqueVersions(TL_stars.StarGift gift) {
        if (gift.upgrade_stars > 0) {
            return false;
        }
        if (!gift.limited) {
            return true;
        }
        for (int i = 0; i < UNNAMED.length; i += 2) {
            if (gift.id == (Long) UNNAMED[i]) {
                return true;
            }
        }
        return AstraStrings.t("Подарок", "Gift").equals(gift.title);
    }

    private static final java.util.Set<Long> own = java.util.concurrent.ConcurrentHashMap.newKeySet();

    /**
     * A sticker of the app's own has no preview to show while Telegram prepares its frames (it does so on all but the
     * fastest phones), so it is drawn from the first frame on.
     */
    public static boolean isOwn(org.telegram.messenger.ImageLocation location) {
        return location != null && location.document != null && own.contains(location.document.id);
    }

    /** A sticker of a file of the app's own: put where the loader looks for a loaded one. */
    private static TLRPC.Document document(int account, long id, String asset, byte[] bytes) {
        TLRPC.TL_document document = new TLRPC.TL_document();
        own.add(id);
        document.id = id;
        document.dc_id = 2;
        document.file_reference = new byte[0];
        document.mime_type = "application/x-tgsticker";
        TLRPC.TL_documentAttributeFilename name = new TLRPC.TL_documentAttributeFilename();
        name.file_name = "sticker.tgs";
        document.attributes.add(name);
        TLRPC.TL_documentAttributeSticker sticker = new TLRPC.TL_documentAttributeSticker();
        sticker.alt = "🎁";
        sticker.stickerset = new TLGen_InputStickerSet_inputStickerSetEmpty();
        document.attributes.add(sticker);
        TLRPC.TL_documentAttributeImageSize size = new TLRPC.TL_documentAttributeImageSize();
        size.w = size.h = 512;
        document.attributes.add(size);
        try {
            byte[] data = bytes;
            if (data == null) {
                try (InputStream stream = ApplicationLoader.applicationContext.getAssets().open("astragram/" + asset)) {
                    data = read(stream);
                }
            }
            document.size = data.length;
            File path = FileLoader.getInstance(account).getPathToAttach(document, true);
            if (path.length() != data.length) {
                path.getParentFile().mkdirs();
                try (FileOutputStream stream = new FileOutputStream(path)) {
                    stream.write(data);
                }
            }
        } catch (Exception e) {
            FileLog.e(e);
        }
        return document;
    }

    private static byte[] read(InputStream stream) throws Exception {
        ByteArrayOutputStream result = new ByteArrayOutputStream();
        byte[] buffer = new byte[16384];
        int count;
        while ((count = stream.read(buffer)) > 0) {
            result.write(buffer, 0, count);
        }
        return result.toByteArray();
    }

    // Upgraded looks.

    static ArrayList<TLGen_StarGiftAttribute> known(int account, long gift) {
        return attributes.get(account + "_" + gift);
    }

    /** Models, patterns and backdrops an upgrade of the gift can give; the callback runs on the main thread. */
    static void attributes(int account, long id, Attributes callback) {
        String key = account + "_" + id;
        ArrayList<TLGen_StarGiftAttribute> known = attributes.get(key);
        Long last = failed.get(key);
        if (known != null || last != null && System.currentTimeMillis() - last < 20000) {
            callback.run(known == null ? new ArrayList<>() : known);
            return;
        }
        ArrayList<Attributes> list = waiting.get(key);
        if (list != null) {
            list.add(callback);
            return;
        }
        waiting.put(key, list = new ArrayList<>());
        list.add(callback);
        Attributes done = result -> {
            if (result.isEmpty()) {
                failed.put(key, System.currentTimeMillis());
            } else {
                attributes.put(key, result);
            }
            ArrayList<Attributes> callbacks = waiting.remove(key);
            for (Attributes each : callbacks) {
                each.run(result);
            }
        };
        TL_stars.StarGift gift = gift(account, id);
        if (gift == null) {
            done.run(new ArrayList<>());
        } else if (gift.upgrade_stars > 0) {
            load(account, id, done);
        } else if (hasNoUniqueVersions(gift) || AstraStudio.isStudio(account)) {
            own(account, gift, done);
        } else {
            load(account, id, result -> {
                if (result.isEmpty()) {
                    own(account, gift, done);
                } else {
                    done.run(result);
                }
            });
        }
    }

    private static void load(int account, long id, Attributes done) {
        TLMethod_payments_getStarGiftUpgradeAttributes req = new TLMethod_payments_getStarGiftUpgradeAttributes();
        req.gift_id = id;
        ConnectionsManager.getInstance(account).sendRequest(req, (response, error) -> AndroidUtilities.runOnUIThread(() ->
            done.run(response instanceof TL_stars.starGiftUpgradeAttributes ? ((TL_stars.starGiftUpgradeAttributes) response).attributes : new ArrayList<>())));
    }

    /** The gift in other colours, on the patterns and backdrops of the oldest gift Telegram does upgrade. */
    private static void own(int account, TL_stars.StarGift gift, Attributes done) {
        long donor = 0;
        for (TL_stars.StarGift other : gifts(account)) {
            if (other.upgrade_stars > 0 && (donor == 0 || other.id < donor)) {
                donor = other.id;
            }
        }
        boolean studio = AstraStudio.isStudio(account);
        if (donor == 0 && !studio) {
            done.run(new ArrayList<>());
            return;
        }
        Attributes make = looks -> animation(account, gift.sticker, 0, data -> {
            if (data == null || looks.isEmpty()) {
                done.run(new ArrayList<>());
                return;
            }
            Utilities.globalQueue.postRunnable(() -> {
                ArrayList<TLGen_StarGiftAttribute> result = new ArrayList<>();
                for (int i = 0; i < MODELS.length; i++) {
                    TLGen_StarGiftAttribute_starGiftAttributeModel model = new TLGen_StarGiftAttribute_starGiftAttributeModel();
                    model.name = MODELS[i];
                    TLGen_StarGiftAttributeRarity_starGiftAttributeRarity rarity = new TLGen_StarGiftAttributeRarity_starGiftAttributeRarity();
                    rarity.permille = (int) COLORS[i][0];
                    model.rarity = rarity;
                    byte[] recolored = i == 0 ? null : recolor(data, COLORS[i]);
                    model.document = recolored == null ? gift.sticker : document(account, gift.id * 31 + i, null, recolored);
                    result.add(model);
                }
                for (TLGen_StarGiftAttribute look : looks) {
                    if (look instanceof TLGen_StarGiftAttribute_starGiftAttributePattern || look instanceof TLGen_StarGiftAttribute_starGiftAttributeBackdrop) {
                        result.add(look);
                    }
                }
                AndroidUtilities.runOnUIThread(() -> done.run(result));
            });
        });
        if (studio) {
            make.run(AstraStudio.looks(gift.sticker));
        } else {
            load(account, donor, make);
        }
    }

    /** The animation's text; null when it did not load in 20 seconds. */
    private static void animation(int account, TLRPC.Document sticker, int tries, Utilities.Callback<byte[]> done) {
        Utilities.globalQueue.postRunnable(() -> {
            byte[] result = null;
            for (File file : new File[]{FileLoader.getInstance(account).getPathToAttach(sticker, true), FileLoader.getInstance(account).getPathToAttach(sticker)}) {
                if (result == null && file.exists() && file.length() > 0 && file.length() >= sticker.size) {
                    try (InputStream stream = new GZIPInputStream(new FileInputStream(file))) {
                        result = read(stream);
                    } catch (Exception e) {
                        FileLog.e(e);
                    }
                }
            }
            byte[] data = result;
            AndroidUtilities.runOnUIThread(() -> {
                if (data != null || tries >= 40) {
                    done.run(data);
                    return;
                }
                if (tries == 0) {
                    FileLoader.getInstance(account).loadFile(sticker, "gift", FileLoader.PRIORITY_NORMAL, 1);
                }
                AndroidUtilities.runOnUIThread(() -> animation(account, sticker, tries + 1, done), 500);
            });
        });
    }

    /** The text of a Lottie animation with its fills, strokes and gradients recoloured, packed; null when it is broken. */
    static byte[] recolor(byte[] data, double[] variant) {
        try {
            Colors colors = new Colors(data);
            colors.walk();
            colors.found.sort((a, b) -> Integer.compare(a.start, b.start));
            if (colors.found.isEmpty()) {
                return null;
            }
            ByteArrayOutputStream result = new ByteArrayOutputStream();
            try (GZIPOutputStream out = new GZIPOutputStream(result)) {
                int position = 0;
                for (Color color : colors.found) {
                    if (color.start < position) {
                        continue;
                    }
                    double[] rgb = recolored(color, variant);
                    out.write(data, position, color.start - position);
                    out.write((number(rgb[0]) + "," + number(rgb[1]) + "," + number(rgb[2])).getBytes("UTF-8"));
                    position = color.end;
                }
                out.write(data, position, data.length - position);
            }
            return result.toByteArray();
        } catch (Exception e) {
            FileLog.e(e);
            return null;
        }
    }

    private static String number(double value) {
        long thousandths = Math.round(Math.min(1, Math.max(0, value)) * 1000);
        return thousandths >= 1000 ? "1" : "0." + String.valueOf(1000 + thousandths).substring(1);
    }

    private static double[] recolored(Color color, double[] variant) {
        double high = Math.max(color.red, Math.max(color.green, color.blue));
        double low = Math.min(color.red, Math.min(color.green, color.blue));
        double chroma = high - low;
        boolean greys = variant[4] > 0;
        if (!greys && chroma < 0.1) {
            return new double[]{color.red, color.green, color.blue};
        }
        double lightness = Math.pow(Math.min(1, Math.max(0, (high + low) / 2)), variant[3]);
        double saturation = greys ? variant[2] : variant[2] * Math.min(1, chroma / 0.35);
        double c = (1 - Math.abs(2 * lightness - 1)) * saturation;
        double[] result = new double[3];
        for (int i = 0; i < 3; i++) {
            double position = (variant[1] + (1 - i) / 3.0) % 1;
            if (position < 0) {
                position += 1;
            }
            // As in the iPhone app, or the same model would look different there.
            double ramp = Math.min(1, Math.max(0, 2 - Math.abs(position * 6 - 2)));
            result[i] = lightness - c / 2 + c * ramp;
        }
        return result;
    }

    private static class Color {
        int start;
        int end;
        double red;
        double green;
        double blue;
    }

    private static class Number {
        double value;
        int start;
        int end;
    }

    /** Reads JSON and notes where the colours stand: the text around them must stay as it is. */
    private static class Colors {
        final byte[] bytes;
        int position;
        final ArrayList<Color> found = new ArrayList<>();

        Colors(byte[] bytes) {
            this.bytes = bytes;
        }

        void walk() throws Exception {
            collect(value(0));
        }

        private void collect(Object value) {
            if (value instanceof List) {
                for (Object item : (List<?>) value) {
                    collect(item);
                }
            } else if (value instanceof HashMap) {
                HashMap<?, ?> map = (HashMap<?, ?>) value;
                Object type = map.get("ty");
                if ("fl".equals(type) || "st".equals(type)) {
                    colors(get(map.get("c"), "k"), 1, false);
                } else if ("gf".equals(type) || "gs".equals(type)) {
                    Object count = get(map.get("g"), "p");
                    if (count instanceof Number && ((Number) count).value > 0 && ((Number) count).value < 1000) {
                        colors(get(get(map.get("g"), "k"), "k"), (int) ((Number) count).value, true);
                    }
                }
                for (Object item : map.values()) {
                    collect(item);
                }
            }
        }

        private static Object get(Object value, String key) {
            return value instanceof HashMap ? ((HashMap<?, ?>) value).get(key) : null;
        }

        private void colors(Object value, int count, boolean stops) {
            if (!(value instanceof List) || ((List<?>) value).isEmpty()) {
                return;
            }
            List<?> items = (List<?>) value;
            if (!(items.get(0) instanceof Number)) {
                for (Object item : items) {
                    colors(get(item, "s"), count, stops);
                    colors(get(item, "e"), count, stops);
                }
                return;
            }
            for (int i = 0; i < count; i++) {
                int start = stops ? i * 4 + 1 : 0;
                if (start + 2 >= items.size() || !(items.get(start) instanceof Number) || !(items.get(start + 1) instanceof Number) || !(items.get(start + 2) instanceof Number)) {
                    return;
                }
                Color color = new Color();
                color.start = ((Number) items.get(start)).start;
                color.end = ((Number) items.get(start + 2)).end;
                color.red = ((Number) items.get(start)).value;
                color.green = ((Number) items.get(start + 1)).value;
                color.blue = ((Number) items.get(start + 2)).value;
                found.add(color);
            }
        }

        private int next() throws Exception {
            while (position < bytes.length && (bytes[position] == ' ' || bytes[position] == '\t' || bytes[position] == '\n' || bytes[position] == '\r')) {
                position++;
            }
            if (position >= bytes.length) {
                throw new Exception("animation");
            }
            return bytes[position];
        }

        private Object value(int depth) throws Exception {
            int first = next();
            if (depth > 200) {
                throw new Exception("animation");
            }
            if (first == '{' || first == '[') {
                boolean object = first == '{';
                position++;
                HashMap<String, Object> map = object ? new HashMap<>() : null;
                ArrayList<Object> list = object ? null : new ArrayList<>();
                if (next() == (object ? '}' : ']')) {
                    position++;
                    return object ? map : list;
                }
                while (true) {
                    String key = null;
                    if (object) {
                        if (next() != '"') {
                            throw new Exception("animation");
                        }
                        key = string();
                        if (next() != ':') {
                            throw new Exception("animation");
                        }
                        position++;
                    }
                    Object item = value(depth + 1);
                    if (!object) {
                        list.add(item);
                    } else if (!map.containsKey(key)) {
                        map.put(key, item);
                    }
                    int separator = next();
                    position++;
                    if (separator == (object ? '}' : ']')) {
                        return object ? map : list;
                    }
                    if (separator != ',') {
                        throw new Exception("animation");
                    }
                }
            }
            if (first == '"') {
                return string();
            }
            Number number = new Number();
            number.start = position;
            while (position < bytes.length && ",]} \t\n\r".indexOf(bytes[position]) < 0) {
                position++;
            }
            number.end = position;
            try {
                number.value = Double.parseDouble(new String(bytes, number.start, position - number.start, "UTF-8"));
                return number;
            } catch (NumberFormatException e) {
                if (number.start == position) {
                    throw e;
                }
                return Boolean.FALSE;
            }
        }

        private String string() throws Exception {
            int start = ++position;
            while (position < bytes.length) {
                if (bytes[position] == '\\') {
                    position += 2;
                } else if (bytes[position] == '"') {
                    return new String(bytes, start, position++ - start, "UTF-8");
                } else {
                    position++;
                }
            }
            throw new Exception("animation");
        }
    }
}
