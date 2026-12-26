import 'package:flutter/widgets.dart';

import '../../l10n/l10n.dart';
import '../../playback/mpv/mpv_player.dart';
import 'setting_rows.dart';

class AudioDeviceRow extends StatefulWidget {
  const AudioDeviceRow({super.key, required this.value, required this.enabled, required this.onChanged});

  final String value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  State<AudioDeviceRow> createState() => _AudioDeviceRowState();
}

class _AudioDeviceRowState extends State<AudioDeviceRow> {
  late final _devices = MpvPlayer.audioDevices();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = widget.value;
    return SettingChoiceRow<String>(
      title: l10n.audioDevice,
      subtitle: l10n.audioDeviceHint,
      value: value,
      enabled: widget.enabled,
      options: {
        '': l10n.audioDeviceAuto,
        for (final (name, label) in _devices) name: label,
        if (value.isNotEmpty && !_devices.any((d) => d.$1 == value)) value: l10n.audioDeviceMissing,
      },
      onChanged: widget.onChanged,
    );
  }
}
