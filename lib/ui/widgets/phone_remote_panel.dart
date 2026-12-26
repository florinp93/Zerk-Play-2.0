import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phone_bleed.dart';
import '../../l10n/l10n.dart';
import '../../services/phone_remote/phone_remote.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'remote_setup_panel.dart' show QrView;

Future<void> showPhoneRemoteDialog(BuildContext context) => showAppDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Zc.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Zs.radiusLarge)),
        child: const SizedBox(width: 900, child: Padding(padding: EdgeInsets.all(48), child: _PhoneRemotePanel())),
      ),
    );

class _PhoneRemotePanel extends StatefulWidget {
  const _PhoneRemotePanel();

  @override
  State<_PhoneRemotePanel> createState() => _PhoneRemotePanelState();
}

class _PhoneRemotePanelState extends State<_PhoneRemotePanel> {
  final _remote = PhoneRemote.instance;
  bool _noNetwork = false;

  @override
  void initState() {
    super.initState();
    _remote.running.addListener(_changed);
    _remote.lastPress.addListener(_changed);
    unawaited(_start());
  }

  @override
  void dispose() {
    _remote.running.removeListener(_changed);
    _remote.lastPress.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    try {
      await _remote.start();
    } catch (e) {
      debugPrint('[remote] $e');
      if (mounted) setState(() => _noNetwork = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final running = _remote.running.value;
    final url = _remote.url;
    final base = _remote.baseUrl;
    return FocusZone(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l10n.phoneRemoteTitle, style: Zt.title.copyWith(fontSize: 30)),
        const SizedBox(height: 10),
        Text(l10n.phoneRemoteBody, style: Zt.body),
        const SizedBox(height: 28),
        if (_noNetwork)
          Text(l10n.phoneSetupNoNetwork, style: Zt.body.copyWith(color: Zc.danger))
        else
          Row(children: [
            Container(
              width: 280,
              height: 280,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Zs.radiusLarge)),
              child: running && url != null
                  ? QrView(data: url.toString())
                  : Center(child: CircularProgressIndicator(color: Zc.accent)),
            ),
            const SizedBox(width: 36),
            Flexible(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l10n.setupAddress, style: Zt.caption),
                const SizedBox(height: 4),
                Text(base == null ? '…' : '${base.host}:${base.port}', style: Zt.label.copyWith(fontSize: 28)),
                const SizedBox(height: 22),
                Text(l10n.setupCode, style: Zt.caption),
                const SizedBox(height: 4),
                Text(_remote.code, style: Zt.label.copyWith(fontSize: 40, letterSpacing: 6)),
                const SizedBox(height: 22),
                Text(
                  _remote.lastPress.value == null ? l10n.phoneWaiting : l10n.phoneConnected,
                  style: Zt.body.copyWith(color: _remote.lastPress.value == null ? Zc.textFaint : Zc.success),
                ),
              ]),
            ),
          ]),
        const SizedBox(height: 36),
        Wrap(spacing: 20, children: [
          TvButton(
            label: l10n.done,
            icon: Icons.check_rounded,
            primary: true,
            autofocus: true,
            onSelect: () => Navigator.of(context).pop(),
          ),
          if (running)
            TvButton(
              label: l10n.phoneRemoteTurnOff,
              icon: Icons.power_settings_new_rounded,
              onSelect: () async {
                await _remote.stop();
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
        ]),
      ]),
    );
  }
}
