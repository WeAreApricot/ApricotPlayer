# The whole Windows release package in one command: puts the bundled programs
# in place, plays real media with them, builds the installer and the portable
# ZIP with build_stable_release.ps1 and checks both. Windows releases are built
# with this on the developer's computer; rust-windows-package.yml runs the same
# script as a fallback. It publishes nothing.
param(
    [ValidateSet("beta", "stable")]
    [string]$Channel = "stable"
)

$ErrorActionPreference = "Stop"
$RustRoot = Split-Path -Parent $PSScriptRoot
$RepoRoot = Split-Path -Parent $RustRoot
$Work = Join-Path $RustRoot (".cargo-local\package-check-" + [Guid]::NewGuid().ToString("N"))
$Watch = [Diagnostics.Stopwatch]::StartNew()
function Write-Step([string]$Name) { Write-Host ("[{0:mm\:ss}] {1}" -f $Watch.Elapsed, $Name) }

$OldMpv, $OldFfmpeg, $OldRelease = $env:APRICOT_TEST_MPV, $env:APRICOT_TEST_FFMPEG, $env:APRICOT_RELEASE_DIR
$Shell = Get-Process -Id $PID
$OldPriority = $Shell.PriorityClass
Push-Location $RustRoot
try {
    # The build uses every core; speech, music and other programs come first.
    $Shell.PriorityClass = "BelowNormal"
    if (-not $env:APRICOT_GOOGLE_CLIENT_ID -and -not (Test-Path -LiteralPath "local-dist\apricot-sync\windows.dpapi")) {
        throw "No Google desktop client: a release must not lose Google Drive sync"
    }
    Write-Step "Preparing the bundled programs"
    & (Join-Path $PSScriptRoot "prepare_windows_runtimes.ps1")

    Write-Step "Qualifying real playback"
    # The real libmpv tests find libmpv next to mpv.exe.
    New-Item -ItemType Directory -Path $Work -Force | Out-Null
    Copy-Item -LiteralPath "$RepoRoot\vendor\mpv\mpv.exe", "$RepoRoot\vendor\mpv\d3dcompiler_43.dll", ".cargo-local\libmpv\libmpv-2.dll" -Destination $Work
    $env:APRICOT_TEST_MPV = Join-Path $Work "mpv.exe"
    $env:APRICOT_TEST_FFMPEG = Join-Path $RepoRoot "vendor\ffmpeg\ffmpeg.exe"
    cargo test -p apricot-playback real_libmpv --locked -- --ignored --test-threads=1
    if ($LASTEXITCODE -ne 0) { throw "The real libmpv tests failed" }

    Write-Step "Building the installer and the portable ZIP"
    & (Join-Path $PSScriptRoot "build_stable_release.ps1") -Channel $Channel | Tee-Object -Variable Lines | Out-Host
    $Release = ($Lines | Where-Object { $_ -like "STABLE_FILES=*" } | Select-Object -Last 1) -replace '^STABLE_FILES=', ''
    if (-not $Release) { throw "The build did not report its folder" }

    Write-Step "Checking the package"
    Expand-Archive -LiteralPath (Join-Path $Release "ApricotPlayer.zip") -DestinationPath (Join-Path $Work "zip")
    $Root = Join-Path $Work "zip\ApricotPlayer"
    $Runtime = if ($Channel -eq "beta") { $Root } else { Join-Path $Root "_internal" }
    if ((Get-FileHash -LiteralPath (Join-Path $Runtime "assets\LICENSE.txt")).Hash -ne (Get-FileHash -LiteralPath (Join-Path $RepoRoot "LICENSE")).Hash) {
        throw "Missing or incorrect license in the portable package"
    }
    $Info = Get-Content -LiteralPath (Join-Path $Runtime "build-info.json") -Raw | ConvertFrom-Json
    if ($Info.dirty -or $Info.commit -ne (git rev-parse HEAD).Trim()) { throw "The package was not built from the current commit" }
    $env:APRICOT_RELEASE_DIR = $Release
    cargo test --locked -p apricot-updater --features stable-identity --test release_files -- --ignored
    if ($LASTEXITCODE -ne 0) { throw "The updater rejected the installer or ZIP" }
    foreach ($Check in "--qualification-smoke", "--qualification-ytdlp", "--qualification-youtube-helper", "--qualification-playback") {
        $Run = Start-Process -FilePath (Join-Path $Root "ApricotPlayer.exe") -ArgumentList $Check -Wait -PassThru -WindowStyle Hidden
        if ($Run.ExitCode -ne 0) { throw "$Check failed with exit code $($Run.ExitCode)" }
        Write-Host "$Check passed"
    }
    Get-Content -LiteralPath (Join-Path $Release "SHA256SUMS.txt")
    Write-Step "Done: $Release"
}
finally {
    $env:APRICOT_TEST_MPV, $env:APRICOT_TEST_FFMPEG, $env:APRICOT_RELEASE_DIR = $OldMpv, $OldFfmpeg, $OldRelease
    $Shell.PriorityClass = $OldPriority
    Pop-Location
    Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
}
