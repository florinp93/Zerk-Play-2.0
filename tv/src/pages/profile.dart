import '../../../lib/app/app_services.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../dom.dart';
import '../icons.dart';
import '../nav.dart';
import '../settings_rows.dart';
import '../widgets.dart';
import 'title_page.dart';

class ProfilePage extends Page {
  ProfilePage(this.s, this.l10n, this.actions) : super(div('page profile')) {
    root.appendChild(div('profile-viewport', [_track]));
    s.profiles.addListener(_build);
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final _track = div('profile-track');
  Future<List<String>>? _library;
  List<String>? _ids;
  ElementsZone? _buttons;
  ScrollGridZone? _avatars;
  bool _busy = false;

  @override
  List<Zone> get zones => [?_buttons, ?_avatars];

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } catch (e) {
      print('[profile] $e');
      UiSounds.play(UiSound.error);
      actions.toast(l10n.profileSaveFailed);
    } finally {
      _busy = false;
    }
  }

  void _rename() {
    final profile = s.profiles.profile;
    if (profile == null) return;
    UiSounds.play(UiSound.select);
    actions.push(TextInputPage(l10n, title: l10n.profileName, initial: profile.name, hint: l10n.profileNameHint, onDone: (name) {
      actions.pop();
      if (name == null || name.trim().isEmpty || name.trim() == profile.name) return;
      _run(() => s.profiles.rename(name));
    }));
  }

  void _build() {
    final profiles = s.profiles;
    final profile = profiles.profile;
    _track.clear();
    if (profile == null) {
      _buttons = _avatars = null;
      return;
    }
    _library ??= profiles.library()
      ..then((ids) {
        _ids = ids;
        _build();
      });
    final rename = tvButton(Ic.edit, l10n.profileName);
    _track
      ..appendChild(el('h1', cls: 'headline', text: l10n.profile))
      ..appendChild(div('profile-head', [
        avatar(profile.avatarUrl, profile.name, 168),
        div('profile-name', [el('h2', cls: 'display', text: profile.name), div('profile-buttons', [rename])]),
      ]))
      ..appendChild(el('h3', cls: 'row-title', text: l10n.profilePicture))
      ..appendChild(el('p', cls: 'meta', text: l10n.profilePictureHint));
    final oldButtons = _buttons, oldAvatars = _avatars;
    final buttons = _buttons = ElementsZone([rename], onActivate: (_) => _rename());
    final ids = _ids;
    if (ids == null) {
      _avatars = null;
    } else {
      final choices = [
        for (final id in ids)
          el('button', cls: 'avatar-choice${profile.libraryAvatar == id ? ' selected' : ''}', children: [
            avatar(profiles.libraryAvatar(id), id, 124),
            if (profile.libraryAvatar == id) div('avatar-check', [icon(Ic.check)]),
          ])
            ..tabIndex = -1,
      ];
      _track.appendChild(div('avatar-grid', choices));
      final grid = _avatars = ScrollGridZone(choices, columns: 10, track: _track, viewHeight: 1080, onActivate: (i) {
        UiSounds.play(UiSound.select);
        _run(() => profiles.pickAvatar(ids[i]));
      });
      if (oldAvatars != null) {
        grid
          ..index = oldAvatars.index.clamp(0, choices.length - 1)
          ..visited = true;
      }
    }
    if (oldButtons == null) return;
    final wasAvatars = current != null && current == oldAvatars;
    current = null;
    if (!active) return;
    if (wasAvatars && _avatars != null) {
      Nav.focusZone(this, _avatars!);
    } else {
      Nav.focusZone(this, buttons);
    }
  }

  @override
  void dispose() => s.profiles.removeListener(_build);
}
