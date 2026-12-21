import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/host.dart';
import '../../core/windows/native_window.dart';
import '../../l10n/l10n.dart';
import '../core/input_mode.dart';
import '../core/playback_launcher.dart';
import '../theme/tokens.dart';
import 'exit_app.dart';

class WindowControls extends StatefulWidget {
  const WindowControls({super.key, required this.child});

  final Widget child;

  static const _inset = 24.0;
  static const _button = 52.0;
  static const _gap = 14.0;

  static final reserved = Listenable.merge([NativeWindow.fullScreen, InputMode.pointer]);

  static double reservedWidth() {
    if (!Host.isDesktop || !InputMode.pointer.value) return 0;
    return _inset + _button + (NativeWindow.fullScreen.value ? _gap + _button : 0);
  }

  @override
  State<WindowControls> createState() => _WindowControlsState();
}

class _WindowControlsState extends State<WindowControls> {
  final _listenable = Listenable.merge([NativeWindow.fullScreen, InputMode.pointer, playbackActiveNotifier]);
  bool _near = false;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _show() {
    _hide?.cancel();
    if (!_near) setState(() => _near = true);
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _near = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!Host.isDesktop) return widget.child;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        Positioned(
          top: 0,
          right: 0,
          child: ListenableBuilder(
            listenable: _listenable,
            builder: (context, _) {
              final enabled = InputMode.pointer.value && !playbackActiveNotifier.value;
              if (!enabled) return const SizedBox.shrink();
              final fullScreen = NativeWindow.fullScreen.value;
              final l10n = context.l10n;
              return MouseRegion(
                hitTestBehavior: HitTestBehavior.translucent,
                onEnter: (_) => _show(),
                onHover: (_) => _show(),
                onExit: (_) => _scheduleHide(),
                child: SizedBox(
                  width: 320,
                  height: 130,
                  child: Align(
                    alignment: Alignment.topRight,
                    child: IgnorePointer(
                      ignoring: !_near,
                      child: AnimatedOpacity(
                        opacity: _near ? 1 : 0,
                        duration: Zm.fast,
                        child: Padding(
                          padding: const EdgeInsets.all(WindowControls._inset),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (fullScreen) ...[
                              _CornerButton(
                                icon: Icons.fullscreen_exit_rounded,
                                label: l10n.exitFullScreen,
                                onTap: () => unawaited(NativeWindow.setFullScreen(false)),
                              ),
                              const SizedBox(width: WindowControls._gap),
                              _CornerButton(icon: Icons.close_rounded, label: l10n.closeApp, onTap: () => unawaited(exitApp())),
                            ] else
                              _CornerButton(
                                icon: Icons.fullscreen_rounded,
                                label: l10n.fullScreen,
                                onTap: () => unawaited(NativeWindow.setFullScreen(true)),
                              ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CornerButton extends StatefulWidget {
  const _CornerButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_CornerButton> createState() => _CornerButtonState();
}

class _CornerButtonState extends State<_CornerButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: Zm.fast,
            width: WindowControls._button,
            height: WindowControls._button,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _hover ? Colors.white : Zc.background.withValues(alpha: 0.7),
              border: Border.all(color: Colors.white.withValues(alpha: 0.4), width: 2),
            ),
            child: Icon(widget.icon, size: 28, color: _hover ? Zc.background : Colors.white),
          ),
        ),
      ),
    );
  }
}
