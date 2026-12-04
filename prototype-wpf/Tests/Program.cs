using System.Net;
using Proto.Core;

int failed = 0, passed = 0;
void Check(string name, bool ok) { if (ok) passed++; else { failed++; Console.WriteLine("FAILED: " + name); } }
bool Near(double a, double b) => Math.Abs(a - b) < 1e-9;

// 2026-12-01 14:00 UTC = 09:00 at gmtoffset -18000; regular session 09:30-16:00 local
const long T = 1796133600;
string Json(string currency, string times, string o, string h, string l, string c, string v) =>
    """
    {"chart":{"result":[{"meta":{"symbol":"TEST","currency":"CUR","gmtoffset":-18000,
    "regularMarketPrice":102,"regularMarketTime":PRICETIME,"chartPreviousClose":100,
    "currentTradingPeriod":{"regular":{"start":REGSTART,"end":REGEND}}},
    "timestamp":[TIMES],"indicators":{"quote":[{"open":[O],"high":[H],"low":[L],"close":[C],"volume":[V]}]}}],"error":null}}
    """.Replace("CUR", currency).Replace("PRICETIME", $"{T + 2400}").Replace("REGSTART", $"{T + 1800}").Replace("REGEND", $"{T + 25200}")
       .Replace("TIMES", times).Replace("[O]", $"[{o}]").Replace("[H]", $"[{h}]").Replace("[L]", $"[{l}]").Replace("[C]", $"[{c}]").Replace("[V]", $"[{v}]");

var one = ChartParser.Parse(Json("USD", $"{T},{T + 1800},{T + 2100},{T + 2400}",
    "100,101,103,null", "150,104,105,106", "99,100,101,101", "101,103,102,null", "500,1000,3000,10"))!;
Check("empty bar is skipped", one.Bars.Count == 3);
Check("pre-market bar", !one.Bars[0].Regular && one.Bars[1].Regular);
Check("pre-market wick is cut", Near(one.Bars[0].High, 101));
Check("previous close from meta", Near(one.PrevClose, 100));
Check("price and change", Near(one.Price, 102) && Near(one.ChangePct, 2));

// VWAP by hand: bar 2 typical (104+100+103)/3 = 102.333..., bar 3 (105+101+102)/3 = 102.666...
var vwap = Indicators.Vwap(one.Bars);
Check("VWAP starts with the regular session", double.IsNaN(vwap[0]));
Check("VWAP first", Near(vwap[1], 307.0 / 3));
Check("VWAP weighted", Near(vwap[2], (307.0 / 3 * 1000 + 308.0 / 3 * 3000) / 4000));

var pence = ChartParser.Parse(Json("GBp", $"{T + 1800}", "10000", "10100", "9900", "10050", "5"))!;
Check("pence become pounds", pence.Currency == "GBP" && Near(pence.Bars[0].Close, 100.5) && Near(pence.Price, 1.02) && Near(pence.PrevClose, 1));
var pounds = ChartParser.Parse(Json("GBP", $"{T + 1800}", "10", "11", "9", "10", "5"))!;
Check("GBP is not divided", Near(pounds.Bars[0].Close, 10));

var days = ChartParser.Parse(Json("USD", $"{T + 1800 - 86400},{T + 1800}", "90,101", "92,102", "89,100", "91,101", "5,5"))!;
Check("several days: only the newest", days.Bars.Count == 1);
Check("several days: previous close from the bars", Near(days.PrevClose, 91));
Check("empty answer", ChartParser.Parse("""{"chart":{"result":null,"error":{}}}""") is null);

