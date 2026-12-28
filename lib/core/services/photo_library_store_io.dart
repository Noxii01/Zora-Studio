import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../storage/local_storage.dart';

/// Native (iOS / Android / desktop) blob store for the in-app photo library.
/// Full-size image bytes live as files in the app documents folder so they
/// never bloat SharedPreferences; if the documents folder is unavailable
/// (e.g. unit tests) it falls back to base64 inside the local key-value store.
const String _kBlobPrefix = 'fotografia.libblob.';

Future<Directory?> _dir() async {
  try {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}fotografia_library');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  } catch (_) {
    return null;
  }
}

File _file(Directory d, String id) => File('${d.path}${Platform.pathSeparator}$id.bin');

Future<void> storePut(String id, Uint8List bytes) async {
  final d = await _dir();
  if (d == null) {
    try {
      await LocalStore.setString('$_kBlobPrefix$id', base64Encode(bytes));
    } catch (_) {}
    return;
  }
  try {
    await _file(d, id).writeAsBytes(bytes, flush: true);
  } catch (_) {}
}

Future<Uint8List?> storeGet(String id) async {
  final d = await _dir();
  if (d == null) {
    final b64 = LocalStore.getString('$_kBlobPrefix$id');
    if (b64 == null || b64.isEmpty) return null;
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }
  try {
    final f = _file(d, id);
    if (!await f.exists()) return null;
    return await f.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> storeDelete(String id) async {
  await LocalStore.remove('$_kBlobPrefix$id');
  final d = await _dir();
  if (d == null) return;
  try {
    final f = _file(d, id);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}
