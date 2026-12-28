import 'package:exif/exif.dart';
import 'package:flutter/material.dart';

import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class ExifCardTool extends StatefulWidget {
  const ExifCardTool({super.key});
  @override
  State<ExifCardTool> createState() => _ExifCardToolState();
}

class _ExifCardToolState extends State<ExifCardTool> {
  final GlobalKey _captureKey = GlobalKey();
  final _cCamera = TextEditingController();
  final _cLens = TextEditingController();
  final _cFocal = TextEditingController();
  final _cAperture = TextEditingController();
  final _cShutter = TextEditingController();
  final _cIso = TextEditingController();
  final _cDate = TextEditingController();
  final _cPlace = TextEditingController();
  final _cCaption = TextEditingController();

  PhotoData _photo = SamplePhotos.primary;
  String _style = 'Dark Glass';
  bool _exifFound = false;
  bool _loading = false;

  static const _styles = ['Dark Glass', 'Minimal White', 'Film Border', 'Editorial Warm'];

  @override
  void initState() {
    super.initState();
    _loadExif(_photo);
  }

  @override
  void dispose() {
    for (final c in [_cCamera, _cLens, _cFocal, _cAperture, _cShutter, _cIso, _cDate, _cPlace, _cCaption]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadExif(PhotoData p) async {
    setState(() {
      _photo = p;
      _loading = true;
    });
    String camera = '', lens = '', focal = '', aperture = '', shutter = '', iso = '', date = '';
    var found = false;
    try {
      final tags = await readExifFromBytes(p.bytes);
      String g(String key) {
        final t = tags[key];
        if (t == null) return '';
        final s = t.printable.trim();
        return s == 'N/A' ? '' : s;
      }

      final make = g('Image Make'), model = g('Image Model');
      camera = [make, model].where((e) => e.isNotEmpty).toSet().join(' ').trim();
      if (camera.toLowerCase().startsWith(model.toLowerCase()) && model.isNotEmpty) camera = model;
      lens = g('EXIF LensModel');
      focal = g('EXIF FocalLength').replaceAll(' ', '');
      aperture = g('EXIF FNumber').replaceAll(' ', '');
      final exp = g('EXIF ExposureTime').replaceAll(' ', '');
      shutter = exp;
      iso = g('EXIF ISOSpeedRatings').split(RegExp(r'[,\s]+')).firstWhere((e) => e.isNotEmpty, orElse: () => '');
      date = g('EXIF DateTimeOriginal');
      if (date.isEmpty) date = g('Image DateTime');
      found = tags.isNotEmpty && [camera, lens, focal, aperture, shutter, iso, date].any((e) => e.isNotEmpty);
    } catch (_) {
      found = false;
    }
    if (!mounted) return;
    setState(() {
      _exifFound = found;
      _loading = false;
      _cCamera.text = camera;
      _cLens.text = lens;
      _cFocal.text = focal;
      _cAperture.text = aperture;
      _cShutter.text = shutter;
      _cIso.text = iso;
      _cDate.text = date;
    });
  }

  String _t(TextEditingController c, String fallback) {
    final v = c.text.trim();
    return v.isEmpty ? fallback : v;
  }

  @override
  Widget build(BuildContext context) {
    final d = {
      'camera': _t(_cCamera, 'Fujifilm X-T5'),
      'lens': _t(_cLens, 'XF 23mm f/1.4 R LM WR'),
      'focal': _t(_cFocal, '23mm'),
      'aperture': _t(_cAperture, 'f/2.8'),
      'shutter': _t(_cShutter, '1/250s'),
      'iso': _t(_cIso, 'ISO 160'),
      'date': _t(_cDate, '16 Dec 2026'),
      'place': _t(_cPlace, 'Lago di Braies, Dolomites'),
      'caption': _t(_cCaption, 'First light over still water'),
    };
    return ToolScaffold(
      title: 'EXIF Card Studio',
      subtitle: 'Turn camera metadata into shareable photo cards',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegPills<String>(
            options: _styles,
            selected: _style,
            accent: AppColors.amber,
            onSelected: (s) => setState(() => _style = s),
          ),
          const SizedBox(height: 4),
          PreviewFrame(
            child: RepaintBoundary(
              key: _captureKey,
              child: _card(d),
            ),
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: _loadExif),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: LinearProgressIndicator(minHeight: 2, color: AppColors.amber, backgroundColor: AppColors.border),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InfoBanner(
                _exifFound
                    ? 'EXIF metadata read from this photo and filled in below. Everything is parsed on-device — location tags are never uploaded.'
                    : 'No camera EXIF was found in this photo (samples have none). The card uses style defaults — edit any field below to match your shot.',
                color: _exifFound ? AppColors.green : AppColors.amber,
                icon: _exifFound ? Icons.verified_outlined : Icons.info_outline_rounded,
              ),
            ),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('CARD DETAILS · overrides EXIF',
                    style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: AppField(label: 'Camera', hint: 'Fujifilm X-T5', controller: _cCamera, onChanged: (_) => setState(() {}))),
                  const SizedBox(width: 8),
                  Expanded(child: AppField(label: 'Lens', hint: 'XF 23mm f/1.4 R', controller: _cLens, onChanged: (_) => setState(() {}))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: AppField(label: 'Focal length', hint: '23mm', controller: _cFocal, onChanged: (_) => setState(() {}))),
                  const SizedBox(width: 8),
                  Expanded(child: AppField(label: 'Aperture', hint: 'f/2.8', controller: _cAperture, onChanged: (_) => setState(() {}))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: AppField(label: 'Shutter', hint: '1/250s', controller: _cShutter, onChanged: (_) => setState(() {}))),
                  const SizedBox(width: 8),
                  Expanded(child: AppField(label: 'ISO', hint: 'ISO 160', controller: _cIso, onChanged: (_) => setState(() {}))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: AppField(label: 'Date', hint: '16 Dec 2026', controller: _cDate, onChanged: (_) => setState(() {}))),
                  const SizedBox(width: 8),
                  Expanded(child: AppField(label: 'Location', hint: 'Dolomites, Italy', controller: _cPlace, onChanged: (_) => setState(() {}))),
                ]),
                const SizedBox(height: 8),
                AppField(label: 'Caption', hint: 'First light over still water', controller: _cCaption, onChanged: (_) => setState(() {})),
                const SizedBox(height: 8),
                GhostButton(
                  label: 'Reset overrides to EXIF',
                  icon: Icons.restart_alt_rounded,
                  small: true,
                  color: AppColors.cyan,
                  onPressed: () => _loadExif(_photo),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: 'Export card',
            subtitle: 'Share-ready PNG at 1080p, 2K or 4K',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_exif_${_style.toLowerCase().replaceAll(' ', '_')}',
              saveLabel: 'Export EXIF Card',
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Four editorial card styles are unlocked: Dark Glass, Minimal White, Film Border and Editorial Warm. Your camera, lens and exposure settings are read straight from the file and never leave the device.',
            color: AppColors.amber,
            icon: Icons.photo_camera_back_outlined,
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ styles
  Widget _card(Map<String, String> d) {
    switch (_style) {
      case 'Minimal White':
        return _minimalWhite(d);
      case 'Film Border':
        return _filmBorder(d);
      case 'Editorial Warm':
        return _editorial(d);
      default:
        return _darkGlass(d);
    }
  }

  Widget _photoView({double aspect = 4 / 3}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: AspectRatio(aspectRatio: aspect, child: PhotoView(bytes: _photo.bytes, fit: BoxFit.cover)),
    );
  }

  Widget _darkGlass(Map<String, String> d) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A1F28), Color(0xFF0C0F14), Color(0xFF12181F)],
        ),
        border: Border.all(color: const Color(0xFF2A323E)),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(11), child: _photoView()),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
                child: const Icon(Icons.camera_rounded, size: 15, color: AppColors.amber),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d['camera']!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.text, letterSpacing: -0.2)),
                    const SizedBox(height: 1),
                    Text(d['lens']!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.amber.withValues(alpha: 0.4))),
                child: const Text('EXIF', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: AppColors.amber, letterSpacing: 1)),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 10),
          Row(
            children: [
              _glassStat('FOCAL', d['focal']!),
              _glassStat('APERTURE', d['aperture']!),
              _glassStat('SHUTTER', d['shutter']!),
              _glassStat('ISO', d['iso']!),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              const Icon(Icons.place_outlined, size: 11, color: AppColors.amber),
              const SizedBox(width: 4),
              Expanded(
                child: Text('${d['place']}  ·  ${d['date']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w500)),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text('“${d['caption']}”', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AppColors.text, fontStyle: FontStyle.italic, height: 1.3)),
        ],
      ),
    );
  }

  Widget _glassStat(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 7.5, letterSpacing: 1.1, color: AppColors.muted, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.text)),
        ],
      ),
    );
  }

  Widget _minimalWhite(Map<String, String> d) {
    const ink = Color(0xFF141414);
    const grey = Color(0xFF7A7A7A);
    return Container(
      color: const Color(0xFFFFFFFF),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _photoView(aspect: 3 / 2),
          const SizedBox(height: 14),
          Text('PHOTOGRAPHED WITH', style: TextStyle(fontSize: 8, letterSpacing: 2.4, color: grey.withValues(alpha: 0.9), fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(d['camera']!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w300, color: ink, letterSpacing: 0.4)),
          const SizedBox(height: 2),
          Text(d['lens']!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: grey, fontWeight: FontWeight.w400)),
          const SizedBox(height: 13),
          Container(height: 1, color: const Color(0xFFE5E5E5)),
          const SizedBox(height: 11),
          Row(
            children: [
              for (final kv in [['FOCAL', d['focal']!], ['APERTURE', d['aperture']!], ['SHUTTER', d['shutter']!], ['ISO', d['iso']!]])
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(kv[0], style: const TextStyle(fontSize: 7.5, letterSpacing: 1.3, color: grey, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(kv[1], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ink)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text('${d['place']} — ${d['date']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: grey, letterSpacing: 0.3)),
              ),
              Container(width: 26, height: 2, color: ink),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filmBorder(Map<String, String> d) {
    const film = Color(0xFF0C0B0A);
    const orange = Color(0xFFF59E0B);
    return Container(
      color: film,
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _photoView(aspect: 3 / 2),
              ),
              const Positioned(left: 0, top: 0, bottom: 0, width: 9, child: _Sprockets()),
              const Positioned(right: 0, top: 0, bottom: 0, width: 9, child: _Sprockets()),
            ],
          ),
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Text('▸ 35  ${d['focal']}  ${d['aperture']}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: orange, letterSpacing: 0.6)),
                const Spacer(),
                Text('${d['shutter']}  ${d['iso']}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: orange, letterSpacing: 0.6)),
                const Spacer(),
                const Text('▸ 36A', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: orange, letterSpacing: 0.6)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('${d['camera']} · ${d['lens']}'.toUpperCase(),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 8, letterSpacing: 1.0, color: orange.withValues(alpha: 0.75), fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 8),
                Text(d['date']!.toUpperCase(), style: TextStyle(fontSize: 8, letterSpacing: 1.0, color: orange.withValues(alpha: 0.75), fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(d['caption']!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Color(0xFFE8D9BE), fontStyle: FontStyle.italic)),
          ),
        ],
      ),
    );
  }

  Widget _editorial(Map<String, String> d) {
    const paper = Color(0xFFF2EADC);
    const ink = Color(0xFF2A231B);
    const brown = Color(0xFF8B5E34);
    return Container(
      color: paper,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('FIELD NOTES', style: TextStyle(fontSize: 8.5, letterSpacing: 2.6, fontWeight: FontWeight.w800, color: brown.withValues(alpha: 0.95))),
              const SizedBox(width: 8),
              Expanded(child: Container(height: 1, color: brown.withValues(alpha: 0.35))),
              const SizedBox(width: 8),
              Text('No. 01', style: TextStyle(fontSize: 9, letterSpacing: 1.2, color: brown.withValues(alpha: 0.9), fontStyle: FontStyle.italic)),
            ],
          ),
          const SizedBox(height: 11),
          _photoView(aspect: 4 / 3),
          const SizedBox(height: 12),
          Text(d['caption']!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, height: 1.15, fontWeight: FontWeight.w700, color: ink, letterSpacing: -0.2)),
          const SizedBox(height: 5),
          Text('${d['place']} · ${d['date']}', style: const TextStyle(fontSize: 10.5, color: brown, fontStyle: FontStyle.italic, fontWeight: FontWeight.w500)),
          const SizedBox(height: 11),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in [d['camera']!, d['lens']!, d['focal']!, d['aperture']!, d['shutter']!, d['iso']!])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: ink.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: ink.withValues(alpha: 0.12)),
                  ),
                  child: Text(v, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: ink)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Sprockets extends StatelessWidget {
  const _Sprockets();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
          for (var i = 0; i < 8; i++)
            Container(
              width: 8,
              height: 9,
              decoration: BoxDecoration(color: const Color(0xFFE9E2D2), borderRadius: BorderRadius.circular(1.6)),
            ),
        ],
    );
  }
}
