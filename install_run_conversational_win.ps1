<#
.SYNOPSIS
    Installs and launches Webcam Live AI Video Commentary on Windows 11.

.DESCRIPTION
    Windows 11 counterpart to install_run.sh. Performs the same job:

      1. Creates a Python virtual environment in .venv (if missing).
      2. Installs the Python requirements into it.
      3. Downloads the default Piper voice (amy) into piper_voices\amy (if missing).
      4. Launches webcam_processor_conversational.py, then waits for the user to close it.

    Unlike the Bash script, this one also checks that the prerequisites a
    Windows machine may not have are present, and offers to install them with
    winget: Python itself, and FFmpeg (whose ffplay.exe Piper uses to play
    audio - without it Piper silently writes output.wav instead of speaking).

.PARAMETER SkipChecks
    Skip the prerequisite checks and go straight to installing and running.

.PARAMETER SkipInstall
    Skip dependency installation. Use when the environment is already set up
    and you only want to relaunch the application.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install_run_win.ps1

.EXAMPLE
    .\install_run_win.ps1 -SkipInstall

.NOTES
    Run from the project directory. The script re-anchors itself there, so it
    works from any current directory.
#>

[CmdletBinding()]
param(
    [switch]$SkipChecks,
    [switch]$SkipInstall
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# --- Anchor to the project directory (the folder holding this script) --------

# Resolve the real (physical) path of the project directory. On systems where
# the directory is a junction, symlink, or redirected/mapped path (e.g. a
# network share presented as C:\Users\...\Desktop\Shared but actually living at
# \\host.lan\Data\...), the "requested" and "actual" paths differ. Mixing the
# two views breaks pip's uninstall/rename logic (.deleteme) with WinError 2.
# Resolving once at the start keeps every derived path on one consistent view.
function Resolve-RealPath {
    param([Parameter(Mandatory)][string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $Path }
    try {
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($item.LinkType -and $item.Target) {
            $target = $item.Target
            if ($target -is [array]) { $target = $target[0] }
            if ($target) { return [System.IO.Path]::GetFullPath($target) }
        }
        return $item.FullName
    } catch {
        return $Path
    }
}

$ProjectRoot = $PSScriptRoot
if (-not $ProjectRoot) { $ProjectRoot = (Get-Location).Path }
$ProjectRoot = Resolve-RealPath $ProjectRoot
Set-Location -LiteralPath $ProjectRoot

$VenvDir     = Join-Path $ProjectRoot '.venv'
$VenvPython  = Join-Path $VenvDir 'Scripts\python.exe'
$VenvPiper   = Join-Path $VenvDir 'Scripts\piper.exe'
$Requirements = Join-Path $ProjectRoot 'requirements.txt'
$AppScript   = Join-Path $ProjectRoot 'webcam_processor_conversational.py'
$VoiceRoot   = Join-Path $ProjectRoot 'piper_voices'
$VoiceName   = 'amy'
$VoiceId     = 'en_US-amy-medium'
$VoiceDir    = Join-Path $VoiceRoot $VoiceName

# winget package identifiers (verified against the winget-pkgs catalog)
$WingetPythonId  = 'Python.Python.3.12'
$WingetFfmpegId  = 'Gyan.FFmpeg'

# --- Helpers -----------------------------------------------------------------

function Write-Step {
    param([Parameter(Mandatory)][string]$Message)
    Write-Host $Message
}

function Write-Fail {
    param([Parameter(Mandatory)][string]$Message)
    Write-Host ''
    Write-Host "ERROR: $Message" -ForegroundColor Red
    exit 1
}

# Returns the full path to a usable Python interpreter, or $null.
# Prefers the project venv, then a real `python` on PATH (the Windows Store
# alias lives at WindowsApps\python.exe and is rejected here), then `py`.
function Resolve-Python {
    if (Test-Path -LiteralPath $VenvPython) { return $VenvPython }

    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) {
        $resolved = $cmd.Source
        if ($resolved -and $resolved -notmatch '\\WindowsApps\\') { return $resolved }
    }

    $py = Get-Command py -ErrorAction SilentlyContinue
    if ($py) { return $py.Source }

    return $null
}

# True when the interpreter reports a version >= $Minimum.
function Test-PythonVersion {
    param(
        [Parameter(Mandatory)][string]$PythonExe,
        [Parameter(Mandatory)][version]$Minimum
    )
    try {
        $raw = & $PythonExe '--version' 2>&1
    } catch {
        return $false
    }
    if ($LASTEXITCODE -ne 0) { return $false }

    # Output looks like "Python 3.12.3"
    if ($raw -match '(\d+)\.(\d+)') {
        return ([version]"$($Matches[1]).$($Matches[2])") -ge $Minimum
    }
    return $false
}

function Install-WithWinget {
    param(
        [Parameter(Mandatory)][string]$PackageId,
        [Parameter(Mandatory)][string]$Label
    )

    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        Write-Host "winget is not available on this system." -ForegroundColor Yellow
        Write-Host "Install $Label manually, then re-run this script."
        return $false
    }

    Write-Host "Installing $Label with winget ..."
    & $winget.Source install --id $PackageId --exact --accept-source-agreements --accept-package-agreements

    if ($LASTEXITCODE -ne 0) {
        # 0x8A15002B / -1978335189 = APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE.
        # Despite the name, this commonly means winget's local source index is
        # stale or corrupt and it cannot resolve the package. Try refreshing the
        # source once, then retry the install before giving up.
        if ($LASTEXITCODE -eq -1978335189) {
            Write-Host 'winget could not resolve the package (stale source index?).' -ForegroundColor Yellow
            Write-Host 'Refreshing winget sources and retrying ...'
            & $winget.Source source update --accept-source-agreements 2>&1 | Out-Null
            & $winget.Source install --id $PackageId --exact --accept-source-agreements --accept-package-agreements

            if ($LASTEXITCODE -ne 0) {
                Write-Host "winget still failed (exit code $LASTEXITCODE) after refreshing sources." -ForegroundColor Yellow
                Write-Host 'Try running these commands manually in an elevated PowerShell:'
                Write-Host '  winget source reset --force'
                Write-Host "  winget install --id $PackageId --exact"
                return $false
            }
        } else {
            Write-Host "winget reported exit code $LASTEXITCODE while installing $Label." -ForegroundColor Yellow
            return $false
        }
    }

    # winget adds its link directory to the user PATH in the registry, but a
    # running session does not see that change. Refresh PATH so later lookups
    # in this same run can find the new tool.
    Update-SessionPath

    return $true
}

