using System.Windows;
using System.Windows.Media;
using Proto.Core;

namespace Proto.App;

/// <summary>One line of the marks table: the levels and the current price, highest first.</summary>
public sealed record LevelRow(string Name, string ValueText, string DistText, Brush NameBrush, Brush DistBrush, FontWeight Weight)
{
    public static List<LevelRow> Build(Chart chart, IReadOnlyList<Level> levels) =>
        levels.Select(l => (l.Name, l.Value, IsPrice: false))
              .Append(("Kurs", chart.Price, true))
              .OrderByDescending(x => x.Value)
              .Select(x => x.IsPrice
                  ? new LevelRow("Kurs", x.Value.ToString("N2"), "", CandleChart.Accent, CandleChart.Accent, FontWeights.SemiBold)
                  : new LevelRow(x.Name, x.Value.ToString("N2"),
                        chart.Price > 0 ? $"{(x.Value / chart.Price - 1) * 100:+0.00;-0.00} %" : "",
                        CandleChart.Text, CandleChart.Muted, FontWeights.Normal))
              .ToList();
}
