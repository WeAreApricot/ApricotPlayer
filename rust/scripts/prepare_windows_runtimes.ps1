# Puts the programs a Windows package bundles in place: mpv and libmpv, FFmpeg
# and Node.js. The local release build and the GitHub workflow both use it, so
# their packages carry the same versions. Files already in place are kept.
$ErrorActionPreference = "Stop"
# Windows PowerShell downloads many times slower while it draws progress.
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$RustRoot = Split-Path -Parent $PSScriptRoot
$Vendor = Join-Path (Split-Path -Parent $RustRoot) "vendor"
$LocalRoot = Join-Path $RustRoot ".cargo-local"
$StampPath = Join-Path $LocalRoot "windows-runtimes.json"

$Mpv = Join-Path $Vendor "mpv\mpv.exe"
$D3dCompiler = Join-Path $Vendor "mpv\d3dcompiler_43.dll"
$LibMpv = Join-Path $LocalRoot "libmpv\libmpv-2.dll"
$Ffmpeg = Join-Path $Vendor "ffmpeg\ffmpeg.exe"
$Node = Join-Path $Vendor "node\node.exe"

# A dated FFmpeg release: the upstream latest tag can disappear while builds rotate.
$FfmpegUrl = "https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/autobuild-2026-12-16-13-58/ffmpeg-N-130073-g2a475454f8-win64-gpl.zip"
$FfmpegHash = "6fb2f10776fca7cf66e2cd7f6a42b6a437a0f5034448cfcc249b41094b8d50fc"
$NodeVersion = "24.18.0"
$NodeHash = "9a4eb5f1c29c6a2e93852ead46b999e284a6a5ca8bab4d4e241d587d025a52de"

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Save-Verified([string]$Url, [string]$Path, [string]$Hash) {
    Write-Host "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing
    if ((Get-Sha256 $Path) -ne $Hash) { throw "SHA-256 verification failed for $Url" }
}

function Expand-Verified([string]$Archive, [string]$Name, [string]$Destination) {
    $Folder = "$Archive.extracted"
    if (-not (Test-Path -LiteralPath $Folder)) {
        & $SevenZip x $Archive "-o$Folder" -y | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "7-Zip failed with exit code $LASTEXITCODE" }
    }
    $Found = Get-ChildItem -LiteralPath $Folder -Filter $Name -File -Recurse | Select-Object -First 1
    if (-not $Found) { throw "$Name was not found in $Archive" }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination) | Out-Null
    Copy-Item -LiteralPath $Found.FullName -Destination $Destination -Force
}

# What the last run put in place: the archive and the hash of each file.
$Stamp = @{}
if (Test-Path -LiteralPath $StampPath) {
    (Get-Content -LiteralPath $StampPath -Raw | ConvertFrom-Json).PSObject.Properties |
        ForEach-Object { $Stamp[$_.Name] = [string]$_.Value }
}

function Test-InPlace([string]$Path, [string]$Source) {
    return (Test-Path -LiteralPath $Path -PathType Leaf) -and
        $Stamp[(Split-Path -Leaf $Path)] -eq "$Source $(Get-Sha256 $Path)"
}

function Set-InPlace([string]$Path, [string]$Source) {
    $Stamp[(Split-Path -Leaf $Path)] = "$Source $(Get-Sha256 $Path)"
    $Stamp | ConvertTo-Json | Set-Content -LiteralPath $StampPath -Encoding utf8
}

$SevenZip = Join-Path $env:ProgramFiles "7-Zip\7z.exe"
if (-not (Test-Path -LiteralPath $SevenZip -PathType Leaf)) { throw "7-Zip was not found" }
$Temporary = Join-Path $LocalRoot ("runtimes-staging-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $Temporary -Force | Out-Null
try {
    # shinchiro keeps only recent builds, so none can be pinned for long.
    # mpv.exe and libmpv come from the same newest x86_64 build, checked
    # against their release digests; the real libmpv tests qualify it.
    $Headers = @{ Accept = "application/vnd.github+json" }
    if ($env:GITHUB_TOKEN) { $Headers.Authorization = "Bearer $env:GITHUB_TOKEN" }
    $Release = Invoke-RestMethod -Uri "https://api.github.com/repos/shinchiro/mpv-winbuild-cmake/releases/latest" -Headers $Headers
    $Player = $Release.assets | Where-Object { $_.name -match '^mpv-x86_64-\d{8}-git-[0-9a-f]+\.7z$' } | Select-Object -First 1
    $Library = $Release.assets | Where-Object { $_.name -match '^mpv-dev-x86_64-\d{8}-git-[0-9a-f]+\.7z$' } | Select-Object -First 1
    foreach ($Asset in @($Player, $Library)) {
        if (-not $Asset -or $Asset.digest -notmatch '^sha256:[0-9a-f]{64}$') { throw "Could not find the mpv x86_64 release assets" }
    }
    if (-not ((Test-InPlace $Mpv $Player.name) -and (Test-InPlace $D3dCompiler $Player.name))) {
        $Archive = Join-Path $Temporary "mpv.7z"
        Save-Verified $Player.browser_download_url $Archive $Player.digest.Substring(7)
        Expand-Verified $Archive "mpv.exe" $Mpv
        Expand-Verified $Archive "d3dcompiler_43.dll" $D3dCompiler
        Set-InPlace $Mpv $Player.name
        Set-InPlace $D3dCompiler $Player.name
    }
    if (-not (Test-InPlace $LibMpv $Library.name)) {
        $Archive = Join-Path $Temporary "libmpv.7z"
        Save-Verified $Library.browser_download_url $Archive $Library.digest.Substring(7)
        Expand-Verified $Archive "libmpv-2.dll" $LibMpv
        Set-InPlace $LibMpv $Library.name
    }
    if (-not (Test-InPlace $Ffmpeg $FfmpegHash)) {
        $Archive = Join-Path $Temporary "ffmpeg.zip"
        Save-Verified $FfmpegUrl $Archive $FfmpegHash
        Expand-Verified $Archive "ffmpeg.exe" $Ffmpeg
        Set-InPlace $Ffmpeg $FfmpegHash
    }
    if (-not (Test-Path -LiteralPath $Node -PathType Leaf) -or (Get-Sha256 $Node) -ne $NodeHash) {
        $Download = Join-Path $Temporary "node.exe"
        Save-Verified "https://nodejs.org/dist/v$NodeVersion/win-x64/node.exe" $Download $NodeHash
        if ((Get-AuthenticodeSignature -LiteralPath $Download).Status -ne "Valid") { throw "Node.js Authenticode verification failed" }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Node) | Out-Null
        Copy-Item -LiteralPath $Download -Destination $Node -Force
    }
}
finally {
    Remove-Item -LiteralPath $Temporary -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "Windows runtimes are ready: $($Player.name), FFmpeg and Node.js $NodeVersion"
