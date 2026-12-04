using System.Text.Json;
using System.Text.RegularExpressions;

namespace Proto.Core;

public sealed record Bar(long Time, string Day, bool Regular, double Open, double High, double Low, double Close, double Volume);

/// <summary>The newest trading day of one symbol (Bars) and the days before it (Earlier). PrevClose is NaN if unknown.
/// GmtOffset and RegStartTod (local seconds of the regular opening, -1 if unknown) turn bar times into exchange time.</summary>
public sealed record Chart(string Symbol, string Name, string Currency, double Price, long PriceTime, double PrevClose, IReadOnlyList<Bar> Bars,
    IReadOnlyList<Bar> Earlier, long GmtOffset = 0, long RegStartTod = -1)
{
    public double ChangePct => PrevClose > 0 && Price > 0 ? (Price / PrevClose - 1.0) * 100.0 : double.NaN;
}

/// <summary>Reads the Yahoo chart JSON. Same rules as ConvertFrom-IntradayChart in the widget.</summary>
public static class ChartParser
{
    public static Chart? Parse(string json)
    {
        using var doc = JsonDocument.Parse(json);
        if (!TryGet(doc.RootElement, "chart", out var chart) || !TryGet(chart, "result", out var results) ||
            results.ValueKind != JsonValueKind.Array || results.GetArrayLength() == 0) return null;
        var r = results[0];
        if (!TryGet(r, "meta", out var meta)) return null;

        // London etc. quote in pence / cents (case matters: GBp is not GBP)
        string raw = Text(meta, "currency") ?? "USD";
        (double unit, string currency) = raw switch
        {
            "GBp" or "GBX" => (0.01, "GBP"),
            "ZAc" => (0.01, "ZAR"),
            "ILA" => (0.01, "ILS"),
            _ => (1.0, raw.ToUpperInvariant())
        };

        long offset = (long)(Number(meta, "gmtoffset") ?? 0);
        long regStart = -1, regEnd = -1;
        if (TryGet(meta, "currentTradingPeriod", out var period) && TryGet(period, "regular", out var reg) &&
            Number(reg, "start") is { } s && Number(reg, "end") is { } e && e - s < 86000 &&
            Text(meta, "instrumentType") != "CRYPTOCURRENCY")
        {
            regStart = TimeOfDay((long)s + offset);
            regEnd = TimeOfDay((long)e + offset);
        }

        var all = new List<Bar>();
        if (TryGet(r, "timestamp", out var stamps) && TryGet(r, "indicators", out var ind) &&
            TryGet(ind, "quote", out var quotes) && quotes.GetArrayLength() > 0)
        {
            var q = quotes[0];
            int n = stamps.GetArrayLength();
            for (int i = 0; i < n; i++)
            {
                if (At(q, "close", i) is not { } c0 || c0 <= 0) continue;
                long t = stamps[i].GetInt64();
                double close = c0 * unit;
                double open = At(q, "open", i) * unit ?? close;
                double high = At(q, "high", i) * unit ?? Math.Max(open, close);
                double low = At(q, "low", i) * unit ?? Math.Min(open, close);
                long tod = TimeOfDay(t + offset);
                bool regular = regStart < 0 || regStart >= regEnd || (tod >= regStart && tod < regEnd);
                if (!regular)
                {
                    // single off-exchange prints give long wicks outside the regular session
                    double top = Math.Max(open, close), bottom = Math.Min(open, close);
                    if (high > top * 1.01) high = top;
                    if (low < bottom * 0.99) low = bottom;
                }
                string day = DateTimeOffset.FromUnixTimeSeconds(t + offset).UtcDateTime.ToString("yyyy-MM-dd");
                all.Add(new Bar(t, day, regular, open, high, low, close, At(q, "volume", i) ?? 0));
            }
        }

        var bars = all;
        IReadOnlyList<Bar> earlier = [];
        double prevClose = double.NaN;
        if (all.Count > 0)
        {
            string newest = all[^1].Day;
            bars = all.Where(b => b.Day == newest).ToList();
            earlier = all.Where(b => b.Day != newest).ToList();
            // several days (fallback request): the last regular bar before the newest day
            var before = all.LastOrDefault(b => b.Day != newest && b.Regular);
            if (before is not null) prevClose = before.Close;
        }
        // chartPreviousClose belongs to the start of the range, so it is only right when one day was loaded
        if (double.IsNaN(prevClose) && (Number(meta, "previousClose") ?? Number(meta, "chartPreviousClose")) is { } pc)
            prevClose = pc * unit;

        double price = (Number(meta, "regularMarketPrice") ?? 0) * unit;
        long priceTime = (long)(Number(meta, "regularMarketTime") ?? 0);
        if (bars.Count > 0)
        {
            var last = bars[^1];
            if (price <= 0 || (!last.Regular && last.Time > priceTime)) { price = last.Close; priceTime = last.Time; }
        }
        string symbol = Text(meta, "symbol") ?? "";
        return new Chart(symbol, Text(meta, "shortName") ?? symbol, currency, price, priceTime, prevClose, bars, earlier, offset, regStart);
    }

    private static long TimeOfDay(long seconds) => ((seconds % 86400) + 86400) % 86400;

    private static bool TryGet(JsonElement e, string name, out JsonElement value)
    {
        value = default;
        return e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out value) && value.ValueKind != JsonValueKind.Null;
    }

    private static string? Text(JsonElement e, string name) =>
        TryGet(e, name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

    private static double? Number(JsonElement e, string name) =>
        TryGet(e, name, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetDouble() : null;

    private static double? At(JsonElement quote, string name, int i) =>
        TryGet(quote, name, out var a) && a.ValueKind == JsonValueKind.Array && i < a.GetArrayLength() &&
        a[i].ValueKind == JsonValueKind.Number ? a[i].GetDouble() : null;
}

public static class Indicators
{
    /// <summary>VWAP over the regular-session bars of one day; NaN until there is volume.</summary>
    public static double[] Vwap(IReadOnlyList<Bar> bars)
    {
        var result = new double[bars.Count];
        double priceVolume = 0, volume = 0;
        for (int i = 0; i < bars.Count; i++)
        {
            var b = bars[i];
            if (b.Regular && b.Volume > 0)
            {
                priceVolume += (b.High + b.Low + b.Close) / 3.0 * b.Volume;
                volume += b.Volume;
            }
            result[i] = volume > 0 ? priceVolume / volume : double.NaN;
        }
        return result;
    }
}

public static partial class Symbols
{
    public const int Max = 10;

    [GeneratedRegex(@"^[A-Z0-9\^][A-Z0-9\.\-=\^]{0,19}$")]
    private static partial Regex Valid();

    /// <summary>Up to 10 symbols, upper case, no duplicates.</summary>
    public static List<string> Clean(IEnumerable<string> items) =>
        items.SelectMany(x => x.Split([' ', ',', ';', '\t', '\r', '\n'], StringSplitOptions.RemoveEmptyEntries))
             .Select(x => x.ToUpperInvariant()).Where(x => Valid().IsMatch(x)).Distinct().Take(Max).ToList();

    /// <summary>Reads "Symbols" from a settings file (the widget's intraday.json has the same field). Never writes.</summary>
    public static List<string> FromJson(string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            if (doc.RootElement.ValueKind != JsonValueKind.Object || !doc.RootElement.TryGetProperty("Symbols", out var a)) return [];
            if (a.ValueKind == JsonValueKind.String) return Clean([a.GetString()!]);
            if (a.ValueKind != JsonValueKind.Array) return [];
            return Clean(a.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String).Select(x => x.GetString()!));
        }
        catch (JsonException) { return []; }
    }
}
