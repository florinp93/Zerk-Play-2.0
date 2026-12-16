import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

@JS('Hls')
extension type HlsJs._(JSObject _) implements JSObject {
  external HlsJs([HlsConfig config]);

  external static bool isSupported();
  external void loadSource(String url);
  external void attachMedia(web.HTMLMediaElement media);

  external void on(String event, JSFunction callback);
  external void recoverMediaError();
  external void destroy();

  external JSArray<HlsSubtitleTrack> get subtitleTracks;

  external int get subtitleTrack;
  external set subtitleTrack(int index);

  external set subtitleDisplay(bool display);

  static const _src = 'https://cdn.jsdelivr.net/npm/hls.js@1.6.15/dist/hls.min.js';
  static Future<void>? _loading;

  static Future<void> ensureLoaded() => _loading ??= _inject().catchError((Object e) {
        _loading = null;
        throw e;
      });

  static Future<void> _inject() {
    if (globalContext.has('Hls')) return Future.value();
    final done = Completer<void>();
    final define = globalContext['define'];
    if (define != null) globalContext['define'] = null;
    void restore() {
      if (define != null) globalContext['define'] = define;
    }

    final script = web.HTMLScriptElement()
      ..src = _src
      ..async = true;
    script.onload = ((web.Event _) {
      restore();
      done.complete();
    }).toJS;
    script.onerror = ((web.Event _) {
      restore();
      script.remove();
      done.completeError(StateError('network error loading $_src'));
    }).toJS;
    web.document.head!.append(script);
    return done.future;
  }
}

extension type HlsConfig._(JSObject _) implements JSObject {
  external factory HlsConfig({
    double startPosition,
    int manifestLoadingTimeOut,
    int fragLoadingTimeOut,
  });
}

extension type HlsSubtitleTrack._(JSObject _) implements JSObject {
  external String get url;
  external String? get name;
  external String? get lang;
}

extension type HlsErrorData._(JSObject _) implements JSObject {
  external bool get fatal;

  external String get type;
  external String get details;
}
