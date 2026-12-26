import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../app/notifications.dart';
import '../../l10n/l10n.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import '../widgets/media_row.dart';
import 'routes.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  Set<String> _fresh = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final s = AppServicesScope.read(context);
    if (s.isSignedIn) {
      await HubNotices.refresh(token: s.janus.session.accessToken, userId: s.janus.session.userId, force: true);
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _fresh = {for (final n in HubNotices.items.value) if (HubNotices.isUnread(n)) n.id};
    });
    await HubNotices.markAllRead();
  }

  Future<void> _open(HubNotice n) async {
    final s = AppServicesScope.read(context);
    try {
      final item = switch (n) {
        HubNotice(itemId: final id?) => await s.catalog.item(id),
        HubNotice(tmdbId: final id?) => await s.catalog.byTmdbId(id, series: n.tmdbType == 'tv'),
        _ => null,
      };
      if (item != null && mounted) openItem(context, item);
    } catch (e) {
      debugPrint('[notices] open ${n.id}: $e');
    }
  }

  static IconData _icon(HubNoticeKind k) => switch (k) {
        HubNoticeKind.announcement => Icons.campaign_rounded,
        HubNoticeKind.available => Icons.download_done_rounded,
        HubNoticeKind.episode => Icons.fiber_new_rounded,
      };

  static String _kind(L10n l, HubNoticeKind k) => switch (k) {
        HubNoticeKind.announcement => l.notificationAnnouncement,
        HubNoticeKind.available => l.notificationAvailable,
        HubNoticeKind.episode => l.notificationEpisode,
      };

  String _when(BuildContext context, DateTime? at) {
    if (at == null) return '';
    return MaterialLocalizations.of(context).formatMediumDate(at);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ValueListenableBuilder<List<HubNotice>>(
      valueListenable: HubNotices.items,
      builder: (context, items, _) => ListView(
        padding: EdgeInsets.only(left: contentLeft, right: Phone.right(), top: Phone.on ? Zs.pageTop : 70, bottom: 120),
        children: [
          Text(l10n.notifications, style: Zt.headline),
          const SizedBox(height: 10),
          Text(l10n.notificationsHint, style: Zt.body),
          const SizedBox(height: 34),
          if (!_loading && items.isEmpty) Text(l10n.notificationsEmpty, style: Zt.body),
          for (final (i, n) in items.indexed)
            _NoticeRow(
              notice: n,
              fresh: _fresh.contains(n.id),
              icon: _icon(n.kind),
              kind: _kind(l10n, n.kind),
              when: _when(context, n.at),
              autofocus: i == 0,
              onSelect: n.itemId != null || n.tmdbId != null ? () => _open(n) : null,
            ),
        ],
      ),
    );
  }
}

class _NoticeRow extends StatelessWidget {
  const _NoticeRow({
    required this.notice,
    required this.fresh,
    required this.icon,
    required this.kind,
    required this.when,
    required this.autofocus,
    this.onSelect,
  });

  final HubNotice notice;
  final bool fresh;
  final IconData icon;
  final String kind;
  final String when;
  final bool autofocus;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onSelect ?? () {},
      builder: (context, focused) {
        final fg = focused ? Zc.background : Zc.text;
        final faint = focused ? Colors.black54 : Zc.textFaint;
        return AnimatedContainer(
          duration: Zm.fast,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
          decoration: BoxDecoration(
            color: focused ? Colors.white : Zc.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: fresh && !focused ? Zc.accent : Colors.transparent, width: 2),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 34, color: focused ? Zc.background : Zc.accentSoft),
            const SizedBox(width: 22),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text([kind, if (when.isNotEmpty) when].join('  ·  '), style: Zt.caption.copyWith(color: faint)),
                const SizedBox(height: 6),
                Text(notice.title, style: Zt.label.copyWith(fontSize: 24, color: fg)),
                if (notice.text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(notice.text, style: Zt.body.copyWith(color: focused ? Colors.black87 : Zc.textMuted)),
                  ),
              ]),
            ),
            if (onSelect != null) Icon(Icons.chevron_right_rounded, size: 30, color: faint),
          ]),
        );
      },
    );
  }
}
