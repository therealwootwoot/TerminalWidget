using System.Globalization;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using Proto.Core;

namespace Proto.App;

/// <summary>Candles, volume, VWAP, previous close and a crosshair, drawn without any chart library.</summary>
public sealed class CandleChart : FrameworkElement
{
    public static readonly Brush Up = Frozen(34, 197, 94);
    public static readonly Brush Down = Frozen(239, 68, 68);
    public static readonly Brush Muted = Frozen(140, 155, 175);
    public static readonly Brush Text = Frozen(244, 247, 252);
    private static readonly Brush Vwap = Frozen(245, 158, 11);
    public static readonly Brush Accent = Frozen(56, 189, 248);
    private static readonly Brush Box = Frozen(22, 28, 38);
    private static readonly Pen GridPen = FrozenPen(Frozen(32, 40, 52), 1);
    private static readonly Pen UpPen = FrozenPen(Up, 1);
    private static readonly Pen DownPen = FrozenPen(Down, 1);
    private static readonly Pen VwapPen = FrozenPen(Vwap, 1.6);
    private static readonly Pen CrossPen = FrozenPen(Muted, 1, dashed: true);
    private static readonly Pen PrevPen = FrozenPen(Accent, 1, dashed: true);

    private static readonly Dictionary<string, (Brush Label, Pen Line)> LevelStyles = BuildStyles();

    private static Dictionary<string, (Brush, Pen)> BuildStyles()
    {
        (Brush, Pen) Style(byte r, byte g, byte b) => (Frozen(r, g, b), FrozenPen(Frozen(r, g, b, 150), 1, dashed: true));
        var grey = Style(148, 163, 184);
        var violet = Style(168, 85, 247);
        var yellow = Style(250, 204, 21);
        return new()
        {
            ["Vortageshoch"] = grey, ["Vortagestief"] = grey,
            ["Pivot R2"] = violet, ["Pivot R1"] = violet, ["Pivot P"] = violet, ["Pivot S1"] = violet, ["Pivot S2"] = violet,
            ["Eröffn.spanne Hoch"] = yellow, ["Eröffn.spanne Tief"] = yellow,
        };
    }

    private Chart? _chart;
    private IReadOnlyList<Level> _levels = [];
    private double[] _vwap = [];
    private Point? _mouse;

    public CandleChart() => ClipToBounds = true;

    public void Show(Chart? chart, IReadOnlyList<Level>? levels = null)
    {
        _chart = chart;
        _levels = levels ?? [];
        _vwap = chart is null ? [] : Indicators.Vwap(chart.Bars);
        InvalidateVisual();
    }

    protected override void OnMouseMove(MouseEventArgs e) { _mouse = e.GetPosition(this); InvalidateVisual(); }
    protected override void OnMouseLeave(MouseEventArgs e) { _mouse = null; InvalidateVisual(); }

