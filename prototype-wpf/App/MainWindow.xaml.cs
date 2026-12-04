using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Proto.Core;

namespace Proto.App;

public partial class MainWindow : Window
{
    private static readonly string[] Defaults = ["AAPL", "MSFT", "NVDA", "AMZN", "TSLA", "SAP.DE", "SIE.DE", "OMV.VI", "EBS.VI", "ASML.AS"];
    private static readonly string LocalData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    private static readonly string DataDir = Path.Combine(LocalData, "TerminalWidgetPrototype");

    private readonly bool _demo;
    private readonly string? _screenshot;
    private readonly QuoteFeed _feed = new();
    private readonly DispatcherTimer _refresh = new() { Interval = TimeSpan.FromSeconds(30) };

    // UI pause = how much later than planned a 100 ms timer fires on the window thread
    private readonly DispatcherTimer _heartbeat = new(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(100) };
    private readonly Stopwatch _sinceBeat = new();
    private double _longestPause;

    private List<Row> _rows = [];
    private CancellationTokenSource? _loading;
    private double _windowMs = double.NaN, _firstPriceMs = double.NaN, _allMs = double.NaN;
    private double _lastLoadMs = double.NaN, _bestLoadMs = double.NaN;
    private bool _firstLoadLogged;
    private string _lastUpdate = "–";

    public MainWindow()
    {
        var args = Environment.GetCommandLineArgs();
        _demo = args.Contains("--demo");
        int shot = Array.IndexOf(args, "--screenshot");
        if (shot >= 0 && shot + 1 < args.Length) _screenshot = Path.GetFullPath(args[shot + 1]);

        InitializeComponent();
        if (_demo) DemoBadge.Visibility = Visibility.Visible;
        SetSymbols(StartSymbols());

        _refresh.Tick += async (_, _) => await LoadAsync();
        _heartbeat.Tick += (_, _) =>
        {
            _longestPause = Math.Max(_longestPause, _sinceBeat.Elapsed.TotalMilliseconds - 100);
            _sinceBeat.Restart();
        };
        ContentRendered += async (_, _) =>
        {
            _windowMs = SinceStart();
            _sinceBeat.Start();
            _heartbeat.Start();
            _refresh.Start();
            ShowStatus();
            await LoadAsync();
            if (_screenshot is not null) await SaveScreenshotAndCloseAsync(_screenshot);
        };
        Closed += (_, _) => _loading?.Cancel();
    }

    private static double SinceStart() => (DateTime.Now - Process.GetCurrentProcess().StartTime).TotalMilliseconds;

    private List<string> StartSymbols()
    {
        if (!_demo)
        {
            // own list first, then (read only) the widget's intraday list, so both can be compared
            foreach (var file in new[] { Path.Combine(DataDir, "symbols.json"), Path.Combine(LocalData, "TerminalWidget", "intraday.json") })
            {
                try
                {
                    if (!File.Exists(file)) continue;
                    var list = Symbols.FromJson(File.ReadAllText(file));
                    if (list.Count > 0) return list;
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
            }
        }
        return [.. Defaults];
    }

    private void SetSymbols(List<string> symbols)
    {
        var old = _rows.ToDictionary(r => r.Symbol);
        _rows = symbols.Select(s => old.GetValueOrDefault(s) ?? new Row(s)).ToList();
        SymbolBox.Text = string.Join(" ", symbols);
        var selected = (List.SelectedItem as Row)?.Symbol;
        List.ItemsSource = _rows;
        List.SelectedIndex = Math.Max(0, _rows.FindIndex(r => r.Symbol == selected));
    }

    private async Task LoadAsync()
    {
        if (_loading is not null) return;
        if (_feed.IsPaused) { ShowStatus(); return; }
        var run = _loading = new CancellationTokenSource();
        var rows = _rows;
        var timer = Stopwatch.StartNew();
        try
        {
            if (_demo)
            {
                foreach (var row in rows) Apply(new FetchResult(row.Symbol, DemoData.Create(row.Symbol), null));
            }
            else await _feed.LoadAsync(rows.Select(r => r.Symbol).ToList(), r => { if (!run.IsCancellationRequested) Apply(r); }, run.Token);

            _lastLoadMs = timer.Elapsed.TotalMilliseconds;
            // the best time counts only when every symbol was loaded (it is the network floor)
            if (rows.All(r => r.Error is null && r.Data is not null) && !(_bestLoadMs <= _lastLoadMs)) _bestLoadMs = _lastLoadMs;
            _lastUpdate = DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture);
            if (!_firstLoadLogged) { _allMs = SinceStart(); _firstLoadLogged = true; LogStartup(); }
        }
        catch (OperationCanceledException) { }
        finally
        {
            if (_loading == run) _loading = null;
            run.Dispose();
            ShowStatus();
        }
    }

