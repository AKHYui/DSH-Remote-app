/// Dialog shown when a newer GitHub Release is available.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/update_service.dart';
import '../theme.dart';

Future<void> showUpdateDialog(
  BuildContext context, {
  required AppReleaseInfo release,
  required String currentVersion,
}) async {
  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return AlertDialog(
        title: Text('发现新版本 v${release.version}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前版本：v${normaliseVersion(currentVersion)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
                ),
                if (release.body.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    release.body,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('前往下载'),
          ),
        ],
      );
    },
  );
  if (open != true) return;

  final opened = await UpdateService.instance.openUrl(release.htmlUrl);
  if (!opened && context.mounted) {
    await Clipboard.setData(ClipboardData(text: release.htmlUrl));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制 Release 下载地址')),
      );
    }
  }
}
