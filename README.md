# FlowType

FlowType is a prototype voice-dictation desktop app. Speak naturally, and get clean, polished text inserted wherever your cursor is.

## Features
- Press `F8` to toggle recording. (Note: Electron's global shortcuts only fire on keydown, so a press-to-toggle approach is used instead of hold-to-talk for this prototype without requiring native C++ modules).
- Uses a local `whisper.cpp` binary for fast, free speech-to-text.
- Uses Google's Gemini API to clean up the transcript (removes filler words, fixes punctuation).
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

2. Set up your API key:
   - Copy `.env.example` to `.env`
   - Add your Gemini API key to the `.env` file under `GEMINI_API_KEY`.
   *(Note: Storing secrets in a `.env` file is fine for a local prototype, but requires a proper secrets manager before any real distribution).*

3. Run the app:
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
