import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../l10n/l10n.dart';
import '../theme/tokens.dart';

Duration guideWindowOf(AppSettings settings) => Duration(minutes: Phone.portrait ? 90 : settings.guideWindow);

String guideWindowLabel(L10n l10n, int minutes) =>
    l10n.guideHours(NumberFormat('0.#', l10n.localeName).format(minutes / 60));

int nextGuideWindow(int current) =>
    guideWindowChoices[(guideWindowChoices.indexOf(current) + 1) % guideWindowChoices.length];

DateTime panGuide(DateTime start, Duration by, {required DateTime earliest, required DateTime latest, required Duration window}) {
  final last = latest.subtract(window);
  final next = start.add(by);
  if (next.isBefore(earliest) || last.isBefore(earliest)) return earliest;
  return next.isAfter(last) ? last : next;
}

class GuidePan extends StatefulWidget {
  const GuidePan({super.key, required this.onPan, required this.child});

  final ValueChanged<int> onPan;
  final Widget child;

  @override
  State<GuidePan> createState() => _GuidePanState();
}

class _GuidePanState extends State<GuidePan> {
  static const _step = 60.0;
  double _moved = 0;

  void _add(double dx) {
    _moved += dx;
    final steps = (_moved / _step).truncate();
    if (steps == 0) return;
    _moved -= steps * _step;
    widget.onPan(steps);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent) return;
          final dx = e.scrollDelta.dx != 0
              ? e.scrollDelta.dx
              : HardwareKeyboard.instance.isShiftPressed
                  ? e.scrollDelta.dy
                  : 0.0;
          if (dx != 0) _add(dx);
        },
        child: GestureDetector(
          onHorizontalDragStart: (_) => _moved = 0,
          onHorizontalDragUpdate: (d) => _add(-d.delta.dx),
          child: widget.child,
        ),
      );
}

class GuideCorner extends StatelessWidget {
  const GuideCorner({super.key, required this.start, required this.onPan});

  final DateTime start;
  final ValueChanged<int> onPan;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final services = AppServicesScope.of(context);
    final minutes = services.settings.guideWindow;
    final style = Zt.caption.copyWith(fontSize: 17, color: Zc.textMuted);
    Widget tap(Widget child, VoidCallback onTap) => MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8), child: child),
          ),
        );
    if (Phone.portrait) {
      return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        tap(const Icon(Icons.chevron_left_rounded, size: 32, color: Zc.textMuted), () => onPan(-2)),
        Flexible(
          child: Text(DateFormat.MMMd(l10n.localeName).format(start),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
        tap(const Icon(Icons.chevron_right_rounded, size: 32, color: Zc.textMuted), () => onPan(2)),
      ]);
    }
    return Row(children: [
      Expanded(
        child: Text(DateFormat.MMMEd(l10n.localeName).format(start),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      ),
      tap(const Icon(Icons.chevron_left_rounded, size: 26, color: Zc.textMuted), () => onPan(-2)),
      tap(
        Text(guideWindowLabel(l10n, minutes), style: style),
        () => services.updateSettings(services.settings.copyWith(guideWindow: nextGuideWindow(minutes))),
      ),
      tap(const Icon(Icons.chevron_right_rounded, size: 26, color: Zc.textMuted), () => onPan(2)),
      const SizedBox(width: 8),
    ]);
  }
}
