# Session Notes: Windows Installer Addition

**Date:** 2026-12-15  
**Session:** Added Windows 11 support alongside existing Linux installer  
**Update (later same day):** Fixed a bug where the installer re-prompted to
install FFmpeg on every run (see "Bug Fix" section below).

## What Was Done

### 1. Created Windows PowerShell installer
**File:** `install_run_win.ps1`

This is the Windows 11 equivalent of `install_run.sh`. It performs the same core tasks:
- Creates a Python virtual environment in `.venv` (if missing)
- Installs Python requirements from `requirements.txt`
- Downloads the Piper "amy" voice into `piper_voices\amy` (if missing)
- Launches `webcam_processor.py` and waits for user input to terminate

**Windows-specific additions:**
- Checks for Python 3.9+ (rejects the Windows Store `python.exe` alias, which is a stub)
- Checks for FFmpeg/ffplay, which Piper uses for audio playback
- Offers to install missing prerequisites via `winget` (Windows Package Manager)
- Proper exit code propagation (1 on failure, 0 on success)
- Supports `-SkipChecks` and `-SkipInstall` switches for repeated launches

### 2. Updated README.md
**File:** `README.md` (backup at `README.md.bak`)

- Changed installation section to cover both Linux and Windows
- Added Windows-specific instructions including the required `-ExecutionPolicy Bypass` flag
- Documented the FFmpeg/winget prerequisite behavior

## How to Test on Windows

### Prerequisites
- Windows 11 (or Windows 10 with PowerShell 5.1+)
- Internet connection (for downloading Python packages and the Piper voice)
- An AI server running at `localhost:11434` (Ollama) or `localhost:9931` (llama-server)
- A working webcam

### Installation Steps

1. **Download and extract the project:**
   - Download the project ZIP file
   - Extract it to a convenient location (e.g., `C:\Projects\Webcam_Live_AI_Video_Commentary`)

2. **Open PowerShell in the project directory:**
   - Option A: Shift+right-click in the folder → "Open PowerShell window here"
   - Option B: Open PowerShell, then `cd` to the project directory
   - Option C: Type `powershell` in Windows Explorer's address bar

3. **Run the installer:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install_run_win.ps1
   ```

4. **Follow the prompts:**
   - If Python is missing, the script will offer to install it via `winget`
   - If FFmpeg is missing, the script will offer to install it via `winget`
   - The script will create the virtual environment and install dependencies
   - The script will download the Piper "amy" voice (~60 MB)
   - The application will launch and start processing webcam frames

5. **To stop the application:**
   - Press Enter in the PowerShell window, or
   - Press Ctrl+C

### Useful Switches

- **Skip prerequisite checks** (if you've already verified Python and FFmpeg):
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\install_run_win.ps1 -SkipChecks
  ```

- **Skip dependency installation** (if the environment is already set up):
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\install_run_win.ps1 -SkipInstall
  ```

- **Both switches:**
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\install_run_win.ps1 -SkipChecks -SkipInstall
  ```

## Validation Performed

The script was validated using:
- **PowerShell 7.4.6** (installed locally for testing)
- **AST parser** — confirmed zero syntax errors
- **PSScriptAnalyzer** — no errors; only stylistic warnings (Write-Host usage, which is appropriate for a console installer)
- **Functional testing** with stubbed environment:
  - Full happy path (create venv, install requirements, download voice, launch app)
  - `-SkipInstall` switch (relaunch only)
  - Missing `requirements.txt` (clean failure with exit code 1)
  - Missing `webcam_processor.py` (clean failure with exit code 1)
  - Missing `piper.exe` in venv (clean failure with guidance)
  - Voice download step (verified the `.onnx` file is created)
  - Exit code propagation (1 on failure, 0 on success)

## Known Limitations / Future Considerations

1. **Execution policy:** Windows blocks unsigned scripts by default. The `-ExecutionPolicy Bypass` flag is required. This is standard practice for portable scripts, but some users may find it unfamiliar.

2. **FFmpeg dependency:** Piper uses `ffplay` (from FFmpeg) for audio playback. Without it, Piper writes audio to `output.wav` instead of speaking. The script detects this and offers to install FFmpeg via `winget`, but the user must accept the installation.

3. **Python version:** The script requires Python 3.9+. Most modern Windows systems have Python 3.10+ available, but older systems may need a manual Python install.

4. **Windows Store Python alias:** Windows includes a stub `python.exe` in `WindowsApps` that opens the Microsoft Store. The script explicitly rejects this and looks for a real Python installation.

5. **Antivirus interference:** Some antivirus software may flag the script or the winget installations. Users may need to whitelist the project directory.

## Bug Fix: Repeated FFmpeg Install Prompt (2026-12-15, later)

**Symptom:** During a real Windows test, the installer asked to install FFmpeg
over and over again on every run, even after FFmpeg had been installed.

**Root cause:** The ffplay check used `Get-Command ffplay`, which only searches
PATH. winget installs FFmpeg as a **portable** package:

- The real `ffplay.exe` lands in a versioned directory under
  `%LOCALAPPDATA%\Microsoft\WinGet\Packages\<id>\...`
