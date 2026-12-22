/// Persistent app settings: which relay to talk to, and the device token.
///
/// The token is a live credential, so it lives in the platform keystore via
/// `flutter_secure_storage` — never in SharedPreferences, never in the repo.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// How the app connects to the relay.
enum RelayConnectionMode {
  /// Public CA-signed HTTPS/WSS (e.g. Let's Encrypt).
  public,

  /// Self-signed or private CA HTTPS/WSS (imported CA PEM, TOFU fingerprint, or skip verify).
  selfSigned,

  /// Cleartext HTTP/WS (local dev / trusted LAN only).
  http;

  static RelayConnectionMode fromString(String? raw, {String baseUrl = ''}) {
    switch (raw) {
      case 'public':
        return RelayConnectionMode.public;
      case 'self_signed':
      case 'selfSigned':
        return RelayConnectionMode.selfSigned;
      case 'http':
        return RelayConnectionMode.http;
      default:
        if (baseUrl.startsWith('http://')) return RelayConnectionMode.http;
        return RelayConnectionMode.public;
    }
  }

  String get wireName {
    switch (this) {
      case RelayConnectionMode.public:
        return 'public';
      case RelayConnectionMode.selfSigned:
        return 'self_signed';
      case RelayConnectionMode.http:
        return 'http';
    }
  }
}

class RelaySettings {
  const RelaySettings({
    this.baseUrl = '',
    this.token = '',
    this.deviceName = 'my phone',
    this.lastDeviceId = '',
    this.lastAgentPreset = '',
    this.connectionMode = RelayConnectionMode.public,
    this.customCaPem = '',
    this.trustedCertSha256 = '',
    this.allowInsecureTls = false,
    this.petEnabled = true,
    this.petSize = 108.0,
  });

  /// e.g. `https://relay.example.com:58443` or `http://192.168.1.10:8787`
  final String baseUrl;

  /// Device token issued by the relay after pairing.
  final String token;

  /// Label sent when starting a pairing, and shown on the relay.
  final String deviceName;

  /// The desktop the user last opened, so the app can resume there.
  final String lastDeviceId;

  /// The agent preset (mode) the last task was created with.
  final String lastAgentPreset;

  final RelayConnectionMode connectionMode;

  /// User-imported or pasted PEM certificate for a private CA.
  final String customCaPem;

  /// SHA-256 fingerprint (colon-separated uppercase hex) trusted via TOFU.
  final String trustedCertSha256;

  /// Skip TLS certificate verification (for temporary self-signed testing).
  final bool allowInsecureTls;

  /// Whether the floating desktop pet ("大肥鱼") is visible.
  final bool petEnabled;

  /// Width/height (dp) of the floating pet widget (64..180).
  final double petSize;

  bool get hasRelay => baseUrl.isNotEmpty;
  bool get isReady => baseUrl.isNotEmpty && token.isNotEmpty;

  RelaySettings copyWith({
    String? baseUrl,
    String? token,
    String? deviceName,
    String? lastDeviceId,
    String? lastAgentPreset,
    RelayConnectionMode? connectionMode,
    String? customCaPem,
    String? trustedCertSha256,
    bool? allowInsecureTls,
    bool? petEnabled,
    double? petSize,
  }) {
    return RelaySettings(
      baseUrl: baseUrl ?? this.baseUrl,
      token: token ?? this.token,
      deviceName: deviceName ?? this.deviceName,
      lastDeviceId: lastDeviceId ?? this.lastDeviceId,
      lastAgentPreset: lastAgentPreset ?? this.lastAgentPreset,
      connectionMode: connectionMode ?? this.connectionMode,
      customCaPem: customCaPem ?? this.customCaPem,
      trustedCertSha256: trustedCertSha256 ?? this.trustedCertSha256,
      allowInsecureTls: allowInsecureTls ?? this.allowInsecureTls,
      petEnabled: petEnabled ?? this.petEnabled,
      petSize: petSize ?? this.petSize,
    );
  }

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'token': token,
        'deviceName': deviceName,
        'lastDeviceId': lastDeviceId,
        'lastAgentPreset': lastAgentPreset,
        'connectionMode': connectionMode.wireName,
        'customCaPem': customCaPem,
        'trustedCertSha256': trustedCertSha256,
        'allowInsecureTls': allowInsecureTls,
        'petEnabled': petEnabled,
        'petSize': petSize,
      };

  static RelaySettings fromJson(Map<String, dynamic> json) {
    final baseUrl = (json['baseUrl'] as String?) ?? '';
    final rawSize = json['petSize'];
    final petSize = rawSize is num ? rawSize.toDouble().clamp(64.0, 180.0) : 108.0;
    return RelaySettings(
      baseUrl: baseUrl,
      token: (json['token'] as String?) ?? '',
      deviceName: (json['deviceName'] as String?) ?? 'my phone',
      lastDeviceId: (json['lastDeviceId'] as String?) ?? '',
      lastAgentPreset: (json['lastAgentPreset'] as String?) ?? '',
      connectionMode: RelayConnectionMode.fromString(
        json['connectionMode'] as String?,
        baseUrl: baseUrl,
      ),
      customCaPem: (json['customCaPem'] as String?) ?? '',
      trustedCertSha256: (json['trustedCertSha256'] as String?) ?? '',
      allowInsecureTls: (json['allowInsecureTls'] as bool?) ?? false,
      petEnabled: (json['petEnabled'] as bool?) ?? true,
      petSize: petSize,
    );
  }

  /// Normalises what the user typed into a base URL the client can use.
  ///
  /// When [mode] is [RelayConnectionMode.http] (or omitted and the user typed
  /// `http://`/`ws://`), keeps `http://host[:port]`; otherwise yields `https://host[:port]`.
  static String normaliseBaseUrl(String input, {RelayConnectionMode? mode}) {
    var value = input.trim();
    if (value.isEmpty) return '';

    final explicitHttp = value.startsWith('http://') || value.startsWith('ws://');
    final useHttp = mode == RelayConnectionMode.http || (mode == null && explicitHttp);

    if (value.startsWith('wss://')) {
      value = value.substring(6);
    } else if (value.startsWith('ws://')) {
      value = value.substring(5);
    } else if (value.startsWith('https://')) {
      value = value.substring(8);
    } else if (value.startsWith('http://')) {
      value = value.substring(7);
    }

    value = '${useHttp ? 'http' : 'https'}://$value';
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return '';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${useHttp ? 'http' : 'https'}://${uri.host}$port';
  }
}

