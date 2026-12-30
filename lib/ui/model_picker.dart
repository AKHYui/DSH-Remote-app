/// Model display and selection.
///
/// `session.selectModel` is a separate call from `session.prompt` (the prompt
/// has no model argument), and the session's current choice arrives with
/// `session.list` under `projections.modelSelection` — so nothing here needs an
/// extra round trip just to show what is selected.
library;

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';

/// The composer pill showing the session's model and opening the picker.
///
/// Two details exist to fit a real model name into a phone-width composer row:
///
///   * **No leading glyph.** The sparkle icon cost ~21dp of a row that also has to
///     hold `DeepSeek V4 Flash Vision (exp)` (190.7dp in a real font). The muted
///     pill and the chevron already read as a dropdown, so the glyph was the
///     cheapest thing to give up.
///   * **[FittedBox] around the label.** `scaleDown` means a name that is still too
///     long shrinks slightly instead of being cut mid-word: an ellipsis on a model
///     name (`DeepSeek V4 Flash Visi…`) says nothing, while 95% type is readable.
class ModelChip extends StatelessWidget {
  const ModelChip({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: AppColors.surfaceMuted,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (busy)
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows the catalog and returns the chosen selection, or null if dismissed.
Future<ModelSelection?> showModelPicker(
  BuildContext context, {
  required ModelCatalog catalog,
  ModelSelection? current,
}) {
  return showModalBottomSheet<ModelSelection>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ModelPickerSheet(catalog: catalog, current: current),
  );
}

class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet({required this.catalog, this.current});

  final ModelCatalog catalog;
  final ModelSelection? current;

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet> {
  final _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool _matches(ModelInfo info) {
    final needle = _filter.text.trim().toLowerCase();
    if (needle.isEmpty) return true;
    return info.name.toLowerCase().contains(needle) ||
        info.id.toLowerCase().contains(needle);
  }

  ModelInfo? _findCurrentInfo() {
    final cur = widget.current;
    if (cur == null) return null;
    for (final group in widget.catalog.groups) {
      if (group.id != cur.provider) continue;
      for (final info in group.models) {
        if (info.id == cur.model) return info;
      }
    }
    return null;
  }

  Future<void> _selectModel(String provider, ModelInfo info) async {
    final reasoning = info.reasoning;
    if (reasoning == null || reasoning.efforts.isEmpty) {
      Navigator.of(context).pop(ModelSelection(provider: provider, model: info.id));
      return;
    }
    final isSameModel = widget.current?.provider == provider && widget.current?.model == info.id;
    final initialEffort = isSameModel
        ? (widget.current?.reasoningEffort ?? reasoning.defaultEffort)
        : reasoning.defaultEffort;

    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppGap.page, 16, AppGap.page, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('选择思考强度 · ${info.name}', style: Theme.of(ctx).textTheme.titleSmall),
              const SizedBox(height: 12),
              for (final effort in reasoning.efforts)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  selected: effort.id == initialEffort,
                  selectedTileColor: AppColors.accentSoft,
                  title: Text(effort.name),
                  subtitle: effort.description.isNotEmpty ? Text(effort.description) : null,
                  trailing: effort.id == initialEffort
                      ? const Icon(Icons.check_rounded, color: AppColors.accent)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(effort.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    Navigator.of(context).pop(
      ModelSelection(provider: provider, model: info.id, reasoningEffort: chosen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = widget.catalog.groups
        .map((group) => ModelGroup(
              id: group.id,
              name: group.name,
              models: group.models.where(_matches).toList(growable: false),
            ))
        .where((group) => group.models.isNotEmpty)
        .toList(growable: false);

    return SizedBox(
      // Tall enough to be useful, short enough to keep the list obviously
      // scrollable behind the phone's own keyboard.
      height: MediaQuery.of(context).size.height * 0.78,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceMutedStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppGap.page, 0, AppGap.page, 10),
            child: Row(
              children: [
                Text('选择模型', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (widget.current != null)
                  Text(
                    widget.current!.reasoningEffort != null
                        ? '当前 ${widget.current!.shortName} · ${widget.current!.reasoningEffort}'
                        : '当前 ${widget.current!.shortName}',
                    style: theme.textTheme.labelSmall,
                  ),
              ],
            ),
          ),
          Builder(
            builder: (context) {
              final currentInfo = _findCurrentInfo();
              final efforts = currentInfo?.reasoning?.efforts;
              if (currentInfo == null || efforts == null || efforts.isEmpty) {
                return const SizedBox.shrink();
              }
              final activeEffort =
                  widget.current?.reasoningEffort ?? currentInfo.reasoning?.defaultEffort;
              return Padding(
                padding: const EdgeInsets.fromLTRB(AppGap.page, 0, AppGap.page, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('思考强度', style: theme.textTheme.labelSmall),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final effort in efforts)
                          ChoiceChip(
                            label: Text(effort.name),
                            selected: effort.id == activeEffort,
                            onSelected: (_) => Navigator.of(context).pop(
                              ModelSelection(
                                provider: widget.current!.provider,
                                model: widget.current!.model,
                                reasoningEffort: effort.id,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppGap.page, 0, AppGap.page, 10),
            child: TextField(
              controller: _filter,
              autocorrect: false,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '搜索模型…',
                isDense: true,
                prefixIcon: Icon(Icons.search, size: 18),
              ),
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? Center(child: Text('没有匹配的模型', style: theme.textTheme.bodySmall))
                : ListView(
                    padding: const EdgeInsets.only(bottom: AppGap.loose),
                    children: [
                      for (final group in groups) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppGap.page,
                            10,
                            AppGap.page,
                            4,
                          ),
                          child: Text(
                            group.name,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ),
                        for (final info in group.models)
                          _ModelRow(
                            info: info,
                            selected: widget.current != null &&
                                widget.current!.provider == group.id &&
                                widget.current!.model == info.id,
                            onTap: () => _selectModel(group.id, info),
                          ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({required this.info, required this.selected, required this.onTap});

  final ModelInfo info;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: Material(
        color: selected ? AppColors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.timeline),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.timeline),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.name,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: selected ? AppColors.accentText : AppColors.textPrimary,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      if (info.name != info.id)
                        Text(
                          info.id,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall,
                        ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(Icons.check_rounded, size: 18, color: AppColors.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
