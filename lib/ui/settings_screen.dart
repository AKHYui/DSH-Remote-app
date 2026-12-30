/// Settings and diagnostics: what the app is connected to, and what it trusts.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/relay_events.dart';
import '../state/providers.dart';
import '../state/settings.dart';
import '../state/speech_service.dart';
import '../state/update_service.dart';
import '../theme.dart';
import 'setup_screen.dart';
import 'update_dialog.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final state = ref.watch(appControllerProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _Section(
            title: '中继',
            children: [
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: const Text('地址与模式'),
                subtitle: SelectableText(
                  settings.baseUrl.isEmpty
                      ? '未设置'
                      : '${settings.baseUrl} (${settings.connectionMode.wireName})',
                ),
                trailing: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SetupScreen()),
                  ),
                  child: const Text('修改'),
                ),
              ),
              ListTile(
                leading: Icon(
                  state.relayReachable ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                  color: state.relayReachable ? AppColors.online : AppColors.offline,
                ),
                title: Text(state.relayReachable ? '可达' : '不可达'),
                subtitle: Text(
                  state.health == null
                      ? (state.error ?? '尚未探测')
                      : 'v${state.health!.version} · 协议 v${state.health!.protocol} · '
                          '${state.health!.devicesOnline} 台桌面在线',
                ),
                trailing: IconButton(
                  tooltip: '重新探测',
                  onPressed: () => ref.read(appControllerProvider.notifier).refresh(),
                  icon: const Icon(Icons.refresh),
                ),
              ),
              ListTile(
                leading: Icon(_eventsIcon(state.eventsState)),
                title: const Text('事件通道'),
                subtitle: Text(
                  state.eventsError.isEmpty
                      ? _eventsLabel(state.eventsState)
                      : '${_eventsLabel(state.eventsState)}\n${state.eventsError}',
                ),
                isThreeLine: state.eventsError.isNotEmpty,
              ),
            ],
          ),

          _Section(
            title: '信任',
            children: [
              ListTile(
                leading: const Icon(Icons.verified_user_outlined),
                title: const Text('当前 TLS 信任'),
                subtitle: SelectableText(
                  state.caFingerprint.isEmpty ? '尚未加载' : state.caFingerprint,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  settings.connectionMode == RelayConnectionMode.http
                      ? '当前使用明文 HTTP/WS 连接，仅建议在可信局域网或本机调试中使用。'
                      : settings.connectionMode == RelayConnectionMode.selfSigned
                          ? '当前为自签证书模式（支持导入 CA PEM、首次连接指纹信任或跳过校验）。'
                          : '当前使用系统根证书信任公网 HTTPS 证书（如 Let\'s Encrypt）。',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),

          _Section(
            title: '这台手机',
            children: [
              ListTile(
                leading: const Icon(Icons.phone_android),
                title: const Text('设备名称'),
                subtitle: Text(settings.deviceName),
              ),
              ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('设备令牌'),
                subtitle: Text(settings.token.isEmpty
                    ? '无'
                    : '已保存（${settings.token.length} 字符，只存在 Keystore 里）'),
              ),
              ListTile(
                leading: Icon(Icons.logout, color: theme.colorScheme.error),
                title: Text('退出并清除令牌', style: TextStyle(color: theme.colorScheme.error)),
                subtitle: const Text('只是本机清除；要真正作废请在服务器上 revoke-device'),
                onTap: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('清除本机令牌？'),
                      content: const Text(
                        '清除后需要重新配对。\n'
                        '注意：这只影响这台手机。令牌在中继上仍然有效，'
                        '如需作废请在服务器执行 revoke-device。',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          child: const Text('清除'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true) {
                    await ref.read(settingsProvider.notifier).signOut();
                    if (context.mounted) Navigator.of(context).pop();
                  }
                },
              ),
            ],
          ),

          _Section(
            title: '形象与语音',
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.pets_outlined),
                title: const Text('显示大肥鱼形象'),
                subtitle: const Text('在对话右下角显示可拖拽互动的大肥鱼'),
                value: settings.petEnabled,
                onChanged: (value) {
                  ref.read(settingsProvider.notifier).setPetPreferences(enabled: value);
                },
              ),
              if (settings.petEnabled)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('形象尺寸'),
                          Text(
                            '${settings.petSize.round()} dp',
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                      Slider(
                        value: settings.petSize,
                        min: 64,
                        max: 180,
                        divisions: 29,
                        label: '${settings.petSize.round()} dp',
                        onChanged: (value) {
                          ref.read(settingsProvider.notifier).setPetPreferences(size: value);
                        },
                      ),
                    ],
                  ),
                ),
              const _VoiceModelTile(),
            ],
          ),

          const _Section(
            title: '关于',
            children: [
              _AboutTiles(),
            ],
          ),
        ],
      ),
    );
  }

  static IconData _eventsIcon(RelayEventsState state) => switch (state) {
        RelayEventsState.connected => Icons.bolt,
        RelayEventsState.connecting => Icons.bolt_outlined,
        RelayEventsState.idle => Icons.bolt_outlined,
        RelayEventsState.stopped => Icons.bolt_outlined,
      };

  static String _eventsLabel(RelayEventsState state) => switch (state) {
        RelayEventsState.connected => '已连接（审批与状态实时推送）',
        RelayEventsState.connecting => '连接中…',
        RelayEventsState.idle => '断开，正在退避重连',
        RelayEventsState.stopped => '已停止',
      };
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(title, style: Theme.of(context).textTheme.titleSmall),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _VoiceModelTile extends StatefulWidget {
  const _VoiceModelTile();

  @override
  State<_VoiceModelTile> createState() => _VoiceModelTileState();
}

