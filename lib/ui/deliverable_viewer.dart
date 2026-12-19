/// In-app preview & download for agent deliverable files (`present`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chat/transcript.dart';
import '../theme.dart';
import 'error_text.dart';
import 'markdown_text.dart';

class DeliverableContent {
  const DeliverableContent({
    required this.name,
    required this.path,
    required this.size,
    required this.mimeType,
    required this.bytes,
  });

  final String name;
  final String path;
  final int size;
  final String mimeType;
  final Uint8List bytes;
}

class DeliverableViewerScreen extends StatefulWidget {
  const DeliverableViewerScreen({
    super.key,
    required this.file,
    required this.loader,
  });

  final DeliverableFile file;
  final Future<DeliverableContent> Function(String path) loader;

  @override
  State<DeliverableViewerScreen> createState() => _DeliverableViewerScreenState();
}

class _DeliverableViewerScreenState extends State<DeliverableViewerScreen> {
  static const _pdfChannel = MethodChannel('dsh_remote/pdf');

  bool _loading = true;
  String? _error;
  DeliverableContent? _content;
  List<Uint8List>? _pdfPages;
  bool _pdfLoading = false;
  bool _rawMarkdown = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loaded = await widget.loader(widget.file.path);
      if (!mounted) return;
      setState(() {
        _content = loaded;
        _loading = false;
      });
      if (_isPdf(loaded)) {
        await _renderPdf(loaded.bytes);
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = explainRelayError(error, baseUrl: '');
        _loading = false;
      });
    }
  }

  Future<void> _renderPdf(Uint8List bytes) async {
    if (!Platform.isAndroid) return;
    setState(() => _pdfLoading = true);
    try {
      final raw = await _pdfChannel.invokeMethod<List<dynamic>>('renderPdf', {
        'bytes': bytes,
      });
      if (!mounted || raw == null) return;
      setState(() {
        _pdfPages = raw.whereType<Uint8List>().toList(growable: false);
        _pdfLoading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _pdfLoading = false);
    }
  }

  bool _isImage(DeliverableContent c) {
    if (c.mimeType.startsWith('image/')) return true;
    final lower = c.name.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp');
  }

  bool _isPdf(DeliverableContent c) {
    return c.mimeType == 'application/pdf' || c.name.toLowerCase().endsWith('.pdf');
  }

  bool _isMarkdown(DeliverableContent c) {
    return c.mimeType == 'text/markdown' || c.name.toLowerCase().endsWith('.md');
  }

  bool _isText(DeliverableContent c) {
    if (c.mimeType.startsWith('text/') || c.mimeType == 'application/json') return true;
    final lower = c.name.toLowerCase();
    const exts = [
      '.txt', '.md', '.json', '.yaml', '.yml', '.csv', '.log', '.xml',
      '.html', '.htm', '.py', '.js', '.ts', '.dart', '.sh', '.ps1',
      '.css', '.sql', '.toml', '.ini', '.conf', '.env',
    ];
    return exts.any(lower.endsWith);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Future<void> _download() async {
    final content = _content;
    if (content == null || _saving) return;
    setState(() => _saving = true);
    try {
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '保存产物文件',
        fileName: content.name,
        bytes: content.bytes,
      );
      if (!mounted) return;
      if (savedPath != null && savedPath.isNotEmpty) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text('已保存：${content.name}')));
      }
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('保存失败：$error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = _content;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (c != null && _isMarkdown(c))
            IconButton(
              tooltip: _rawMarkdown ? '渲染预览' : '查看源码',
              icon: Icon(_rawMarkdown ? Icons.article_outlined : Icons.code),
              onPressed: () => setState(() => _rawMarkdown = !_rawMarkdown),
            ),
          if (c != null && _isText(c))
            IconButton(
              tooltip: '复制文本',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () async {
                final text = utf8.decode(c.bytes, allowMalformed: true);
                await Clipboard.setData(ClipboardData(text: text));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..clearSnackBars()
                  ..showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
              },
            ),
          if (c != null)
            IconButton(
              tooltip: '下载文件',
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined),
              onPressed: _saving ? null : _download,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, size: 42, color: AppColors.offline),
                        const SizedBox(height: 12),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : _buildBody(theme, c!),
    );
  }

  Widget _buildBody(ThemeData theme, DeliverableContent c) {
    if (_isImage(c)) {
      return InteractiveViewer(
        minScale: 0.5,
        maxScale: 5.0,
        child: Center(
          child: Image.memory(c.bytes, fit: BoxFit.contain),
        ),
      );
    }

    if (_isPdf(c)) {
      if (_pdfLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      final pages = _pdfPages;
      if (pages != null && pages.isNotEmpty) {
        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: pages.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: cardDecoration(),
                clipBehavior: Clip.antiAlias,
                child: InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 4.0,
                  child: Image.memory(pages[index], fit: BoxFit.contain),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '第 ${index + 1} / ${pages.length} 页',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        );
      }
    }

    if (_isText(c)) {
      final text = utf8.decode(c.bytes, allowMalformed: true);
      if (_isMarkdown(c) && !_rawMarkdown) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppGap.page),
          child: MarkdownText(text: text),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppGap.page),
        child: SelectableText(
          text,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.45),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insert_drive_file_outlined, size: 52, color: AppColors.accent),
            const SizedBox(height: 14),
            Text(c.name, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              '${_formatBytes(c.size)} · ${c.mimeType}',
              style: theme.textTheme.bodySmall,
            ),
            if (widget.file.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(widget.file.description, style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
            ],
            const SizedBox(height: 20),
            const Text(
              '该文件类型暂不支持直接预览，可下载到手机本地查看或用其他应用打开。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _saving ? null : _download,
              icon: const Icon(Icons.download),
              label: Text(_saving ? '正在保存…' : '下载文件 (${_formatBytes(c.size)})'),
            ),
          ],
        ),
      ),
    );
  }
}
