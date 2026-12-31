param(
    [string]$OutputDir = "",
    [switch]$SkipChecks,
    # "beta" builds the distributed 2.0 beta, which installs GitHub updates.
    [ValidateSet("local-only", "beta", "stable")]
    [string]$Channel = "local-only",
    # ApricotPlayer 2.0 in place of the Python version: Python's folders,
    # ApricotPlayer.exe and Python's installer identity.
    [switch]$Stable
)

$ErrorActionPreference = "Stop"
$RustRoot = Split-Path -Parent $PSScriptRoot
$LocalDistRoot = Join-Path $RustRoot "local-dist"
if (-not $OutputDir) {
    $OutputDir = Join-Path $LocalDistRoot "ApricotPlayer2Beta"
}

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

$OutputDir = Assert-PathInside $OutputDir $LocalDistRoot "Local beta output"
$OutputParent = Split-Path -Parent $OutputDir
$StagingDir = Join-Path $OutputParent ("." + (Split-Path -Leaf $OutputDir) + ".staging-" + [Guid]::NewGuid().ToString("N"))
$BackupDir = Join-Path $OutputParent ("." + (Split-Path -Leaf $OutputDir) + ".backup-" + [Guid]::NewGuid().ToString("N"))
Assert-PathInside $StagingDir $LocalDistRoot "Build staging directory" | Out-Null
Assert-PathInside $BackupDir $LocalDistRoot "Build backup directory" | Out-Null