class _VoiceModelTileState extends State<_VoiceModelTile> {
  bool? _available;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final ok = await SpeechService.instance.isAvailable();
    if (mounted) setState(() => _available = ok);
  }

  @override
  Widget build(BuildContext context) {
    final status = _available == null
        ? '正在检测系统语音识别服务…'
        : (_available! ? '系统语音识别已就绪' : '当前设备未检测到可用的系统语音识别服务');
    return ListTile(
      leading: const Icon(Icons.mic_none_rounded),
      title: const Text('语音输入'),
      subtitle: Text(status),
    );
  }
}

class _AboutTiles extends StatefulWidget {
  const _AboutTiles();

  @override
  State<_AboutTiles> createState() => _AboutTilesState();
}

class _AboutTilesState extends State<_AboutTiles> {
  static const _channel = MethodChannel('dsh_remote/app');
  static const _repoUrl = 'https://github.com/AKHYui/DSH-Remote-app';

  String _version = '0.3.0';
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final v = await _channel.invokeMethod<String>('getVersion');
      if (v != null && v.isNotEmpty && mounted) {
        setState(() => _version = v);
      }
    } on Object {
      // Tests and non-Android targets keep the fallback version string.
    }
  }

  Future<void> _checkForUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await UpdateService.instance.checkForUpdate(
        knownCurrentVersion: _version,
      );
      if (!mounted) return;
      if (result.release != null) {
        await showUpdateDialog(
          context,
          release: result.release!,
          currentVersion: result.currentVersion,
        );
      } else {
        messenger
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text('当前已是最新版本 (v${normaliseVersion(_version)})')));
      }
    } on Object catch (e) {
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('检查更新失败：$e')));
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _openGithub() async {
    try {
      await _channel.invokeMethod<bool>('openUrl', {'url': _repoUrl});
    } on Object {
      await Clipboard.setData(const ClipboardData(text: _repoUrl));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已复制项目 GitHub 地址')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.info_outline_rounded),
          title: const Text('APP 版本'),
          trailing: Text(
            'v$_version',
            style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.system_update_rounded),
          title: const Text('检查更新'),
          trailing: _checkingUpdate
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.chevron_right_rounded),
          onTap: _checkingUpdate ? null : _checkForUpdate,
        ),
        ListTile(
          leading: const Icon(Icons.code_rounded),
          title: const Text('关于'),
          subtitle: const Text(_repoUrl),
          trailing: const Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.textTertiary),
          onTap: _openGithub,
        ),
      ],
    );
  }
}
