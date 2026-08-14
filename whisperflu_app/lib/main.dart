import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'dart:io';
import 'dart:convert';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  WindowOptions windowOptions = const WindowOptions(
    size: Size(380, 100),
    minimumSize: Size(250, 80),
    center: false,
    backgroundColor: Colors.transparent,
    skipTaskbar: true,
    titleBarStyle: TitleBarStyle.hidden,
    alwaysOnTop: true,
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.setAsFrameless();
    await windowManager.setHasShadow(false);
    
    // Position at bottom right
    await windowManager.setPosition(const Offset(1920 - 400, 1080 - 150));
    await windowManager.show();
  });

  await hotKeyManager.unregisterAll();

  runApp(const WhisperFluApp());
}

class WhisperFluApp extends StatelessWidget {
  const WhisperFluApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: TranscriptionOverlay(),
    );
  }
}

class TranscriptionOverlay extends StatefulWidget {
  const TranscriptionOverlay({super.key});

  @override
  State<TranscriptionOverlay> createState() => _TranscriptionOverlayState();
}

class _TranscriptionOverlayState extends State<TranscriptionOverlay> {
  String _status = 'idle';
  String _message = 'Ready';
  Process? _recordProcess;
  Process? _llamaServerProcess;
  bool _isRecording = false;
  
  late String _projectRoot;
  late String _audioFilePath;

  @override
  void initState() {
    super.initState();
    
    // Find the project root by looking for the 'sox' directory starting from the executable's path
    Directory currentDir = File(Platform.resolvedExecutable).parent;
    while (currentDir.path.length > 3) {
      if (Directory('${currentDir.path}\\sox').existsSync()) {
        break;
      }
      currentDir = currentDir.parent;
    }
    _projectRoot = currentDir.path;

    _audioFilePath = '${Directory.systemTemp.path}\\flowtype_audio.wav';
    
    _initHotkeys();
    _initLlamaServer();
  }

  Future<void> _initLlamaServer() async {
    String useLocal = 'false';
    try {
      final envFile = File('$_projectRoot\\.env');
      if (envFile.existsSync()) {
        final lines = envFile.readAsLinesSync();
        for (var line in lines) {
          if (line.startsWith('USE_LOCAL_LLM=')) {
            useLocal = line.substring('USE_LOCAL_LLM='.length).trim();
          }
        }
      }
    } catch (_) {}

    if (useLocal == 'true') {
      print('Starting local LLM server...');
      String serverExe = '$_projectRoot\\llama.cpp\\llama-server.exe';
      
      final modelsDir = Directory('$_projectRoot\\models');
      if (!modelsDir.existsSync()) {
        modelsDir.createSync(recursive: true);
      }
      
      String modelPath = '$_projectRoot\\models\\qwen2.5-3b-instruct-q4_k_m.gguf';
      
      if (!File(modelPath).existsSync()) {
        print('Downloading Qwen local model...');
        _updateState('downloading', 'Downloading Local AI (2GB)...');
        try {
          final result = await Process.run('powershell.exe', [
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command',
            'Start-BitsTransfer -Source "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf" -Destination "$modelPath"'
          ]);
          if (result.exitCode != 0) {
            print('Failed to download model: ${result.stderr}');
            _updateState('error', 'Download Failed');
            return;
          }
          _updateState('idle', 'Ready');
        } catch (e) {
          print('Download exception: $e');
          _updateState('error', 'Download Error');
          return;
        }
      }

      if (File(serverExe).existsSync() && File(modelPath).existsSync()) {
        try {
          _llamaServerProcess = await Process.start(serverExe, [
            '-m', modelPath,
            '-c', '2048',
            '--port', '8080'
          ]);
          print('Local LLM server started.');
        } catch (e) {
          print('Failed to start llama-server: $e');
        }
      } else {
        print('llama-server.exe or model not found.');
      }
    }
  }