Push-Location $RustRoot
try {
    if (-not $SkipChecks) {
        cargo test --workspace
        if ($LASTEXITCODE -ne 0) { throw "cargo test failed with exit code $LASTEXITCODE" }
        cargo clippy --workspace --all-targets -- -D warnings
        if ($LASTEXITCODE -ne 0) { throw "cargo clippy failed with exit code $LASTEXITCODE" }
    }

    $Features = @()
    if ($Channel -eq "stable") { $Features += "apricot-player/release-stable" }
    if ($Channel -eq "beta") { $Features += "apricot-player/release-beta" }
    if ($Stable) { $Features += "apricot-player/stable-identity" }
    if ($Features.Count -gt 0) {
        cargo build --release -p apricot-player --features ($Features -join ",")
    }
    else {
        cargo build --release -p apricot-player
    }
    if ($LASTEXITCODE -ne 0) { throw "cargo build failed with exit code $LASTEXITCODE" }

    $BuiltExe = Join-Path $RustRoot "target\release\apricot-player.exe"
    if (-not (Test-Path -LiteralPath $BuiltExe -PathType Leaf)) {
        throw "Rust executable was not produced at $BuiltExe"
    }

    $Metadata = cargo metadata --no-deps --format-version 1 | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0) { throw "cargo metadata failed with exit code $LASTEXITCODE" }
    $Package = $Metadata.packages | Where-Object { $_.name -eq "apricot-player" } | Select-Object -First 1
    if (-not $Package) { throw "apricot-player package metadata was not found" }
    $Commit = (git rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw "git rev-parse failed with exit code $LASTEXITCODE" }
    $GitStatus = @(git status --porcelain --untracked-files=no -- ":/" ":(exclude,top)CLAUDE.md")
    if ($LASTEXITCODE -ne 0) { throw "git status failed with exit code $LASTEXITCODE" }
    $Dirty = $GitStatus.Count -gt 0
    $RustVersion = ((rustc --version) | Select-Object -First 1).Trim()
    if ($LASTEXITCODE -ne 0) { throw "rustc --version failed with exit code $LASTEXITCODE" }

    New-Item -ItemType Directory -Path $StagingDir -Force | Out-Null
    $ApplicationId = if ($Stable) { "ApricotPlayer" } else { "ApricotPlayer.RustBeta" }
    $ProductName = if ($Stable) { "ApricotPlayer" } else { "ApricotPlayer 2 Beta" }
    $ExecutableName = if ($Stable) { "ApricotPlayer.exe" } else { "ApricotPlayer2Beta.exe" }
    $AppDataName = if ($Stable) { "ApricotPlayer" } else { "ApricotPlayer2Beta" }
    Copy-Item -LiteralPath $BuiltExe -Destination (Join-Path $StagingDir $ExecutableName)
    $NvdaSource = Join-Path (Split-Path -Parent $RustRoot) "vendor\nvda\nvdaControllerClient64.dll"
    if (-not (Test-Path -LiteralPath $NvdaSource -PathType Leaf)) {
        throw "Bundled NVDA Controller Client was not found at $NvdaSource"
    }
    $NvdaDestination = Join-Path $StagingDir "nvda"
    New-Item -ItemType Directory -Path $NvdaDestination -Force | Out-Null
    Copy-Item -LiteralPath $NvdaSource -Destination $NvdaDestination
    $MpvDestination = Join-Path $StagingDir "mpv"
    New-Item -ItemType Directory -Path $MpvDestination -Force | Out-Null
    $LibMpvSource = Join-Path $RustRoot ".cargo-local\libmpv\libmpv-2.dll"
    if (-not (Test-Path -LiteralPath $LibMpvSource -PathType Leaf)) {
        & (Join-Path $PSScriptRoot "prepare_libmpv.ps1")
        if ($LASTEXITCODE -ne 0) { throw "libmpv preparation failed with exit code $LASTEXITCODE" }
    }
    Copy-Item -LiteralPath $LibMpvSource -Destination $MpvDestination
    $ComponentsDestination = Join-Path $StagingDir "components"
    New-Item -ItemType Directory -Path $ComponentsDestination -Force | Out-Null
    # The folder build: the one-file program unpacks itself on every start.
    & (Join-Path $PSScriptRoot "prepare_ytdlp.ps1")
    $YtDlpSource = Join-Path $RustRoot ".cargo-local\yt-dlp\yt-dlp_win"
    if (-not (Test-Path -LiteralPath (Join-Path $YtDlpSource "yt-dlp.exe") -PathType Leaf)) {
        throw "yt-dlp was not found at $YtDlpSource"
    }
    Copy-Item -LiteralPath $YtDlpSource -Destination $ComponentsDestination -Recurse
    $FfmpegSource = Join-Path (Split-Path -Parent $RustRoot) "vendor\ffmpeg\ffmpeg.exe"
    if (-not (Test-Path -LiteralPath $FfmpegSource -PathType Leaf)) {
        throw "Bundled FFmpeg executable was not found at $FfmpegSource"
    }
    $FfmpegDestination = Join-Path $StagingDir "ffmpeg"
    New-Item -ItemType Directory -Path $FfmpegDestination -Force | Out-Null
    Copy-Item -LiteralPath $FfmpegSource -Destination $FfmpegDestination
    # Python bundles Node.js so yt-dlp can solve YouTube's JavaScript challenges.
    $NodeSource = Join-Path (Split-Path -Parent $RustRoot) "vendor\node\node.exe"
    if (-not (Test-Path -LiteralPath $NodeSource -PathType Leaf)) {
        throw "Bundled Node.js executable was not found at $NodeSource"
    }
    $NodeDestination = Join-Path $StagingDir "node"
    New-Item -ItemType Directory -Path $NodeDestination -Force | Out-Null
    Copy-Item -LiteralPath $NodeSource -Destination $NodeDestination
    $DefaultReachedSound = Join-Path (Split-Path -Parent $RustRoot) "assets\default_reached.wav"
    if (-not (Test-Path -LiteralPath $DefaultReachedSound -PathType Leaf)) {
        throw "Bundled default reached sound was not found at $DefaultReachedSound"
    }
    $AssetsDestination = Join-Path $StagingDir "assets"
    New-Item -ItemType Directory -Path $AssetsDestination -Force | Out-Null
    Copy-Item -LiteralPath $DefaultReachedSound -Destination $AssetsDestination
    # Existing updaters allow assets, but reject new top-level ZIP entries.
    Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $RustRoot) "LICENSE") -Destination (Join-Path $AssetsDestination "LICENSE.txt")
    $MetadataDirectory = $StagingDir
    if ($Stable -and $Channel -eq "stable") {
        # Python 1.0.21 accepts only the executable and _internal in its ZIP.
        $MetadataDirectory = Assert-PathInside (Join-Path $StagingDir "_internal") $StagingDir "Compatibility runtime"
        New-Item -ItemType Directory -Path $MetadataDirectory | Out-Null
        Get-ChildItem -LiteralPath $StagingDir -Force |
            Where-Object { $_.Name -ne $ExecutableName -and $_.Name -ne "_internal" } |
            ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination $MetadataDirectory }
    }
    $BuildInfo = [ordered]@{
        schema_version = 1
        application_id = $ApplicationId
        product_name = $ProductName
        executable_name = $ExecutableName
        version = [string]$Package.version
        commit = $Commit
        dirty = $Dirty
        built_at_utc = [DateTime]::UtcNow.ToString("o")
        rust = $RustVersion
        data_schema_version = 1
        update_channel = $Channel
        app_data_directory = "%APPDATA%\$AppDataName"
        bundled_components = [ordered]@{
            nvda_controller_client = "nvda/nvdaControllerClient64.dll"
            libmpv = "mpv/libmpv-2.dll"
            yt_dlp = "components/yt-dlp_win/yt-dlp.exe"
            yt_dlp_version = "2026.08.19"
            ffmpeg = "ffmpeg/ffmpeg.exe"
            node = "node/node.exe"
        }
    }
    $BuildInfo | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $MetadataDirectory "build-info.json") -Encoding utf8

    $ManifestFiles = @()
    Get-ChildItem -LiteralPath $StagingDir -File -Recurse | Sort-Object FullName | ForEach-Object {
        $Relative = $_.FullName.Substring($StagingDir.Length).TrimStart('\', '/').Replace('\', '/')
        $ManifestFiles += [ordered]@{
            path = $Relative
            sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            bytes = $_.Length
        }
    }
    $Manifest = [ordered]@{
        schema_version = 1
        application_id = $ApplicationId
        files = $ManifestFiles
    }
    $Manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $MetadataDirectory "package-manifest.json") -Encoding utf8

    New-Item -ItemType Directory -Path $OutputParent -Force | Out-Null
    if (Test-Path -LiteralPath $OutputDir) {
        Move-Item -LiteralPath $OutputDir -Destination $BackupDir
    }
    try {
        Move-Item -LiteralPath $StagingDir -Destination $OutputDir
    }
    catch {
        if ((Test-Path -LiteralPath $BackupDir) -and -not (Test-Path -LiteralPath $OutputDir)) {
            Move-Item -LiteralPath $BackupDir -Destination $OutputDir
        }
        throw
    }
    if (Test-Path -LiteralPath $BackupDir) {
        Remove-Item -LiteralPath $BackupDir -Recurse -Force
    }
    Write-Output "LOCAL_BETA_BUILD=$OutputDir"
}
finally {
    Pop-Location
    if (Test-Path -LiteralPath $StagingDir) {
        Remove-Item -LiteralPath $StagingDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
