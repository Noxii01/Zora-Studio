import 'dart:async';

import 'package:flutter/foundation.dart';

import '../storage/local_storage.dart';
import 'photo_data.dart';
import 'photo_library_store_io.dart' if (dart.library.js_interop) 'photo_library_store_web.dart' as store;
import 'raw_decoder.dart';

/// One photo auto-saved inside Zora: imported from the gallery,
/// captured as a Live Photo, auto-saved while editing, or exported.
class LibraryPhoto {
  final String id;
  final String name;
  final int created;
  final String kind; // 'import' | 'live' | 'export' | 'edit'
  final Uint8List bytes;
  final List<Uint8List> motion; // live-photo frames (empty for stills)

  /// RAW shooting data when [bytes] is the preview extracted from a RAW file.
  final RawInfo? raw;

  const LibraryPhoto({
    required this.id,
    required this.name,
    required this.created,
    required this.kind,
    required this.bytes,
    this.motion = const [],
    this.raw,
  });

  bool get isLive => motion.length > 1;
  bool get isRaw => raw != null;

  PhotoData get asPhoto => PhotoData(bytes: bytes, name: name, motion: motion, raw: raw);

  bool get isEdited => kind == 'export' || kind == 'edit';

  String get kindLabel => isRaw ? 'RAW' : (isLive ? 'LIVE' : (isEdited ? 'EDITED' : 'IMPORTED'));

  Map<String, dynamic> toMeta() => {
        'id': id,
        'name': name,
        'created': created,
        'kind': kind,
        'frames': motion.length,
        if (raw != null) 'raw': raw!.toJson(),
      };
}

/// Offline, on-device photo library shared by every tool.
///
/// * Metadata index lives in SharedPreferences (localStorage on Web).
/// * Image bytes live in IndexedDB on Web and in app-document files on
///   native, so large photos never hit the 5 MB localStorage quota.
/// * [addBytes] deduplicates identical content and keeps the newest first.
class PhotoLibrary extends ChangeNotifier {
  PhotoLibrary._();
  static final PhotoLibrary instance = PhotoLibrary._();

  static const int maxItems = 48;
  static const String kIndexKey = 'fotografia.photo_library';

  final List<LibraryPhoto> _items = [];
  List<LibraryPhoto> get items => List.unmodifiable(_items);
  int get length => _items.length;

  bool _loaded = false;
  bool get loaded => _loaded;
  Future<void>? _loading;

  Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  /// Re-reads the persistent index and blobs (e.g. after external changes).
  Future<void> reload() async {
    _loaded = false;
    await ensureLoaded();
  }

  Future<void> _load() async {
    final metas = LocalStore.getJsonList(kIndexKey);
    final out = <LibraryPhoto>[];
    for (final m in metas) {
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final bytes = await store.storeGet(id);
      if (bytes == null || bytes.isEmpty) continue;
      final frames = <Uint8List>[];
      final fc = ((m['frames'] as num?)?.toInt() ?? 0).clamp(0, 24);
      for (var i = 0; i < fc; i++) {
        final f = await store.storeGet('${id}_m$i');
        if (f != null && f.isNotEmpty) frames.add(f);
      }
      out.add(LibraryPhoto(
        id: id,
        name: (m['name'] ?? 'Photo').toString(),
        created: (m['created'] as num?)?.toInt() ?? 0,
        kind: (m['kind'] ?? 'import').toString(),
        bytes: bytes,
        motion: frames,
        raw: RawInfo.fromJson(m['raw']),
      ));
    }
    _items
      ..clear()
      ..addAll(out);
    _loaded = true;
    notifyListeners();
  }

  /// Deterministic 64-bit-ish content fingerprint (two 32-bit lanes) used as
  /// the storage id so re-adding the same photo never duplicates it.
  static String _fingerprint(Uint8List bytes, List<Uint8List> motion) {
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    void mix(Uint8List b) {
      for (var i = 0; i < b.length; i++) {
        final v = b[i];
        h1 = ((h1 ^ v) * 0x01000193) & 0xFFFFFFFF;
        h2 = ((h2 + v + 1) * 0x85ebca6b) & 0xFFFFFFFF;
        h2 ^= (h2 >> 13) & 0x7FFFF;
      }
    }

    mix(bytes);
    for (final m in motion) {
      mix(m);
    }
    return '${bytes.length.toRadixString(36)}_${h1.toRadixString(36)}_${h2.toRadixString(36)}';
  }

  Future<LibraryPhoto?> addBytes(
    Uint8List bytes, {
    String name = 'Photo',
    String kind = 'import',
    List<Uint8List> motion = const [],
    RawInfo? raw,
  }) async {
    if (bytes.isEmpty) return null;
    try {
      await ensureLoaded();
      final live = motion.length > 1;
      final id = _fingerprint(bytes, live ? motion : const []);
      final oldIndex = _items.indexWhere((e) => e.id == id);
      if (oldIndex >= 0) _items.removeAt(oldIndex);
      final item = LibraryPhoto(
        id: id,
        name: name.trim().isEmpty ? 'Photo' : name.trim(),
        created: DateTime.now().millisecondsSinceEpoch,
        kind: live ? 'live' : kind,
        bytes: bytes,
        motion: live ? motion : const [],
        raw: live ? null : raw,
      );
      _items.insert(0, item);
      try {
        await store.storePut(id, bytes);
        if (live) {
          for (var i = 0; i < motion.length; i++) {
            await store.storePut('${id}_m$i', motion[i]);
          }
        }
      } catch (_) {}
      while (_items.length > maxItems) {
        final old = _items.removeLast();
        await _deleteBlobs(old);
      }
      await _persist();
      notifyListeners();
      return item;
    } catch (_) {
      return null;
    }
  }

  Future<LibraryPhoto?> addPhoto(PhotoData p, {String kind = 'import', List<Uint8List>? motion}) {
    final frames = motion ?? p.motion;
    return addBytes(p.bytes, name: p.name, kind: frames.length > 1 ? 'live' : kind, motion: frames, raw: p.raw);
  }

  Future<void> remove(String id) async {
    await ensureLoaded();
    final i = _items.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final item = _items.removeAt(i);
    await _deleteBlobs(item);
    await _persist();
    notifyListeners();
  }

  Future<void> clear() async {
    await ensureLoaded();
    for (final it in _items) {
      await _deleteBlobs(it);
    }
    _items.clear();
    await _persist();
    notifyListeners();
  }

  Future<void> _deleteBlobs(LibraryPhoto it) async {
    try {
      await store.storeDelete(it.id);
      for (var i = 0; i < it.motion.length; i++) {
        await store.storeDelete('${it.id}_m$i');
      }
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      await LocalStore.setJsonList(kIndexKey, [for (final it in _items) it.toMeta()]);
    } catch (_) {}
  }
}
