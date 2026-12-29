import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'media_row.dart' show contentLeft;

class HomeSilence extends StatelessWidget {
  const HomeSilence({super.key, required this.cause, required this.onRetry});

  static const noLibraries = 'no-libraries';

  final Object cause;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.only(left: contentLeft, right: Phone.right(700), bottom: Zs.rowGap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.cloud_off_rounded, size: 40, color: Zc.textMuted),
          const SizedBox(width: 18),
          Expanded(child: Text(l10n.homeSilentTitle, style: Zt.headline)),
        ]),
        const SizedBox(height: 14),
        Text(cause == noLibraries ? l10n.homeNoLibraries : l10n.serverProblem(cause), style: Zt.body),
        const SizedBox(height: 24),
        FocusZone(
          debugLabel: 'home-silence',
          child: TvButton(label: l10n.tryAgain, icon: Icons.refresh_rounded, autofocus: true, onSelect: onRetry),
        ),
      ]),
    );
  }
}
