# TerminalWidget 17.2

## Fixed
- Position window, price chart: the popup over a buy / sell / dividend marker did not draw. `$t` (the booking) overwrote `$T` (top edge of the chart); PowerShell names ignore case.
- `SetUnhandledExceptionMode` failed at every 17.1 start because the splash created a window first, so the handler for interface errors was not registered. The block now runs before the splash.

## Changed
- News has the lowest priority: saved news and feeds load only once the news list is shown (also when it is part of the start layout; then after the window is up). Until then there is no unread count, no news alert, no news markers in the chart and no headlines in the dashboard, quick glance or summary.
- Fixed candlestick icon for the taskbar, the windows and the tray. The day-change triangle / pill and its two settings are gone; the tray tooltip still shows the values.
- The window appears right after it is drawn from the cached quotes. Quote refresh, alert check and the rest follow.
- `startup-times.log`: "sichtbar nach" (window visible) and "fertig nach" (start work done), with more steps. Do not compare "sichtbar nach" with the old "Fenster nach".

## Not tested on a real screen
Look of the icon at your display scaling, the hover popup, and the feel of the earlier window. The new start times are not measured yet.