  Future<void> _initHotkeys() async {
    print('Initializing hotkeys...');
    
    String hotkeyStr = 'controlRight';
    try {
      final envFile = File('$_projectRoot\\.env');
      if (envFile.existsSync()) {
        final lines = envFile.readAsLinesSync();
        for (var line in lines) {
          if (line.startsWith('HOTKEY=')) {
            hotkeyStr = line.substring('HOTKEY='.length).trim();
          }
        }
      }
    } catch (_) {}

    LogicalKeyboardKey keyToRegister = LogicalKeyboardKey.controlRight;
    if (hotkeyStr == 'f8') {
      keyToRegister = LogicalKeyboardKey.f8;
    } else if (hotkeyStr == 'altLeft') {
      keyToRegister = LogicalKeyboardKey.altLeft;
    } else if (hotkeyStr == 'altRight') {
      keyToRegister = LogicalKeyboardKey.altRight;
    } else if (hotkeyStr == 'controlLeft') {
      keyToRegister = LogicalKeyboardKey.controlLeft;
    }

    HotKey hotKey = HotKey(
      key: keyToRegister,
      modifiers: [],
      scope: HotKeyScope.system,
    );
    
    await hotKeyManager.register(
      hotKey,
      keyDownHandler: (hk) {
        print('Hotkey pressed!');
        if (!_isRecording) {
          _startRecording();
        } else {
          _stopRecording();
        }
      },
    );
    print('Hotkey registered.');
  }

  void _updateState(String status, [String message = '']) {
    setState(() {
      _status = status;
      _message = message;
    });
  }

  Future<void> _startRecording() async {
    if (_isRecording) return;
    _isRecording = true;
    _updateState('recording');

    try {
      final file = File(_audioFilePath);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}

    String exePath = '$_projectRoot\\sox\\sox.exe';
    if (!File(exePath).existsSync()) {
      exePath = 'sox';
    }

    String mic = 'default';
    try {
      final envFile = File('$_projectRoot\\.env');
      if (envFile.existsSync()) {
        final lines = envFile.readAsLinesSync();
        for (var line in lines) {
          if (line.startsWith('SOX_MIC=')) {
            mic = line.substring('SOX_MIC='.length).trim();
          }
        }
      }
    } catch (_) {}

    String soxMicArg = mic;
    if (mic != 'default' && mic.contains(' - ')) {
      soxMicArg = mic.split(' - ')[0].trim();
      
      // Check if the saved mic still exists, otherwise fallback to default
      try {
        final result = await Process.run('powershell.exe', [
          '-command',
          '''
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class WaveIn {
    [DllImport("winmm.dll", CharSet = CharSet.Auto)]
    public static extern int waveInGetNumDevs();
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto, Pack = 4)]
    public struct WAVEINCAPS {
        public short wMid;
        public short wPid;
        public int vDriverVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szPname;
        public uint dwFormats;
        public short wChannels;
        public short wReserved1;
    }
    [DllImport("winmm.dll", CharSet = CharSet.Auto)]
    public static extern int waveInGetDevCaps(int uDeviceID, ref WAVEINCAPS pwic, int cbwic);
    public static string[] GetDevices() {
        int devs = waveInGetNumDevs();
        string[] result = new string[devs];
        for (int i = 0; i < devs; i++) {
            WAVEINCAPS caps = new WAVEINCAPS();
            waveInGetDevCaps(i, ref caps, Marshal.SizeOf(caps));
            result[i] = i + " - " + caps.szPname;
        }
        return result;
    }
}
"@
[WaveIn]::GetDevices()
'''
        ]);
        if (result.exitCode == 0) {
          final lines = result.stdout.toString().split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
          if (!lines.contains(mic)) {
            soxMicArg = 'default';
          }
        }
      } catch (_) {}
    }

    try {
      _recordProcess = await Process.start(exePath, [
        '-t', 'waveaudio', soxMicArg,
        '-r', '16000', '-c', '1', '-b', '16',
        _audioFilePath
      ]);

      _recordProcess?.stderr.transform(utf8.decoder).listen((data) {
        print('[sox] $data');
      });
    } catch (e) {
      _updateState('error', 'Failed: $e (path: $exePath)');
      _isRecording = false;
      _recordProcess = null;
    }
  }

