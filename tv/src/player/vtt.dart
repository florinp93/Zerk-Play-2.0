final class VttCue {
  const VttCue(this.start, this.end, this.text);

  final Duration start;
  final Duration end;
  final String text;
}

final _timing = RegExp(r'((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})\s*-->\s*((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})');
final _tags = RegExp(r'<[^>]*>');

Duration? _time(String raw) {
  final parts = raw.replaceAll(',', '.').split(':');
  final secs = double.tryParse(parts.last);
  if (secs == null) return null;
  var total = secs;
  var scale = 60.0;
  for (final p in parts.reversed.skip(1)) {
    final v = int.tryParse(p);
    if (v == null) return null;
    total += v * scale;
    scale *= 60;
  }
  return Duration(milliseconds: (total * 1000).round());
}

String _decode(String text) => text
    .replaceAll(_tags, '')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lrm;', '')
    .replaceAll('&rlm;', '');

List<VttCue> parseVtt(String source) {
  final lines = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final cues = <VttCue>[];
  for (var i = 0; i < lines.length; i++) {
    final m = _timing.firstMatch(lines[i]);
    if (m == null) continue;
    final start = _time(m[1]!), end = _time(m[2]!);
    final text = <String>[];
    while (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty) {
      text.add(lines[++i]);
    }
    if (start == null || end == null || text.isEmpty) continue;
    cues.add(VttCue(start, end, _decode(text.join('\n'))));
  }
  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}
