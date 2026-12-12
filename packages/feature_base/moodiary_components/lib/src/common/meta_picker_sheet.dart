import 'dart:async';

import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:mui/mui.dart';

class MetaPickerSheet<T> extends StatefulWidget {
  const MetaPickerSheet.single({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.searchHint,
    required this.options,
    required this.matchesLabel,
    this.selected,
    this.chipSize = .small,
    this.onCreate,
    this.highlightSelected = true,
  }) : recentLabel = null,
       initial = null,
       selectionSubtitle = null,
       createValue = null,
       normalizeName = null,
       onChanged = null;

  const MetaPickerSheet.multi({
    super.key,
    required this.title,
    required this.selectionSubtitle,
    required this.icon,
    required this.searchHint,
    required this.options,
    required this.matchesLabel,
    required String this.recentLabel,
    required T Function(String) this.createValue,
    required Set<T> this.initial,
    this.normalizeName,
    this.onChanged,
  }) : chipSize = .small,
       selected = null,
       subtitle = null,
       onCreate = null,
       highlightSelected = false;

  final String title;
  final MChipSize chipSize;
  final String? subtitle;
  final String Function(int)? selectionSubtitle;
  final IconData icon;
  final String searchHint;
  final List<MSheetOption<T>> options;
  final T? selected;
  final Set<T>? initial;
  final String Function(int) matchesLabel;
  final String? recentLabel;
  final T Function(String)? createValue;
  final Future<T?> Function(String query)? onCreate;
  final String? Function(String)? normalizeName;

  /// 多选模式下每次选择变化都会回调当前选中集合（已选 + 待新建）。
  ///
  /// 面板没有「完成」按钮：关闭面板即保存，调用方在 `MSheet.show` 返回后
  /// 直接用最后一次回调的集合，不必区分面板是怎么关的。
  final ValueChanged<Set<T>>? onChanged;

  /// 单选模式下是否高亮 [selected]。
  ///
  /// 当 `T` 本身可空（选项里有一个「无」值）时，`selected == null` 会被读成
  /// 「选中了那个空值」，没有「什么都没选」的表达。批量移动分类这类场景
  /// 没有任何当前值，传 false 让所有选项都不高亮。
  final bool highlightSelected;

  @override
  State<MetaPickerSheet<T>> createState() => _MetaPickerSheetState<T>();
}

class _MetaPickerSheetState<T> extends State<MetaPickerSheet<T>> {
  static const _recentLimit = 12;
  final _search = TextEditingController();
  late final _selected = {...?widget.initial};
  final _created = <String>{};
  bool _expanded = false;
  bool _creating = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pick(T value) => Navigator.pop<List<T>>(context, [value]);

  void _notify() => widget.onChanged?.call({
    ..._selected,
    ..._created.map(widget.createValue!),
  });

  Future<void> _createSingle(String query) async {
    setState(() => _creating = true);
    try {
      final value = await widget.onCreate!(query);
      if (mounted &&
          value != null &&
          ModalRoute.of(context)?.isCurrent == true) {
        _pick(value);
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Widget _option(MSheetOption<T> option) {
    final multi = widget.initial != null;
    final selected = multi
        ? _selected.contains(option.value)
        : widget.highlightSelected && option.value == widget.selected;
    return MChip(
      label: option.label,
      leading: option.leading,
      selected: selected,
      size: widget.chipSize,
      onTap: option.enabled && !_creating
          ? () {
              if (!multi) return _pick(option.value);
              setState(() {
                if (selected) {
                  _selected.remove(option.value);
                } else {
                  _selected.add(option.value);
                }
              });
              _notify();
            }
          : null,
    );
  }

  Widget _removable(String label, VoidCallback remove) {
    void onRemove() {
      setState(remove);
      _notify();
    }

    return MChip(
      label: label,
      selected: true,
      onTap: onRemove,
      onRemove: onRemove,
      removeTooltip: context.l10n.diary.tagRemove(name: label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final multi = widget.initial != null;
    final raw = _search.text.trim();
    final query = widget.normalizeName == null
        ? raw
        : widget.normalizeName!(raw) ?? '';
    final needle = query.toLowerCase();
    final options = widget.options;
    final matches = options.where(
      (option) => option.label.toLowerCase().contains(needle),
    );
    final pendingMatches = _created.where(
      (name) => query.isNotEmpty && name.toLowerCase().contains(needle),
    );
    final visible = multi && query.isEmpty && !_expanded
        ? matches.take(_recentLimit)
        : matches;
    final byValue = {for (final option in options) option.value: option};
    final selectedChips = [
      for (final value in _selected)
        if (byValue[value] case final option?)
          _removable(option.label, () => _selected.remove(value)),
      for (final name in _created)
        _removable(name, () => _created.remove(name)),
    ];
    final canCreateTag =
        multi &&
        query.isNotEmpty &&
        !options.any((option) => option.label.toLowerCase() == needle) &&
        !_created.any((name) => name.toLowerCase() == needle);
    return MSheetScaffold<List<T>>(
      title: widget.title,
      subtitle:
          widget.selectionSubtitle?.call(_selected.length + _created.length) ??
          widget.subtitle,
      icon: widget.icon,
      // 多选：底部只有「新建」，选中集合通过 onChanged 实时交给调用方，关闭面板即保存。
      // 单选：点选项即返回；带 onCreate 时底部是「新建」。
      actions: [
        if (multi)
          MAction(
            label: context.l10n.common.create,
            enabled: canCreateTag,
            onPressed: () {
              setState(() {
                _created.add(query);
                _search.clear();
              });
              _notify();
            },
          )
        else if (widget.onCreate != null)
          MAction(
            label: context.l10n.common.create,
            enabled: !_creating,
            onPressed: () => unawaited(_createSingle(query)),
          ),
      ],
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          if (multi ||
              _search.text.isNotEmpty ||
              options.where((option) => option.value != null).length >= 8)
            SearchBar(
              controller: _search,
              hintText: widget.searchHint,
              leading: const Icon(LucideIcons.search),
              onChanged: (_) => setState(() {}),
            ),
          if (selectedChips.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 8, children: selectedChips),
          if (multi) const Divider(height: 1),
          if (multi && query.isEmpty && options.isEmpty) ...[
            Icon(
              LucideIcons.tag,
              size: 32,
              color: context.theme.colors.outline,
            ),
            Text(context.l10n.diary.tagEmpty, textAlign: .center),
            Text(context.l10n.diary.tagEmptyBody, textAlign: .center),
          ] else ...[
            if (query.isNotEmpty || multi)
              Text(
                query.isNotEmpty
                    ? widget.matchesLabel(
                        matches.length + pendingMatches.length,
                      )
                    : widget.recentLabel!,
                style: context.theme.typography.labelMedium.onSurfaceVariant,
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in visible) _option(option),
                for (final name in pendingMatches)
                  _removable(name, () => _created.remove(name)),
              ],
            ),
            if (multi &&
                query.isEmpty &&
                !_expanded &&
                options.length > _recentLimit)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: MChip(
                  label: context.l10n.diary.tagShowAll(count: options.length),
                  trailing: const Icon(LucideIcons.chevronDown, size: 16),
                  variant: .ghost,
                  onTap: () => setState(() => _expanded = true),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
