using System.Net;

namespace Proto.Core;

public sealed record FetchResult(string Symbol, Chart? Chart, string? Error);

/// <summary>Loads charts in the background: time limit per request, at most 4 at once, pause when throttled.</summary>
public sealed class QuoteFeed
{
    private readonly HttpClient _http;
    private readonly Func<DateTimeOffset> _now;
    private int _backoffLevel;

    public DateTimeOffset PausedUntil { get; private set; }

    public QuoteFeed(HttpMessageHandler? handler = null, Func<DateTimeOffset>? now = null)
    {
        _http = handler is null ? new HttpClient() : new HttpClient(handler);
        _http.Timeout = TimeSpan.FromSeconds(10);
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36");
        _now = now ?? (() => DateTimeOffset.UtcNow);
    }

    public static string Url(string symbol, string range) =>
        $"https://query1.finance.yahoo.com/v8/finance/chart/{Uri.EscapeDataString(symbol).Replace("%3D", "=")}?interval=5m&range={range}&includePrePost=true";

    public bool IsPaused => _now() < PausedUntil;

    /// <summary>Calls onResult once per symbol as soon as it arrives (on the caller's synchronization context).</summary>
    public async Task LoadAsync(IReadOnlyList<string> symbols, Action<FetchResult> onResult, CancellationToken cancel = default)
    {
        if (IsPaused) return;
        using var gate = new SemaphoreSlim(4);
        bool throttled = false;
        await Task.WhenAll(symbols.Select(async symbol =>
        {
            await gate.WaitAsync(cancel);
            FetchResult result;
            try
            {
                if (throttled) return;
                // Task.Run keeps connecting and parsing away from the window thread
                result = await Task.Run(() => OneAsync(symbol, cancel), cancel);
            }
            catch (HttpRequestException ex) when (ex.StatusCode == HttpStatusCode.TooManyRequests)
            {
                throttled = true;
                result = new FetchResult(symbol, null, "gedrosselt");
            }
            catch (HttpRequestException ex)
            {
                result = new FetchResult(symbol, null, ex.StatusCode is { } code ? $"HTTP {(int)code}" : "keine Verbindung");
            }
            catch (OperationCanceledException) when (!cancel.IsCancellationRequested)
            {
                result = new FetchResult(symbol, null, "Zeitlimit");
            }
            catch (Exception ex) when (ex is System.Text.Json.JsonException or InvalidOperationException or FormatException)
            {
                result = new FetchResult(symbol, null, "Antwort nicht lesbar");
            }
            finally { gate.Release(); }
            onResult(result);
        }));

        if (throttled)
        {
            _backoffLevel = Math.Min(5, _backoffLevel + 1);
            PausedUntil = _now().AddSeconds(Math.Min(300, 30 * Math.Pow(2, _backoffLevel - 1)));
        }
        else _backoffLevel = 0;
    }

    private async Task<FetchResult> OneAsync(string symbol, CancellationToken cancel)
    {
        var chart = ChartParser.Parse(await _http.GetStringAsync(Url(symbol, "1d"), cancel));
        // before the open the one-day answer can be empty: take the newest day of the last five
        if (chart is null || chart.Bars.Count == 0)
            chart = ChartParser.Parse(await _http.GetStringAsync(Url(symbol, "5d"), cancel));
        return chart is null || chart.Bars.Count == 0
            ? new FetchResult(symbol, null, "keine Daten")
            : new FetchResult(symbol, chart, null);
    }
}
