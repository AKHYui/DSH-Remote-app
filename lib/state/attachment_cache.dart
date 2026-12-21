/// Persistent local cache for attachments sent from this phone.
///
/// DSH's durable `user/message` log may strip base64 image payloads or omit
/// original filenames when replayed after an app restart. Caching sent
/// attachments on disk keyed by `requestId` (`source.rpcId`) keeps thumbnails
/// and file previews available across restarts without re-fetching anything.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../chat/transcript.dart';

class SentAttachmentCache {
  SentAttachmentCache._();

  static final SentAttachmentCache instance = SentAttachmentCache._();

  static const int _maxCacheBytes = 120 * 1024 * 1024; // 120 MiB

  final Map<String, List<UserAttachment>> _memory = {};
  final Set<String> _missCache = {};
  Future<Directory?>? _rootFuture;

  Future<Directory?> _rootDir() {
    return _rootFuture ??= _resolveRootDir();
  }

  Future<Directory?> _resolveRootDir() async {
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}${Platform.pathSeparator}sent_attachments');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } on Object {
      // Tests and unsupported platforms fall back to in-memory caching only.
      return null;
    }
  }

  List<UserAttachment>? peek(String rpcId) => _memory[rpcId];

  Future<void> save(String rpcId, List<UserAttachment> attachments) async {
    if (rpcId.isEmpty || attachments.isEmpty) return;
    _memory[rpcId] = attachments;
    _missCache.remove(rpcId);

    final root = await _rootDir();
    if (root == null) return;

    try {
      final entryDir = Directory('${root.path}${Platform.pathSeparator}$rpcId');
      if (!await entryDir.exists()) {
        await entryDir.create(recursive: true);
      }
      final manifest = <Map<String, dynamic>>[];
      for (var i = 0; i < attachments.length; i++) {
        final att = attachments[i];
        String? binName;
        if (att.bytes != null && att.bytes!.isNotEmpty) {
          binName = '$i.bin';
          final binFile = File('${entryDir.path}${Platform.pathSeparator}$binName');
          await binFile.writeAsBytes(att.bytes!, flush: false);
        }
        manifest.add({
          'kind': att.kind,
          'name': att.name,
          'mediaType': att.mediaType,
          'sizeBytes': att.sizeBytes,
          'path': att.path,
          if (binName != null) 'bin': binName,
        });
      }
      final manifestFile = File('${entryDir.path}${Platform.pathSeparator}manifest.json');
      await manifestFile.writeAsString(jsonEncode(manifest), flush: true);
      await _pruneIfNeeded(root);
    } on Object {
      // Best-effort disk cache; in-memory copy is already available.
    }
  }

  Future<List<UserAttachment>?> load(String rpcId) async {
    if (rpcId.isEmpty) return null;
    final mem = _memory[rpcId];
    if (mem != null) return mem;
    if (_missCache.contains(rpcId)) return null;

    final root = await _rootDir();
    if (root == null) return null;

    try {
      final entryDir = Directory('${root.path}${Platform.pathSeparator}$rpcId');
      final manifestFile = File('${entryDir.path}${Platform.pathSeparator}manifest.json');
      if (!await manifestFile.exists()) {
        _missCache.add(rpcId);
        return null;
      }
      final raw = jsonDecode(await manifestFile.readAsString());
      if (raw is! List) {
        _missCache.add(rpcId);
        return null;
      }
      final out = <UserAttachment>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final binName = item['bin'];
        Uint8List? bytes;
        if (binName is String && binName.isNotEmpty) {
          final binFile = File('${entryDir.path}${Platform.pathSeparator}$binName');
          if (await binFile.exists()) {
            bytes = await binFile.readAsBytes();
          }
        }
        out.add(
          UserAttachment(
            kind: (item['kind'] ?? 'file').toString(),
            name: (item['name'] ?? '').toString(),
            mediaType: (item['mediaType'] ?? '').toString(),
            bytes: bytes,
            sizeBytes: item['sizeBytes'] is int ? item['sizeBytes'] as int : null,
            path: (item['path'] ?? '').toString(),
          ),
        );
      }
      if (out.isEmpty) {
        _missCache.add(rpcId);
        return null;
      }
      _memory[rpcId] = out;
      return out;
    } on Object {
      return null;
    }
  }

  Future<void> _pruneIfNeeded(Directory root) async {
    try {
      final entries = <({Directory dir, int size, DateTime modified})>[];
      var total = 0;
      await for (final entity in root.list(followLinks: false)) {
        if (entity is! Directory) continue;
        var dirSize = 0;
        var newest = DateTime.fromMillisecondsSinceEpoch(0);
        await for (final f in entity.list(followLinks: false)) {
          if (f is File) {
            final stat = await f.stat();
            dirSize += stat.size;
            if (stat.modified.isAfter(newest)) newest = stat.modified;
          }
        }
        total += dirSize;
        entries.add((dir: entity, size: dirSize, modified: newest));
      }
      if (total <= _maxCacheBytes) return;
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (total <= _maxCacheBytes) break;
        await entry.dir.delete(recursive: true);
        total -= entry.size;
      }
    } on Object {
      // Ignore pruning failures.
    }
  }
}
