# ==============================================================================
# IbkrConnectionTest.ps1 (v19.0, Etappe 3) - read-only connection test for IBKR
# Only for the private PC. It places no orders, stores no passwords and changes nothing in the widget.
# Two ways are tested one after the other:
#   A  Client Portal Gateway (HTTP, https://localhost:5000): login status, accounts, one price snapshot
#   B  IB Gateway / TWS (socket): can the API port be reached, which server version answers
# Run (PowerShell 5.1 or 7):   powershell -ExecutionPolicy Bypass -File .\tools\IbkrConnectionTest.ps1 -Symbol AAPL
# Result: written to ibkr-test-result.txt next to this script (and shown on screen).
# ==============================================================================
param(
    [string]$Symbol = "AAPL",
    [string]$GatewayUrl = "https://localhost:5000/v1/api",
    [int[]]$SocketPorts = @(4001, 4002, 7496, 7497),   # IB Gateway live/paper, TWS live/paper
    [int]$TimeoutSec = 8
)
$ErrorActionPreference = "Continue"
$script:Out = New-Object System.Collections.Generic.List[string]
function Say { param([string]$Text) $script:Out.Add($Text); Write-Host $Text }

# the Client Portal Gateway uses a self-signed certificate on localhost only
$script:SkipCert = ($PSVersionTable.PSEdition -eq "Core")
if (-not $script:SkipCert) {
    # PS 5.1: a script block callback fails on the TLS thread (no runspace), so it has to be compiled; localhost only
    if (-not ("IbkrLocalCert" -as [type])) {
        Add-Type -ReferencedAssemblies System -TypeDefinition @"
using System.Net;
using System.Net.Security;
public static class IbkrLocalCert {
    public static void Enable() {
        ServicePointManager.ServerCertificateValidationCallback = (sender, cert, chain, errors) => {
            var req = sender as HttpWebRequest;
            return errors == SslPolicyErrors.None || (req != null && req.RequestUri.IsLoopback);
        };
    }
}
"@
    }
    [IbkrLocalCert]::Enable()
}
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

function Invoke-Cp {
    param([string]$Path)
    $args2 = @{ Uri = ($GatewayUrl.TrimEnd("/") + $Path); Method = "Get"; TimeoutSec = $TimeoutSec; ErrorAction = "Stop"; Headers = @{ "User-Agent" = "TerminalWidget-IbkrTest" } }
    if ($script:SkipCert) { $args2.SkipCertificateCheck = $true }
    return (Invoke-RestMethod @args2)
}

Say ("IBKR connection test {0}  (PowerShell {1} {2})" -f (Get-Date -Format "yyyy-MM-dd HH:mm"), $PSVersionTable.PSEdition, $PSVersionTable.PSVersion)
Say ""
Say "=== Way A: Client Portal Gateway (HTTP) ==="
$aOk = $false; $aData = "unknown"
try {
    $st = Invoke-Cp "/iserver/auth/status"
    Say ("Gateway reachable. Authenticated: {0}, connected: {1}" -f $st.authenticated, $st.connected)
    if (-not $st.authenticated) { Say "NOT logged in: open $($GatewayUrl -replace '/v1/api$','') in the browser, log in, then run this test again." }
    else {
        $acc = Invoke-Cp "/iserver/accounts"
        Say ("Accounts: {0}" -f (@($acc.accounts) -join ", "))
        $sec = @(Invoke-Cp ("/iserver/secdef/search?symbol={0}&secType=STK" -f [uri]::EscapeDataString($Symbol)))
        $conid = if ($sec.Count -gt 0) { $sec[0].conid } else { $null }
        if ($null -eq $conid) { Say "Symbol $Symbol not found." }
        else {
            Say ("{0}: conid {1} ({2})" -f $Symbol, $conid, $sec[0].companyName)
            $url = "/iserver/marketdata/snapshot?conids=$conid&fields=31,84,86,6509"
            [void](Invoke-Cp $url); Start-Sleep -Seconds 2   # the first call only starts the data stream
            $snap = @(Invoke-Cp $url)[0]
            Say ("Snapshot: last {0}  bid {1}  ask {2}  data type '{3}'" -f $snap."31", $snap."84", $snap."86", $snap."6509")
            Say "  (data type: R = real time, D = delayed, Z = frozen; empty = no market data subscription for this symbol)"
            $aOk = $true; $aData = if ([string]$snap."6509" -match "R") { "real time" } elseif ([string]$snap."6509" -match "^Z") { "frozen (market closed, run again during trading hours)" } elseif ([string]$snap."6509" -match "^[DY]") { "delayed" } else { "no data" }
        }
    }
} catch { Say ("Gateway not reachable or error: {0}" -f $_.Exception.Message); Say "  Start the Client Portal Gateway first (see docs\IBKR-Verbindungstest.md)." }

Say ""
Say "=== Way B: IB Gateway / TWS (socket) ==="
$bOk = $false
foreach ($port in $SocketPorts) {
    $cl = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $cl.BeginConnect("127.0.0.1", $port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(1500)) { Say ("Port {0}: closed" -f $port); continue }
        $cl.EndConnect($iar)
        $ns = $cl.GetStream(); $ns.ReadTimeout = 3000
        # handshake of the TWS API: "API\0" + length-prefixed version range; the server answers with its version
        $ver = [Text.Encoding]::ASCII.GetBytes("v100..176")
        $len = [BitConverter]::GetBytes([int]$ver.Length); [Array]::Reverse($len)
        $pkt = [Text.Encoding]::ASCII.GetBytes("API`0") + $len + $ver
        $ns.Write($pkt, 0, $pkt.Length)
        $buf = New-Object byte[] 256; $n = $ns.Read($buf, 0, 256)
        if ($n -gt 4) { $txt = [Text.Encoding]::ASCII.GetString($buf, 4, $n - 4) -replace "`0", " "; Say ("Port {0}: API answers (server version / time: {1})" -f $port, $txt.Trim()); $bOk = $true }
        else { Say ("Port {0}: open, but no answer (is 'Enable ActiveX and Socket Clients' on and 127.0.0.1 trusted?)" -f $port) }
    } catch { if ($_.Exception.Message -match "refused|verweigert") { Say ("Port {0}: closed (no program listens)" -f $port) } else { Say ("Port {0}: {1}" -f $port, $_.Exception.Message) } } finally { $cl.Close() }
}
Say "Note: way B only proves that the API port answers. Prices and accounts over the socket need IBKR's C# library (TWSAPI), which is not part of this test."

Say ""
Say "=== Summary ==="
Say ("Way A (HTTP):   {0}   data: {1}" -f $(if ($aOk) { "works" } else { "not working" }), $aData)
Say ("Way B (socket): {0}" -f $(if ($bOk) { "port reachable" } else { "no API port reachable" }))
$file = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "ibkr-test-result.txt"
try { [IO.File]::WriteAllLines($file, [string[]]$script:Out.ToArray(), (New-Object System.Text.UTF8Encoding($true))); Say "Result saved: $file" } catch { }
