/// On-device streaming speech-to-text powered by `sherpa_onnx` + `record`.
///
/// Uses a compact streaming bilingual Chinese/English Zipformer int8 model
/// downloaded once into application support storage on first use (so the APK
/// itself stays small and works completely offline thereafter).
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

class SpeechService {
  SpeechService._();

  static final SpeechService instance = SpeechService._();

  static const String _modelDirName = 'streaming-zipformer-bilingual-zh-en';
  static const String _archiveDirName =
      'sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20';
  static const List<String> _modelUrls = [
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20.tar.bz2',
    'https://ghfast.top/https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20.tar.bz2',
  ];

  static const String _encoderFile = 'encoder-epoch-99-avg-1.int8.onnx';
  static const String _decoderFile = 'decoder-epoch-99-avg-1.int8.onnx';
  static const String _joinerFile = 'joiner-epoch-99-avg-1.int8.onnx';
  static const String _tokensFile = 'tokens.txt';

  bool _bindingsInitialized = false;
  sherpa.OnlineRecognizer? _recognizer;
  AudioRecorder? _recorder;
  sherpa.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _audioSub;
  bool _listening = false;
  String _committedText = '';
  void Function(String text)? _onText;
  void Function(Object error)? _onError;

  bool get isListening => _listening;

  Future<Directory?> _modelDir() async {
    try {
      final support = await getApplicationSupportDirectory();
      return Directory(
        '${support.path}${Platform.pathSeparator}asr_models${Platform.pathSeparator}$_modelDirName',
      );
    } on Object {
      return null;
    }
  }

  Future<bool> isModelReady() async {
    final dir = await _modelDir();
    if (dir == null || !await dir.exists()) return false;
    for (final name in [_encoderFile, _decoderFile, _joinerFile, _tokensFile]) {
      final f = File('${dir.path}${Platform.pathSeparator}$name');
      if (!await f.exists() || await f.length() == 0) return false;
    }
    return true;
  }

  Future<void> deleteModel() async {
    await stop();
    _recognizer?.free();
    _recognizer = null;
    final dir = await _modelDir();
    if (dir != null && await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<void> downloadModel({
    required void Function(double? progress, String stage) onProgress,
  }) async {
    if (await isModelReady()) return;
    final dir = await _modelDir();
    if (dir == null) {
      throw StateError('无法访问应用存储目录');
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    onProgress(null, '正在连接模型仓库…');
    final client = http.Client();
    Uint8List? archiveBytes;
    Object? lastError;
    try {
      for (final url in _modelUrls) {
        try {
          final request = http.Request('GET', Uri.parse(url));
          final response = await client.send(request).timeout(const Duration(seconds: 25));
          if (response.statusCode != 200) {
            lastError = HttpException('HTTP ${response.statusCode}');
            continue;
          }
          final total = response.contentLength ?? 0;
          final chunks = <int>[];
          var received = 0;
          await for (final chunk in response.stream) {
            chunks.addAll(chunk);
            received += chunk.length;
            if (total > 0) {
              onProgress(
                (received / total).clamp(0.0, 0.92),
                '正在下载离线语音模型 ${(received / (1024 * 1024)).toStringAsFixed(1)} / ${(total / (1024 * 1024)).toStringAsFixed(1)} MB',
              );
            } else {
              onProgress(
                null,
                '正在下载离线语音模型 ${(received / (1024 * 1024)).toStringAsFixed(1)} MB',
              );
            }
          }
          archiveBytes = Uint8List.fromList(chunks);
          break;
        } on Object catch (e) {
          lastError = e;
        }
      }
    } finally {
      client.close();
    }

    if (archiveBytes == null) {
      throw StateError('离线语音模型下载失败：$lastError');
    }

    onProgress(0.95, '正在解压语音模型…');
    final bz2 = BZip2Decoder().decodeBytes(archiveBytes);
    final tar = TarDecoder().decodeBytes(bz2);
    final wanted = {
      _encoderFile,
      _decoderFile,
      _joinerFile,
      _tokensFile,
    };
    for (final file in tar) {
      if (!file.isFile) continue;
      final normalized = file.name.replaceAll('\\', '/');
      final base = normalized.split('/').last;
      if (!wanted.contains(base)) continue;
      if (!normalized.contains(_archiveDirName) && !wanted.contains(normalized)) {
        continue;
      }
      final out = File('${dir.path}${Platform.pathSeparator}$base');
      await out.writeAsBytes(file.content as List<int>, flush: true);
    }

    if (!await isModelReady()) {
      throw StateError('语音模型解压不完整，请重试。');
    }
    onProgress(1.0, '模型准备完成');
  }

  Future<sherpa.OnlineRecognizer> _ensureRecognizer() async {
    if (_recognizer != null) return _recognizer!;
    final dir = await _modelDir();
    if (dir == null || !await isModelReady()) {
      throw StateError('离线语音模型尚未下载');
    }
    if (!_bindingsInitialized) {
      sherpa.initBindings();
      _bindingsInitialized = true;
    }
    final sep = Platform.pathSeparator;
    final config = sherpa.OnlineRecognizerConfig(
      feat: const sherpa.FeatureConfig(sampleRate: 16000, featureDim: 80),
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: '${dir.path}$sep$_encoderFile',
          decoder: '${dir.path}$sep$_decoderFile',
          joiner: '${dir.path}$sep$_joinerFile',
        ),
        tokens: '${dir.path}$sep$_tokensFile',
        numThreads: 2,
        provider: 'cpu',
        debug: false,
      ),
      decodingMethod: 'greedy_search',
      enableEndpoint: true,
      rule1MinTrailingSilence: 2.4,
      rule2MinTrailingSilence: 1.2,
      rule3MinUtteranceLength: 20.0,
    );
    _recognizer = sherpa.OnlineRecognizer(config);
    return _recognizer!;
  }

  Future<bool> start({
    required void Function(String text) onText,
    void Function(Object error)? onError,
  }) async {
    if (_listening) return true;
    final recorder = _recorder ??= AudioRecorder();
    final hasPerm = await recorder.hasPermission();
    if (!hasPerm) {
      throw StateError('未获得麦克风录音权限');
    }

    final recognizer = await _ensureRecognizer();
    final stream = recognizer.createStream();
    _stream = stream;
    _committedText = '';
    _onText = onText;
    _onError = onError;
    _listening = true;

    final audioStream = await recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ),
    );