class SettingsController extends StateNotifier<RelaySettings> {
  SettingsController(this._storage) : super(const RelaySettings()) {
    _load();
  }

  static const _key = 'dsh-relay-settings-v1';

  final FlutterSecureStorage _storage;
  bool _loaded = false;

  bool get loaded => _loaded;

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw != null && raw.isNotEmpty) {
        state = RelaySettings.fromJson(
          (jsonDecode(raw) as Map).cast<String, dynamic>(),
        );
      }
    } on Object {
      // A corrupt or unreadable store must not brick the app; start empty.
    } finally {
      _loaded = true;
      // Riverpod state assignment before listeners attach is fine, but the UI
      // needs to know loading finished.
      state = state.copyWith();
    }
  }

  Future<void> _persist() async {
    try {
      await _storage.write(key: _key, value: jsonEncode(state.toJson()));
    } on Object {
      // Persisting is best-effort; the in-memory value still works this session.
    }
  }

  Future<void> setRelay({
    required String baseUrl,
    required String deviceName,
    RelayConnectionMode? connectionMode,
    String? customCaPem,
    String? trustedCertSha256,
    bool? allowInsecureTls,
  }) async {
    final mode = connectionMode ?? state.connectionMode;
    state = state.copyWith(
      baseUrl: RelaySettings.normaliseBaseUrl(baseUrl, mode: mode),
      deviceName: deviceName.trim().isEmpty ? 'my phone' : deviceName.trim(),
      connectionMode: mode,
      customCaPem: customCaPem ?? state.customCaPem,
      trustedCertSha256: trustedCertSha256 ?? state.trustedCertSha256,
      allowInsecureTls: allowInsecureTls ?? state.allowInsecureTls,
    );
    await _persist();
  }

  Future<void> setToken(String token) async {
    state = state.copyWith(token: token.trim());
    await _persist();
  }

  Future<void> rememberDevice(String deviceId) async {
    state = state.copyWith(lastDeviceId: deviceId);
    await _persist();
  }

  /// Remembers the mode a task was created with, so the next sheet pre-selects it.
  Future<void> rememberPreset(String presetId) async {
    if (presetId.isEmpty || presetId == state.lastAgentPreset) return;
    state = state.copyWith(lastAgentPreset: presetId);
    await _persist();
  }

  Future<void> setPetPreferences({bool? enabled, double? size}) async {
    state = state.copyWith(
      petEnabled: enabled ?? state.petEnabled,
      petSize: size != null ? size.clamp(64.0, 180.0) : state.petSize,
    );
    await _persist();
  }

  Future<void> signOut() async {
    state = RelaySettings(
      baseUrl: state.baseUrl,
      deviceName: state.deviceName,
      connectionMode: state.connectionMode,
      customCaPem: state.customCaPem,
      trustedCertSha256: state.trustedCertSha256,
      allowInsecureTls: state.allowInsecureTls,
      petEnabled: state.petEnabled,
      petSize: state.petSize,
    );
    await _persist();
  }
}
