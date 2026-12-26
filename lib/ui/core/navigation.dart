import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import '../shell/shell.dart';
import '../theme/tokens.dart';
import '../widgets/exit_app.dart';
import 'input_mode.dart';
import 'phone_bleed.dart';
import 'playback_launcher.dart';
import 'text_focus.dart';
import 'ui_sounds.dart';

class BackIntent extends Intent {
  const BackIntent();
}

class _BackAction extends ContextAction<BackIntent> {
  _BackAction(this.onBack, this.parentContext);

  final bool Function() onBack;
  final BuildContext? parentContext;

  @override
  bool isEnabled(BackIntent intent, [BuildContext? context]) {
    if (focusedTextField() != null && HardwareKeyboard.instance.isLogicalKeyPressed(LogicalKeyboardKey.backspace)) {
      return false;
    }
    return true;
  }

  @override
  Object? invoke(BackIntent intent, [BuildContext? context]) {
    if (onBack()) return true;
    final parent = parentContext;
    if (parent != null && parent.mounted) return Actions.maybeInvoke(parent, intent) == true;
    return false;
  }
}

class BackHandler extends StatelessWidget {
  const BackHandler({super.key, required this.onBack, required this.child});

  final bool Function() onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Actions(actions: {BackIntent: _BackAction(onBack, context)}, child: child);
  }
}

final class SystemBack with WidgetsBindingObserver {
  SystemBack._();

  static DateTime _lastKey = DateTime(0);
  static DateTime _unhandled = DateTime(0);

  static void markUnhandled() => _unhandled = DateTime.now();

  static void install() {
    WidgetsBinding.instance.addObserver(SystemBack._());
    HardwareKeyboard.instance.addHandler((e) {
      if (e.logicalKey == LogicalKeyboardKey.goBack) _lastKey = DateTime.now();
      return e is KeyDownEvent && _backKeys.contains(e.logicalKey) && focusedTextField() == null && DoubleBack.handle();
    });
  }

  static final _backKeys = {
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.browserBack,
    LogicalKeyboardKey.gameButtonB,
  };

  @override
  Future<bool> didPopRoute() async {
    const window = Duration(milliseconds: 600);
    final now = DateTime.now();
    if (now.difference(_lastKey) < window) return now.difference(_unhandled) >= window;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null || !focus.mounted || ModalRoute.of(focus)?.isCurrent == false) return false;
    return Actions.maybeInvoke(focus, const BackIntent()) == true;
  }
}

abstract final class DoubleBack {
  static const _window = Duration(milliseconds: 450);
  static DateTime _last = DateTime(0);
  static GlobalKey<NavigatorState>? navigator;

  static bool handle() {
    final now = DateTime.now();
    final second = now.difference(_last) < _window;
    _last = second ? DateTime(0) : now;
    final context = navigator?.currentState?.overlay?.context;
    if (!second || playbackActive || context == null) return false;
    unawaited(confirmExit(context));
    return true;
  }
}

class BackKeys extends StatelessWidget {
  const BackKeys({super.key, required this.navigatorKey, required this.child});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): BackIntent(),
        SingleActivator(LogicalKeyboardKey.backspace): BackIntent(),
        SingleActivator(LogicalKeyboardKey.browserBack): BackIntent(),
        SingleActivator(LogicalKeyboardKey.goBack): BackIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonB): BackIntent(),
      },
      child: BackHandler(
        onBack: () {
          final nav = navigatorKey.currentState;
          if (nav != null && nav.canPop()) {
            UiSounds.play(UiSound.back);
            nav.pop();
            return true;
          }
          SystemBack.markUnhandled();
          return false;
        },
        child: child,
      ),
    );
  }
}

Route<T> tvRoute<T>(Widget page, {String? name}) {
  return PageRouteBuilder<T>(
    settings: RouteSettings(name: name),
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => Material(
      color: Zc.background,
      child: Stack(clipBehavior: Clip.none, children: [
        const Positioned.fill(child: IgnorePointer(child: Bleed(child: ColoredBox(color: Zc.background)))),
        Positioned.fill(child: _PhoneRoom(name: name, child: page)),
        const _PointerBackButton(),
      ]),
    ),
    transitionsBuilder: (context, animation, secondary, child) => Stack(fit: StackFit.passthrough, children: [
      Positioned.fill(
        child: IgnorePointer(
          child: FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.45, curve: Curves.easeOut)),
            child: const Bleed(child: ColoredBox(color: Zc.background)),
          ),
        ),
      ),
      FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: const Interval(0.4, 1, curve: Curves.easeInOut)),
        child: child,
      ),
    ]),
  );
}

class _PhoneRoom extends StatelessWidget {
  const _PhoneRoom({required this.name, required this.child});

  static const _bar = 74.0;
  static const _roomy = {'details', 'series', 'request', 'event', 'collection'};

  final String? name;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final top = Phone.on && !_roomy.contains(name?.split(':').first) ? _bar : 0.0;
    final bottom = Phone.on ? media.viewInsets.bottom : 0.0;
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: MediaQuery(
        data: media.copyWith(
          size: Size(media.size.width, media.size.height - top - bottom),
          viewInsets: Phone.on ? EdgeInsets.zero : null,
        ),
        child: PhoneBleed(insets: PhoneBleed.of(context) + EdgeInsets.only(top: top), backButton: top == 0, child: child),
      ),
    );
  }
}

class _PointerBackButton extends StatelessWidget {
  const _PointerBackButton();

  void _back(BuildContext context) {
    final focus = FocusManager.instance.primaryFocus?.context;
    final ctx = focus != null && focus.mounted ? focus : context;
    Actions.maybeInvoke(ctx, const BackIntent());
  }

  void _home(BuildContext context) {
    UiSounds.play(UiSound.back);
    Navigator.of(context).popUntil((route) => route.isFirst);
    Shell.goHome();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Positioned(
      left: Phone.on ? 20 : 28,
      top: Phone.on ? 14 : 28,
      child: ValueListenableBuilder(
        valueListenable: InputMode.pointer,
        builder: (context, pointer, _) => IgnorePointer(
          ignoring: !pointer,
          child: AnimatedOpacity(
            opacity: pointer ? 1 : 0,
            duration: Zm.fast,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _CircleButton(icon: Icons.arrow_back_rounded, label: l10n.back, onTap: () => _back(context)),
              if (Shell.active) ...[
                const SizedBox(width: 14),
                _CircleButton(icon: Icons.home_rounded, label: l10n.home, onTap: () => _home(context)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _CircleButton extends StatefulWidget {
  const _CircleButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_CircleButton> createState() => _CircleButtonState();
}

class _CircleButtonState extends State<_CircleButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: Tooltip(
        message: widget.label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: Zm.fast,
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _hover ? Colors.white : Zc.background.withValues(alpha: 0.7),
                border: Border.all(color: Colors.white.withValues(alpha: 0.4), width: 2),
              ),
              child: Icon(widget.icon, size: 32, color: _hover ? Zc.background : Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