- A shim (`ffplay.exe`) is placed in `%LOCALAPPDATA%\Microsoft\WinGet\Links\`
- winget adds that Links directory to the *user* PATH in the registry

Two problems compounded:

1. The session that performed the install does not see the registry PATH change,
   so `Get-Command` could not resolve the shim in that same session.
2. The check never looked in the actual WinGet install locations, so an
   already-installed FFmpeg read as "missing" on every subsequent run,
   re-triggering the install prompt.

**Fix:** Replaced the PATH-only check with a `Resolve-Ffplay` function that
probes, in order:

1. PATH (`Get-Command ffplay`)
2. `%LOCALAPPDATA%\Microsoft\WinGet\Links\ffplay.exe` (the winget shim)
3. A recursive scan of `%LOCALAPPDATA%\Microsoft\WinGet\Packages\` for any
   `ffplay.exe`
4. Machine-wide FFmpeg installs (`%ProgramFiles%\ffmpeg\bin`,
   `%ProgramFiles(x86)%\ffmpeg\bin`)

Also added:

- `Update-SessionPath` — refreshes the session PATH from the Machine and User
  registry values after a winget install, so later lookups in the same run see
  the new tool.
- A PATH augmentation before launch: the directory containing the resolved
  ffplay is appended to `$env:Path` so the child `webcam_processor.py` process
  (which Piper spawns `ffplay` by name) can find it even if the Links directory
  was not on PATH.

**Secondary bug found and fixed during testing:** the machine-wide fallback used
`'${env:ProgramFiles(x86)}\ffmpeg\bin'` in single quotes, which prevented
variable expansion and caused `Join-Path` to fail with "Cannot find drive".
Changed to the brace form `${env:ProgramFiles(x86)}` with a null guard.

**Validation:** Re-downloaded PowerShell 7.4.6, confirmed clean parse and no
PSScriptAnalyzer errors, and tested all three `Resolve-Ffplay` branches in
isolation (shim present, package-only, nothing present). Ran the full script
three consecutive times against a stubbed winget layout: no FFmpeg prompt on any
run, no errors — confirming idempotency.

## Bug Fix: winget Source Error on Real Windows Test (2026-12-15, later)

**Symptom:** On a real Windows 11 machine, the installer prompted once (the
repeated-prompt bug was fixed), but `winget install --id Gyan.FFmpeg` failed
with exit code `-1978335189`.

**Root cause:** Exit code `-1978335189` = `0x8A15002B` =
`APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE`. Despite the name ("No
applicable update found"), this error during an `install` command almost always
means winget's local source index is stale or corrupt, so it cannot resolve the
package. This is a known winget issue, not a bug in the installer script.

**Fix:** Added automatic recovery to `Install-WithWinget`:

1. When winget fails with `-1978335189`, the script runs `winget source update`
   to refresh the local index.
2. It then retries the install once.
3. If the retry also fails, it prints the manual recovery commands
   (`winget source reset --force` followed by the install command) so the user
   can run them in an elevated PowerShell.

**Validation:** Confirmed clean parse and no PSScriptAnalyzer errors. Verified
the exit-code comparison matches the real Windows HRESULT value exactly. (The
retry path itself could not be exercised on Linux because bash truncates exit
codes to 8 bits, but the comparison logic is confirmed correct.)

**Note for the user:** If you hit this again, run these in an *elevated*
PowerShell:

```
winget source reset --force
winget install --id Gyan.FFmpeg --exact
```

Then re-run the installer script.

## Diagnostic Addition: ffplay Not Found After Install (2026-12-15, later)

**Symptom:** After running `winget source reset --force` and reinstalling
FFmpeg, the installer still reported "ffplay was not found."

**Likely causes:**
1. FFmpeg installed but the winget shim/link directory is not where the script
   probes (e.g., a non-standard LOCALAPPDATA, or a different winget version).
2. The winget install actually failed silently despite the source reset.
3. ffplay is installed but not on PATH and not in the WinGet directories the
   script checks.

**Fix:** Added a `Show-FfplayDiagnostics` function that reports exactly what
the ffplay probe checked and what it found:

- `LOCALAPPDATA` value
- `Get-Command ffplay` result (PATH lookup)
- WinGet Links shim path and whether it exists
- WinGet Packages root and a recursive scan for `ffplay.exe`
- Final `Resolve-Ffplay` result

The diagnostics run automatically whenever ffplay is not found, both before and
after the winget install attempt, so the user can see exactly where the probe
is looking and what it finds.

**Validation:** Confirmed clean parse and no PSScriptAnalyzer errors. Tested
the diagnostics function against a simulated winget layout (ffplay present in
Links and Packages, then removed) — output correctly reflects the state of each
probe location.

**Next step for the user:** Re-run the installer script. The diagnostics will
print automatically when ffplay is not found. Share that output so we can see
exactly which location is missing ffplay.exe on that machine.

## Root Cause Found: Redirected/Network Project Path (2026-12-15, later)

**Symptom:** The user reported "Many things went wrong." The attached log
(`testing.txt`) showed the installer failing during `pip install --upgrade pip`
with `WinError 2` ("The system cannot find the file specified") while trying to
rename `pip3.exe` to `pip3.exe.deleteme`.

**Root cause:** The project directory
`C:\Users\lutusp\Desktop\Shared\temp\Webcam_Live_AI_Video_Commentary` is a
**redirected / junctioned path** that actually lives on a network share at
`\\host.lan\Data\temp\Webcam_Live_AI_Video_Commentary`. Python's venv creation
detected this and printed:

```
Actual environment location may have moved due to redirects, links or junctions.
  Requested location: "C:\Users\...\Desktop\Shared\temp\...\.venv\Scripts\python.exe"
  Actual location:    "\\host.lan\Data\temp\...\.venv\Scripts\python.exe"