    _audioSub = audioStream.listen(
      (bytes) {
        if (!_listening || _stream == null) return;
        final samples = _pcm16ToFloat32(bytes);
        if (samples.isEmpty) return;
        stream.acceptWaveform(samples: samples, sampleRate: 16000);
        while (recognizer.isReady(stream)) {
          recognizer.decode(stream);
        }
        final partial = recognizer.getResult(stream).text.trim();
        final combined = _joinUtterances(_committedText, partial);
        _onText?.call(combined);
        if (recognizer.isEndpoint(stream)) {
          if (partial.isNotEmpty) {
            _committedText = combined;
          }
          recognizer.reset(stream);
        }
      },
      onError: (Object error) {
        _onError?.call(error);
      },
      cancelOnError: false,
    );

    return true;
  }

  Future<String> stop() async {
    if (!_listening) return _committedText;
    _listening = false;
    await _audioSub?.cancel();
    _audioSub = null;
    try {
      await _recorder?.stop();
    } on Object {
      // Ignore recorder stop errors when already stopped.
    }

    final recognizer = _recognizer;
    final stream = _stream;
    _stream = null;
    var finalCombined = _committedText;
    if (recognizer != null && stream != null) {
      try {
        stream.inputFinished();
        while (recognizer.isReady(stream)) {
          recognizer.decode(stream);
        }
        final tail = recognizer.getResult(stream).text.trim();
        finalCombined = _joinUtterances(_committedText, tail);
      } finally {
        stream.free();
      }
    }
    _onText?.call(finalCombined);
    _onText = null;
    _onError = null;
    return finalCombined;
  }

  static Float32List _pcm16ToFloat32(Uint8List bytes) {
    final sampleCount = bytes.length ~/ 2;
    if (sampleCount == 0) return Float32List(0);
    final bd = ByteData.sublistView(bytes);
    final out = Float32List(sampleCount);
    for (var i = 0; i < sampleCount; i++) {
      out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  static String _joinUtterances(String committed, String current) {
    if (committed.isEmpty) return current;
    if (current.isEmpty) return committed;
    final last = committed.codeUnitAt(committed.length - 1);
    final first = current.codeUnitAt(0);
    final bothAscii = last < 128 && first < 128;
    return bothAscii ? '$committed $current' : '$committed$current';
  }
}
