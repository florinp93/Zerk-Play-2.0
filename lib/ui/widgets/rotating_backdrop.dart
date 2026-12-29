import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../core/effects.dart';
import '../core/playback_launcher.dart';
import 'backdrop.dart';
import 'trailer.dart';

class RotatingBackdrop extends StatefulWidget {
  const RotatingBackdrop({super.key, required this.urls, required this.trailer});

  static const interval = Duration(seconds: 15);

  final List<Uri> urls;
  final TrailerController trailer;

  @override
  State<RotatingBackdrop> createState() => _RotatingBackdropState();
}

class _RotatingBackdropState extends State<RotatingBackdrop> {
  Timer? _timer;
  int _index = 0;
  bool _onTop = true;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(RotatingBackdrop.interval, (_) => _turn());
  }

  @override
  void didUpdateWidget(RotatingBackdrop old) {
    super.didUpdateWidget(old);
    if (old.urls.firstOrNull != widget.urls.firstOrNull || _index >= widget.urls.length) _index = 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _rotates =>
      widget.urls.length > 1 && !Effects.reduced && AppServicesScope.read(context).settings.rotateBackdrops;

  void _turn() {
    if (!mounted || !_rotates || !_onTop || playbackActive) return;
    if (widget.trailer.playing || widget.trailer.loading) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed && state != AppLifecycleState.inactive) return;
    setState(() => _index = (_index + 1) % widget.urls.length);
  }

  @override
  Widget build(BuildContext context) {
    AppServicesScope.of(context);
    _onTop = ModalRoute.isCurrentOf(context) ?? true;
    final urls = widget.urls;
    if (!_rotates) _index = 0;
    return Backdrop(
      url: urls.isEmpty ? null : urls[_index],
      next: _rotates ? urls[(_index + 1) % urls.length] : null,
      drift: true,
      video: TrailerVideo(controller: widget.trailer),
    );
  }
}
