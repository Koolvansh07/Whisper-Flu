# FlowType

FlowType is a prototype voice-dictation desktop app. Speak naturally, and get clean, polished text inserted wherever your cursor is.

## Features
- Press `F8` to toggle recording. (Note: Electron's global shortcuts only fire on keydown, so a press-to-toggle approach is used instead of hold-to-talk for this prototype without requiring native C++ modules).
- Uses a local `whisper.cpp` binary for fast, free speech-to-text.
- Cleans up transcripts using either the cloud-based Google Gemini API or a completely local, offline **Qwen2.5-3B-Instruct** model (automatically downloaded on first run).
- **Personalized Lexicon (`lexicon.json`)**: Allows you to teach the AI specific acronyms, proper nouns, and unique vocabulary so it spells your words perfectly every time.
- **Clipboard Context**: Automatically analyzes the text currently in your clipboard to improve spelling and capitalization context before dictating.
- Automatically pastes the cleaned text at your cursor's current position.
- Minimal floating UI overlay to show recording status.

## Tech Stack
- Electron (Main process & UI container)
- React & Tailwind CSS (Floating UI overlay)
- SoX (Audio recording)
- whisper.cpp (Local STT)
- Gemini API (Cleanup)

## Prerequisites

1. **Node.js**: Ensure Node.js is installed.
2. **SoX (Sound eXchange)**: Required for recording audio.
   - **Windows**: Download [SoX for Windows](http://sourceforge.net/projects/sox/) and add it to your System PATH.
   - **Mac**: `brew install sox`
   - **Linux**: `sudo apt install sox libsox-fmt-all`
3. **Gemini API Key**: You need an active API key for Google Gemini.

## One-Time Setup: whisper.cpp

To make local transcription work, you need to compile `whisper.cpp` and download a model.

### 1. Clone the repository
Open a terminal in the root of this project and run:
```bash
git clone https://github.com/ggerganov/whisper.cpp.git
```

### 2. Build the executable
Navigate into the `whisper.cpp` directory:
```bash
cd whisper.cpp
```

- **On Mac/Linux**:
  ```bash
  make
  ```
- **On Windows (with Visual Studio)**:
  Open Developer Command Prompt for VS and run:
  ```cmd
  cmake -B build
  cmake --build build --config Release
  ```
  *(Note: The app expects the executable at `whisper.cpp/main.exe` or `whisper.cpp/whisper-cli.exe`. Copy the generated `.exe` from the build folder into the `whisper.cpp` root if necessary).*

### 3. Download the model
Still inside the `whisper.cpp` directory, download the base English model:

- **On Mac/Linux**:
  ```bash
  bash ./models/download-ggml-model.sh base.en
  ```
- **On Windows**:
  Download [ggml-base.en.bin](https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin) and place it inside the `whisper.cpp/models/` folder.

## Installation & Running

1. Install Node dependencies:
   ```bash
   npm install
   ```

2. Configuration (`.env` file):
   - Copy `.env.example` to `.env`
   - You can choose to run the transcript cleanup either locally (offline) or in the cloud.
   - **Local Mode (Offline)**: Set `USE_LOCAL_LLM=true` in the `.env` file. The app will automatically securely download a 2GB Qwen2.5 model to the `models/` folder on its first launch. No internet connection or API keys are required for this mode!
   - **Cloud Mode**: Set `USE_LOCAL_LLM=false` and provide your Google Gemini API key via `GEMINI_API_KEY`.

3. Configure your Personalized Dictionary (Optional):
   - Create or edit `lexicon.json` in the root folder.
   - Example format: `{"API": "Application Programming Interface", "ReactJS": "React"}`
   - The AI will use this as a spelling authority for industry jargon and specific names you use.

4. Run the app:
   ```bash
   npm run build:ui
   npm start
   ```

   For development (hot-reloading React):
   ```bash
   npm run dev
   ```

## Usage
1. Keep the app running in the background.
2. Focus on any text field in any application (e.g., Word, Notion, browser).
3. Press `F8` to start recording. You will see a small red indicator on the bottom right of your screen.
4. Speak naturally.
5. Press `F8` again to stop. The indicator will show "Transcribing..." then "Polishing text...".
6. The cleaned text will be automatically pasted into your application.