    private void Apply(FetchResult result)
    {
        var row = _rows.FirstOrDefault(r => r.Symbol == result.Symbol);
        if (row is null) return;
        row.Update(result);
        if (result.Chart is not null && double.IsNaN(_firstPriceMs)) _firstPriceMs = SinceStart();
        if (row == List.SelectedItem) ShowSelected();
    }

    private void ShowSelected()
    {
        var row = List.SelectedItem as Row;
        var chartData = row?.Data;
        var levels = chartData is null ? new List<Level>() : Levels.Compute(chartData);
        Chart.Show(chartData, levels);
        LevelList.ItemsSource = chartData is null ? null : LevelRow.Build(chartData, levels);
        ChartTitle.Text = row is null ? "" : row.Data is null ? row.Symbol : $"{row.Symbol} · {row.Data.Name}";
        ChartInfo.Text = row?.Data is { } d
            ? $"{row.PriceText}   {row.ChangeText}   ·   5-Minuten-Kerzen vom {DateTime.ParseExact(d.Bars[^1].Day, "yyyy-MM-dd", CultureInfo.InvariantCulture):d}, Uhrzeit dieses PCs"
            : row?.Error ?? "Kurse werden geladen …";
    }

    private static string Seconds(double ms) => double.IsNaN(ms) ? "–" : $"{ms / 1000:N2} s";

    private void ShowStatus()
    {
        string pause = _feed.IsPaused ? $"   ·   Quelle drosselt, Pause bis {_feed.PausedUntil.ToLocalTime():HH:mm:ss}" : "";
        StatusText.Text = $"Fenster nach {Seconds(_windowMs)}   ·   erster Kurs nach {Seconds(_firstPriceMs)}   ·   erste Ladung fertig nach {Seconds(_allMs)}   ·   Laden zuletzt {Seconds(_lastLoadMs)}, beste {Seconds(_bestLoadMs)}" +
                          $"   ·   längste UI-Pause {_longestPause:N0} ms   ·   Stand {_lastUpdate} (alle 30 s){pause}";
    }

    private void LogStartup()
    {
        try
        {
            Directory.CreateDirectory(DataDir);
            int ok = _rows.Count(r => r.Data is not null && r.Error is null);
            File.AppendAllText(Path.Combine(DataDir, "startup.log"),
                $"{DateTime.Now:yyyy-MM-dd HH:mm:ss}  demo={_demo}  window={_windowMs:F0}ms  firstPrice={_firstPriceMs:F0}ms  " +
                $"firstLoad={_allMs:F0}ms  longestUiPause={_longestPause:F0}ms  loaded={ok}/{_rows.Count}{Environment.NewLine}");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
    }

    private void List_SelectionChanged(object sender, SelectionChangedEventArgs e) => ShowSelected();

    private async void Apply_Click(object sender, RoutedEventArgs e) => await ApplySymbolsAsync();

    private async void SymbolBox_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter) await ApplySymbolsAsync();
    }

    private async Task ApplySymbolsAsync()
    {
        var list = Symbols.Clean([SymbolBox.Text]);
        if (list.Count == 0) return;
        _loading?.Cancel();
        _loading = null;
        SetSymbols(list);
        if (!_demo)
        {
            try
            {
                Directory.CreateDirectory(DataDir);
                File.WriteAllText(Path.Combine(DataDir, "symbols.json"), JsonSerializer.Serialize(new { Symbols = list }));
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
        }
        await LoadAsync();
    }

    /// <summary>For the automatic check: picture of the window content plus a short text report.</summary>
    private async Task SaveScreenshotAndCloseAsync(string path)
    {
        await Task.Delay(1500);
        ShowStatus();
        UpdateLayout();
        var dpi = VisualTreeHelper.GetDpi(Root);
        var bitmap = new RenderTargetBitmap((int)(Root.ActualWidth * dpi.DpiScaleX), (int)(Root.ActualHeight * dpi.DpiScaleY),
            dpi.PixelsPerInchX, dpi.PixelsPerInchY, PixelFormats.Pbgra32);
        bitmap.Render(Root);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        using (var file = File.Create(path)) encoder.Save(file);
        File.WriteAllLines(Path.ChangeExtension(path, ".txt"), _rows.Select(r => r.ToString()).Append(StatusText.Text));
        Close();
    }
}
