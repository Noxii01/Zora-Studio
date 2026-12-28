import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class DofTableTool extends StatefulWidget {
  const DofTableTool({super.key});
  @override
  State<DofTableTool> createState() => _DofTableToolState();
}

class _DofTableToolState extends State<DofTableTool> {
  double _focal = 50;
  double _aperture = 2.8;
  int _sensorIdx = 0;

  @override
  Widget build(BuildContext context) {
    final sensor = sensorFormats[_sensorIdx];
    return ToolScaffold(
      title: 'DOF Table',
      subtitle: 'Near / far / total DOF for every focus distance',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Lens settings',
            icon: Icons.table_chart_outlined,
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
                  min: 14,
                  max: 300,
                  divisions: 143,
                  valueText: '${_focal.round()} mm',
                  onChanged: (v) => setState(() => _focal = v),
                ),
                ParamSlider(
                  label: 'Aperture',
                  value: _aperture,
                  min: 1.4,
                  max: 22,
                  divisions: 52,
                  valueText: formatAperture(_aperture),
                  onChanged: (v) => setState(() => _aperture = v),
                ),
                const SizedBox(height: 4),
                InfoBanner(
                  '${sensor.name} · CoC ${sensor.cocMm.toStringAsFixed(3)} mm · hyperfocal ${hyperfocalMeters(_focal, _aperture, sensor.cocMm).toStringAsFixed(2)} m. Focus distances in meters.',
                  color: AppColors.cyan,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              children: [
                _row(['Focus', 'Near', 'Far', 'Total DOF'], header: true),
                for (final d in standardFocusDistances) _buildRow(d, sensor),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(double d, SensorFormat sensor) {
    final r = computeDof(_focal, _aperture, d, sensor.cocMm);
    final near = r.nearM;
    final far = r.farInfinite ? '∞' : r.farM.toStringAsFixed(r.farM < 10 ? 2 : 1);
    final total = r.farInfinite ? '∞' : (r.totalM < 10 ? r.totalM.toStringAsFixed(2) : r.totalM.toStringAsFixed(1));
    final sharp = r.inFrontPct;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border, width: 0.6))),
      child: Row(
        children: [
          Expanded(
            flex: 10,
            child: Text(d < 1 ? '${d.toStringAsFixed(2)} m' : '${d.toStringAsFixed(d == d.roundToDouble() ? 0 : 1)} m',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.amber)),
          ),
          Expanded(flex: 11, child: Text('${near.toStringAsFixed(near < 10 ? 2 : 1)} m', style: const TextStyle(fontSize: 12, color: AppColors.cyan))),
          Expanded(flex: 11, child: Text(far == '∞' ? '∞' : '$far m', style: const TextStyle(fontSize: 12, color: AppColors.green))),
          Expanded(
            flex: 13,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(total == '∞' ? '∞' : '$total m', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                Text('${sharp.round()}% front', style: const TextStyle(fontSize: 8.5, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(List<String> cells, {bool header = false}) {
    const flexes = [10, 11, 11, 13];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: flexes[i],
              child: Text(
                cells[i].toUpperCase(),
                textAlign: i == cells.length - 1 ? TextAlign.right : TextAlign.left,
                style: const TextStyle(fontSize: 9.5, letterSpacing: 0.7, color: AppColors.muted, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}
