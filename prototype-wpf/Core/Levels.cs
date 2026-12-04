namespace Proto.Core;

public sealed record Level(string Name, double Value);

/// <summary>Marks for the newest day: previous day, classic pivots, opening range, VWAP. Same formulas as the widget.
/// The previous day comes from the regular-session bars of the 5-day request (the widget uses daily bars).</summary>
public static class Levels
{
    public static List<Level> Compute(Chart chart, int openingMinutes = 15)
    {
        var list = new List<Level>();
        var previous = chart.Earlier.Where(b => b.Regular).GroupBy(b => b.Day).OrderBy(g => g.Key).LastOrDefault();
        if (previous is not null)
        {
            var bars = previous.OrderBy(b => b.Time).ToList();
            double high = bars.Max(b => b.High), low = bars.Min(b => b.Low), close = bars[^1].Close;
            double p = (high + low + close) / 3.0;
            list.Add(new("Vortageshoch", high));
            list.Add(new("Vortagestief", low));
            list.Add(new("Vortagesschluss", close));
            list.Add(new("Pivot R2", p + (high - low)));
            list.Add(new("Pivot R1", 2 * p - low));
            list.Add(new("Pivot P", p));
            list.Add(new("Pivot S1", 2 * p - high));
            list.Add(new("Pivot S2", p - (high - low)));
        }

        var today = chart.Bars.Where(b => b.Regular).ToList();
        if (today.Count > 0)
        {
            long start = chart.RegStartTod >= 0 ? chart.RegStartTod : TimeOfDay(chart, today[0]);
            long end = start + 60L * openingMinutes;
            var range = today.Where(b => TimeOfDay(chart, b) >= start && TimeOfDay(chart, b) < end).ToList();
            if (range.Count > 0)
            {
                list.Add(new("Eröffn.spanne Hoch", range.Max(b => b.High)));
                list.Add(new("Eröffn.spanne Tief", range.Min(b => b.Low)));
            }
            list.Add(new("Tageshoch", today.Max(b => b.High)));
            list.Add(new("Tagestief", today.Min(b => b.Low)));
            double vwap = Indicators.Vwap(chart.Bars).LastOrDefault(v => !double.IsNaN(v), double.NaN);
            if (!double.IsNaN(vwap)) list.Add(new("VWAP", vwap));
        }
        return list;
    }

    private static long TimeOfDay(Chart chart, Bar bar) => (((bar.Time + chart.GmtOffset) % 86400) + 86400) % 86400;
}
