import '../../core/editing/tone_adjustments.dart';
import '../../core/storage/local_storage.dart';
import 'pc_live_timeline.dart';
import 'pc_models.dart';

/// One photo inside a saved / auto-saved desktop project. [ref] is the stable
/// catalog id (`sample-3`, `lib-<libraryId>`) so the photo itself never has to
/// be duplicated — only the non-destructive adjustments are stored.
class PcProjectPhoto {
  final String ref;
  final String name;
  final ToneAdjustments adj;
  final PcAppliedPreset? preset;

  /// Star rating 0..5 and pick/reject flag (`''`, `'pick'`, `'reject'`).
  /// Both are pure metadata and never touch the pixels of the original file.
  final int rating;
  final String flag;

  /// Edited Live Photo timeline (trim, order, frame timing, cover frame).
  /// Null when the photo has no timeline or it is still at its defaults.
  final PcLiveTimeline? timeline;

  const PcProjectPhoto({
    required this.ref,
    required this.name,
    required this.adj,
    this.preset,
    this.rating = 0,
    this.flag = '',
    this.timeline,
  });

  Map<String, dynamic> toJson() => {
        'ref': ref,
        'name': name,
        'adj': adj.toJson(),
        if (rating > 0) 'rating': rating,
        if (flag.isNotEmpty) 'flag': flag,
        if (timeline != null && !timeline!.isDefault) 'timeline': timeline!.toJson(),
        if (preset != null)
          'preset': {
            'name': preset!.name,
            'base': preset!.base.toJson(),
            'amount': preset!.amount,
            'custom': preset!.custom,
          },
      };

  static PcProjectPhoto? fromJson(Map<String, dynamic> m) {
    final ref = m['ref']?.toString() ?? '';
    if (ref.isEmpty) return null;
    try {
      final adjRaw = m['adj'];
      final adj = adjRaw is Map
          ? ToneAdjustments.fromJson(Map<String, dynamic>.from(adjRaw))
          : ToneAdjustments.identity;
      PcAppliedPreset? preset;
      final pRaw = m['preset'];
      if (pRaw is Map) {
        final pm = Map<String, dynamic>.from(pRaw);
        final baseRaw = pm['base'];
        final base = baseRaw is Map
            ? ToneAdjustments.fromJson(Map<String, dynamic>.from(baseRaw))
            : adj;
        final nm = pm['name']?.toString() ?? '';
        if (nm.isNotEmpty) {
          preset = PcAppliedPreset(
            name: nm,
            base: base,
            amount: ((pm['amount'] as num?)?.toDouble() ?? 100).clamp(10, 100).toDouble(),
            custom: pm['custom'] == true,
          );
        }
      }
      final flagRaw = m['flag']?.toString() ?? '';
      PcLiveTimeline? timeline;
      final tlRaw = m['timeline'];
      if (tlRaw is Map) {
        final tl = PcLiveTimeline.fromJson(Map<String, dynamic>.from(tlRaw));
        if (tl.frames.isNotEmpty) timeline = tl;
      }
      return PcProjectPhoto(
        ref: ref,
        name: m['name']?.toString() ?? 'Photo',
        adj: adj,
        preset: preset,
        rating: ((m['rating'] as num?)?.toInt() ?? 0).clamp(0, 5),
        flag: flagRaw == 'pick' || flagRaw == 'reject' ? flagRaw : '',
        timeline: timeline,
      );
    } catch (_) {
      return null;
    }
  }
}

/// A work-in-progress (or explicitly saved) project shown in the start
/// screen's "Drafts" section. Everything lives in local storage only.
class PcProjectDraft {
  final String id;
  final String name;
  final int updated;
  final String? activeRef;
  final List<PcProjectPhoto> photos;

  /// True when the user explicitly saved the project (File → Save Project or
  /// "Save & close"); false for an auto-saved / handed-off draft.
  final bool saved;

  /// Whether the bundled sample photos / built-in preset groups are shown in
  /// this project. My Photos and My Presets are always available; legacy
  /// drafts default both to true.
  final bool showSamples;
  final bool showBuiltInPresets;

  /// True for a sample-only session opened by clicking a bundled sample on
  /// the start screen: the catalog lists only sample photos and every preset
  /// (built-in + My Presets) is available regardless of the project toggles.
  final bool sampleOnly;

  /// The "Live Photo" switch from the New Project dialog (checked by default).
  /// When false, the motion timeline is hidden even for a captured live photo.
  final bool livePhoto;

  const PcProjectDraft({
    required this.id,
    required this.name,
    required this.updated,
    this.activeRef,
    required this.photos,
    this.saved = false,
    this.showSamples = true,
    this.showBuiltInPresets = true,
    this.sampleOnly = false,
    this.livePhoto = true,
  });

  int get editedCount => photos.length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'updated': updated,
        if (activeRef != null) 'activeRef': activeRef,
        'saved': saved,
        'showSamples': showSamples,
        'showBuiltInPresets': showBuiltInPresets,
        if (sampleOnly) 'sampleOnly': true,
        'livePhoto': livePhoto,
        'photos': [for (final p in photos) p.toJson()],
      };

  static PcProjectDraft? fromJson(Map<String, dynamic> m) {
    final id = m['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final rawPhotos = m['photos'];
    final photos = <PcProjectPhoto>[];
    if (rawPhotos is List) {
      for (final raw in rawPhotos) {
        if (raw is Map) {
          final p = PcProjectPhoto.fromJson(Map<String, dynamic>.from(raw));
          if (p != null) photos.add(p);
        }
      }
    }
    if (photos.isEmpty) return null;
    return PcProjectDraft(
      id: id,
      name: (m['name']?.toString() ?? '').trim().isEmpty ? 'Project' : m['name'].toString(),
      updated: (m['updated'] as num?)?.toInt() ?? 0,
      activeRef: m['activeRef']?.toString(),
      photos: photos,
      saved: m['saved'] == true,
      showSamples: m['showSamples'] is bool ? m['showSamples'] as bool : true,
      showBuiltInPresets: m['showBuiltInPresets'] is bool ? m['showBuiltInPresets'] as bool : true,
      sampleOnly: m['sampleOnly'] == true,
      livePhoto: m['livePhoto'] is bool ? m['livePhoto'] as bool : true,
    );
  }
}

/// Local persistence for the start screen's drafts / projects.
class PcProjectStore {
  PcProjectStore._();
  static const String storeKey = 'zora.projects';
  static const int maxProjects = 12;

  static List<PcProjectDraft> load() {
    final out = <PcProjectDraft>[];
    for (final m in LocalStore.getJsonList(storeKey)) {
      final d = PcProjectDraft.fromJson(m);
      if (d != null) out.add(d);
    }
    out.sort((a, b) => b.updated.compareTo(a.updated));
    return out;
  }

  static Future<void> saveAll(List<PcProjectDraft> drafts) async {
    final sorted = [...drafts]..sort((a, b) => b.updated.compareTo(a.updated));
    await LocalStore.setJsonList(
      storeKey,
      [for (final d in sorted.take(maxProjects)) d.toJson()],
    );
  }

  static Future<void> upsert(PcProjectDraft draft) async {
    final list = load()..removeWhere((d) => d.id == draft.id);
    list.insert(0, draft);
    await saveAll(list);
  }

  static Future<void> remove(String id) async {
    final list = load()..removeWhere((d) => d.id == id);
    await saveAll(list);
  }

  static Future<void> clear() async {
    await LocalStore.setJsonList(storeKey, []);
  }
}
