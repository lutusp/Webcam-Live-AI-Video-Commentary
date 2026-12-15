<h1 align="center">Webcam Live AI Video Commentary</h1>

* This project creates a running AI-based spoken commentary based on a live video feed.
* The program captures frames from the system webcam, uses AI to analyze the frames, and narrates editorial comments in real time.
* The user can edit the system prompt and query strings in the Python program to change what the AI engine says and how it says it.
* In greater detail:
    * The program grabs frames from the system webcam or any other accessible camera.
    * An AI engine then generates a comment about the captured frame, with style and content based on a user-provided system prompt and query.
    * The AI engine's commentary is then spoken in real time.
    * Then the process repeats.
* Here are requirements / installation instructions:
    * Must have an accessible AI engine compatible with the OpenAI protocol, either local or remote.
    * This requirement is most easily met by starting a local Ollama or llama server, but a remote server is also feasible.
      * For reasons of privacy, a local server is a better choice.
      * Remember that the webcam image is transmitted to the server.
    * On small systems with limited GPU power, to avoid processing delays, use a small model.
       * I usually serve a small model like google/gemma-4-E2B.
       * Creating a comment about a video frame is not very challenging, and fast response time is desirable.
    * The program relies on a live webcam for input (or processes test images for preliminary testing).
    * When the program runs, it tests for an active Ollama or llama.cpp server (ports 11434 or 9931) and automatically uses one it finds.
    * For output voice synthesis, install the Piper voice synthesizer --
        * From a shell session (Windows or Linux):
        ```
            python3 -m venv .venv
            .venv\Scripts\activate
            pip install piper-tts
        ```
    * IMPORTANT: Install at least one Piper voice:
        ```
            cd piper_voices
            mkdir amy
            cd amy
            python3 -m piper.download_voices en_US-amy-medium
        ```
    * This one voice download is essential for voice synthesis.
    * There are many voices, many languages. The "amy" voice is a good first choice.
    * See many more Piper voices [here](https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US).
* Launch the program:

     * Make sure the AI server is running.
     * Make sure the Webcam is active.
     * Run the Python program:
     ```
        .venv\Scripts\activate
        python3 webcam_processor.py
     ```
     * This program can use any of the installed Piper voices in the subdirectory "piper_voices" and defaults to the "amy" voice.
     * As time passes, as voice synthesizers become more powerful and realistic, users may want to replace the Piper synthesizer.
     * Depending on what the user enters for a system prompt and query string, this program can produce startling, and certainly entertaining, results.
     