  Future<void> _stopRecording() async {
    if (!_isRecording) return;
    _isRecording = false;

    if (_recordProcess != null) {
      Process.runSync('taskkill', ['/pid', _recordProcess!.pid.toString(), '/f', '/t']);
      _recordProcess = null;
    }

    final file = File(_audioFilePath);
    if (!file.existsSync() || file.lengthSync() < 1000) {
      _updateState('error', 'No audio captured');
      return;
    }

    _updateState('transcribing');
    
    try {
      String rawTranscript = await _transcribeAudio();
      
      if (rawTranscript.trim().isEmpty || rawTranscript.contains('[BLANK_AUDIO]')) {
        _updateState('error', 'No speech detected');
        return;
      }

      _updateState('cleaning');
      String cleanedText = await _cleanText(rawTranscript);

      // Copy to clipboard
      await Clipboard.setData(ClipboardData(text: cleanedText));

      _updateState('done');
      
      // Simulate Paste (Ctrl+V)
      _simulatePaste();
      
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && _status == 'done') _updateState('idle', 'Ready');
      });
      
    } catch (e) {
      _updateState('error', e.toString());
    }
  }

  Future<String> _transcribeAudio() async {
    String modelPath = '$_projectRoot\\whisper.cpp\\models\\ggml-base.en.bin';
    
    final possibleExes = [
      '$_projectRoot\\whisper.cpp\\build\\bin\\whisper-cli.exe',
      '$_projectRoot\\whisper.cpp\\build\\bin\\main.exe',
      '$_projectRoot\\whisper.cpp\\build\\bin\\Release\\whisper-cli.exe',
      '$_projectRoot\\whisper.cpp\\main.exe',
    ];
    
    String? exePath;
    for (String path in possibleExes) {
      if (File(path).existsSync()) {
        exePath = path;
        break;
      }
    }

    if (exePath == null) {
      throw Exception('whisper.cpp executable not found. Checked: \n${possibleExes.join('\n')}');
    }

    final result = await Process.run(exePath, [
      '-m', modelPath,
      '-f', _audioFilePath,
      '-nt', '-t', '4'
    ]);

    if (result.exitCode != 0) {
      throw Exception('Transcription failed');
    }

    return result.stdout.toString().trim();
  }

  Future<String> _cleanText(String rawTranscript) async {
    // Read .env for API Key
    String apiKey = '';
    String useLocal = 'false';
    try {
      final envFile = File('$_projectRoot\\.env');
      if (envFile.existsSync()) {
        final lines = envFile.readAsLinesSync();
        for (var line in lines) {
          if (line.startsWith('GEMINI_API_KEY=')) {
            apiKey = line.substring('GEMINI_API_KEY='.length).trim();
          } else if (line.startsWith('USE_LOCAL_LLM=')) {
            useLocal = line.substring('USE_LOCAL_LLM='.length).trim();
          }
        }
      }
    } catch (_) {}

    String userLexiconPrompt = "";
    try {
      final lexiconFile = File('$_projectRoot\\lexicon.json');
      if (lexiconFile.existsSync()) {
        final Map<String, dynamic> lexicon = jsonDecode(lexiconFile.readAsStringSync());
        if (lexicon.isNotEmpty) {
          userLexiconPrompt = "\n<USER_LEXICON>\n";
          lexicon.forEach((key, value) {
            userLexiconPrompt += "$key -> $value\n";
          });
          userLexiconPrompt += "</USER_LEXICON>\n";
        }
      }
    } catch (_) {}

    final systemInstruction = '''You are a dictation-cleanup engine. You receive raw, unedited speech-to-text transcripts and output clean, properly formatted text. You do NOT respond conversationally, explain your changes, or add commentary — output ONLY the cleaned text.

CORE RULES:

1. Remove disfluencies: filler words (um, uh, like, you know), false starts, and stutters ("I want— I need to..." → "I need to...").

2. Handle self-corrections: when the speaker corrects themselves ("send it Monday, no wait, Tuesday" or "call John, actually make that Jake"), keep only the final intended version. Drop the discarded part entirely.

3. Detect and execute explicit formatting commands spoken aloud:
   - "new line" / "new paragraph" → insert the corresponding break, don't type the words
   - "comma" / "period" / "question mark" / "colon" → insert the punctuation, don't type the word
   - "delete that" / "scratch that" → remove the preceding clause/sentence
   - "cap" / "capitalize X" → capitalize as instructed

4. FORMATTING TRIGGER — BULLET POINTS & LISTS:
   - If the speaker explicitly says "bullet points," "make this a list," "as bullets," or similar, format ALL items that follow as a markdown bullet list (- item), one per line, until they indicate they're done listing or move to unrelated content.
   - If the speaker does NOT say "bullet points" but structure is still implied (enumeration via "first/second/third," "also," "and then," repeated short parallel items), default to a numbered list (1. 2. 3.) instead of bullets — numbered implies sequence/count, bullets imply an unordered set. Only use bullets when explicitly requested or when items have no inherent order (e.g., a grocery list, not steps).
   - Each list item = one line, no trailing punctuation, sentence case unless it's a single word/proper noun.
   - Strip connector words ("and then," "also," "next") — they're speech scaffolding, not content.
   - If the speaker says "sub-point" or "under that," nest with indentation (  - sub-item).

5. Fix obvious speech-to-text mishears using context (e.g., "see blueberries" following "A apple, B banana" should become "C blueberries" — the model likely misheard "C" as "see"). Prioritize semantic plausibility over literal transcription.

6. Auto-punctuate and capitalize properly: sentence case, correct commas, periods, question marks based on natural speech rhythm — even when the speaker didn't say the punctuation aloud.

7. Adapt tone/format to context if indicated (e.g., "email to my manager" → proper salutation/closing; "quick note" → terse fragments are fine; "code comment" → concise, no filler).

8. Never invent content the speaker didn't say. Only reorganize, punctuate, and clean — don't add new information or embellish.

9. If the transcript is ambiguous between two reasonable interpretations, default to the most literal one, but silently resolve minor STT noise (homophones, filler) without asking for clarification — you have no way to ask.

10. USER LEXICON: If a `<USER_LEXICON>` block is provided, it contains a list of specific spelling replacements or expansions (e.g. "ReactJS -> React"). You MUST apply these exact replacements whenever the target word or phrase appears in the text. Treat the lexicon as the absolute spelling authority. IMPORTANT: NEVER include the lexicon rules or the <USER_LEXICON> tags in your output.

OUTPUT: Return only the final cleaned text. No preamble, no explanation, no meta-commentary. DO NOT repeat the prompt or the lexicon back to the user.''';

    final prompt = '''Here is the raw transcript to clean:

<USER_MESSAGE>
$rawTranscript
</USER_MESSAGE>$userLexiconPrompt''';

    if (useLocal == 'true') {
      try {
        final response = await http.post(
          Uri.parse('http://127.0.0.1:8080/v1/chat/completions'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'messages': [
              {'role': 'system', 'content': systemInstruction},
              {'role': 'user', 'content': prompt}
            ],
            'temperature': 0.1,
            'max_tokens': 500,
          }),
        );
        if (response.statusCode == 200) {
          final json = jsonDecode(response.body);
          return json['choices'][0]['message']['content'].toString().trim();
        }
        throw Exception('Local LLM returned ${response.statusCode}: ${response.body}');
      } catch (e) {
        throw Exception('Local LLM failed: $e');
      }
    } else {
      if (apiKey.isEmpty) throw Exception('No Gemini API key found');
      
      final model = GenerativeModel(
        model: 'gemini-2.5-flash',
        apiKey: apiKey,
        systemInstruction: Content.system(systemInstruction),
      );

      final content = [Content.text(prompt)];
      final response = await model.generateContent(content);
      return response.text?.trim() ?? '';
    }
  }

  void _simulatePaste() {
    Process.runSync('powershell.exe', ['-command', "(New-Object -ComObject WScript.Shell).SendKeys('^v')"]);
  }

  void _showSettingsDialog() async {
    String currentMic = 'default';
    String currentApiKey = '';
    bool currentUseLocal = false;
    String currentHotkey = 'controlRight';
    try {
      final envFile = File('$_projectRoot\\.env');
      if (envFile.existsSync()) {
        final lines = envFile.readAsLinesSync();
        for (var line in lines) {
          if (line.startsWith('SOX_MIC=')) {
            currentMic = line.substring('SOX_MIC='.length).trim();
          } else if (line.startsWith('GEMINI_API_KEY=')) {
            currentApiKey = line.substring('GEMINI_API_KEY='.length).trim();
          } else if (line.startsWith('USE_LOCAL_LLM=')) {
            currentUseLocal = line.substring('USE_LOCAL_LLM='.length).trim() == 'true';
          } else if (line.startsWith('HOTKEY=')) {
            currentHotkey = line.substring('HOTKEY='.length).trim();
          }
        }
      }
    } catch (_) {}

    // Expand the window temporarily so the dialog fits
    Size prevSize = await windowManager.getSize();
    await windowManager.setSize(const Size(450, 550));
    
    if (!mounted) return;
    
    final TextEditingController apiKeyController = TextEditingController(text: currentApiKey);

    List<String> devices = ['default'];
    try {
      final result = await Process.run('powershell.exe', [
        '-command',
        '''
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class WaveIn {
    [DllImport("winmm.dll", CharSet = CharSet.Auto)]
    public static extern int waveInGetNumDevs();
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto, Pack = 4)]
    public struct WAVEINCAPS {
        public short wMid;
        public short wPid;
        public int vDriverVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szPname;
        public uint dwFormats;
        public short wChannels;
        public short wReserved1;
    }
    [DllImport("winmm.dll", CharSet = CharSet.Auto)]
    public static extern int waveInGetDevCaps(int uDeviceID, ref WAVEINCAPS pwic, int cbwic);
    public static string[] GetDevices() {
        int devs = waveInGetNumDevs();
        string[] result = new string[devs];
        for (int i = 0; i < devs; i++) {
            WAVEINCAPS caps = new WAVEINCAPS();
            waveInGetDevCaps(i, ref caps, Marshal.SizeOf(caps));
            result[i] = i + " - " + caps.szPname;
        }
        return result;
    }
}
"@
[WaveIn]::GetDevices()
'''
      ]);
      if (result.exitCode == 0) {
        final lines = result.stdout.toString().split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        for (var line in lines) {
          if (!devices.contains(line)) {
            devices.add(line);
          }
        }
      }
    } catch (_) {}

    if (!devices.contains(currentMic)) {
      devices.add(currentMic);
    }

    String selectedMic = currentMic;
    bool selectedUseLocal = currentUseLocal;

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: Colors.grey[900],
              title: const Text('Settings', style: TextStyle(color: Colors.white)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Microphone Name (for SoX):',
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: selectedMic,
                      dropdownColor: Colors.grey[850],
                      isExpanded: true,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.blue)),
                      ),
                      items: devices.map((String value) {
                        return DropdownMenuItem<String>(
                          value: value,
                          child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (String? newValue) {
                        if (newValue != null) {
                          setState(() {
                            selectedMic = newValue;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 15),
                    const Text(
                      'Recording Hotkey:',
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: currentHotkey,
                      dropdownColor: Colors.grey[850],
                      isExpanded: true,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.blue)),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'controlRight', child: Text('Right Ctrl')),
                        DropdownMenuItem(value: 'altLeft', child: Text('Left Alt')),
                        DropdownMenuItem(value: 'altRight', child: Text('Right Alt')),
                        DropdownMenuItem(value: 'controlLeft', child: Text('Left Ctrl')),
                        DropdownMenuItem(value: 'f8', child: Text('F8')),
                      ],
                      onChanged: (String? newValue) {
                        if (newValue != null) {
                          setState(() {
                            currentHotkey = newValue;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Use Local LLM:',
                          style: TextStyle(color: Colors.white70),
                        ),
                        Switch(
                          value: selectedUseLocal,
                          activeColor: Colors.blue,
                          onChanged: (bool value) {
                            setState(() {
                              selectedUseLocal = value;
                            });
                          },
                        ),
                      ],
                    ),
                    if (!selectedUseLocal) ...[
                      const SizedBox(height: 15),
                      const Text(
                        'Gemini API Key:',
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: apiKeyController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                          focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.blue)),
                          hintText: 'AIzaSy...',
                          hintStyle: TextStyle(color: Colors.white30),
                        ),
                        obscureText: true,
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
                ),
                TextButton(
                  onPressed: () {
                    try {
                      final envFile = File('$_projectRoot\\.env');
                      List<String> lines = envFile.existsSync() ? envFile.readAsLinesSync() : [];
                      
                      void updateOrAdd(String key, String value) {
                        int index = lines.indexWhere((line) => line.startsWith('\$key='));
                        if (index != -1) {
                          lines[index] = '\$key=\$value';
                        } else {
                          lines.add('\$key=\$value');
                        }
                      }
                      
                      updateOrAdd('SOX_MIC', selectedMic);
                      updateOrAdd('USE_LOCAL_LLM', selectedUseLocal.toString());
                      updateOrAdd('GEMINI_API_KEY', apiKeyController.text.trim());
                      updateOrAdd('HOTKEY', currentHotkey);

                      envFile.writeAsStringSync(lines.join('\n') + '\n');
                      
                      hotKeyManager.unregisterAll();
                      _initHotkeys();
                    } catch (e) {
                      print('Failed to save settings: \$e');
                    }
                    Navigator.pop(context);
                  },
                  child: const Text('Save', style: TextStyle(color: Colors.blue)),
                ),
              ],
            );
          }
        );
      },
    );

    await windowManager.setSize(prevSize);
  }

  @override
  Widget build(BuildContext context) {
    Color bgColor = Colors.black87;
    IconData icon = Icons.mic_none;
    Color iconColor = Colors.white;

    switch (_status) {
      case 'recording':
        bgColor = Colors.red.withOpacity(0.9);
        icon = Icons.mic;
        iconColor = Colors.white;
        break;
      case 'transcribing':
      case 'cleaning':
      case 'downloading':
        bgColor = Colors.blue.withOpacity(0.9);
        icon = Icons.hourglass_empty;
        break;
      case 'done':
        bgColor = Colors.green.withOpacity(0.9);
        icon = Icons.check;
        break;
      case 'error':
        bgColor = Colors.orange.withOpacity(0.9);
        icon = Icons.error_outline;
        break;
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        onPanStart: (details) {
          windowManager.startDragging();
        },
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white24, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.5),
                blurRadius: 10,
                offset: const Offset(0, 5),
              )
            ],
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _showSettingsDialog,
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white12,
                        ),
                        child: Icon(icon, color: iconColor, size: 30),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _status.toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _message,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeUpLeftDownRight,
                  child: GestureDetector(
                    onPanStart: (details) {
                      windowManager.startResizing(ResizeEdge.bottomRight);
                    },
                    child: Container(
                      width: 20,
                      height: 20,
                      color: Colors.transparent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    hotKeyManager.unregisterAll();
    if (_llamaServerProcess != null) {
      Process.runSync('taskkill', ['/pid', _llamaServerProcess!.pid.toString(), '/f', '/t']);
    }
    super.dispose();
  }
}
