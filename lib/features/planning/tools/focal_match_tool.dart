import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class FocalMatchTool extends StatefulWidget {
  const FocalMatchTool({super.key});
  @override
  State<FocalMatchTool> createState() => _FocalMatchToolState();
}

class _FocalMatchToolState extends State<FocalMatchTool> {
  double _focal = 50;
  double _aperture = 1.8;
  int _fromIdx = 0;
  int _toIdx = 1;

  @override
  Widget build(BuildContext context) {
    final from = sensorFormats[_fromIdx];
    final to = sensorFormats[_toIdx];
    final r = matchFocalLengths(_focal, _aperture, from, to);
    return ToolScaffold(
      title: 'Focal Length Match',
      subtitle: 'Equivalent focal length & aperture across camera bodies',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Source camera',
            icon: Icons.camera_alt_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: from.name,
                  labelOf: (s) => s,
                  onSelected: (s) => setState(() => _fromIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                ParamSlider(
                  label: 'Focal length on ${from.name}',
                  value: _focal,
                  min: 8,
                  max: 400,
                  divisions: 196,
                  valueText: '${_focal.round()} mm',
                  onChanged: (v) => setState(() => _focal = v),
                ),
                ParamSlider(
                  label: 'Aperture on ${from.name}',
                  value: _aperture,
                  min: 1.0,
                  max: 22,
                  divisions: 63,
                  valueText: formatAperture(_aperture),
                  onChanged: (v) => setState(() => _aperture = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Target camera',
            icon: Icons.compare_arrows_rounded,
            accent: AppColors.cyan,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: to.name,
                  labelOf: (s) => s,
                  accent: AppColors.cyan,
                  onSelected: (s) => setState(() => _toIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                const SizedBox(height: 6),
                StatGrid(children: [
                  StatTile(
                    label: 'Full-frame equivalent',
                    value: '${r.equivFocalMm.round()} mm',
                    sub: 'identical field of view on full frame',
                    accent: AppColors.amber,
                    icon: Icons.crop_rounded,
                  ),
                  StatTile(
                    label: 'Use on ${to.name}',
                    value: '${r.targetFocalMm.toStringAsFixed(1)} mm',
                    sub: 'gives the same framing',
                    accent: AppColors.cyan,
                    icon: Icons.swap_horiz_rounded,
                  ),
                  StatTile(
                    label: 'Equivalent aperture (DOF)',
                    value: formatAperture(r.equivAperture),
                    sub: 'full-frame depth of field match',
                    accent: AppColors.green,
                  ),
                  StatTile(
                    label: 'Aperture on ${to.name}',
                    value: formatAperture(r.targetApertureForSameDof),
                    sub: 'same depth of field & framing',
                    accent: AppColors.violet,
                  ),
                ]),
                const SizedBox(height: 10),
                InfoBanner(
                  '${formatAperture(_aperture)} on ${from.name} at ${_focal.round()} mm looks like ${formatAperture(r.equivAperture)} on full frame at ${r.equivFocalMm.round()} mm — both for field of view and background blur. To recreate it on ${to.name}, stand back with ${r.targetFocalMm.toStringAsFixed(0)} mm at ${formatAperture(r.targetApertureForSameDof)}.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Same framing on every system',
            icon: Icons.grid_view_rounded,
            child: Column(
              children: [
                for (final s in sensorFormats)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Text(s.name, style: const TextStyle(fontSize: 12, color: AppColors.text, fontWeight: FontWeight.w600)),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text('${(r.equivFocalMm / s.crop).toStringAsFixed(1)} mm',
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 12, color: AppColors.cyan, fontWeight: FontWeight.w700)),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(formatAperture(r.equivAperture / s.crop),
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
