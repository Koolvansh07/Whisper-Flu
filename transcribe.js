const { exec } = require('child_process');
const path = require('path');
const fs = require('fs');

/**
 * Transcribes a WAV audio file using a local whisper.cpp executable.
 * @param {string} audioFilePath - Path to the WAV file.
 * @returns {Promise<string>} The raw transcribed text.
 */
async function transcribeAudio(audioFilePath) {
  return new Promise((resolve, reject) => {
    const modelPath = path.join(__dirname, 'whisper.cpp', 'models', 'ggml-tiny.en.bin');

    // List of possible executable paths
    const possibleExes = [
      path.join(__dirname, 'whisper.cpp', 'build', 'bin', 'whisper-cli.exe'),
      path.join(__dirname, 'whisper.cpp', 'build', 'bin', 'main.exe'),
      path.join(__dirname, 'whisper.cpp', 'bin', process.platform === 'win32' ? 'whisper-cli.exe' : 'whisper-cli'),
      path.join(__dirname, 'whisper.cpp', 'bin', process.platform === 'win32' ? 'main.exe' : 'main'),
      path.join(__dirname, 'whisper.cpp', 'build', 'bin', 'Release', 'whisper-cli.exe'),
      path.join(__dirname, 'whisper.cpp', process.platform === 'win32' ? 'whisper-cli.exe' : 'whisper-cli'),
      path.join(__dirname, 'whisper.cpp', process.platform === 'win32' ? 'main.exe' : 'main'),
    ];

    let actualExe = null;
    for (const exePath of possibleExes) {
      if (fs.existsSync(exePath)) {
        actualExe = exePath;
        break;
      }
    }

    if (!actualExe) {
      return reject(new Error('whisper.cpp executable not found. Please build it or follow the README instructions.'));
    }

    if (!fs.existsSync(modelPath)) {
      return reject(new Error('Model file not found. Please download ggml-base.en.bin into whisper.cpp/models/'));
    }

    // Call whisper.cpp. We use -nt to avoid timestamps and -m for model. 
    // -f is the input file. -t limits threads to avoid overloading if CPU is shared.
    const command = `"${actualExe}" -m "${modelPath}" -f "${audioFilePath}" -nt -t 4`;
    
    exec(command, (error, stdout, stderr) => {
      if (error) {
        console.error('Whisper execution error:', stderr);
        return reject(new Error('Transcription failed'));
      }
      
      // Clean up stdout (remove leading/trailing spaces and newlines)
      const transcript = stdout.trim();
      resolve(transcript);
    });
  });
}

module.exports = { transcribeAudio };
