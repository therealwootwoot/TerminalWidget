namespace Proto.Core;

/// <summary>Made-up prices for --demo (screenshots and offline use). Not market data.</summary>
public static class DemoData
{
    public static Chart Create(string symbol)
    {
        var random = new Random(symbol.Aggregate(17, (a, c) => a * 31 + c));
        double previous = 40 + random.NextDouble() * 360, price = previous * (1 + (random.NextDouble() - 0.5) * 0.02);
        long start = new DateTimeOffset(2026, 12, 1, 14, 30, 0, TimeSpan.Zero).ToUnixTimeSeconds();
        var bars = new List<Bar>();
        for (int i = 0; i < 78; i++)
        {
            double open = price, close = open * (1 + (random.NextDouble() - 0.49) * 0.006);
            bars.Add(new Bar(start + i * 300, "2026-12-01", true, open,
                Math.Max(open, close) * (1 + random.NextDouble() * 0.002),
                Math.Min(open, close) * (1 - random.NextDouble() * 0.002),
                close, 20000 + random.Next(80000) + (i < 6 || i > 70 ? 90000 : 0)));
            price = close;
        }
        return new Chart(symbol, "Demo (erfundene Kurse)", "USD", price, bars[^1].Time, previous, bars);
    }
}
