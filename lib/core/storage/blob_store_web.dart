import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _store = 'blobs';
Future<web.IDBDatabase>? _db;

Future<web.IDBDatabase> _open() => _db ??= () {
      final done = Completer<web.IDBDatabase>();
      final req = web.window.indexedDB.open('zerk_play', 1);
      req.onupgradeneeded = ((web.Event _) => (req.result! as web.IDBDatabase).createObjectStore(_store)).toJS;
      req.onsuccess = ((web.Event _) => done.complete(req.result! as web.IDBDatabase)).toJS;
      req.onerror = ((web.Event _) => done.completeError(StateError('IndexedDB: ${req.error?.message}'))).toJS;
      return done.future;
    }();

Future<JSAny?> _run(web.IDBRequest Function(web.IDBObjectStore store) action, {bool write = false}) async {
  final db = await _open();
  final store = db.transaction(_store.toJS, write ? 'readwrite' : 'readonly').objectStore(_store);
  final req = action(store);
  final done = Completer<JSAny?>();
  req.onsuccess = ((web.Event _) => done.complete(req.result)).toJS;
  req.onerror = ((web.Event _) => done.completeError(StateError('IndexedDB: ${req.error?.message}'))).toJS;
  return done.future;
}

Future<String?> readBlob(String name) async {
  final v = await _run((s) => s.get(name.toJS));
  return v.isA<JSString>() ? (v! as JSString).toDart : null;
}

Future<void> writeBlob(String name, String text) => _run((s) => s.put(text.toJS, name.toJS), write: true);

Future<void> deleteBlob(String name) => _run((s) => s.delete(name.toJS), write: true);
