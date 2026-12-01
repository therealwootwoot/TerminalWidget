using System.ComponentModel;
using System.Globalization;
using System.Windows.Media;
using Proto.Core;

namespace Proto.App;

/// <summary>One entry of the symbol list. A failed refresh keeps the last prices and shows the reason.</summary>
public sealed class Row(string symbol) : INotifyPropertyChanged
{
    public string Symbol { get; } = symbol;
    public Chart? Data { get; private set; }
    public string? Error { get; private set; }

    public string PriceText => Data is null ? "–" : $"{Data.Price.ToString("N2", CultureInfo.CurrentCulture)} {Data.Currency}";
    public string ChangeText => Data is null || double.IsNaN(Data.ChangePct) ? "" : $"{(Data.ChangePct >= 0 ? "▲" : "▼")} {Math.Abs(Data.ChangePct):N2} %";
    public Brush ChangeBrush => Data is { ChangePct: < 0 } ? CandleChart.Down : CandleChart.Up;
    public string Detail => Error is not null ? (Data is null ? Error : $"{Error} · alter Stand {Age}") : Data is null ? "lädt …" : $"{Age} · {Data.Name}";

    private string Age
    {
        get
        {
            long s = Math.Max(0, DateTimeOffset.UtcNow.ToUnixTimeSeconds() - (Data?.PriceTime ?? 0));
            return s < 90 ? $"vor {s} s" : s < 5400 ? $"vor {s / 60} min" : s < 172800 ? $"vor {s / 3600} h" : $"vor {s / 86400} Tagen";
        }
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    public void Update(FetchResult result)
    {
        if (result.Chart is not null) Data = result.Chart;
        Error = result.Error;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(null));
    }

    public override string ToString() => $"{Symbol} {PriceText} {ChangeText} {Error}";
}
