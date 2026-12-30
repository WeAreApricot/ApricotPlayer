# Optional receiver for ApricotPlayer on Windows. Run in Windows PowerShell on a trusted private network.
# Closing this console invalidates the pairing code. No file, URL, keystroke or arbitrary command is accepted.
[CmdletBinding()]
param([string] $Address)
$ErrorActionPreference = 'Stop'
$addresses = @(Get-NetConnectionProfile | Where-Object NetworkCategory -eq 'Private' | ForEach-Object {
    Get-NetIPAddress -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -AddressState Preferred |
        Where-Object IPAddress -Match '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' |
        Select-Object -ExpandProperty IPAddress
})
if (!$Address) { $Address = $addresses | Select-Object -First 1 }
if (!$Address -or $Address -notin $addresses) { throw 'Choose an IPv4 address on a private home network.' }
if (!('ApricotRemoteWindow' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ApricotRemoteWindow {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string className, string title);
    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hwnd, uint message, IntPtr command, IntPtr argument);
}
'@
}
$udp = [Net.Sockets.UdpClient]::new([Net.IPEndPoint]::new([ipaddress]$Address, 48631))
$udp.Client.ReceiveTimeout = 500
$key = [byte[]]::new(16)
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($key)
$rng.Dispose()
$mac = [Security.Cryptography.HMACSHA256]::new($key)
$encoding = [Text.Encoding]::ASCII
$seen = @{}
$commands = @{ play = 1; pause = 2; next = 3; previous = 4; back = 6; forward = 6 }
try {
    Write-Host "Pairing code: ${Address}:$([Convert]::ToBase64String($key))"
    Write-Host 'Keep this window open. Press Ctrl+C to stop.'
    while ($true) {
        $sender = [Net.IPEndPoint]::new([ipaddress]::Any, 0)
        try { $bytes = $udp.Receive([ref]$sender) }
        catch [Net.Sockets.SocketException] {
            if ($_.Exception.SocketErrorCode -in 'TimedOut','ConnectionReset') { continue }
            throw
        }
        if ($bytes.Length -gt 140) { continue }
        $packet = $encoding.GetString($bytes)
        if ($packet -cnotmatch '\A(AP1 ([0-9]{10}) ([A-F0-9-]{36}) (ping|play|pause|next|previous|back|forward) (10|30|60|300|600)) ([A-Za-z0-9+/]{43}=)\z') { continue }
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        if ([Math]::Abs($now - [long]$Matches[2]) -gt 30) { continue }
        $expected = $mac.ComputeHash($encoding.GetBytes($Matches[1]))
        $tag = [Convert]::FromBase64String($Matches[6])
        $diff = 0
        for ($i = 0; $i -lt 32; $i++) { $diff = $diff -bor ($expected[$i] -bxor $tag[$i]) }
        if ($diff -ne 0) { continue }
        $nonce = $Matches[3]
        foreach ($id in @($seen.Keys)) { if ($seen[$id] -lt $now) { $seen.Remove($id) } }
        if ($seen.ContainsKey($nonce)) { continue }
        $seen[$nonce] = $now + 65
        $window = [ApricotRemoteWindow]::FindWindow('ApricotPlayer2BetaMainWindow', $null)
        if ($window -eq [IntPtr]::Zero) { continue }
        $action = $Matches[4]
        if ($action -ne 'ping') {
            # WM_MEDIA_KEY in apricot-ui-windows/src/win32.rs, with a signed seek in milliseconds.
            $amount = 0
            if ($action -eq 'back') { $amount = -1000 * [int]$Matches[5] }
            if ($action -eq 'forward') { $amount = 1000 * [int]$Matches[5] }
            if (![ApricotRemoteWindow]::PostMessage($window, 0x801e, [IntPtr]($commands[$action]), [IntPtr]$amount)) { continue }
        }
        $reply = $mac.ComputeHash($encoding.GetBytes("OK $packet"))
        [void]$udp.Send($reply, $reply.Length, $sender)
    }
} finally {
    $udp.Close()
    $mac.Dispose()
    [Array]::Clear($key, 0, $key.Length)
}
