import 'package:flutter/material.dart';

import '../../app/hub_link.dart';
import '../../l10n/l10n.dart';
import '../theme/tokens.dart';

class ServerStatusBanner extends StatelessWidget {
  const ServerStatusBanner({super.key, required this.home});

  final bool home;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HubStatus?>(
      valueListenable: HubLink.status,
      builder: (context, status, _) {
        if (status == null) return const SizedBox.shrink();
        final down = !status.up;
        if (!down && (!home || status.message.isEmpty)) return const SizedBox.shrink();
        final l10n = context.l10n;
        final String title;
        final String text;
        if (down && !status.maintenance) {
          title = l10n.serverDownKnown;
          text = status.message;
        } else {
          title = status.maintenance ? l10n.serverMaintenance : l10n.serverMessageTitle;
          text = status.message;
        }
        final colour = down ? Zc.danger : Zc.accent;
        return IgnorePointer(
          child: Align(
            alignment: Alignment.topLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1100),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xE6101019),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colour.withValues(alpha: 0.7), width: 1.5),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(down ? Icons.cloud_off_rounded : Icons.campaign_rounded, color: colour, size: 30),
                const SizedBox(width: 16),
                Flexible(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title, style: Zt.label.copyWith(fontSize: 21)),
                    if (text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, style: Zt.caption.copyWith(color: Zc.textMuted)),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
