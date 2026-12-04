import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/windows/display_choice.dart';
import '../../core/windows/native_window.dart';
import '../../core/windows/window_placement.dart';
import '../../l10n/l10n.dart';
import '../../playback/interface_refresh.dart';
import 'setting_rows.dart';

class MonitorSettingRow extends StatefulWidget {
  const MonitorSettingRow({super.key});

  @override
  State<MonitorSettingRow> createState() => _MonitorSettingRowState();
}

class _MonitorSettingRowState extends State<MonitorSettingRow> {
  List<MonitorInfo>? _monitors;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final list = await NativeWindow.monitors();
    if (mounted) setState(() => _monitors = list);
  }

  Future<void> _choose(String id) async {
    final services = AppServicesScope.read(context);
    await services.updateSettings(services.settings.copyWith(monitor: id));
    if (id.isNotEmpty && await WindowPlacement.moveTo(id)) InterfaceRefresh.restart();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final monitors = _monitors;
    if (monitors == null || monitors.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final value = AppServicesScope.of(context).settings.monitor;
    final chosen = pickMonitor(monitors, value);
    final options = <String, String>{
      '': l10n.windowMonitorAutomatic,
      for (final m in monitors) m.id: monitorLabel(m, monitors, l10n.windowMonitorNumber),
    };
    return SettingChoiceRow<String>(
      title: l10n.windowMonitor,
      subtitle: l10n.windowMonitorHint,
      value: value.isEmpty ? '' : chosen?.id ?? value,
      options: {...options, if (value.isNotEmpty && chosen == null) value: value.split('|').last},
      onChanged: (v) => unawaited(_choose(v)),
    );
  }
}

class InterfaceRefreshSettingRow extends StatefulWidget {
  const InterfaceRefreshSettingRow({super.key});

  @override
  State<InterfaceRefreshSettingRow> createState() => _InterfaceRefreshSettingRowState();
}

class _InterfaceRefreshSettingRowState extends State<InterfaceRefreshSettingRow> {
  List<int>? _rates;

  @override
  void initState() {
    super.initState();
    unawaited(InterfaceRefresh.options().then((r) {
      if (mounted) setState(() => _rates = r);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final services = AppServicesScope.of(context);
    final value = services.settings.interfaceRefreshRate;
    final rates = _rates;
    if (rates == null || (rates.isEmpty && value == 0)) return const SizedBox.shrink();
    return SettingChoiceRow<int>(
      title: l10n.interfaceRefreshRate,
      subtitle: l10n.interfaceRefreshRateHint,
      value: value,
      options: {0: l10n.interfacePanelDefault, for (final hz in {...rates, if (value > 0) value}) hz: '$hz Hz'},
      onChanged: (v) => services.updateSettings(services.settings.copyWith(interfaceRefreshRate: v)),
    );
  }
}
