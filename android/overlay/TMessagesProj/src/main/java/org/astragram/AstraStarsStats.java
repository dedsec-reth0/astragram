package org.astragram;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.tgnet.TLRPC;
import org.telegram.tgnet.tl.TL_stars;
import org.telegram.tgnet.tl.TL_stats;
import org.telegram.ui.Stars.BotStarsActivity;

/** Telegram's page of statistics of Stars, told from the history of the account's AstraGram Stars. */
public class AstraStarsStats extends BotStarsActivity {
    private static final long DAY = 86400;

    public AstraStarsStats(int account) {
        super(TYPE_STARS, AstraOwn.user(account));
    }

    @Override
    protected boolean isAstra() {
        return true;
    }

    @Override
    protected String[] astraTitles() {
        return new String[]{AstraStrings.t("Сейчас на балансе", "On the balance now"), AstraStrings.t("Получено за всё время", "Received in all"), AstraStrings.t("Потрачено за всё время", "Spent in all")};
    }

    @Override
    protected String astraInfo() {
        return AstraStrings.t("Посчитано по истории звёзд AstraGram на этом устройстве, до 200 последних операций.", "Counted from the history of AstraGram Stars on this device, up to the last 200 operations.");
    }

    @Override
    protected TLRPC.TL_payments_starsRevenueStats astraStats() {
        JSONArray history = AstraOwn.operations(currentAccount, "starsHistory");
        long offset = java.util.TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 1000;
        long today = (AstraOwn.now() + offset) / DAY;
        long first = today - 13;
        for (int i = 0; i < history.length(); i++) {
            first = Math.min(first, (history.optJSONObject(i).optLong("date") + offset) / DAY);
        }
        first = Math.max(first, today - 364);
        long[][] days = new long[2][(int) (today - first) + 1];
        long[] all = new long[2];
        for (int i = 0; i < history.length(); i++) {
            JSONObject each = history.optJSONObject(i);
            int way = AstraStarsController.isPlus(each.optString("kind")) ? 0 : 1;
            long day = (each.optLong("date") + offset) / DAY - first;
            all[way] += each.optLong("amount");
            if (day >= 0 && day < days[way].length) {
                days[way][(int) day] += each.optLong("amount");
            }
        }
        JSONArray x = new JSONArray().put("x"), plus = new JSONArray().put("y0"), minus = new JSONArray().put("y1");
        for (int i = 0; i < days[0].length; i++) {
            x.put((first + i) * DAY * 1000);
            plus.put(days[0][i]);
            minus.put(days[1][i]);
        }
        JSONObject graph = AstraBot.json("columns", new JSONArray().put(x).put(plus).put(minus), "types", AstraBot.json("x", "x", "y0", "bar", "y1", "bar"), "stacked", true,
            "names", AstraBot.json("y0", AstraStrings.t("Получено", "Received"), "y1", AstraStrings.t("Потрачено", "Spent")),
            "colors", AstraBot.json("y0", "YELLOW#E7A03A", "y1", "BLUE#3896E8"));
        TLRPC.TL_payments_starsRevenueStats result = new TLRPC.TL_payments_starsRevenueStats();
        TL_stats.TL_statsGraph chart = new TL_stats.TL_statsGraph();
        chart.json = new TLRPC.TL_dataJSON();
        chart.json.data = graph.toString();
        result.revenue_graph = chart;
        result.status = new TLRPC.TL_starsRevenueStatus();
        result.status.available_balance = TL_stars.StarsAmount.ofStars(AstraOwn.stars(currentAccount));
        result.status.current_balance = TL_stars.StarsAmount.ofStars(all[0]);
        result.status.overall_revenue = TL_stars.StarsAmount.ofStars(all[1]);
        return result;
    }
}
