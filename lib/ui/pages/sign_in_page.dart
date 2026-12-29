import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_services.dart';
import '../../app/hub_link.dart';
import '../../app/release.dart';
import '../../app/server_profiles.dart';
import '../../core/emby/server_kind.dart';
import '../../core/host.dart';
import '../../l10n/l10n.dart';
import '../../services/remote_setup/remote_setup_server.dart';
import '../../services/updater/updater.dart';
import '../core/ui_sounds.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import '../widgets/common.dart';
import '../widgets/remote_setup_panel.dart';
import '../widgets/setting_rows.dart';
import '../widgets/side_panel.dart';
import '../widgets/update_dialog.dart';
import '../widgets/zerk_logo.dart';
import 'onboarding_page.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _email = TextEditingController();
  final _code = TextEditingController(text: _CodeFormatter.format(HubLink.code ?? ''));
  final _hub = TextEditingController(text: HubLink.hub);
  final _userNode = FocusNode();
  ServerKind _kind = ServerKind.emby;
  bool _manual = false;
  String? _error = HubLink.droppedMessage;
  bool _busy = false;
  HubInvite? _invite;

  @override
  void initState() {
    super.initState();
    if (kReleaseMode && Updater.supported) {
      Future.delayed(const Duration(seconds: 5), () => mounted ? checkForUpdate(context) : null);
    }
    final janus = AppServicesScope.read(context).janus;
    janus.getServerUrl().then((url) {
      if (mounted && url.isNotEmpty) _server.text = url;
    });
    janus.getServerKind().then((kind) {
      if (mounted) setState(() => _kind = kind);
    });
  }

  @override
  void dispose() {
    for (final c in [_server, _user, _pass, _email, _code, _hub]) {
      c.dispose();
    }
    _userNode.dispose();
    super.dispose();
  }

  void _showManual(bool manual) {
    UiSounds.play(UiSound.select);
    setState(() {
      _manual = manual;
      _error = null;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on HubLinkException catch (e) {
      UiSounds.play(UiSound.error);
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      UiSounds.play(UiSound.error);
      if (mounted) setState(() => _error = context.l10n.serverProblem(e, signIn: true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _redeem() => _run(() async {
        final code = _code.text.trim();
        if (code.isEmpty) return;
        try {
          await AppServicesScope.read(context).linkHub(code, hub: _hub.text);
        } on HubLinkException catch (e) {
          if (e.code != 'invite-code' && e.code != 'one-time-code') rethrow;
          final invite = await HubLink.invite(code, hub: _hub.text);
          if (!mounted) return;
          if (!invite.usable && !invite.canRetry) throw HubLinkException('unusable', context.l10n.inviteUnusable);
          if (invite.oneTime) return await AppServicesScope.read(context).signInOneTime(invite);
          _invite = invite;
        }
        if (!mounted) return;
        UiSounds.play(UiSound.select);
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _userNode.requestFocus();
        });
      });

  Future<void> _signInLinked() => _run(_signInWithConfig);

  Future<void> _signInWithConfig() async {
    final config = HubLink.config!;
    await AppServicesScope.read(context).signIn(
        server: config.serverUrl, kind: config.serverKind, username: _user.text.trim(), password: _pass.text);
  }

  Future<void> _acceptInvite() => _run(() async {
        final invite = _invite!;
        final services = AppServicesScope.read(context);
        final l10n = context.l10n;
        final username = _user.text.trim();
        if (username.isEmpty) return;
        if (_pass.text.length < 6) throw HubLinkException('password', l10n.invitePasswordShort);
        final code = await HubLink.acceptInvite(invite, username: username, password: _pass.text, email: _email.text.trim());
        _code.text = _CodeFormatter.format(code);
        _invite = null;
        await services.linkHub(code, hub: invite.hub);
        if (mounted) await _signInWithConfig();
      });

  Future<String?> _fromPhone(String username, String password, String email) async {
    if (!mounted || _busy) return 'The TV is busy. Try again in a moment.';
    _user.text = username;
    _pass.text = password;
    _email.text = email;
    await (_invite != null ? _acceptInvite() : _signInLinked());
    return mounted ? _error : null;
  }

  Future<void> _signInManual() => _run(() async {
        var url = _server.text.trim();
        if (url.isNotEmpty && !url.contains('://')) url = 'http://$url';
        await AppServicesScope.read(context)
            .signIn(server: url, kind: _kind, username: _user.text.trim(), password: _pass.text);
      });

  Future<void> _otherCode() async {
    await AppServicesScope.read(context).unlinkHub();
    if (!mounted) return;
    setState(() {
      _invite = null;
      _code.clear();
      _error = null;
    });
  }

  Widget _phonePanel(L10n l10n, HubInvite? invite) => Padding(
        padding: const EdgeInsets.only(top: 44),
        child: RemoteSetupPanel(
          key: ValueKey(invite?.code ?? 'sign-in'),
          signIn: PhoneSignIn(
            title: invite == null ? l10n.codeSignInTitle : l10n.inviteTitle(invite.server),
            create: invite != null,
            askEmail: invite?.asksEmail ?? false,
            submit: _fromPhone,
          ),
        ),
      );

  Widget _updateButton(L10n l10n) => TvButton(
        label: l10n.checkForUpdates,
        icon: Icons.system_update_rounded,
        onSelect: () => checkForUpdate(context, quiet: false),
      );

  @override
  Widget build(BuildContext context) {
    final firstRun = !AppServicesScope.of(context).settings.onboarded;
    return PopScope(
      canPop: !_manual,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _manual) _showManual(false);
      },
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: _Backdrop()),
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: Zm.slow,
                switchInCurve: Zm.curve,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(animation),
                    child: child,
                  ),
                ),
                child: _manual
                    ? KeyedSubtree(key: const ValueKey('manual'), child: _manualLayout(context, firstRun))
                    : KeyedSubtree(key: const ValueKey('code'), child: _codeLayout(context, firstRun)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorText() => AnimatedSize(
        duration: Zm.normal,
        child: _error == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Text(_error!, style: Zt.body.copyWith(color: Zc.danger)),
              ),
      );

  Widget _arrange(bool portrait, {required List<Widget> children}) => portrait
      ? SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        )
      : Center(
          child: SingleChildScrollView(
            clipBehavior: Clip.none,
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: children),
          ),
        );

  List<Widget> _features(L10n l10n, String site, double width) => [
        const SizedBox(height: 40),
        Wrap(
          spacing: 18,
          runSpacing: 18,
          children: [
            _Feature(width: width, icon: Icons.add_circle_outline_rounded, color: Zc.request, text: l10n.codeFeatureRequests),
            _Feature(width: width, icon: Icons.groups_rounded, color: Zc.cinema, text: l10n.codeFeatureTogether),
            _Feature(width: width, icon: Icons.account_circle_rounded, color: Zc.accentSoft, text: l10n.codeFeatureProfiles),
            _Feature(width: width, icon: Icons.live_tv_rounded, color: Zc.success, text: l10n.codeFeatureLiveTv),
          ],
        ),
        if (site.isNotEmpty) ...[
          const SizedBox(height: 40),
          Text(l10n.codeOwnerHint(site), style: Zt.caption.copyWith(fontSize: 20)),
        ],
      ];

  List<Widget> _savedServers(BuildContext context) {
    final l10n = context.l10n;
    final saved = AppServicesScope.of(context).otherServers;
    if (saved.isEmpty) return const [];
    return [
      TvButton(
        label: saved.length == 1 ? l10n.backToServer(saved.first.label) : l10n.savedServers,
        icon: Icons.dns_rounded,
        onSelect: () => _openSaved(saved),
      ),
    ];
  }

  Future<void> _openSaved(List<ServerProfile> saved) async {
    if (_busy) return;
    final services = AppServicesScope.read(context);
    final chosen = saved.length == 1
        ? saved.first
        : await showSidePanel<ServerProfile>(context, title: context.l10n.savedServers, options: [
            for (final p in saved) PanelOption(value: p, title: p.label, subtitle: p.detail, icon: Icons.dns_rounded),
          ]);
    if (chosen == null) return;
    UiSounds.play(UiSound.select);
    await _run(() => services.switchServer(chosen));
  }

  Widget _codeLayout(BuildContext context, bool firstRun) {
    final l10n = context.l10n;
    final invite = _invite;
    final linked = HubLink.linked && invite == null;
    final site = Uri.tryParse(Release.hub)?.host ?? '';
    final portrait = Phone.on;
    return _arrange(
      portrait,
      children: [
        SizedBox(
          width: portrait ? 600 : 800,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ZerkLogo(size: portrait ? 72 : 96),
              SizedBox(height: portrait ? 24 : 40),
              if (firstRun) ...[
                Text(l10n.stepOf(1, OnboardingPage.stepCount + 1), style: Zt.caption.copyWith(color: Zc.accentSoft)),
                const SizedBox(height: 12),
              ],
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (r) => LinearGradient(
                  colors: [Colors.white, Color(0xFFD9D6FF), Zc.accentSoft],
                  stops: [0, 0.55, 1],
                ).createShader(r),
                child: Text(l10n.codeHeadline, style: Zt.display.copyWith(fontSize: portrait ? 46 : 62, height: 1.08)),
              ),
              const SizedBox(height: 22),
              Text(l10n.codePitch, style: Zt.body.copyWith(fontSize: 24)),
              if (!portrait)
                if (linked || invite != null) _phonePanel(l10n, invite) else ..._features(l10n, site, 391),
            ],
          ),
        ),
        portrait ? const SizedBox(height: 36) : const SizedBox(width: 110),
        SizedBox(
          width: Phone.on ? 600 : 640,
          child: FocusZone(
            child: Container(
              padding: const EdgeInsets.fromLTRB(44, 42, 44, 36),
              decoration: BoxDecoration(
                color: Zc.surface.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: Zc.outline, width: 1.5),
                boxShadow: [
                  BoxShadow(color: Zc.accent.withValues(alpha: 0.22), blurRadius: 90, spreadRadius: -10),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (invite != null) ...[
                    Text(l10n.inviteTitle(invite.server), style: Zt.headline.copyWith(fontSize: 36)),
                    const SizedBox(height: 8),
                    Text(l10n.inviteBody, style: Zt.caption.copyWith(fontSize: 20)),
                    const SizedBox(height: 26),
                    _Field(controller: _user, label: l10n.username, focusNode: _userNode, autofocus: Host.isDesktop),
                    _Field(
                      controller: _pass,
                      label: l10n.password,
                      obscure: true,
                      onSubmit: invite.asksEmail ? null : _acceptInvite,
                    ),
                    if (invite.asksEmail) ...[
                      _Field(controller: _email, label: l10n.inviteEmail, onSubmit: _acceptInvite),
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 18),
                        child: Text(l10n.inviteEmailHint('${invite.accessDays}'), style: Zt.caption.copyWith(fontSize: 18)),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(spacing: 16, runSpacing: 16, children: [
                      TvButton(
                        label: _busy ? l10n.inviteCreating : l10n.inviteCreate,
                        icon: Icons.person_add_alt_1_rounded,
                        primary: true,
                        autofocus: !Host.isDesktop,
                        onSelect: _acceptInvite,
                      ),
                      TvButton(label: l10n.unlinkHub, icon: Icons.swap_horiz_rounded, onSelect: _otherCode),
                    ]),
                  ] else if (!linked) ...[
                    Text(l10n.codeEnterTitle, style: Zt.headline.copyWith(fontSize: 36)),
                    const SizedBox(height: 8),
                    Text(l10n.codeEnterHint, style: Zt.caption.copyWith(fontSize: 20)),
                    const SizedBox(height: 28),
                    _Field(
                      controller: _code,
                      hint: 'XXXX-XXXX-XXXX',
                      code: true,
                      autofocus: Host.isDesktop,
                      onSubmit: _redeem,
                    ),
                    if (Release.hub.isEmpty || _hub.text != Release.hub)
                      _Field(controller: _hub, label: l10n.hubAddress, hint: l10n.hubAddressHint),
                    const SizedBox(height: 8),
                    TvButton(
                      label: _busy ? l10n.codeChecking : l10n.codeContinue,
                      icon: Icons.arrow_forward_rounded,
                      primary: true,
                      autofocus: !Host.isDesktop,
                      onSelect: _redeem,
                    ),
                  ] else ...[
                    Row(children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(color: Zc.success.withValues(alpha: 0.16), shape: BoxShape.circle),
                        child: const Icon(Icons.verified_rounded, color: Zc.success, size: 32),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(l10n.codeEyebrow(HubLink.config!.serverName),
                              style: Zt.label.copyWith(fontSize: 24), overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 4),
                          Text(_CodeFormatter.format(HubLink.code ?? ''),
                              style: Zt.caption.copyWith(fontSize: 18, letterSpacing: 2)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 30),
                    Text(l10n.codeSignInTitle, style: Zt.headline.copyWith(fontSize: 36)),
                    const SizedBox(height: 8),
                    Text(l10n.codeSignInBody(HubLink.config!.serverKind.label), style: Zt.caption.copyWith(fontSize: 20)),
                    const SizedBox(height: 26),
                    _Field(controller: _user, label: l10n.username, focusNode: _userNode, autofocus: Host.isDesktop),
                    _Field(controller: _pass, label: l10n.password, obscure: true, onSubmit: _signInLinked),
                    const SizedBox(height: 8),
                    Wrap(spacing: 16, runSpacing: 16, children: [
                      TvButton(
                        label: _busy ? l10n.signingIn : l10n.signIn,
                        icon: Icons.login_rounded,
                        primary: true,
                        autofocus: !Host.isDesktop,
                        onSelect: _signInLinked,
                      ),
                      TvButton(label: l10n.unlinkHub, icon: Icons.swap_horiz_rounded, onSelect: _otherCode),
                    ]),
                  ],
                  _errorText(),
                  const SizedBox(height: 30),
                  Container(height: 1.5, color: Zc.outline),
                  const SizedBox(height: 26),
                  Text(l10n.codeNoCode, style: Zt.caption.copyWith(fontSize: 20)),
                  const SizedBox(height: 16),
                  Wrap(spacing: 16, runSpacing: 16, children: [
                    TvButton(label: l10n.signInManually, icon: Icons.tune_rounded, onSelect: () => _showManual(true)),
                    ..._savedServers(context),
                    if (!Updater.store) _updateButton(l10n),
                  ]),
                ],
              ),
            ),
          ),
        ),
        if (portrait)
          SizedBox(
            width: 600,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _features(l10n, site, 600)),
          ),
      ],
    );
  }

  Widget _manualLayout(BuildContext context, bool firstRun) {
    final l10n = context.l10n;
    final portrait = Phone.on;
    return _arrange(
      portrait,
      children: [
        SizedBox(
          width: Phone.on ? 600 : 640,
          child: FocusZone(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ZerkLogo(size: 96),
                const SizedBox(height: 36),
                if (firstRun) ...[
                  Text(l10n.stepOf(1, OnboardingPage.stepCount + 1), style: Zt.caption.copyWith(color: Zc.accentSoft)),
                  const SizedBox(height: 10),
                ],
                Text(l10n.signInWelcome, style: Zt.display.copyWith(fontSize: 52)),
                const SizedBox(height: 12),
                Text(l10n.signInSubtitle, style: Zt.body),
                const SizedBox(height: 32),
                _Choice<ServerKind>(
                  title: l10n.mediaServer,
                  values: ServerKind.values,
                  value: _kind,
                  label: (k) => k.label,
                  onChanged: (k) => setState(() => _kind = k),
                ),
                _Field(controller: _server, label: l10n.serverAddress, hint: l10n.serverAddressHint),
                _Field(controller: _user, label: l10n.username),
                _Field(controller: _pass, label: l10n.password, obscure: true, onSubmit: _signInManual),
                SettingToggleRow(
                  title: l10n.allowSelfSigned,
                  subtitle: l10n.allowSelfSignedHint,
                  value: AppServicesScope.of(context).settings.acceptInvalidCertificates,
                  onChanged: (v) {
                    final services = AppServicesScope.read(context);
                    services.updateSettings(services.settings.copyWith(acceptInvalidCertificates: v));
                  },
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 18),
                  child: Text(l10n.allowSelfSignedWarning, style: Zt.caption.copyWith(fontSize: 20, color: Zc.danger)),
                ),
                const SizedBox(height: 20),
                Wrap(spacing: 16, runSpacing: 16, children: [
                  TvButton(
                    label: _busy ? l10n.signingIn : l10n.signIn,
                    icon: Icons.login_rounded,
                    primary: true,
                    autofocus: true,
                    onSelect: _signInManual,
                  ),
                  TvButton(label: l10n.codeBack, icon: Icons.qr_code_2_rounded, onSelect: () => _showManual(false)),
                  if (!Updater.store) _updateButton(l10n),
                ]),
                _errorText(),
              ],
            ),
          ),
        ),
        if (!portrait) ...[
          const SizedBox(width: 90),
          Container(width: 1.5, height: 520, color: Zc.outline),
          const SizedBox(width: 90),
          const SizedBox(width: 760, child: RemoteSetupPanel()),
        ],
      ],
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(color: Zc.background),
      child: Stack(children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.75, -0.7),
                radius: 1.25,
                colors: [Color(0xFF2A2464), Color(0x00221E4A)],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.95, 0.9),
                radius: 1.1,
                colors: [Color(0x5547234F), Color(0x00000000)],
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.width, required this.icon, required this.color, required this.text});

  final double width;
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Zc.outline, width: 1.2),
      ),
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(14)),
          child: Icon(icon, color: color, size: 28),
        ),
        const SizedBox(width: 16),
        Expanded(child: Text(text, style: Zt.label.copyWith(fontSize: 20, height: 1.3), maxLines: 2)),
      ]),
    );
  }
}