# Re-reads the persisted Machine and User PATH into this session. winget
# installs portable tools into %LOCALAPPDATA%\Microsoft\WinGet\Links and adds
# that directory to the user PATH; without this refresh the current session
# keeps a stale PATH and cannot see the freshly installed tool.
function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user    = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

# Locates ffplay.exe without relying on PATH.
#
# winget installs FFmpeg as a *portable* package: the real exe lands in a
# versioned directory under %LOCALAPPDATA%\Microsoft\WinGet\Packages, and a
# shim is placed in %LOCALAPPDATA%\Microsoft\WinGet\Links. That Links directory
# is normally on PATH, but not always in the session that performed the
# install, so a PATH-only check would report FFmpeg as missing on every run and
# re-trigger the install. Probe the known locations directly.
function Resolve-Ffplay {
    # 1. Already resolvable on PATH?
    $onPath = Get-Command ffplay -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }

    # 2. The winget shim directory (this is where portable installs link to).
    $linksDir = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'
    $shim = Join-Path $linksDir 'ffplay.exe'
    if (Test-Path -LiteralPath $shim) { return $shim }

    # 3. Scan winget's portable package directories for any FFmpeg install.
    $packagesRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (Test-Path -LiteralPath $packagesRoot) {
        $found = Get-ChildItem -LiteralPath $packagesRoot -Filter 'ffplay.exe' -Recurse -File -ErrorAction SilentlyContinue |
                 Select-Object -First 1
        if ($found) { return $found.FullName }
    }

    # 4. Last resort: a machine-wide FFmpeg install outside winget.
    #    Note: ${env:ProgramFiles(x86)} needs the brace form because the
    #    variable name contains parentheses.
    $programFilesX86 = ${env:ProgramFiles(x86)}
    foreach ($dir in @("$env:ProgramFiles\ffmpeg\bin", $(if ($programFilesX86) { "$programFilesX86\ffmpeg\bin" }))) {
        if (-not $dir) { continue }
        $candidate = Join-Path $dir 'ffplay.exe'
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }

    return $null
}

