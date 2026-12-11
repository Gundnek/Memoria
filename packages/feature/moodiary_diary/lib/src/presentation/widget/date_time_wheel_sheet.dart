import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';

/// 日期时间滚轮选择器：同一个面板里同时调节年 / 月 / 日与时 / 分。
///
/// 取值范围与原先的 `showDatePicker` 保持一致（1949-10-01 至当前时刻）。
class DateTimeWheelSheet extends StatefulWidget {
  const DateTimeWheelSheet({super.key, required this.initial});

  final DateTime initial;

  static Future<DateTime?> show(
    BuildContext context, {
    required DateTime initial,
  }) => MSheet.show<DateTime>(
    context,
    builder: (_) => DateTimeWheelSheet(initial: initial),
  );

  @override
  State<DateTimeWheelSheet> createState() => _DateTimeWheelSheetState();
}

class _DateTimeWheelSheetState extends State<DateTimeWheelSheet> {
  static final DateTime _first = DateTime(1949, 10, 1);
  late final DateTime _last = DateTime.now();

  late int _year;
  late int _month;
  late int _day;
  late int _hour;
  late int _minute;

  int get _dayCount => DateTime(_year, _month + 1, 0).day;

  @override
  void initState() {
    super.initState();
    final t = widget.initial;
    _year = t.year.clamp(_first.year, _last.year);
    _month = t.month;
    _day = t.day.clamp(1, _dayCount);
    _hour = t.hour;
    _minute = t.minute;
  }

  void _setDate({int? year, int? month}) => setState(() {
    if (year != null) _year = year;
    if (month != null) _month = month;
    // 2 月没有 31 号：换月后把日收回当月上限
    if (_day > _dayCount) _day = _dayCount;
  });

  void _apply() {
    final picked = DateTime(_year, _month, _day, _hour, _minute);
    Navigator.of(context).pop(
      picked.isBefore(_first)
          ? _first
          : picked.isAfter(_last)
          ? _last
          : picked,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return MSheetScaffold<DateTime>(
      title: l10n.editor.meta.dateTime,
      icon: LucideIcons.calendarClock,
      actions: [
        MAction(label: l10n.common.cancel),
        MAction(label: l10n.common.ok, isPrimary: true, onPressed: _apply),
      ],
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          _WheelBand(
            children: [
              _WheelColumn(
                count: _last.year - _first.year + 1,
                initial: _year - _first.year,
                labelOf: (index) => '${_first.year + index}',
                onChanged: (index) => _setDate(year: _first.year + index),
              ),
              const _WheelSeparator('/'),
              _WheelColumn(
                count: 12,
                initial: _month - 1,
                labelOf: (index) => '${index + 1}'.padLeft(2, '0'),
                onChanged: (index) => _setDate(month: index + 1),
              ),
              const _WheelSeparator('/'),
              // 天数随年月变，key 跟着变以重建控制器，避免越界索引
              _WheelColumn(
                key: ValueKey(_dayCount),
                count: _dayCount,
                initial: _day - 1,
                labelOf: (index) => '${index + 1}'.padLeft(2, '0'),
                onChanged: (index) => setState(() => _day = index + 1),
              ),
            ],
          ),
          const SizedBox(height: 8),
          MTimeWheel(
            hour: _hour,
            minute: _minute,
            onChanged: (hour, minute) => setState(() {
              _hour = hour;
              _minute = minute;
            }),
          ),
        ],
      ),
    );
  }
}

/// 选中行的底色与上下淡出，与 `MTimeWheel` 保持一致。
class _WheelBand extends StatelessWidget {
  const _WheelBand({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SizedBox(
      height: 176,
      child: Stack(
        alignment: .center,
        children: [
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: theme.colors.surfaceContainerHighest,
              borderRadius: .circular(theme.radii.md),
            ),
          ),
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: .topCenter,
              end: .bottomCenter,
              stops: const [0, 0.25, 0.75, 1],
              colors: [
                theme.colors.onSurface.withValues(alpha: 0),
                theme.colors.onSurface,
                theme.colors.onSurface,
                theme.colors.onSurface.withValues(alpha: 0),
              ],
            ).createShader(bounds),
            child: Row(children: children),
          ),
        ],
      ),
    );
  }
}

class _WheelSeparator extends StatelessWidget {
  const _WheelSeparator(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Text(
      text,
      style: context.theme.typography.headlineMedium.onSurfaceVariant,
    ),
  );
}

class _WheelColumn extends StatefulWidget {
  const _WheelColumn({
    super.key,
    required this.count,
    required this.initial,
    required this.labelOf,
    required this.onChanged,
  });

  final int count;
  final int initial;
  final String Function(int index) labelOf;
  final ValueChanged<int> onChanged;

  @override
  State<_WheelColumn> createState() => _WheelColumnState();
}

class _WheelColumnState extends State<_WheelColumn> {
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(initialItem: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Expanded(
    child: ListWheelScrollView.useDelegate(
      controller: _controller,
      itemExtent: 44,
      physics: const FixedExtentScrollPhysics(),
      diameterRatio: 1.6,
      overAndUnderCenterOpacity: 0.28,
      onSelectedItemChanged: widget.onChanged,
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: widget.count,
        builder: (context, index) => Center(
          child: Text(
            widget.labelOf(index),
            style: context.theme.typography.headlineMedium.onSurface.tabular,
          ),
        ),
      ),
    ),
  );
}
