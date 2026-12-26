/// Android native JPEG compression helper shared by the picker and send path.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import '../chat/attachments.dart';

const MethodChannel _appChannel = MethodChannel('dsh_remote/app');

String _asJpgName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name.jpg';
  return '${name.substring(0, dot)}.jpg';
}

/// Compresses [attachment] on Android if it is a non-GIF image larger than [maxBytes].
Future<PendingAttachment> compressImageToBudget(
  PendingAttachment attachment, {
  int maxBytes = maxAttachmentBytes,
}) async {
  if (!Platform.isAndroid ||
      !attachment.isImage ||
      attachment.bytes.length <= maxBytes ||
      attachment.wireMediaType == 'image/gif') {
    return attachment;
  }
  try {
    final compressed = await _appChannel.invokeMethod<Uint8List>(
      'compressImage',
      {
        'bytes': attachment.bytes,
        'maxBytes': maxBytes,
      },
    );
    if (compressed != null && compressed.isNotEmpty && compressed.length < attachment.bytes.length) {
      return PendingAttachment.forContent(
        id: attachment.id,
        name: _asJpgName(attachment.name),
        bytes: compressed,
        kind: 'image',
      );
    }
  } on Object {
    // Fall back to the original bytes; caller checks final size.
  }
  return attachment;
}

/// Ensures the combined raw size of inline [images] fits within [maxTotalBytes].
Future<List<PendingAttachment>> fitImagesToTotalBudget(
  List<PendingAttachment> images, {
  int maxTotalBytes = maxTotalInlineImageBytes,
}) async {
  if (images.isEmpty) return images;
  var total = images.fold<int>(0, (sum, img) => sum + img.bytes.length);
  if (total <= maxTotalBytes) return images;

  final perBudget = (maxTotalBytes ~/ images.length).clamp(128 * 1024, maxAttachmentBytes);
  final out = <PendingAttachment>[];
  for (final img in images) {
    if (img.bytes.length > perBudget) {
      out.add(await compressImageToBudget(img, maxBytes: perBudget));
    } else {
      out.add(img);
    }
  }
  total = out.fold<int>(0, (sum, img) => sum + img.bytes.length);
  if (total > maxTotalBytes) {
    // Second pass: tighten further for the largest images if some images (like GIFs) couldn't shrink.
    final fixedBytes = out
        .where((img) => img.wireMediaType == 'image/gif')
        .fold<int>(0, (sum, img) => sum + img.bytes.length);
    final compressible = out.where((img) => img.wireMediaType != 'image/gif').length;
    if (compressible > 0 && maxTotalBytes > fixedBytes) {
      final tighter = ((maxTotalBytes - fixedBytes) ~/ compressible).clamp(96 * 1024, perBudget);
      for (var i = 0; i < out.length; i++) {
        if (out[i].wireMediaType != 'image/gif' && out[i].bytes.length > tighter) {
          out[i] = await compressImageToBudget(out[i], maxBytes: tighter);
        }
      }
    }
  }
  return out;
}