# Reports what the ffplay probe checked and what it found, for troubleshooting.
function Show-FfplayDiagnostics {
    Write-Host ''
    Write-Host '--- ffplay diagnostics ---' -ForegroundColor Cyan
    Write-Host "LOCALAPPDATA = $env:LOCALAPPDATA"

    $onPath = Get-Command ffplay -ErrorAction SilentlyContinue
    Write-Host "Get-Command ffplay -> $(if ($onPath) { $onPath.Source } else { 'not on PATH' })"

    $linksDir = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'
    $shim = Join-Path $linksDir 'ffplay.exe'
    Write-Host "WinGet Links shim ($shim) -> $(if (Test-Path -LiteralPath $shim) { 'EXISTS' } else { 'missing' })"

    $packagesRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    Write-Host "WinGet Packages root ($packagesRoot) -> $(if (Test-Path -LiteralPath $packagesRoot) { 'exists' } else { 'missing' })"
    if (Test-Path -LiteralPath $packagesRoot) {
        $all = Get-ChildItem -LiteralPath $packagesRoot -Filter 'ffplay.exe' -Recurse -File -ErrorAction SilentlyContinue
        Write-Host "  ffplay.exe found under Packages: $($all.Count)"
        $all | Select-Object -First 3 | ForEach-Object { Write-Host "    $($_.FullName)" }
    }

    $resolved = Resolve-Ffplay
    Write-Host "Resolve-Ffplay -> $(if ($resolved) { $resolved } else { 'NOT FOUND' })"
    Write-Host '--- end diagnostics ---' -ForegroundColor Cyan
    Write-Host ''
}

# --- Console setup ----------------------------------------------------------

try {
    Clear-Host
} catch {
    # Clear-Host can fail in hosts without a console; not fatal.
    Write-Verbose 'Clear-Host unavailable in this host; continuing.'
}

Write-Host 'Webcam Live AI Video Commentary - Windows setup'
Write-Host "Project directory: $ProjectRoot"
Write-Host ''

if (-not (Test-Path -LiteralPath $AppScript)) {
    Write-Fail "webcam_processor_conversational.py not found in $ProjectRoot. Run this script from the project directory."
}
if (-not (Test-Path -LiteralPath $Requirements)) {
    Write-Fail 'requirements.txt not found. The project files may be incomplete.'
}

# --- Prerequisite checks ----------------------------------------------------

$PythonExe = $null
$ffplay = $null

if (-not $SkipChecks) {

    # Python -----------------------------------------------------------------
    $PythonExe = Resolve-Python
    if (-not $PythonExe) {
        Write-Host 'Python 3 was not found on this system.' -ForegroundColor Yellow
        $answer = Read-Host "Install Python 3.12 with winget now? [Y/n]"
        if ($answer -notmatch '^(n|N)') {
            if (-not (Install-WithWinget -PackageId $WingetPythonId -Label 'Python 3.12')) {
                Write-Fail 'Python is required. Install it from https://www.python.org/downloads/ and re-run.'
            }
            $PythonExe = Resolve-Python
        }
        if (-not $PythonExe) {
            Write-Fail 'Python is required. Install it from https://www.python.org/downloads/ and re-run.'
        }
    }

    if (-not (Test-PythonVersion -PythonExe $PythonExe -Minimum ([version]'3.9'))) {
        Write-Fail "Python 3.9 or newer is required, but the interpreter on PATH is older. Install a current Python 3 and re-run."
    }

    # FFmpeg / ffplay -------------------------------------------------------
    # Piper plays audio through ffplay. Without it, Piper falls back to
    # writing output.wav, so the commentary would be silent.
    $ffplay = Resolve-Ffplay
    if (-not $ffplay) {
        Write-Host 'ffplay (from FFmpeg) was not found, so Piper cannot play audio.' -ForegroundColor Yellow
        Show-FfplayDiagnostics
        $answer = Read-Host "Install FFmpeg with winget now? [Y/n]"
        if ($answer -notmatch '^(n|N)') {
            Install-WithWinget -PackageId $WingetFfmpegId -Label 'FFmpeg' | Out-Null
        }
        $ffplay = Resolve-Ffplay
        if (-not $ffplay) {
            Write-Host 'Continuing without ffplay: Piper will write output.wav instead of speaking.' -ForegroundColor Yellow
            Write-Host 'To get audio, install FFmpeg and make sure ffplay.exe is on your PATH.'
            Show-FfplayDiagnostics
        }
    }
}

# --- Virtual environment ----------------------------------------------------

