import 'dart:js_interop';

import 'package:web/web.dart' as web;

web.HTMLElement el(String tag, {String? cls, String? text, List<web.Node?> children = const []}) {
  final e = web.document.createElement(tag) as web.HTMLElement;
  if (cls != null) e.className = cls;
  if (text != null) e.textContent = text;
  for (final c in children) {
    if (c != null) e.appendChild(c);
  }
  return e;
}

web.HTMLElement div(String cls, [List<web.Node?> children = const []]) => el('div', cls: cls, children: children);

web.HTMLElement span(String cls, String text) => el('span', cls: cls, text: text);

web.HTMLImageElement img(Uri url, {String cls = '', void Function()? onError}) {
  final e = web.document.createElement('img') as web.HTMLImageElement
    ..className = cls
    ..alt = ''
    ..decoding = 'async';
  if (onError != null) e.onerror = ((web.Event _) => onError()).toJS;
  e.src = url.toString();
  return e;
}

extension Dom on web.HTMLElement {
  void toggle(String cls, bool on) {
    if (on) {
      classList.add(cls);
    } else {
      classList.remove(cls);
    }
  }

  void px(String property, num value) => style.setProperty(property, '${value}px');

  void moveTo(num x, num y) => style.setProperty('transform', 'translate3d(${x}px, ${y}px, 0)');

  void hide(bool hidden) {
    if (hidden) {
      setAttribute('hidden', '');
    } else {
      removeAttribute('hidden');
    }
  }

  void clear() {
    while (firstChild != null) {
      removeChild(firstChild!);
    }
  }
}