```

When pip tried to upgrade itself, its uninstall/rename logic (`.deleteme`)
mixed the `C:\...` view and the `\\host.lan\...` view, and failed with
`WinError 2`. **This was the real blocker** — the ffplay "not found" messages
were a secondary symptom or red herring; the script never got far enough for
ffplay to matter.

**Fix:** Added a `Resolve-RealPath` function that resolves a path through
junctions, symlinks, and reparse points to its physical location. The script
now:

1. Resolves `$ProjectRoot` to its real path immediately at startup, so every
   derived path (`.venv`, `requirements.txt`, `webcam_processor.py`,
   `piper_voices`) is on one consistent view.
2. Re-resolves `$VenvPython` and `$VenvPiper` after venv creation, in case the
   venv itself is a reparse point.

This keeps pip, the voice download, and the app launch all operating on the
same physical path, avoiding the `C:\...` vs `\\host.lan\...` mismatch that
broke pip's `.deleteme` rename logic.

**Validation:** Confirmed clean parse and no PSScriptAnalyzer errors. Tested
`Resolve-RealPath` against a simulated symlink (link → real directory): it
correctly resolved the link to the real target, returned real directories
unchanged, and handled nonexistent paths gracefully.

**Note for the user:** This fix should resolve the pip failure. If you still
see issues, the project directory being on a network share / redirected path
may cause other Python venv problems. For the most reliable experience, place
the project on a local drive (e.g., `C:\Projects\Webcam_Live_AI_Video_Commentary`)
rather than a redirected or network path.

## Bug Fix: piper Not Found by App at Launch (2026-12-15, later)

**Symptom:** Running `piper --version` manually in PowerShell returned
"not recognized as the name of a cmdlet." More importantly, when the installer
launched the app, the app's call to `subprocess.run(["piper", ...])` would
fail because `piper` was not on PATH.

**Root cause:** `piper.exe` is installed inside the project's virtual
environment (`.venv\Scripts\piper.exe`), not globally. When the installer
launches the app via `Start-Process -FilePath $VenvPython`, the venv's
`Scripts\` directory is *not* automatically added to the child process's PATH.
The app calls `piper` by name (line 110 of `webcam_processor.py`), which
requires `piper` to be on PATH. Without it, the subprocess call fails.

**Fix:** Added PATH augmentation before launching the app. The installer now
adds both:
1. The venv's `Scripts\` directory (where `piper.exe` lives)
2. The ffplay directory (from FFmpeg/winget)

to `$env:Path` before `Start-Process`, so the child process inherits a PATH
that includes both tools.

**Validation:** Confirmed clean parse and no PSScriptAnalyzer errors. Tested
the PATH augmentation logic: starting with a minimal PATH that excludes the
venv Scripts and ffplay directories, both are correctly added after the
augmentation logic runs.

**Note for manual testing:** If you want to run `piper` manually in PowerShell,
either activate the venv first (`.\.venv\Scripts\Activate.ps1`) or use the full
path (`.\.venv\Scripts\piper.exe --version`). The installer handles this
automatically when launching the app.

## Files in the Project

- `install_run.sh` — Original Linux installer (Bash)
- `install_run_win.ps1` — New Windows installer (PowerShell)
- `README.md` — Updated with both Linux and Windows instructions
- `README.md.bak` — Backup of the original README
- `webcam_processor.py` — Main application (unchanged)
- `requirements.txt` — Python dependencies (unchanged)
- `piper_voices/` — Directory for Piper voice models (created by installer)

## Next Steps for Testing

1. **Test on a clean Windows 11 system** (or a VM) to verify the full installation flow
2. **Test with Python already installed** to verify the prerequisite check works
3. **Test with FFmpeg already installed** to verify the audio playback check
4. **Test the `-SkipChecks` and `-SkipInstall` switches** for repeated launches
5. **Test error paths** (e.g., no internet, missing AI server) to verify graceful failures
6. **Consider adding a `--help` switch** to the PowerShell script for discoverability
7. **Consider signing the PowerShell script** for enterprise environments (requires a code-signing certificate)

## References

- [PowerShell Execution Policy](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies)
- [winget (Windows Package Manager)](https://learn.microsoft.com/en-us/windows/package-manager/)
- [Piper TTS](https://github.com/OHF-voice/piper1-gpl)
- [FFmpeg](https://ffmpeg.org/)