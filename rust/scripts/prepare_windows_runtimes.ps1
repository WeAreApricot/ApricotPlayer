# Puts the programs a Windows package bundles in place: libmpv, FFmpeg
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

$LibMpv = Join-Path $LocalRoot "libmpv\libmpv-2.dll"
$Ffmpeg = Join-Path $Vendor "ffmpeg\ffmpeg.exe"
$Node = Join-Path $Vendor "node\node.exe"

# The last FFmpeg build of a month: upstream deletes the daily ones after two
# weeks and keeps these for two years.
$FfmpegUrl = "https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/autobuild-2026-11-30-12-45/ffmpeg-N-129410-g7deb6639f9-win64-gpl.zip"
$FfmpegHash = "18fbb8bf7aea6afd9defd850778e71f5944131b7cab49f5e32931fe8826a3822"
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
    # The newest x86_64 build is checked against its release digest; the real
    # libmpv tests qualify it.
    $Headers = @{ Accept = "application/vnd.github+json" }
    if ($env:GITHUB_TOKEN) { $Headers.Authorization = "Bearer $env:GITHUB_TOKEN" }
    $Release = Invoke-RestMethod -Uri "https://api.github.com/repos/shinchiro/mpv-winbuild-cmake/releases/latest" -Headers $Headers
    $Library = $Release.assets | Where-Object { $_.name -match '^mpv-dev-x86_64-\d{8}-git-[0-9a-f]+\.7z$' } | Select-Object -First 1
    if (-not $Library -or $Library.digest -notmatch '^sha256:[0-9a-f]{64}$') { throw "Could not find the libmpv x86_64 release asset" }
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
Write-Host "Windows runtimes are ready: $($Library.name), FFmpeg and Node.js $NodeVersion"
