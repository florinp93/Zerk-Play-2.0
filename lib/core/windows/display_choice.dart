import 'native_window.dart';

MonitorInfo? pickMonitor(List<MonitorInfo> monitors, String id) {
  if (id.isEmpty) return null;
  final split = id.indexOf('|');
  final device = split < 0 ? id : id.substring(0, split);
  final name = split < 0 ? '' : id.substring(split + 1);
  for (final m in monitors) {
    if (m.device == device && m.name == name) return m;
  }
  if (name.isNotEmpty) {
    final byName = monitors.where((m) => m.name == name).toList();
    if (byName.length == 1) return byName.single;
    for (final m in byName) {
      if (m.device == device) return m;
    }
    if (byName.isNotEmpty) return byName.first;
    return null;
  }
  for (final m in monitors) {
    if (m.device == device) return m;
  }
  return null;
}

String monitorLabel(MonitorInfo m, List<MonitorInfo> all, String Function(String number) unnamed) {
  final digits = RegExp(r'(\d+)$').firstMatch(m.device)?.group(1);
  var name = m.name.isEmpty ? unnamed(digits ?? '') : m.name;
  if (m.name.isNotEmpty && digits != null && all.where((o) => o.name == m.name).length > 1) name = '$name ($digits)';
  final size = m.width > 0 && m.height > 0 ? ' · ${m.width} × ${m.height}' : '';
  final hz = m.hz > 1 ? ' · ${m.hz} Hz' : '';
  return '$name$size$hz';
}

List<int> interfaceRateOptions(Iterable<int> rates, int defaultHz) {
  final lower = {for (final hz in rates) if (hz >= 60 && hz < defaultHz) hz};
  final list = [for (final hz in lower) if (!lower.contains(hz + 1)) hz]..sort((a, b) => b.compareTo(a));
  return list;
}

int? interfaceModeFor(Iterable<int> rates, int defaultHz, int target) {
  if (target <= 0 || target >= defaultHz) return null;
  final available = rates.toSet();
  if (available.contains(target)) return target;
  if (available.contains(target - 1)) return target - 1;
  return null;
}
