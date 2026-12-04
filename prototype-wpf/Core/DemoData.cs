using System.Globalization;

namespace Proto.Core;

/// <summary>Made-up prices for --demo (screenshots and offline use). Not market data.</summary>
public static class DemoData
{
    public static Chart Create(string symbol)
    {
        var random = new Random(symbol.Aggregate(17, (a, c) => a * 31 + c));
        double price = 40 + random.NextDouble() * 360;
        var starts = new[] { new DateTimeOffset(2026, 11, 27, 14, 30, 0, TimeSpan.Zero), new DateTimeOffset(2026, 11, 30, 14, 30, 0, TimeSpan.Zero), new DateTimeOffset(2026, 12, 1, 14, 30, 0, TimeSpan.Zero) };
        var days = new List<List<Bar>>();
        foreach (var d in starts)
        {
            long start = d.ToUnixTimeSeconds();
            string day = d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            var bars = new List<Bar>();
            for (int i = 0; i < 78; i++)
            {
                double open = price, close = open * (1 + (random.NextDouble() - 0.49) * 0.006);
                bars.Add(new Bar(start + i * 300, day, true, open,
                    Math.Max(open, close) * (1 + random.NextDouble() * 0.002),
                    Math.Min(open, close) * (1 - random.NextDouble() * 0.002),
                    close, 20000 + random.Next(80000) + (i < 6 || i > 70 ? 90000 : 0)));
                price = close;
            }
            days.Add(bars);
        }
        var today = days[^1];
        return new Chart(symbol, "Demo (erfundene Kurse)", "USD", today[^1].Close, today[^1].Time, days[^2][^1].Close,
            today, days.Take(2).SelectMany(x => x).ToList(), 0, 14 * 3600 + 30 * 60);
    }
}
