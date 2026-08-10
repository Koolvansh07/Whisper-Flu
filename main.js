const { app, BrowserWindow, globalShortcut, clipboard, ipcMain } = require('electron');
const path = require('path');
const { execSync, exec, spawn } = require('child_process');
const fs = require('fs');
require('dotenv').config();

const { transcribeAudio } = require('./transcribe');
const { cleanText } = require('./cleanup');

let mainWindow;
let isRecording = false;
let recordProcess = null;
const audioFilePath = path.join(app.getPath('temp'), 'flowtype_audio.wav');

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 440,
    height: 320,
    transparent: true,
    frame: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      nodeIntegration: false,
      contextIsolation: true,
    },
  });

  // Position it at the bottom right
  const { width, height } = require('electron').screen.getPrimaryDisplay().workAreaSize;
  mainWindow.setPosition(width - 415, height - 240);
  mainWindow.setIgnoreMouseEvents(true);

  if (process.env.NODE_ENV === 'development') {
    mainWindow.loadURL('http://localhost:5173');
  } else {
    mainWindow.loadFile(path.join(__dirname, 'dist-react', 'index.html'));
  }
}

function updateState(state, message = '') {
  if (mainWindow) {
    mainWindow.webContents.send('state-change', state, message);
  }
}

function startRecording() {
  if (isRecording) return;
  isRecording = true;
  updateState("recording");

  // Remove stale file so we never transcribe a previous take
  try {
    fs.unlinkSync(audioFilePath);
  } catch (_) {}

  const isWin = process.platform === "win32";
  const exe = isWin
    ? fs.existsSync(path.join(__dirname, "sox", "sox.exe"))
      ? path.join(__dirname, "sox", "sox.exe")
      : "sox"
    : "rec";
  const args = isWin
    ? [
        "-t",
        "waveaudio",
        "default",
        "-r",
        "16000",
        "-c",
        "1",
        "-b",
        "16",
        audioFilePath,
      ]
    : ["-r", "16000", "-c", "1", "-b", "16", audioFilePath];

  recordProcess = spawn(exe, args); // no shell

  recordProcess.stderr.on("data", (d) => console.error("[sox]", d.toString()));

  recordProcess.on("error", (err) => {
    // Now this actually fires on ENOENT (sox/rec not installed)
    console.error("Recording error:", err);
    updateState(
      "error",
      "Recording failed — is SoX installed? (brew install sox)"
    );
    isRecording = false;
    recordProcess = null;
  });
}

function stopRecordProcess() {
  return new Promise((resolve) => {
    if (!recordProcess) return resolve();
    recordProcess.once("close", resolve); // wait for SoX to flush + exit
    if (process.platform === "win32") {
      try {
        execSync(`taskkill /pid ${recordProcess.pid} /f /t`);
      } catch (_) {}
    } else {
      recordProcess.kill("SIGINT");
    }
    recordProcess = null;
  });
}

async function stopRecording() {
  if (!isRecording) return;
  isRecording = false;

  await stopRecordProcess();

  if (!fs.existsSync(audioFilePath) || fs.statSync(audioFilePath).size < 1000) {
    updateState("error", "No audio captured — check mic permission / SoX");
    return;
  }

  try {
    updateState('transcribing');
    const rawTranscript = await transcribeAudio(audioFilePath);
    
    if (!rawTranscript || rawTranscript.trim() === '' || rawTranscript.includes('[BLANK_AUDIO]')) {
      updateState('error', 'No speech detected');
      return;
    }

    updateState('cleaning');
    const apiKey = process.env.GEMINI_API_KEY;

    // Optional: write clipboard context for personalized feature
    const currentClipboard = clipboard.readText();
    if (currentClipboard) {
      try {
        fs.writeFileSync(path.join(__dirname, 'clipboard_context.txt'), currentClipboard.slice(0, 1000));
      } catch (e) {
        console.error("Failed to write clipboard_context.txt", e);
      }
    }

    const cleanedText = await cleanText(rawTranscript, apiKey);

    // Copy to clipboard
    const previousClipboard = currentClipboard;
    clipboard.writeText(cleanedText);

    updateState('done');

    // Simulate Paste (Ctrl+V or Cmd+V)
    simulatePaste();

    // Optionally restore clipboard after a delay
    setTimeout(() => {
      clipboard.writeText(previousClipboard);
    }, 1000);

  } catch (error) {
    console.error(error);
    updateState('error', error.message);
  }
}

function simulatePaste() {
  if (process.platform === 'win32') {
    // Give focus back to the previous window before pasting (it should already have focus, but just in case)
    execSync(`powershell.exe -command "(New-Object -ComObject WScript.Shell).SendKeys('^v')"`);
  } else if (process.platform === 'darwin') {
    execSync(`osascript -e 'tell application "System Events" to keystroke "v" using command down'`);
  } else {
    // Linux requires xdotool
    try {
      execSync(`xdotool key ctrl+v`);
    } catch (e) {
      console.error('xdotool not found on Linux');
    }
  }
}

app.whenReady().then(() => {
  createWindow();

  // Pre-warm the local LLM if enabled
  if (process.env.USE_LOCAL_LLM === 'true') {
    console.log("Pre-warming local LLM...");
    const { getLlamaSession } = require('./llmInstance');
    getLlamaSession().catch(err => console.error("Failed to pre-warm LLM:", err));
  }

  // Register Global Hotkey (e.g., F8 or Control+Space)
  globalShortcut.register('F8', () => {
    if (!isRecording) {
      startRecording();
    } else {
      stopRecording();
    }
  });

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) {
      createWindow();
    }
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') {
    app.quit();
  }
});

app.on('will-quit', () => {
  globalShortcut.unregisterAll();
});
