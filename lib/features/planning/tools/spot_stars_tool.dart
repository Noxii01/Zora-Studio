import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class SpotStarsTool extends StatefulWidget {
  const SpotStarsTool({super.key});
  @override
  State<SpotStarsTool> createState() => _SpotStarsToolState();
}

class _SpotStarsToolState extends State<SpotStarsTool> {
  double _focal = 20;
  double _aperture = 2.8;
  int _sensorIdx = 0;
  double _mp = 24;
  double _dec = 0;

  @override
  Widget build(BuildContext context) {
    final sensor = sensorFormats[_sensorIdx];
    final r = computeSpotStars(
      focalMm: _focal,
      aperture: _aperture,
      sensor: sensor,
      megapixels: _mp,
      declinationDeg: _dec,
    );
    return ToolScaffold(
      title: 'Spot Stars',
      subtitle: 'NPF · 500 · 300 · 250 rules for pin-sharp stars',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Lens & sensor',
            icon: Icons.camera_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: sensor.name,
                  labelOf: (s) => s,
                  onSelected: (s) => setState(() => _sensorIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                ParamSlider(
                  label: 'Focal length',
                  value: _focal,
                  min: 8,
                  max: 200,
                  divisions: 96,
                  valueText: '${_focal.round()} mm',
                  icon: Icons.straighten_rounded,
                  onChanged: (v) => setState(() => _focal = v),
                ),
                ParamSlider(
                  label: 'Aperture',
                  value: _aperture,
                  min: 1.2,
                  max: 22,
                  divisions: 52,
                  valueText: formatAperture(_aperture),
                  onChanged: (v) => setState(() => _aperture = v),
                ),
                ParamSlider(
                  label: 'Sensor resolution',
                  value: _mp,
                  min: 12,
                  max: 102,
                  divisions: 45,
                  valueText: '${_mp.round()} MP',
                  onChanged: (v) => setState(() => _mp = v),
                ),
                ParamSlider(
                  label: 'Star declination (optional)',
                  value: _dec,
                  min: 0,
                  max: 80,
                  divisions: 16,
                  valueText: '${_dec.round()}°',
                  icon: Icons.star_outline_rounded,
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _dec = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Maximum shutter before trailing',
            icon: Icons.auto_awesome_rounded,
            accent: AppColors.cyan,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatGrid(children: [
                  StatTile(
                    label: 'NPF Accurate',
                    value: formatShutter(r.npfAccurateSec),
                    sub: '${r.npfAccurateSec.toStringAsFixed(2)} s · sharpest stars',
                    accent: AppColors.green,
                    icon: Icons.star_rounded,
                  ),
                  StatTile(
                    label: 'NPF Relaxed',
                    value: formatShutter(r.npfRelaxedSec),
                    sub: '${r.npfRelaxedSec.toStringAsFixed(2)} s · for social sharing',
                    accent: AppColors.cyan,
                    icon: Icons.star_half_rounded,
                  ),
                  StatTile(
                    label: '500 Rule',
                    value: formatShutter(r.rule500Sec),
                    sub: '500 ÷ ${r.equivFocalMm.round()} mm equiv',
                    accent: AppColors.amber,
                  ),
                  StatTile(
                    label: '300 Rule',
                    value: formatShutter(r.rule300Sec),
                    sub: '300 ÷ ${r.equivFocalMm.round()} mm equiv',
                    accent: AppColors.amber,
                  ),
                  StatTile(
                    label: '250 Rule',
                    value: formatShutter(r.rule250Sec),
                    sub: '250 ÷ ${r.equivFocalMm.round()} mm equiv',
                    accent: AppColors.orange,
                  ),
                  StatTile(
                    label: 'Pixel pitch',
                    value: '${r.pixelPitchUm.toStringAsFixed(2)} µm',
                    sub: '${sensor.name} · ${_mp.round()} MP',
                    accent: AppColors.violet,
                  ),
                ]),
                const SizedBox(height: 10),
                const InfoBanner(
                  'NPF Accurate = (35 × aperture + 30 × pixel pitch) ÷ focal length. The relaxed variant adds 1.6× tolerance (and compensates for star declination) for smaller prints and social media.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