class _CodeFormatter extends TextInputFormatter {
  static String format(String raw) {
    final clean = raw.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    final capped = clean.length > 12 ? clean.substring(0, 12) : clean;
    final out = StringBuffer();
    for (var i = 0; i < capped.length; i++) {
      if (i > 0 && i % 4 == 0) out.write('-');
      out.write(capped[i]);
    }
    return out.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = format(newValue.text);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

class _Choice<T> extends StatelessWidget {
  const _Choice({required this.values, required this.value, required this.label, required this.onChanged, this.title});

  final List<T> values;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(title!, style: Zt.caption.copyWith(fontSize: 20)),
          ),
        Row(children: [
          for (final kind in values) ...[
            if (kind != values.first) const SizedBox(width: 16),
            Expanded(
              child: TvFocusable(
                onSelect: () => onChanged(kind),
                builder: (context, focused) {
                  final selected = kind == value;
                  return AnimatedContainer(
                    duration: Zm.fast,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? Zc.accent : (focused ? Zc.surfaceTop : Zc.surface),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: focused ? Colors.white : Zc.outline, width: focused ? 2.5 : 1.5),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (selected) ...[const Icon(Icons.check_rounded, size: 26, color: Colors.white), const SizedBox(width: 8)],
                      Flexible(
                        child: Text(label(kind),
                            style: Zt.label.copyWith(fontSize: 24, color: Colors.white), overflow: TextOverflow.ellipsis),
                      ),
                    ]),
                  );
                },
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _Field extends StatefulWidget {
  const _Field({
    required this.controller,
    this.label,
    this.hint,
    this.obscure = false,
    this.onSubmit,
    this.code = false,
    this.autofocus = false,
    this.focusNode,
  });

  final TextEditingController controller;
  final String? label;
  final String? hint;
  final bool obscure;
  final bool code;
  final bool autofocus;
  final FocusNode? focusNode;
  final VoidCallback? onSubmit;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  FocusNode? _own;
  bool _shown = false;

  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _node.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _node.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _node.hasFocus;
    final code = widget.code;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: AnimatedContainer(
        duration: Zm.fast,
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: code ? 16 : 10),
        decoration: BoxDecoration(
          color: focused ? Zc.surfaceTop : Zc.surfaceHigh,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: focused ? Colors.white : Zc.outline, width: focused ? 2.5 : 1.5),
        ),
        child: TextField(
          focusNode: _node,
          autofocus: widget.autofocus,
          controller: widget.controller,
          obscureText: widget.obscure && !_shown,
          textAlign: code ? TextAlign.center : TextAlign.start,
          textCapitalization: code ? TextCapitalization.characters : TextCapitalization.none,
          inputFormatters: code ? [_CodeFormatter()] : null,
          keyboardType: code ? TextInputType.visiblePassword : null,
          autocorrect: false,
          enableSuggestions: false,
          style: code
              ? Zt.display.copyWith(fontSize: Phone.on ? 38 : 46, letterSpacing: Phone.on ? 3 : 6, fontFeatures: const [FontFeature.tabularFigures()])
              : Zt.label.copyWith(fontSize: 26, fontWeight: FontWeight.w500),
          cursorColor: Zc.accent,
          textInputAction: widget.onSubmit == null ? TextInputAction.next : TextInputAction.done,
          onSubmitted: (_) => widget.onSubmit != null ? widget.onSubmit!() : ZoneNavigator.move(TraversalDirection.down),
          decoration: InputDecoration(
            border: InputBorder.none,
            isDense: code,
            labelText: widget.label,
            hintText: widget.hint,
            suffixIcon: widget.obscure
                ? ExcludeFocus(
                    child: IconButton(
                      tooltip: _shown ? context.l10n.hidePassword : context.l10n.showPassword,
                      icon: Icon(_shown ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: Zc.textMuted),
                      onPressed: () => setState(() => _shown = !_shown),
                    ),
                  )
                : null,
            labelStyle: Zt.caption.copyWith(fontSize: 20),
            hintStyle: code
                ? Zt.display.copyWith(fontSize: Phone.on ? 38 : 46, letterSpacing: Phone.on ? 3 : 6, color: Zc.textFaint.withValues(alpha: 0.25))
                : Zt.caption.copyWith(fontSize: 22),
          ),
        ),
      ),
    );
  }
}
