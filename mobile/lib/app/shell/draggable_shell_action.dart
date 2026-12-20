import 'dart:math' as math;

import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:mui/mui.dart';

/// 可自由拖动的玻璃圆角方形动作按钮（首页新建日记 / 助手新会话）。
///
/// 位置以可用区域内的 0~1 归一化坐标保存，跟随屏幕尺寸与安全区约束。
class DraggableShellAction extends StatefulWidget {
  static const double size = 60;

  final MoodiaryKVs<String> positionKey;
  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;

  const DraggableShellAction({
    super.key,
    required this.positionKey,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  State<DraggableShellAction> createState() => _DraggableShellActionState();
}

class _DraggableShellActionState extends State<DraggableShellAction> {
  static const _edgeMargin = 12.0;

  Offset _fraction = const Offset(1, 1);

  @override
  void initState() {
    super.initState();
    final parsed = _parse(widget.positionKey.get());
    if (parsed != null) _fraction = parsed;
  }

  static Offset? _parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(',');
    if (parts.length != 2) return null;
    final x = double.tryParse(parts[0]);
    final y = double.tryParse(parts[1]);
    if (x == null || y == null || !x.isFinite || !y.isFinite) return null;
    return Offset(x.clamp(0.0, 1.0).toDouble(), y.clamp(0.0, 1.0).toDouble());
  }

  void _save() {
    widget.positionKey.set(
      '${_fraction.dx.toStringAsFixed(4)},${_fraction.dy.toStringAsFixed(4)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        const size = DraggableShellAction.size;
        final leftEdge = media.viewPadding.left + _edgeMargin;
        final topEdge = media.viewPadding.top + _edgeMargin;
        final rightEdge = media.viewPadding.right + _edgeMargin;
        // 底栏覆盖在 body 上方，按钮限制在底栏之上。
        final bottomEdge =
            MGlassNavBar.height + media.viewPadding.bottom + _edgeMargin;
        final maxLeft = math.max(
          leftEdge,
          constraints.maxWidth - rightEdge - size,
        );
        final maxTop = math.max(
          topEdge,
          constraints.maxHeight - bottomEdge - size,
        );
        final spanX = math.max(0.0, maxLeft - leftEdge);
        final spanY = math.max(0.0, maxTop - topEdge);
        final position = Offset(
          leftEdge + _fraction.dx * spanX,
          topEdge + _fraction.dy * spanY,
        );

        void drag(Offset delta) {
          if (spanX <= 0 && spanY <= 0) return;
          final dx = spanX <= 0
              ? _fraction.dx
              : (_fraction.dx + delta.dx / spanX).clamp(0.0, 1.0).toDouble();
          final dy = spanY <= 0
              ? _fraction.dy
              : (_fraction.dy + delta.dy / spanY).clamp(0.0, 1.0).toDouble();
          setState(() => _fraction = Offset(dx, dy));
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: position.dx,
              top: position.dy,
              width: size,
              height: size,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) => drag(details.delta),
                onPanEnd: (_) => _save(),
                onPanCancel: _save,
                child: MGlassActionButton(
                  icon: widget.icon,
                  tooltip: widget.tooltip,
                  onPressed: widget.onPressed,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
