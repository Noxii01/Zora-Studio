import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Web blob store for the in-app photo library: IndexedDB (large quota,
/// survives reloads, never leaves the device and needs no network).
const String _dbName = 'fotografia_library';
const String _storeName = 'blobs';

Future<web.IDBDatabase>? _dbFuture;

Future<web.IDBDatabase> _open() {
  final c = Completer<web.IDBDatabase>();
  final req = web.window.indexedDB.open(_dbName, 1);
  req.onupgradeneeded = ((web.Event e) {
    final db = req.result as web.IDBDatabase;
    if (!db.objectStoreNames.contains(_storeName)) {
      db.createObjectStore(_storeName);
    }
  }).toJS;
  req.onsuccess = ((web.Event e) {
    if (!c.isCompleted) c.complete(req.result as web.IDBDatabase);
  }).toJS;
  req.onerror = ((web.Event e) {
    if (!c.isCompleted) c.completeError(StateError('IndexedDB open failed'));
  }).toJS;
  req.onblocked = ((web.Event e) {
    if (!c.isCompleted) c.completeError(StateError('IndexedDB blocked'));
  }).toJS;
  return c.future;
}

Future<web.IDBDatabase> _db() async {
  final f = _dbFuture ??= _open();
  try {
    return await f;
  } catch (_) {
    _dbFuture = null;
    rethrow;
  }
}

Future<JSAny?> _result(web.IDBRequest req) {
  final c = Completer<JSAny?>();
  req.onsuccess = ((web.Event e) {
    if (!c.isCompleted) c.complete(req.result);
  }).toJS;
  req.onerror = ((web.Event e) {
    if (!c.isCompleted) c.complete(null);
  }).toJS;
  return c.future;
}

Future<void> storePut(String id, Uint8List bytes) async {
  try {
    final db = await _db();
    final tx = db.transaction(_storeName.toJS, 'readwrite');
    await _result(tx.objectStore(_storeName).put(bytes.toJS, id.toJS));
  } catch (_) {}
}

Future<Uint8List?> storeGet(String id) async {
  try {
    final db = await _db();
    final tx = db.transaction(_storeName.toJS, 'readonly');
    final res = await _result(tx.objectStore(_storeName).get(id.toJS));
    if (res == null) return null;
    if (res.isA<JSUint8Array>()) {
      return (res as JSUint8Array).toDart;
    }
    if (res.isA<JSArrayBuffer>()) {
      return (res as JSArrayBuffer).toDart.asUint8List();
    }
    return null;
  } catch (_) {
    return null;
  }
}

Future<void> storeDelete(String id) async {
  try {
    final db = await _db();
    final tx = db.transaction(_storeName.toJS, 'readwrite');
    await _result(tx.objectStore(_storeName).delete(id.toJS));
  } catch (_) {}
}
