const { execFile } = require("child_process");
const path = require("path");
const fs = require("fs");

/**
 * Transcribes a WAV audio file using a local whisper.cpp executable.
 * @param {string} audioFilePath - Path to the WAV file.
 * @returns {Promise<string>} The raw transcribed text.
 */
async function transcribeAudio(audioFilePath) {
  return new Promise((resolve, reject) => {
    const modelPath = path.join(
      __dirname,
      "whisper.cpp",
      "models",
      "ggml-tiny.en.bin",
    );

    const possibleExes = [
      path.join(__dirname, "whisper.cpp", "build", "bin", "whisper-cli.exe"),
      path.join(__dirname, "whisper.cpp", "build", "bin", "whisper-cli"),
      path.join(__dirname, "whisper.cpp", "build", "bin", "main.exe"),
      path.join(__dirname, "whisper.cpp", "build", "bin", "main"),
      path.join(
        __dirname,
        "whisper.cpp",
        "build",
        "bin",
        "Release",
        "whisper-cli.exe",
      ),
      path.join(__dirname, "whisper.cpp", "main.exe"),
      path.join(__dirname, "whisper.cpp", "main"),
    ];

    const actualExe = possibleExes.find((p) => fs.existsSync(p));

    if (!actualExe) {
      return reject(
        new Error(
          "whisper.cpp executable not found. Please build it or follow the README instructions.",
        ),
      );
    }
    if (!fs.existsSync(modelPath)) {
      return reject(
        new Error(
          `Model file not found at ${modelPath}. Download it into whisper.cpp/models/`,
        ),
      );
    }

    execFile(
      actualExe,
      ["-m", modelPath, "-f", audioFilePath, "-nt", "-t", "4"],
      { maxBuffer: 1024 * 1024 * 64 },
      (error, stdout, stderr) => {
        if (error) {
          console.error("Whisper execution error:", stderr);
          return reject(new Error("Transcription failed"));
        }
        resolve(stdout.trim());
      },
    );
  });
}

module.exports = { transcribeAudio };
