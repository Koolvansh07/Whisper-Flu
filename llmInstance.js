const path = require('path');
const fs = require('fs');
const axios = require('axios');

let llamaInstance = null;
let llamaModel = null;
let llamaContext = null;
let session = null;

const MODEL_URL = "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf";
const MODEL_DIR = path.join(__dirname, 'models');
const MODEL_PATH = path.join(MODEL_DIR, 'qwen2.5-3b-instruct-q4_k_m.gguf');

async function downloadModel() {
  if (!fs.existsSync(MODEL_DIR)) {
    fs.mkdirSync(MODEL_DIR, { recursive: true });
  }

  if (fs.existsSync(MODEL_PATH)) {
    const stats = fs.statSync(MODEL_PATH);
    // Qwen2.5-3B-Instruct Q4_K_M is ~2GB. If it's less than 1GB, it's corrupted.
    if (stats.size > 1024 * 1024 * 1024) { 
      return MODEL_PATH;
    } else {
      console.log("Existing model file seems corrupted or incomplete, deleting...");
      fs.unlinkSync(MODEL_PATH);
    }
  }

  console.log(`Downloading local LLM model to ${MODEL_PATH}... (This might take a while)`);
  
  try {
    const response = await axios({
      url: MODEL_URL,
      method: 'GET',
      responseType: 'stream'
    });

    return new Promise((resolve, reject) => {
      const file = fs.createWriteStream(MODEL_PATH);
      response.data.pipe(file);
      file.on('finish', () => {
        file.close();
        console.log('Download complete.');
        resolve(MODEL_PATH);
      });
      file.on('error', (err) => {
        fs.unlink(MODEL_PATH, () => reject(err));
      });
    });
  } catch (error) {
    throw new Error(`Failed to download model: ${error.message}`);
  }
}

async function getLlamaSession() {
  if (session) return session;

  try {
    await downloadModel();
    
    // Dynamically import node-llama-cpp because it's an ES Module
    const { getLlama, LlamaChatSession } = await import('node-llama-cpp');

    let llamaInstance;
    try {
      // First try to load with GPU acceleration
      llamaInstance = await getLlama();
      console.log("Loading model into memory (GPU)...");
      llamaModel = await llamaInstance.loadModel({
        modelPath: MODEL_PATH,
      });
    } catch (e) {
      console.warn("GPU load failed, falling back to CPU mode:", e.message);
      llamaInstance = await getLlama({ gpu: false });
      console.log("Loading model into memory (CPU)...");
      llamaModel = await llamaInstance.loadModel({
        modelPath: MODEL_PATH,
      });
    }
    
    llamaContext = await llamaModel.createContext();
    
    session = new LlamaChatSession({
      contextSequence: llamaContext.getSequence()
    });

    console.log("Model loaded successfully.");
    return session;
  } catch (error) {
    console.error("Failed to initialize Llama model:", error);
    throw error;
  }
}

module.exports = { getLlamaSession };
