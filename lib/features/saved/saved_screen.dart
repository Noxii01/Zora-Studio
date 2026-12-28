import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/editing/tone_adjustments.dart';
import '../../../core/services/photo_library.dart';
import '../../../core/state/app_state.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/live_photo_player.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class SavedScreen extends ConsumerStatefulWidget {
  const SavedScreen({super.key});
  @override
  ConsumerState<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends ConsumerState<SavedScreen> {
  List<Map<String, dynamic>> _presets = [];
  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _watermarks = [];
  List<Map<String, dynamic>> _wallFavs = [];

  List<LibraryPhoto> get _photos => PhotoLibrary.instance.items;

  @override
  void initState() {
    super.initState();
    _reload();
    PhotoLibrary.instance.addListener(_onLibraryChanged);
    PhotoLibrary.instance.ensureLoaded();
  }

  @override
  void dispose() {
    PhotoLibrary.instance.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    if (mounted) setState(() {});
  }

  void _reload() {
    setState(() {
      _presets = LocalStore.getJsonList(LocalStore.kCustomPresets);
      _locations = LocalStore.getJsonList(LocalStore.kSavedLocations);
      _watermarks = LocalStore.getJsonList(LocalStore.kSavedWatermarks);
      _wallFavs = LocalStore.getJsonList(LocalStore.kWallFavorites);
    });
  }

  Future<bool> _confirm(String title, String message) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: Text(message, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: AppColors.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    return r ?? false;
  }

  Future<void> _delete(String key, int index, String what) async {
    final ok = await _confirm('Remove $what?', 'This only deletes the saved item from this device. It cannot be undone.');
    if (!ok) return;
    await LocalStore.removeAt(key, index);
    if (mounted) {
      _reload();
      showToast(context, 'Removed $what');
    }
  }

  Future<void> _resetAll() async {
    final ok = await _confirm(
      'Clear all saved data?',
      'Custom presets, My Photos, saved locations, watermarks and wall-art favourites will be erased from this device.',
    );
    if (!ok) return;
    for (final k in [LocalStore.kCustomPresets, LocalStore.kSavedLocations, LocalStore.kSavedWatermarks, LocalStore.kWallFavorites]) {
      await LocalStore.setJsonList(k, []);
    }
    await PhotoLibrary.instance.clear();
    if (mounted) {
      _reload();
      showToast(context, 'All saved data cleared');
    }
  }

  Future<void> _deletePhoto(LibraryPhoto p) async {
    final ok = await _confirm('Remove photo?', '“${p.name}” will be removed from My Photos on this device. Exports already saved to your gallery or downloads are not affected.');
    if (!ok) return;
    await PhotoLibrary.instance.remove(p.id);
    if (mounted) showToast(context, 'Removed photo from My Photos');
  }

  void _openPhotoInPro(LibraryPhoto p) {
    ref.read(appStateProvider.notifier).handoffPhotoToProEditor(p.asPhoto);
    context.push('/tool/pro_tone');
  }

  Future<void> _showLivePhoto(LibraryPhoto p) async {
    await showDialog<void>(
      context: context,
      builder: (dctx) => Dialog(
        backgroundColor: AppColors.card,
        insetPadding: const EdgeInsets.all(18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: LivePhotoPlayer(still: p.bytes, motion: p.motion, autoPlay: true, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const TinyTag('LIVE PHOTO', color: AppColors.cyan, icon: Icons.motion_photos_on_rounded),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(p.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text('Tap the photo to replay or pause the captured moment. Editing tools use its key still.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: GhostButton(label: 'Close', small: true, onPressed: () => Navigator.of(dctx).pop()),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PrimaryButton(
                        label: 'Edit still',
                        icon: Icons.tune_rounded,
                        color: AppColors.cyan,
                        small: true,
                        onPressed: () {
                          Navigator.of(dctx).pop();
                          _openPhotoInPro(p);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _applyPreset(Map<String, dynamic> item) {
    final name = (item['name'] ?? 'Custom Preset').toString();
    final adj = ToneAdjustments.fromJson(
      item['adj'] is Map ? Map<String, dynamic>.from(item['adj'] as Map) : null,
    );
    ref.read(appStateProvider.notifier).handoffToProEditor(adj, name, 1.0);
    context.push('/tool/pro_tone');
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos;
    final totalSaved = _presets.length + _locations.length + _watermarks.length + _wallFavs.length + photos.length;
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, 18, pad, 32),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.cyan.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.cyan.withValues(alpha: 0.35)),
                  ),
                  child: const Icon(Icons.bookmarks_rounded, color: AppColors.cyan, size: 21),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('YOUR LIBRARY · ON THIS DEVICE',
                          style: TextStyle(fontSize: 10, letterSpacing: 2.2, color: AppColors.cyan, fontWeight: FontWeight.w800)),
                      SizedBox(height: 2),
                      Text('Saved & Presets',
                          style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.1)),
                    ],
                  ),
                ),
                const Padding(padding: EdgeInsets.only(top: 4), child: FreeBadge(compact: true)),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'Your custom looks, My Photos library, favourite locations, watermarks and wall-art picks live only on this device. No account, no cloud, no tracking.',
              style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.45),
            ),
            const SizedBox(height: 14),
            _promiseCard(),
            const SizedBox(height: 16),

            // ---------------- My Photos (auto-saved library)
            _SectionTitle(label: 'My Photos', count: photos.length, icon: Icons.photo_library_outlined, accent: AppColors.green),
            if (photos.isEmpty)
              _empty('No photos saved yet', 'Every photo you import, capture as a Live Photo or export from any tool is saved here automatically. Tap “Library” in any editing tool to reuse it — no re-uploading.')
            else ...[
              LayoutBuilder(builder: (context, c) => _photoGrid(c.maxWidth, photos)),
              const SizedBox(height: 6),
              const Text(
                'Tap a photo to edit it in Pro Tone Editor. Live Photos play their captured moment first. Every tool’s “Library” button can pick these photos again.',
                style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
              ),
            ],
            const SizedBox(height: 16),

            // ---------------- Custom presets
            _SectionTitle(label: 'Custom Presets', count: _presets.length, icon: Icons.palette_outlined, accent: AppColors.amber),
            if (_presets.isEmpty)
              _empty('No custom presets yet', 'Open Pro Tone Editor, dial in your look, then tap “Save Preset”. Your look will appear here and can be applied with one tap.')
            else
              for (var i = 0; i < _presets.length; i++) _presetTile(_presets[i], i),
            const SizedBox(height: 16),

            // ---------------- Saved locations
            _SectionTitle(label: 'Saved Shooting Locations', count: _locations.length, icon: Icons.place_outlined, accent: AppColors.cyan),
            if (_locations.isEmpty)
              _empty('No saved locations', 'In Shot Planner, Sun Tracker, Moon Tracker or any sky tool, tap the bookmark icon next to a location to save it for quick recall.')
            else
              for (var i = 0; i < _locations.length; i++) _locationTile(_locations[i], i),
            const SizedBox(height: 16),

            // ---------------- Saved watermarks
            _SectionTitle(label: 'Watermark Templates', count: _watermarks.length, icon: Icons.branding_watermark_outlined, accent: AppColors.violet),
            if (_watermarks.isEmpty)
              _empty('No watermark templates', 'Create text or logo watermarks in Watermark Studio and save them for batch exports.')
            else
              for (var i = 0; i < _watermarks.length; i++) _watermarkTile(_watermarks[i], i),
            const SizedBox(height: 16),

            // ---------------- Wall art favourites
            _SectionTitle(label: 'Wall Art Favourites', count: _wallFavs.length, icon: Icons.favorite_outline_rounded, accent: AppColors.pink),
            if (_wallFavs.isEmpty)
              _empty('No wall-art favourites', 'Heart your favourite frame and room combinations in Wall Art & Frames to compare them later.')
            else
              for (var i = 0; i < _wallFavs.length; i++) _wallFavTile(_wallFavs[i], i),
            const SizedBox(height: 16),

            // ---------------- Guide
            _guideCard(),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: GhostButton(
                label: 'Clear all saved data ($totalSaved items)',
                icon: Icons.delete_sweep_outlined,
                color: AppColors.red,
                onPressed: totalSaved == 0 ? null : _resetAll,
              ),
            ),
          ],
        );
      }),
    );
  }

  // ------------------------------------------------------------------ photos
  Widget _photoGrid(double width, List<LibraryPhoto> photos) {
    final cols = width >= 860 ? 6 : (width >= 620 ? 5 : (width >= 440 ? 4 : 3));
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 0.78,
      ),
      itemCount: photos.length,
      itemBuilder: (context, i) => _photoTile(photos[i]),
    );
  }

  Widget _photoTile(LibraryPhoto p) {
    final chipColor = p.isLive ? AppColors.cyan : (p.isEdited ? AppColors.amber : AppColors.green);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => p.isLive ? _showLivePhoto(p) : _openPhotoInPro(p),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: PhotoView(bytes: p.bytes, fit: BoxFit.cover),
                ),
                Positioned(
                  left: 5,
                  top: 5,
                  child: TinyTag(
                    p.kindLabel,
                    color: chipColor,
                    icon: p.isLive ? Icons.motion_photos_on_rounded : null,
                  ),
                ),
                if (p.isLive)
                  Center(
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: const Color(0x9905070A),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white38),
                      ),
                      child: const Icon(Icons.play_arrow_rounded, size: 19, color: Colors.white),
                    ),
                  ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: Material(
                    color: const Color(0x9905070A),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _deletePhoto(p),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.close_rounded, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ promise
  Widget _promiseCard() {
    const promises = [
      (Icons.money_off_rounded, 'No subscriptions'),
      (Icons.lock_open_rounded, 'No paywalls'),
      (Icons.person_off_outlined, 'No accounts'),
      (Icons.block_rounded, 'No ads or tracking'),
      (Icons.wifi_off_rounded, 'Works offline'),
      (Icons.high_quality_outlined, 'Exports up to 4K'),
    ];
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF10261E), Color(0xFF12161D), Color(0xFF141A22)],
        ),
        border: Border.all(color: AppColors.green.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_rounded, color: AppColors.green, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('The Zora Promise',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
              ),
              TinyTag('100% FREE FOREVER', color: AppColors.green),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Every tool and every export is unlocked for everyone. We never charge, gate, advertise or sell your data — and your photos never leave your device.',
            style: TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.45),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in promises)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(p.$1, size: 12, color: AppColors.green),
                      const SizedBox(width: 5),
                      Text(p.$2, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ tiles
  Widget _presetTile(Map<String, dynamic> item, int i) {
    final name = (item['name'] ?? 'Custom Preset').toString();
    final adj = item['adj'] is Map ? item['adj'] as Map : const {};
    final tags = <String>[];
    if (adj['exposure'] is num && (adj['exposure'] as num) != 0) tags.add('Exp ${(adj['exposure'] as num) > 0 ? '+' : ''}${(adj['exposure'] as num).toStringAsFixed(1)}');
    if (adj['temp'] is num && (adj['temp'] as num) != 0) tags.add('Temp ${(adj['temp'] as num).round()}');
    if (adj['vibrance'] is num && (adj['vibrance'] as num) != 0) tags.add('Vib ${(adj['vibrance'] as num).round()}');
    if (adj['contrast'] is num && (adj['contrast'] as num) != 0) tags.add('Con ${(adj['contrast'] as num).round()}');
    if (adj['saturation'] is num && (adj['saturation'] as num) == -100) tags.add('B&W');
    if (adj['curve'] is List && (adj['curve'] as List).isNotEmpty) tags.add('Curve');
    if (adj['hsl'] is List && (adj['hsl'] as List).any((v) => v is num && v != 0)) tags.add('HSL');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
              child: const Icon(Icons.auto_fix_high_rounded, color: AppColors.amber, size: 19),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(tags.isEmpty ? 'Neutral look' : tags.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                ],
              ),
            ),
            GhostButton(label: 'Apply', small: true, color: AppColors.amber, onPressed: () => _applyPreset(item)),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Delete preset',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.muted),
              onPressed: () => _delete(LocalStore.kCustomPresets, i, 'preset'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _locationTile(Map<String, dynamic> item, int i) {
    final name = (item['name'] ?? 'Location').toString();
    final lat = (item['lat'] as num?)?.toDouble() ?? 0;
    final lng = (item['lng'] as num?)?.toDouble() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: AppColors.cyan.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
              child: const Icon(Icons.location_on_rounded, color: AppColors.cyan, size: 19),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${lat.toStringAsFixed(4)}°, ${lng.toStringAsFixed(4)}°',
                      style: const TextStyle(fontSize: 10.5, color: AppColors.muted, fontFeatures: [FontFeature.tabularFigures()])),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete location',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.muted),
              onPressed: () => _delete(LocalStore.kSavedLocations, i, 'location'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _watermarkTile(Map<String, dynamic> item, int i) {
    final name = (item['name'] ?? 'Watermark').toString();
    final text = (item['text'] ?? '').toString();
    final style = (item['style'] ?? 'text').toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: AppColors.violet.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
              child: Icon(style == 'logo' ? Icons.image_outlined : Icons.text_fields_rounded, color: AppColors.violet, size: 19),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(style == 'logo' ? 'Logo overlay template' : 'Text: $text',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete watermark',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.muted),
              onPressed: () => _delete(LocalStore.kSavedWatermarks, i, 'watermark'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wallFavTile(Map<String, dynamic> item, int i) {
    final name = (item['name'] ?? 'Wall Art').toString();
    final sub = (item['sub'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: AppColors.pink.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
              child: const Icon(Icons.favorite_rounded, color: AppColors.pink, size: 19),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete favourite',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.muted),
              onPressed: () => _delete(LocalStore.kWallFavorites, i, 'favourite'),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ guide
  Widget _guideCard() {
    const steps = [
      (Icons.photo_library_outlined, 'Start with a photo', 'Every editing tool opens with a bundled high-res sample. Tap “Sample” to cycle, or “Pick Photo” to load one from your gallery.'),
      (Icons.tune_rounded, 'Adjust in Pro Tone', 'Sliders, a custom tone curve, 8-channel HSL and 49 presets. Changes are non-destructive in the preview; export when you are happy.'),
      (Icons.download_rounded, 'Export in 1080p, 2K or 4K', 'Choose the resolution pill and tap Export. On phones the file is saved to Photos; on the web it downloads straight to your device.'),
      (Icons.explore_rounded, 'Plan your next shoot', 'Use the Planning tab for golden hour, the Milky Way core, star exposure rules, depth of field and AR sky views.'),
      (Icons.bookmark_added_outlined, 'Save what you love', 'Save custom presets, locations, watermarks and wall-art favourites here. Everything stays on this device.'),
    ];
    return SectionCard(
      title: 'How Zora works',
      icon: Icons.menu_book_outlined,
      subtitle: 'Five quick steps · no account needed',
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(9)),
                    child: Icon(steps[i].$1, size: 16, color: AppColors.amber),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${i + 1}. ${steps[i].$2}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(steps[i].$3, style: const TextStyle(fontSize: 11, color: AppColors.muted, height: 1.4)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const InfoBanner(
            'Zora is built offline-first: 34 tools, 49 presets and all calculations run locally. No servers, no analytics, no sign-in.',
            color: AppColors.green,
            icon: Icons.lock_outline_rounded,
          ),
        ],
      ),
    );
  }

  Widget _empty(String title, String hint) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(hint, style: const TextStyle(fontSize: 11.2, color: AppColors.muted, height: 1.4)),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String label;
  final int count;
  final IconData icon;
  final Color accent;
  const _SectionTitle({required this.label, required this.count, required this.icon, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 15, color: accent),
          const SizedBox(width: 7),
          Text(label.toUpperCase(),
              style: const TextStyle(fontSize: 10.5, letterSpacing: 1.3, color: AppColors.muted, fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
            child: Text('$count', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: accent)),
          ),
        ],
      ),
    );
  }
}
