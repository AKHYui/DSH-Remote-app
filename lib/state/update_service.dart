/// Checks GitHub Releases for newer versions of the Android app.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const String kAppRepoUrl = 'https://github.com/AKHYui/DSH-Remote-app';
const String kLatestReleaseApiUrl =
    'https://api.github.com/repos/AKHYui/DSH-Remote-app/releases/latest';

final class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.name,
    required this.body,
    required this.htmlUrl,
  });

  final String tagName;
  final String name;
  final String body;
  final String htmlUrl;

  /// Normalized version string without a leading `v` or build suffix.
  String get version => normaliseVersion(tagName);

  static AppReleaseInfo? fromJson(Map<String, dynamic> json) {
    final tag = (json['tag_name'] ?? '').toString().trim();
    if (tag.isEmpty) return null;
    final htmlUrl = (json['html_url'] ?? '').toString().trim();
    return AppReleaseInfo(
      tagName: tag,
      name: (json['name'] ?? '').toString().trim(),
      body: (json['body'] ?? '').toString().trim(),
      htmlUrl: htmlUrl.isNotEmpty ? htmlUrl : '$kAppRepoUrl/releases',
    );
  }
}

final class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    required this.release,
  });

  final String currentVersion;

  /// Non-null when [release] is strictly newer than [currentVersion].
  final AppReleaseInfo? release;

  bool get hasUpdate => release != null;
}

/// Strips leading `v`/`V` and any `+build` or `-prerelease` suffix.
String normaliseVersion(String raw) {
  var v = raw.trim();
  if (v.startsWith('v') || v.startsWith('V')) {
    v = v.substring(1);
  }
  final cut = v.indexOf(RegExp(r'[+-]'));
  if (cut >= 0) {
    v = v.substring(0, cut);
  }
  return v.trim();
}

/// Parses a dotted numeric version (e.g. `v0.3.5+20` -> `[0, 3, 5]`).
List<int> parseVersionParts(String raw) {
  final norm = normaliseVersion(raw);
  if (norm.isEmpty) return const [];
  final parts = <int>[];
  for (final seg in norm.split('.')) {
    final parsed = int.tryParse(seg.trim());
    if (parsed == null) return const [];
    parts.add(parsed);
  }
  return parts;
}

/// Returns true when [latest] is strictly greater than [current].
bool isNewerVersion(String latest, String current) {
  final a = parseVersionParts(latest);
  final b = parseVersionParts(current);
  if (a.isEmpty || b.isEmpty) return false;
  final maxLen = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < maxLen; i++) {
    final ai = i < a.length ? a[i] : 0;
    final bi = i < b.length ? b[i] : 0;
    if (ai != bi) return ai > bi;
  }
  return false;
}

class UpdateService {
  UpdateService._();

  static final UpdateService instance = UpdateService._();
  static const _channel = MethodChannel('dsh_remote/app');

  bool _startupChecked = false;

  Future<String> currentVersion() async {
    try {
      final v = await _channel.invokeMethod<String>('getVersion');
      if (v != null && v.isNotEmpty) return v;
    } on Object {
      // Non-Android platforms or unit tests fall through.
    }
    return '0.0.0';
  }

  Future<bool> openUrl(String url) async {
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', {'url': url});
      return ok == true;
    } on Object {
      return false;
    }
  }

  /// Checks once per app launch and silently ignores network/API failures.
  Future<UpdateCheckResult?> checkOnStartup() async {
    if (_startupChecked) return null;
    _startupChecked = true;
    try {
      final result = await checkForUpdate();
      return result.hasUpdate ? result : null;
    } on Object {
      return null;
    }
  }

  /// Queries GitHub Releases API for the latest release and compares versions.
  Future<UpdateCheckResult> checkForUpdate({
    http.Client? client,
    String? knownCurrentVersion,
  }) async {
    final current = knownCurrentVersion ?? await currentVersion();
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient.get(
        Uri.parse(kLatestReleaseApiUrl),
        headers: const {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw Exception('GitHub API 返回 HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw Exception('响应格式无效');
      }
      final release = AppReleaseInfo.fromJson(decoded);
      if (release == null) {
        return UpdateCheckResult(currentVersion: current, release: null);
      }
      final newer = isNewerVersion(release.tagName, current);
      return UpdateCheckResult(
        currentVersion: current,
        release: newer ? release : null,
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }
}
