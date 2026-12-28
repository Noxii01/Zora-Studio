import 'package:flutter/material.dart';

import '../../../core/math/optics_math.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/ui.dart';

class TimelapseTool extends StatefulWidget {
  const TimelapseTool({super.key});
  @override
  State<TimelapseTool> createState() => _TimelapseToolState();
}

class _TimelapseToolState extends State<TimelapseTool> {
  String _solveFor = 'Clip length';
  double _fps = 30;
  double _interval = 5;
  int _shots = 900;
  double _shootMin = 90;
  double _clipSec = 30;
  double _photoMb = 30;

  @override
  Widget build(BuildContext context) {
    TimelapseSolution s;
    switch (_solveFor) {
      case 'Interval':
        s = solveTimelapse(clipSeconds: _clipSec, shootingSeconds: _shootMin * 60, fps: _fps, photoMb: _photoMb);
        break;
      case 'Total shots':
        s = solveTimelapse(intervalSec: _interval, shootingSeconds: _shootMin * 60, fps: _fps, photoMb: _photoMb);
        break;
      case 'Shooting duration':
        s = solveTimelapse(intervalSec: _interval, shots: _shots, fps: _fps, photoMb: _photoMb);
        break;
      case 'Clip length':
      default:
        s = solveTimelapse(intervalSec: _interval, shots: _shots, fps: _fps, photoMb: _photoMb);
        break;
    }
    final interval = s.intervalSec ?? 0;
    final clip = s.clipSeconds ?? 0;
    final shoot = s.shootingSeconds ?? 0;
    final shots = s.shots ?? 0;

    return ToolScaffold(
      title: 'Timelapse Calculator',
      subtitle: 'Solve interval, clip length, duration or total shots',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionCard(
            title: 'What do you want to solve?',
            icon: Icons.timelapse_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegPills<String>(
                  options: const ['Interval', 'Clip length', 'Shooting duration', 'Total shots'],
                  selected: _solveFor,
                  labelOf: (v) => v,
                  onSelected: (v) => setState(() => _solveFor = v),
                ),
                const SizedBox(height: 8),
                const Text('FRAME RATE', style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                SegPills<double>(
                  options: const [24, 25, 30, 50, 60],
                  selected: _fps,
                  labelOf: (v) => '${v.round()} fps',
                  accent: AppColors.cyan,
                  onSelected: (v) => setState(() => _fps = v),
                ),
                const SizedBox(height: 6),
                ..._buildInputs(),
                const Divider(color: AppColors.border, height: 22),
                ParamSlider(
                  label: 'Average RAW file size',
                  value: _photoMb,
                  min: 10,
                  max: 80,
                  divisions: 70,
                  valueText: '${_photoMb.round()} MB',
                  icon: Icons.sd_storage_outlined,
                  onChanged: (v) => setState(() => _photoMb = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Timelapse plan',
            icon: Icons.movie_filter_outlined,
            accent: AppColors.cyan,
            child: Column(
              children: [
                StatGrid(children: [
                  StatTile(
                    label: 'Interval',
                    value: '${interval.toStringAsFixed(interval < 10 ? 2 : 1)} s',
                    sub: _solveFor == 'Interval' ? 'solved' : 'between shots',
                    accent: _solveFor == 'Interval' ? AppColors.cyan : AppColors.amber,
                  ),
                  StatTile(
                    label: 'Clip length',
                    value: '${clip.toStringAsFixed(clip < 60 ? 1 : 0)} s',
                    sub: '${(clip / 60).toStringAsFixed(1)} min at ${_fps.round()} fps',
                    accent: _solveFor == 'Clip length' ? AppColors.cyan : AppColors.amber,
                  ),
                  StatTile(
                    label: 'Shooting duration',
                    value: shoot >= 3600
                        ? '${(shoot / 3600).toStringAsFixed(2)} h'
                        : '${(shoot / 60).toStringAsFixed(1)} min',
                    sub: '${shoot.round()} seconds on location',
                    accent: _solveFor == 'Shooting duration' ? AppColors.cyan : AppColors.amber,
                  ),
                  StatTile(
                    label: 'Total shots',
                    value: '$shots',
                    sub: '${(shots / _fps).toStringAsFixed(1)} s of footage',
                    accent: _solveFor == 'Total shots' ? AppColors.cyan : AppColors.amber,
                  ),
                  StatTile(
                    label: 'Estimated storage',
                    value: '${s.storageGb.toStringAsFixed(2)} GB',
                    sub: '$shots × ${_photoMb.round()} MB',
                    accent: AppColors.green,
                    icon: Icons.save_outlined,
                  ),
                  StatTile(
                    label: 'Speed-up factor',
                    value: interval > 0 ? '${(shoot / (clip <= 0 ? 1 : clip) ).round()}×' : '—',
                    sub: 'real time vs clip',
                    accent: AppColors.violet,
                  ),
                ]),
                const SizedBox(height: 10),
                const InfoBanner(
                  'Tip: for astro timelapses use 15–30 s intervals with 10–20 s exposures, and keep the total clip at 10–20 s for social media. Add 20% extra shots as a safety buffer.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildInputs() {
    switch (_solveFor) {
      case 'Interval':
        return [
          ParamSlider(
            label: 'Target clip length',
            value: _clipSec,
            min: 5,
            max: 180,
            divisions: 35,
            valueText: '${_clipSec.round()} s',
            onChanged: (v) => setState(() => _clipSec = v),
          ),
          ParamSlider(
            label: 'Shooting duration',
            value: _shootMin,
            min: 10,
            max: 600,
            divisions: 59,
            valueText: _shootMin >= 60
                ? '${(_shootMin / 60).toStringAsFixed(1)} h'
                : '${_shootMin.round()} min',
            onChanged: (v) => setState(() => _shootMin = v),
          ),
        ];
      case 'Total shots':
        return [
          ParamSlider(
            label: 'Interval between shots',
            value: _interval,
            min: 0.5,
            max: 60,
            divisions: 119,
            valueText: '${_interval.toStringAsFixed(1)} s',
            onChanged: (v) => setState(() => _interval = v),
          ),
          ParamSlider(
            label: 'Shooting duration',
            value: _shootMin,
            min: 10,
            max: 600,
            divisions: 59,
            valueText: _shootMin >= 60
                ? '${(_shootMin / 60).toStringAsFixed(1)} h'
                : '${_shootMin.round()} min',
            onChanged: (v) => setState(() => _shootMin = v),
          ),
        ];
      case 'Shooting duration':
        return [
          ParamSlider(
            label: 'Interval between shots',
            value: _interval,
            min: 0.5,
            max: 60,
            divisions: 119,
            valueText: '${_interval.toStringAsFixed(1)} s',
            onChanged: (v) => setState(() => _interval = v),
          ),
          ParamSlider(
            label: 'Total shots',
            value: _shots.toDouble(),
            min: 50,
            max: 5000,
            divisions: 495,
            valueText: '$_shots',
            onChanged: (v) => setState(() => _shots = v.round()),
          ),
        ];
      default: // Clip length
        return [
          ParamSlider(
            label: 'Interval between shots',
            value: _interval,
            min: 0.5,
            max: 60,
            divisions: 119,
            valueText: '${_interval.toStringAsFixed(1)} s',
            onChanged: (v) => setState(() => _interval = v),
          ),
          ParamSlider(
            label: 'Total shots',
            value: _shots.toDouble(),
            min: 50,
            max: 5000,
            divisions: 495,
            valueText: '$_shots',
            onChanged: (v) => setState(() => _shots = v.round()),
          ),
        ];
    }
  }
}
