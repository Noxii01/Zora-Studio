import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class ExposureNdTool extends StatefulWidget {
  const ExposureNdTool({super.key});
  @override
  State<ExposureNdTool> createState() => _ExposureNdToolState();
}

class _ExposureNdToolState extends State<ExposureNdTool> {
  String _solveFor = 'Shutter';
  int _shutterIdx = 10; // 1/30
  int _apIdx = 7; // f/5.6
  int _isoIdx = 12; // ISO 800
  double _ev100 = 8;
  double _ndStops = 6;
  int _ndBaseIdx = 5; // 1/250
  Timer? _timer;
  int? _remainingSec;
  int _timerTotal = 0;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    final ndShutter = commonShutterSeconds[_ndBaseIdx] * ndStopsFactor(_ndStops.roundToDouble());
    final total = ndShutter.round().clamp(1, 24 * 3600);
    setState(() {
      _timerTotal = total;
      _remainingSec = total;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_remainingSec == null || _remainingSec! <= 1) {
        t.cancel();
        setState(() => _remainingSec = 0);
        _alertDone();
      } else {
        setState(() => _remainingSec = _remainingSec! - 1);
      }
    });
  }

  void _alertDone() {
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
    if (mounted) showToast(context, 'Long exposure complete — close the shutter!');
  }

  @override
  Widget build(BuildContext context) {
    final n = commonApertures[_apIdx];
    final iso = commonIsos[_isoIdx];
    final t = commonShutterSeconds[_shutterIdx];
    String solvedValue;
    String solvedUnit;
    if (_solveFor == 'Shutter') {
      final v = shutterFromEv(_ev100, n, iso);
      solvedValue = formatShutter(v);
      solvedUnit = 'exposure time';
    } else if (_solveFor == 'Aperture') {
      final v = apertureFromEv(_ev100, t, iso);
      solvedValue = formatAperture(v);
      solvedUnit = 'lens aperture';
    } else {
      final v = isoFromEv(_ev100, t, n);
      solvedValue = formatIso(v);
      solvedUnit = 'sensor sensitivity';
    }
    final ndFactor = ndStopsFactor(_ndStops.roundToDouble());
    final ndShutter = commonShutterSeconds[_ndBaseIdx] * ndFactor;
    final solvedShutterWithNd = _solveFor == 'Shutter'
        ? shutterFromEv(_ev100, n, iso) * ndFactor
        : commonShutterSeconds[_shutterIdx] * ndFactor;

    return ToolScaffold(
      title: 'Exposure & ND Solver',
      subtitle: 'Lock any two of shutter / aperture / ISO + ND calculator',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'Exposure triangle solver',
            icon: Icons.exposure_rounded,
            subtitle: 'Choose which value to solve for a scene brightness of EV100 ${_ev100.toStringAsFixed(0)}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: const ['Shutter', 'Aperture', 'ISO'],
                  selected: _solveFor,
                  labelOf: (v) => 'Solve $v',
                  onSelected: (v) => setState(() => _solveFor = v),
                ),
                const SizedBox(height: 4),
                ParamSlider(
                  label: 'Shutter speed',
                  value: _shutterIdx.toDouble(),
                  min: 0,
                  max: (commonShutterSeconds.length - 1).toDouble(),
                  divisions: commonShutterSeconds.length - 1,
                  valueText: formatShutter(t),
                  accent: _solveFor == 'Shutter' ? AppColors.cyan : AppColors.amber,
                  onChanged: (v) => setState(() => _shutterIdx = v.round()),
                ),
                ParamSlider(
                  label: 'Aperture',
                  value: _apIdx.toDouble(),
                  min: 0,
                  max: (commonApertures.length - 1).toDouble(),
                  divisions: commonApertures.length - 1,
                  valueText: formatAperture(n),
                  accent: _solveFor == 'Aperture' ? AppColors.cyan : AppColors.amber,
                  onChanged: (v) => setState(() => _apIdx = v.round()),
                ),
                ParamSlider(
                  label: 'ISO',
                  value: _isoIdx.toDouble(),
                  min: 0,
                  max: (commonIsos.length - 1).toDouble(),
                  divisions: commonIsos.length - 1,
                  valueText: formatIso(iso),
                  accent: _solveFor == 'ISO' ? AppColors.cyan : AppColors.amber,
                  onChanged: (v) => setState(() => _isoIdx = v.round()),
                ),
                ParamSlider(
                  label: 'Scene brightness',
                  value: _ev100,
                  min: -6,
                  max: 18,
                  divisions: 24,
                  valueText: 'EV100 ${_ev100.toStringAsFixed(0)}',
                  icon: Icons.light_mode_outlined,
                  onChanged: (v) => setState(() => _ev100 = v),
                ),
                const SizedBox(height: 8),
                StatGrid(children: [
                  StatTile(
                    label: 'Solved ${_solveFor.toLowerCase()}',
                    value: solvedValue,
                    sub: solvedUnit,
                    accent: AppColors.cyan,
                    icon: Icons.auto_fix_high_rounded,
                  ),
                  StatTile(
                    label: 'With ND ${_ndStops.round()} stops',
                    value: formatShutter(solvedShutterWithNd),
                    sub: 'ND filter applied to shutter',
                    accent: AppColors.amber,
                    icon: Icons.camera_rounded,
                  ),
                ]),
                const SizedBox(height: 8),
                Text(
                  'Rule of thumb: doubling ISO or opening the aperture by one stop halves the shutter time. ND filters only extend the shutter by 2^stops.',
                  style: TextStyle(fontSize: 11, color: AppColors.muted.withValues(alpha: 0.95), height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'ND filter calculator & long exposure timer',
            icon: Icons.timer_outlined,
            accent: AppColors.cyan,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ParamSlider(
                  label: 'Filter strength',
                  value: _ndStops,
                  min: 1,
                  max: 20,
                  divisions: 19,
                  valueText: '${_ndStops.round()} stops',
                  icon: Icons.blur_on_rounded,
                  onChanged: (v) => setState(() => _ndStops = v),
                ),
                ParamSlider(
                  label: 'Base shutter (without filter)',
                  value: _ndBaseIdx.toDouble(),
                  min: 0,
                  max: (commonShutterSeconds.length - 1).toDouble(),
                  divisions: commonShutterSeconds.length - 1,
                  valueText: formatShutter(commonShutterSeconds[_ndBaseIdx]),
                  accent: AppColors.cyan,
                  onChanged: (v) => setState(() => _ndBaseIdx = v.round()),
                ),
                const SizedBox(height: 8),
                StatGrid(children: [
                  StatTile(
                    label: 'Filter factor',
                    value: '${ndFactor.round()}×',
                    sub: 'ND ${ndFactor.round()} / 2^${_ndStops.round()}',
                    accent: AppColors.cyan,
                  ),
                  StatTile(
                    label: 'Filtered shutter',
                    value: formatShutter(ndShutter),
                    sub: '${ndShutter.toStringAsFixed(ndShutter >= 10 ? 0 : 1)} seconds',
                    accent: AppColors.amber,
                  ),
                ]),
                const SizedBox(height: 12),
                if (_remainingSec != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: _remainingSec == 0
                          ? AppColors.green.withValues(alpha: 0.14)
                          : AppColors.cardAlt,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                          color: _remainingSec == 0 ? AppColors.green : AppColors.border),
                    ),
                    child: Column(
                      children: [
                        Text(
                          _remainingSec == 0 ? 'DONE — close the shutter' : formatShutter(_remainingSec!.toDouble()),
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: _remainingSec == 0 ? AppColors.green : AppColors.amber,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _remainingSec == 0
                              ? 'Alert triggered'
                              : 'counting down from ${_timerTotal}s · haptic & sound alert when finished',
                          style: const TextStyle(fontSize: 10.5, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: PrimaryButton(
                        label: _remainingSec != null && _remainingSec! > 0 ? 'Restart timer' : 'Start countdown',
                        icon: Icons.play_arrow_rounded,
                        onPressed: _startTimer,
                      ),
                    ),
                    const SizedBox(width: 8),
                    GhostButton(
                      label: 'Stop',
                      icon: Icons.stop_rounded,
                      onPressed: () {
                        _timer?.cancel();
                        setState(() => _remainingSec = null);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const InfoBanner(
            '100% offline math: EV100 = log2(N² / t) − log2(ISO / 100). Every solved value updates live — no network, no account.',
          ),
        ],
      ),
    );
  }
}
