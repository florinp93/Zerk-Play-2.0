import 'package:flutter/widgets.dart';

import '../../core/host.dart';
import 'phone.dart';

final class DeviceKeyboard extends ChangeNotifier {
  DeviceKeyboard(this.field) {
    field.addListener(_onField);
  }

  final FocusNode field;
  bool _open = false;

  bool get available => Host.isAndroid && !Phone.on;

  TextInputType? get type => available && !_open ? TextInputType.none : null;

  void open() {
    if (_open) return;
    _open = true;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_open) field.requestFocus();
    });
  }

  void _onField() {
    if (!_open || field.hasFocus) return;
    _open = false;
    notifyListeners();
  }

  @override
  void dispose() {
    field.removeListener(_onField);
    super.dispose();
  }
}
