import 'package:flutter/material.dart';

import '../../../core/tools_registry.dart';
import '../../../shared/widgets/tool_hub.dart';

class PlanningHubScreen extends StatelessWidget {
  const PlanningHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ToolHub(
      category: kPlanning,
      eyebrow: 'ZORA · SHOOT PLANNER',
      title: 'Plan the Shoot',
      subtitle:
          'Offline astro, exposure and optics math for photographers: golden hour, Milky Way core, moon phases, depth of field, star exposure rules and augmented-reality sky finders.',
      heroStatement: 'Know exactly when and where to press the shutter — before you leave home.',
      highlightChips: ['18 planning tools', 'Astro & golden hour', 'Optics & DOF', 'AR sky finders', '100% offline math'],
      heroIcon: Icons.explore_rounded,
    );
  }
}
