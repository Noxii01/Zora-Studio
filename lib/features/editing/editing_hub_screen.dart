import 'package:flutter/material.dart';

import '../../../core/tools_registry.dart';
import '../../../shared/widgets/tool_hub.dart';

class EditingHubScreen extends StatelessWidget {
  const EditingHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ToolHub(
      category: kEditing,
      eyebrow: 'ZORA · EDITING STUDIO',
      title: 'Edit Studio',
      subtitle:
          'A complete mobile darkroom: non-destructive tone editing, 49 film-grade presets, carousels, collages, wall art, batch resizing and clean exports up to 4K.',
      heroStatement: 'Every photo tool you need — free forever, right on your phone.',
      highlightChips: ['16 editing tools', '49 built-in presets', '4K unlocked', 'Works offline', 'No watermark on exports'],
      heroIcon: Icons.tune_rounded,
    );
  }
}
