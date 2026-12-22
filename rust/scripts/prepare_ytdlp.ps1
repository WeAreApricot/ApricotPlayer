param(
    [string]$OutputDir = ""
)

$ErrorActionPreference = "Stop"
$RustRoot = Split-Path -Parent $PSScriptRoot
$LocalRoot = Join-Path $RustRoot ".cargo-local"
if (-not $OutputDir) {
    $OutputDir = Join-Path $LocalRoot "yt-dlp"
}

$Version = "2026.08.19"
$DownloadUrl = "https://github.com/yt-dlp/yt-dlp/releases/download/$Version/yt-dlp_win.zip"
$ExpectedHash = "30b4c14aafab6082becff7881e41b76df46dc43ea7633479410a91e29da492bf"

function Get-FullPath([string]$Path) {
    return [System.IO.Path]::GetFullPath($Path)
}

function Assert-PathInside([string]$Path, [string]$Parent, [string]$Label) {
    $fullPath = Get-FullPath $Path
    $fullParent = (Get-FullPath $Parent).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    if (-not $fullPath.StartsWith($fullParent, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "$Label must stay inside $fullParent"
    }
    return $fullPath
}

$OutputDir = Assert-PathInside $OutputDir $LocalRoot "yt-dlp output"
$Program = Join-Path $OutputDir "yt-dlp_win\yt-dlp.exe"
$Stamp = Join-Path $OutputDir "archive.sha256"
if ((Test-Path -LiteralPath $Program -PathType Leaf) -and (Test-Path -LiteralPath $Stamp -PathType Leaf) -and
    (Get-Content -LiteralPath $Stamp -Raw).Trim() -eq $ExpectedHash) {
    Write-Output "YTDLP_READY=$Program"
    return
}

$Token = [Guid]::NewGuid().ToString("N")
$TemporaryRoot = Assert-PathInside (Join-Path $LocalRoot "yt-dlp-staging-$Token") $LocalRoot "yt-dlp staging"
$Archive = Join-Path $TemporaryRoot "yt-dlp_win.zip"
$StagedOutput = Join-Path $TemporaryRoot "ready"

try {
    New-Item -ItemType Directory -Path $StagedOutput -Force | Out-Null
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $Archive -UseBasicParsing
    $hash = (Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne $ExpectedHash) {
        throw "yt-dlp SHA-256 verification failed"
    }
    Expand-Archive -LiteralPath $Archive -DestinationPath (Join-Path $StagedOutput "yt-dlp_win")
    if (-not (Test-Path -LiteralPath (Join-Path $StagedOutput "yt-dlp_win\yt-dlp.exe") -PathType Leaf)) {
        throw "yt-dlp.exe is missing from the archive"
    }
    Set-Content -LiteralPath (Join-Path $StagedOutput "archive.sha256") -Value $ExpectedHash -Encoding ascii
    if (Test-Path -LiteralPath $OutputDir) {
        Remove-Item -LiteralPath $OutputDir -Recurse -Force
    }
    Move-Item -LiteralPath $StagedOutput -Destination $OutputDir
    Write-Output "YTDLP_READY=$Program"
}
finally {
    if (Test-Path -LiteralPath $TemporaryRoot) {
        Remove-Item -LiteralPath $TemporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