    protected override void OnRender(DrawingContext dc)
    {
        // transparent background so that the mouse is seen everywhere
        dc.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
        if (_chart is null || _chart.Bars.Count == 0) return;
        const double axisWidth = 70, timeHeight = 22;
        double width = ActualWidth - axisWidth, height = ActualHeight - timeHeight;
        if (width < 50 || height < 80) return;
        double priceHeight = height * 0.78, volumeTop = height * 0.81;
        var bars = _chart.Bars;

        double min = bars.Min(b => b.Low), max = bars.Max(b => b.High);
        // the previous close widens the scale only if it is not far away
        double span = Math.Max(max - min, max * 0.001);
        bool showPrevious = _chart.PrevClose > min - span && _chart.PrevClose < max + span;
        if (showPrevious) { min = Math.Min(min, _chart.PrevClose); max = Math.Max(max, _chart.PrevClose); }
        double pad = Math.Max((max - min) * 0.05, max * 0.0005);
        min -= pad; max += pad;
        double Y(double price) => (max - price) / (max - min) * priceHeight;

        // at least 40 slots, so a few candles right after the open are not stretched
        double slot = width / Math.Max(bars.Count, 40);
        double X(int i) => (i + 0.5) * slot;
        double body = Math.Max(1, slot * 0.65);

        for (int k = 0; k <= 4; k++)
        {
            double price = max - (max - min) * k / 4, y = Math.Round(Y(price)) + 0.5;
            dc.DrawLine(GridPen, new Point(0, y), new Point(width, y));
            Write(dc, price.ToString("N2"), new Point(width + 8, Math.Clamp(y - 8, 0, height - 16)), Muted);
        }

        double maxVolume = Math.Max(1, bars.Max(b => b.Volume));
        for (int i = 0; i < bars.Count; i++)
        {
            var b = bars[i];
            bool up = b.Close >= b.Open;
            var brush = up ? Up : Down;
            dc.PushOpacity(b.Regular ? 1 : 0.45);
            dc.DrawLine(up ? UpPen : DownPen, new Point(X(i), Y(b.High)), new Point(X(i), Y(b.Low)));
            double top = Y(Math.Max(b.Open, b.Close));
            dc.DrawRectangle(brush, null, new Rect(X(i) - body / 2, top, body, Math.Max(1, Y(Math.Min(b.Open, b.Close)) - top)));
            dc.Pop();
            double v = b.Volume / maxVolume * (height - volumeTop);
            dc.PushOpacity(0.4);
            dc.DrawRectangle(brush, null, new Rect(X(i) - body / 2, height - v, body, v));
            dc.Pop();
        }

        for (int i = 1; i < bars.Count; i++)
            if (!double.IsNaN(_vwap[i - 1]) && !double.IsNaN(_vwap[i]) && bars[i].Regular)
                dc.DrawLine(VwapPen, new Point(X(i - 1), Y(_vwap[i - 1])), new Point(X(i), Y(_vwap[i])));

        var labelYs = new List<double>();
        if (showPrevious)
        {
            dc.DrawLine(PrevPen, new Point(0, Y(_chart.PrevClose)), new Point(width, Y(_chart.PrevClose)));
            Write(dc, "Vortagesschluss", new Point(4, Y(_chart.PrevClose) - 17), Accent);
            labelYs.Add(Y(_chart.PrevClose));
        }
        // marks inside the visible price range only; the scale is not widened for them
        foreach (var level in _levels)
        {
            if (!LevelStyles.TryGetValue(level.Name, out var style) || level.Value < min || level.Value > max) continue;
            double y = Math.Round(Y(level.Value)) + 0.5;
            dc.DrawLine(style.Line, new Point(0, y), new Point(width, y));
            if (labelYs.Any(l => Math.Abs(l - y) < 14)) continue;
            Write(dc, level.Name, new Point(4, y - 17), style.Label);
            labelYs.Add(y);
        }

        // times in the PC's local time; skip labels that would overlap
        double lastLabel = -100;
        for (int i = 0; i < bars.Count; i++)
        {
            if (X(i) - lastLabel < 90 || X(i) < 20 || X(i) > width - 20) continue;
            Write(dc, LocalTime(bars[i].Time), new Point(X(i) - 14, height + 4), Muted);
            lastLabel = X(i);
        }

        if (_mouse is { } m && m.X >= 0 && m.X < width && m.Y >= 0 && m.Y < height)
        {
            int i = (int)(m.X / slot);
            if (i >= bars.Count) return;
            var b = bars[i];
            dc.DrawLine(CrossPen, new Point(X(i), 0), new Point(X(i), height));
            dc.DrawLine(CrossPen, new Point(0, m.Y), new Point(width, m.Y));
            if (m.Y <= priceHeight)
            {
                dc.DrawRectangle(Box, null, new Rect(width + 2, m.Y - 10, axisWidth - 4, 20));
                Write(dc, (max - m.Y / priceHeight * (max - min)).ToString("N2"), new Point(width + 8, m.Y - 8), Text);
            }
            string info = $"{LocalTime(b.Time)}   E {b.Open:N2}   H {b.High:N2}   T {b.Low:N2}   S {b.Close:N2}   Vol {b.Volume:N0}";
            var formatted = Format(info, Text);
            dc.DrawRoundedRectangle(Box, null, new Rect(4, 4, formatted.Width + 16, 24), 5, 5);
            dc.DrawText(formatted, new Point(12, 8));
        }
    }

    private static string LocalTime(long seconds) =>
        DateTimeOffset.FromUnixTimeSeconds(seconds).ToLocalTime().ToString("HH:mm", CultureInfo.InvariantCulture);

    private FormattedText Format(string text, Brush brush) =>
        new(text, CultureInfo.CurrentCulture, FlowDirection.LeftToRight, new Typeface("Segoe UI"), 12, brush,
            VisualTreeHelper.GetDpi(this).PixelsPerDip);

    private void Write(DrawingContext dc, string text, Point at, Brush brush) => dc.DrawText(Format(text, brush), at);

    private static SolidColorBrush Frozen(byte r, byte g, byte b, byte a = 255)
    {
        var brush = new SolidColorBrush(Color.FromArgb(a, r, g, b));
        brush.Freeze();
        return brush;
    }

    private static Pen FrozenPen(Brush brush, double thickness, bool dashed = false)
    {
        var pen = new Pen(brush, thickness);
        if (dashed) pen.DashStyle = DashStyles.Dash;
        pen.Freeze();
        return pen;
    }
}
