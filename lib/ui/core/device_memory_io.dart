import 'dart:io';

int? deviceMemoryMb() {
  try {
    final info = File('/proc/meminfo').readAsStringSync();
    final kb = int.tryParse(RegExp(r'MemTotal:\s+(\d+)').firstMatch(info)?.group(1) ?? '');
    return kb == null ? null : kb ~/ 1024;
  } catch (_) {
    return null;
  }
}
