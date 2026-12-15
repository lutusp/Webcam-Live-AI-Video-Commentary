<h1 align="center">Webcam Live AI Video Commentary</h1>

* This project creates a running AI-based spoken commentary based on a live video feed.
* The program captures frames from the system webcam, uses AI to analyze the frames, and narrates editorial comments in real time.
* The user can edit the system prompt and query strings in the Python program to change what the AI engine says and how it says it.
* In greater detail:
    * The program grabs a frame from the system webcam or any other accessible camera.
    * An AI engine then analyzes the frame and generates a comment about it, with style and content based on a user-provided system prompt and query (editable at the top of the Python main function).
    * The AI engine's commentary is then spoken in real time.
    * Then the process repeats.
    * This program must have an accessible AI engine compatible with the OpenAI protocol, either local or remote.
    * This requirement is most easily met by starting a local Ollama or llama server, but a remote server is also feasible.
      * For reasons of privacy, a local server is a better choice.
      * Remember that the webcam image is transmitted to the server.
    * On small systems with limited GPU power, to avoid processing delays, use a small model.
       * I usually serve a small model like google/gemma-4-E2B.
       * Creating a comment about a video frame is not very challenging, and fast response time is desirable.
    * The program relies on a live webcam for input (or processes test images for preliminary testing).
    * When the program runs, it tests for an active Ollama or llama.cpp server (ports 11434 or 9931) and automatically uses one it finds.
* Installation / first run instructions:
    * Make sure an AI server is running at port 11434 (Ollama) or 9931 (Llama-server).
    * Make sure the system webcam is active.
    * Create a directory for this application, any convenient name and location.
    * Download this project's ZIP file, place it in the created directory.
    * Extract the ZIP file in that directory.
    * **Linux:**
        * Open a terminal in the project directory.
        * Run these commands:
            ```
            bash install_run.sh
            ```
    * **Windows 11:**
        * Open PowerShell in the project directory (shift+right-click → "Open PowerShell window here", or type `powershell` in the Explorer address bar).
        * Run this command:
            ```
            powershell -ExecutionPolicy Bypass -File .\install_run_win.ps1
            ```
        * The `-ExecutionPolicy Bypass` flag is required because Windows blocks unsigned scripts by default. This only affects this one invocation; it does not change your system's execution policy.
    * On the first run, the install script will create a Python virtual environment, install required Python packages and one Piper voice (amy), then run the application.
    * **Windows note:** The Windows installer also checks for Python and FFmpeg. If either is missing, it will offer to install them using `winget` (the Windows package manager). FFmpeg is needed because Piper uses `ffplay` to play audio; without it, the program will write audio to `output.wav` instead of speaking.
    * This application uses a Python virtual environment, so always use the install script to launch the application after installation is complete.
    * This program defaults to the "amy" voice, but can be configured to use any Piper voices that have been installed in the "piper_voices" subdirectory.
    * Piper supports many voices, many languages. The "amy" voice is a good first choice, but see many more Piper voices [here](https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US).
     * As time passes, as voice synthesizers become more powerful and realistic, users may want to replace the Piper voice synthesizer.
     * Depending on what the user enters for a system prompt and query string (located at the top of the Python program's main function), this program can produce startling, and often entertaining, results.
     
## Conversational Version (mostly coded by DSH)

A separate conversational version is available that maintains continuous dialogue with the LLM over multiple video frames, rather than processing each frame independently.

### Key Differences
- **Original**: Stateless, each frame processed independently
- **Conversational**: Stateful, maintains conversation history and context

### Installation and Running

**Linux:**
```bash
bash install_run_conversational.sh
```

**Windows 11:**
```powershell
powershell -ExecutionPolicy Bypass -File .\install_run_conversational_win.ps1
```

Both installers:
1. Create/activate the Python virtual environment
2. Install dependencies
3. Download the Piper voice (if needed)
4. Launch `webcam_processor_conversational.py`

### Configuration

Edit `webcam_processor_conversational.py` to adjust:
- `max_context_tokens`: Context window size (default: 8000)
- `system_prompt`: Conversation style
- `query`: What to ask about each frame

### Documentation

See `CONVERSATIONAL_README.md` for complete documentation, including:
- Feature details
- Context management strategies
- Performance considerations
- Troubleshooting guide

### Comparison

| Feature | Original | Conversational |
|---------|----------|----------------|
| Memory | None | Full history (managed) |
| Context | Single frame | Multiple frames + text |
| Speed | Fast | Slower (growing context) |
| Use case | Snapshots | Continuous dialogue |

Use the original for quick frame-by-frame analysis, or the conversational version for ongoing dialogue that builds context over time.
