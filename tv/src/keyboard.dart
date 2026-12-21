import 'package:web/web.dart' as web;

import '../../lib/l10n/app_localizations.dart';
import 'dom.dart';
import 'icons.dart';
import 'nav.dart';
import 'tizen.dart';

class TvKeyboard {
  TvKeyboard(L10n l10n, this.field, {required this.onInput, bool full = false}) {
    if (isTizenApp) field.readOnly = true;
    final layout = ['abcdefghijklm', 'nopqrstuvwxyz', '1234567890', if (full) ':/.-_@?=&%#'];
    for (final (row, letters) in layout.indexed) {
      final values = letters.split('');
      if (row == 2) values.addAll([' ', 'back', '']);
      if (row == 3) values.add('shift');
      final keys = [
        for (final value in values)
          switch (value) {
            'back' => el('button', cls: 'keyboard-key key-icon', children: [icon(Ic.backspace)]),
            'shift' => el('button', cls: 'keyboard-key key-icon', children: [icon(Ic.capsLock)]),
            _ => el('button', cls: 'keyboard-key', text: switch (value) {
                ' ' => l10n.keySpace,
                '' => l10n.keyClear,
                _ => full ? value : value.toUpperCase(),
              }),
          }
            ..tabIndex = -1,
      ];
      _letters.addAll([for (final (i, v) in values.indexed) if (RegExp('[a-z]').hasMatch(v)) (keys[i], v)]);
      root.appendChild(div('keyboard-row', keys));
      zones.add(ElementsZone(keys, onActivate: (i) => _press(values[i])));
    }
  }

  final web.HTMLInputElement field;
  final void Function() onInput;
  final root = div('tv-keyboard');
  final zones = <ElementsZone>[];
  final _letters = <(web.HTMLElement, String)>[];
  bool _upper = false;

  void _press(String value) {
    if (value == 'shift') {
      _upper = !_upper;
      for (final (key, letter) in _letters) {
        key.textContent = _upper ? letter.toUpperCase() : letter;
      }
      return;
    }
    final text = field.value;
    field.value = switch (value) {
      '' => '',
      'back' => text.isEmpty ? '' : text.substring(0, text.length - 1),
      _ => text + (_upper ? value.toUpperCase() : value),
    };
    onInput();
  }
}
