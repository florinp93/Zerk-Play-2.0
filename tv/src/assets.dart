import 'dart:js_interop';
import 'dart:js_interop_unsafe';

final String assetBase = switch (globalContext['zerkTvAssets']) {
  final JSString s => s.toDart,
  _ => '',
};

Uri asset(String path) => Uri.parse('$assetBase$path');