if (-not (Test-Path -LiteralPath $VenvPython)) {
    Write-Step 'Creating virtual environment ...'
    if (-not $PythonExe) { $PythonExe = Resolve-Python }
    if (-not $PythonExe) {
        Write-Fail 'No Python interpreter available to create the virtual environment.'
    }
    & $PythonExe -m venv $VenvDir
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $VenvPython)) {
        Write-Fail 'Failed to create the virtual environment. Check that Python installed the venv module.'
    }
}

# Re-anchor the venv paths to their physical location. The project root was
# already resolved above, but the venv itself can still be a reparse point on
# some setups; resolving here guarantees pip and the app see one path view.
$VenvPython = Resolve-RealPath $VenvPython
$VenvPiper  = Resolve-RealPath $VenvPiper

# --- Requirements -----------------------------------------------------------

if (-not $SkipInstall) {
    Write-Step 'Installing program requirements ...'

    # Not --quiet here: if a package fails to build or download, the user needs
    # to see pip's error output, not just a non-zero exit code.
    & $VenvPython -m pip install --upgrade pip
    if ($LASTEXITCODE -ne 0) { Write-Fail 'Failed to upgrade pip inside the virtual environment.' }

    & $VenvPython -m pip install -r $Requirements
    if ($LASTEXITCODE -ne 0) { Write-Fail 'Failed to install the requirements. Check your network connection and re-run.' }
}

if (-not (Test-Path -LiteralPath $VenvPiper)) {
    Write-Fail "piper was not installed into the virtual environment (missing $VenvPiper). Re-run without -SkipInstall."
}

# --- Piper voice ------------------------------------------------------------

if (-not (Test-Path -LiteralPath $VoiceDir)) {
    Write-Step "Installing Piper voice: $VoiceName ..."
    New-Item -ItemType Directory -Path $VoiceDir -Force | Out-Null
    Push-Location -LiteralPath $VoiceDir
    try {
        # download_voices writes into the current directory by default.
        & $VenvPython -m piper_tts.download_voices $VoiceId
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Voice download reported exit code $LASTEXITCODE." -ForegroundColor Yellow
        }
    } finally {
        Pop-Location
    }
}

if (-not (Get-ChildItem -LiteralPath $VoiceDir -Filter '*.onnx' -File -ErrorAction SilentlyContinue)) {
    Write-Fail "No Piper voice model found in $VoiceDir. The application needs a .onnx voice file to speak."
}

# --- Launch -----------------------------------------------------------------

Write-Step 'Launching Webcam Live Video Processor ...'

# The app calls `piper` and `ffplay` by name via subprocess, so both must be
# on PATH when the app runs. The venv's Scripts directory (where piper.exe
# lives) is not automatically added to a child process's PATH, and FFmpeg's
# winget Links directory may not be on PATH in this session either. Add both
# so the app can find them.
$venvScriptsDir = Split-Path -Parent $VenvPython
if ($venvScriptsDir -and ($env:Path -notlike "*$venvScriptsDir*")) {
    $env:Path = "$env:Path;$venvScriptsDir"
}

$ffplayDir = Split-Path -Parent $ffplay
if ($ffplayDir -and ($env:Path -notlike "*$ffplayDir*")) {
    $env:Path = "$env:Path;$ffplayDir"
}

$process = Start-Process -FilePath $VenvPython -ArgumentList @($AppScript) -WorkingDirectory $ProjectRoot -PassThru -NoNewWindow

# Mirrors the Bash script's trap: stop the app on Ctrl+C or on normal exit.
$Global:AppProcess = $process
$null = Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action {
    $proc = $Global:AppProcess
    if ($proc -and -not $proc.HasExited) {
        Write-Host 'Exiting ...'
        try {
            $proc.Kill()
            $proc.WaitForExit()
        } catch {
            # Already gone; nothing to clean up.
            Write-Verbose "Application process already exited: $($_.Exception.Message)"
        }
    }
}

Write-Host ''
Write-Host '*** Press Enter or Ctrl+C to close Webcam Live. ***'
Write-Host ''

# Wait for the application, but stay responsive to Enter. If the host has no
# readable console input (ISE, some CI hosts), fall back to a plain wait.
try {
    while (-not $process.HasExited) {
        if ($Host.UI.RawUI.KeyAvailable) {
            [void]$Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
            break
        }
        Start-Sleep -Milliseconds 200
    }
} catch {
    $process.WaitForExit()
}

if (-not $process.HasExited) {
    Write-Host 'Exiting ...'
    try {
        $process.Kill()
        $process.WaitForExit()
    } catch {
        # Already gone; nothing to clean up.
        Write-Verbose "Application process already exited: $($_.Exception.Message)"
    }
}