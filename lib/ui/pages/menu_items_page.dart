import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../l10n/l10n.dart';
import '../focus/focus_zone.dart';
import '../shell/shell.dart';
import '../theme/tokens.dart';
import '../widgets/media_row.dart';
import '../widgets/setting_rows.dart';

class SideMenuItemsPage extends StatelessWidget {
  const SideMenuItemsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final services = AppServicesScope.of(context);
    final hidden = services.settings.hiddenTabs;
    final tabs = [for (final t in shellTabs(services, respectHidden: false)) if (tabCanHide(t)) t];
    return Padding(
      padding: EdgeInsets.only(left: contentLeft, top: Zs.pageTop, right: Phone.right()),
      child: SizedBox(
        width: 1100,
        child: FocusZone(
          debugLabel: 'settings-menu-items',
          autofocus: true,
          child: ListView(padding: const EdgeInsets.only(bottom: 120), children: [
            Text(l10n.sideMenuItems, style: Zt.headline),
            const SizedBox(height: 12),
            Text(l10n.sideMenuItemsIntro, style: Zt.body),
            const SizedBox(height: 30),
            for (final t in tabs)
              SettingToggleRow(
                title: t.label(l10n),
                value: !hidden.contains(t.name),
                onChanged: (shown) {
                  final next = {...hidden};
                  shown ? next.remove(t.name) : next.add(t.name);
                  services.updateSettings(services.settings.copyWith(hiddenTabs: next));
                },
              ),
          ]),
        ),
      ),
    );
  }
}
