/// System native speech-to-text powered by `speech_to_text`.
///
/// Uses Android's built-in `SpeechRecognizer` with zero bundled model weight.
library;

import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

class SpeechService {
  SpeechService._();

  static final SpeechService instance = SpeechService._();

  final SpeechToText _stt = SpeechToText();
  bool _initialized = false;
  bool _available = false;
  bool _listening = false;
  void Function(String text)? _onText;
  void Function(Object error)? _onError;

  bool get isListening => _listening;

  Future<bool> isAvailable() async {
    if (_initialized) return _available;
    try {
      _available = await _stt.initialize(
        onError: (err) {
          _listening = false;
          _onError?.call(err.errorMsg);
        },
        onStatus: (status) {
          if (status == SpeechToText.doneStatus || status == SpeechToText.notListeningStatus) {
            _listening = false;
          }
        },
      );
      _initialized = true;
    } on Object {
      _available = false;
      _initialized = false;
    }
    return _available;
  }

  Future<bool> start({
    required void Function(String text) onText,
    void Function(Object error)? onError,
  }) async {
    if (_listening) return true;
    _onText = onText;
    _onError = onError;

    final ok = await isAvailable();
    if (!ok) {
      throw StateError('当前设备没有可用的系统语音识别服务，或未授予麦克风权限');
    }

    _listening = true;
    await _stt.listen(
      onResult: (result) {
        _onText?.call(result.recognizedWords.trim());
        if (result.finalResult) {
          _listening = false;
        }
      },
      listenOptions: SpeechListenOptions(
        localeId: 'zh_CN',
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
      ),
    );
    return true;
  }

  Future<void> stop() async {
    if (!_listening && !_stt.isListening) return;
    _listening = false;
    try {
      await _stt.stop();
    } on Object {
      // Ignore stop errors when already idle.
    }
    _onText = null;
    _onError = null;
  }
}