// levels by hand: previous day H 92, L 89, C 91 -> P = 272/3; today bars 09:30, 09:35 (opening range), 09:50 (outside the 15 minutes)
var lv = ChartParser.Parse(Json("USD", $"{T + 1800 - 86400},{T + 1800},{T + 2100},{T + 3000}", "90,101,103,104", "92,102,105,110", "89,100,101,103", "91,101,102,107", "5,5,5,5"))!;
double L(string name) => Levels.Compute(lv).Single(x => x.Name == name).Value;
Check("earlier day kept", lv.Earlier.Count == 1 && lv.Bars.Count == 3);
Check("previous day levels", Near(L("Vortageshoch"), 92) && Near(L("Vortagestief"), 89) && Near(L("Vortagesschluss"), 91));
double pivot = 272.0 / 3;
Check("pivot P", Near(L("Pivot P"), pivot));
Check("pivot R/S", Near(L("Pivot R1"), 2 * pivot - 89) && Near(L("Pivot S1"), 2 * pivot - 92) && Near(L("Pivot R2"), pivot + 3) && Near(L("Pivot S2"), pivot - 3));
Check("opening range 15 min", Near(L("Eröffn.spanne Hoch"), 105) && Near(L("Eröffn.spanne Tief"), 100));
Check("opening range 30 min", Levels.Compute(lv, 30).Single(x => x.Name == "Eröffn.spanne Hoch").Value == 110);
Check("day high and low", Near(L("Tageshoch"), 110) && Near(L("Tagestief"), 100));
Check("VWAP of the day", Near(L("VWAP"), 931.0 / 9));
Check("no previous day, no previous levels", !Levels.Compute(one).Any(x => x.Name.StartsWith("Vortages")));

Check("symbols cleaned", string.Join(",", Symbols.Clean(["aapl, msft;AAPL", "bad symbol!", "^gdaxi eurusd=x"])) == "AAPL,MSFT,BAD,^GDAXI,EURUSD=X");
Check("at most 10", Symbols.Clean(Enumerable.Range(1, 15).Select(i => "S" + i)).Count == 10);
Check("widget file", Symbols.FromJson("""{"Symbols":["sap.de","OMV.VI"]}""").Count == 2);
Check("broken file", Symbols.FromJson("{").Count == 0);
Check("url", QuoteFeed.Url("^GDAXI", "1d").Contains("/%5EGDAXI?interval=5m&range=1d"));

// feed: success, one error, then throttling with a growing pause
var clock = DateTimeOffset.FromUnixTimeSeconds(T);
var status = HttpStatusCode.OK;
var feed = new QuoteFeed(new Fake(url => url.Contains("/BAD?") ? (HttpStatusCode.NotFound, "") : (status, Json("USD", $"{T + 1800}", "1", "1", "1", "1", "1"))), () => clock);
var got = new List<FetchResult>();
await feed.LoadAsync(["AAA", "BAD"], r => { lock (got) got.Add(r); });
Check("one good, one error", got.Count == 2 && got.Single(r => r.Symbol == "AAA").Chart is not null && got.Single(r => r.Symbol == "BAD").Error == "HTTP 404");
status = HttpStatusCode.TooManyRequests;
await feed.LoadAsync(["AAA"], _ => { });
Check("throttled: 30 s pause", feed.IsPaused && feed.PausedUntil == clock.AddSeconds(30));
got.Clear();
await feed.LoadAsync(["AAA"], got.Add);
Check("no requests while paused", got.Count == 0);
clock = clock.AddSeconds(31);
await feed.LoadAsync(["AAA"], _ => { });
Check("second pause is 60 s", feed.PausedUntil == clock.AddSeconds(60));
var slow = new QuoteFeed(new Fake(_ => throw new TaskCanceledException()));
got.Clear();
await slow.LoadAsync(["AAA"], got.Add);
Check("time limit is reported", got.Single().Error == "Zeitlimit");
var demo = DemoData.Create("AAPL");
Check("demo data", demo.Bars.Count == 78 && demo.Earlier.Count == 156 && Levels.Compute(demo).Any(x => x.Name == "Pivot P"));

Console.WriteLine($"{passed} passed, {failed} failed");
return failed == 0 ? 0 : 1;

sealed class Fake(Func<string, (HttpStatusCode, string)> answer) : HttpMessageHandler
{
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var (code, body) = answer(request.RequestUri!.AbsoluteUri);
        return Task.FromResult(new HttpResponseMessage(code) { Content = new StringContent(body) });
    }
}
