import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class HyperfocalTableTool extends StatefulWidget {
  const HyperfocalTableTool({super.key});
  @override
  State<HyperfocalTableTool> createState() => _HyperfocalTableToolState();
}

class _HyperfocalTableToolState extends State<HyperfocalTableTool> {
  int _sensorIdx = 0;

  @override
  Widget build(BuildContext context) {
    final sensor = sensorFormats[_sensorIdx];
    return ToolScaffold(
      title: 'Hyperfocal Table',
      subtitle: '14–200 mm × f/1.4–f/22 focus distances in meters',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Sensor format',
            icon: Icons.grid_on_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: sensorFormats.map((s) => s.name).toList(),
                  selected: sensor.name,
                  labelOf: (s) => s,
                  onSelected: (s) => setState(() => _sensorIdx = sensorFormats.indexWhere((e) => e.name == s)),
                ),
                Text(
                  'CoC ${sensor.cocMm.toStringAsFixed(3)} mm · crop ${sensor.crop}× · focus at the hyperfocal distance and everything from half that distance to infinity is acceptably sharp.',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('FOCAL', style: TextStyle(fontSize: 9.5, letterSpacing: 0.7, color: AppColors.muted, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    _legend(AppColors.green, '< 3 m'),
                    const SizedBox(width: 8),
                    _legend(AppColors.amber, '3–10 m'),
                    const SizedBox(width: 8),
                    _legend(AppColors.muted, '> 10 m'),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const SizedBox(width: 52, child: Text('mm', style: TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w700))),
                          for (final a in hyperfocalApertures)
                            SizedBox(
                              width: 48,
                              child: Text('f/${a == a.roundToDouble() ? a.round() : a}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w700)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      for (final f in hyperfocalFocals)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border, width: 0.6))),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 52,
                                child: Text('${f.round()}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.amber)),
                              ),
                              for (final a in hyperfocalApertures)
                                Builder(builder: (_) {
                                  final h = hyperfocalMeters(f, a, sensor.cocMm);
                                  final color = h < 3
                                      ? AppColors.green
                                      : (h < 10 ? AppColors.amber : AppColors.muted);
                                  return SizedBox(
                                    width: 48,
                                    child: Text(
                                      h < 10 ? h.toStringAsFixed(2) : h.toStringAsFixed(0),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: color,
                                          fontFeatures: const [FontFeature.tabularFigures()]),
                                    ),
                                  );
                                }),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const InfoBanner(
            'Macro & close-up tip: hyperfocal focusing only works for landscape distances. For close subjects use the DOF tool and focus on the eyes / nearest important detail.',
          ),
        ],
      ),
    );
  }

  Widget _legend(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 9.5, color: AppColors.muted)),
      ],
    );
  }
}
