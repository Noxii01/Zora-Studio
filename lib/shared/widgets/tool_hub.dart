import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/tools_registry.dart';
import 'ui.dart';

/// Shared, scrollable tool hub used by the Editing and Planning tabs.
class ToolHub extends StatelessWidget {
  final String category;
  final String eyebrow;
  final String title;
  final String subtitle;
  final String heroStatement;
  final List<String> highlightChips;
  final IconData heroIcon;
  const ToolHub({
    super.key,
    required this.category,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.heroStatement,
    required this.highlightChips,
    this.heroIcon = Icons.auto_awesome_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final groups = groupedTools(category);
    final total = toolsInCategory(category).length;
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, 18, pad, 32),
          children: [
            // ---------- Header
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFF59E0B), Color(0xFFFB7185)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.camera_rounded, color: Color(0xFF0A0C10), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(eyebrow,
                          style: const TextStyle(
                              fontSize: 10, letterSpacing: 2.2, color: AppColors.amber, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(title,
                          style: const TextStyle(
                              fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.1)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Padding(padding: EdgeInsets.only(top: 4), child: FreeBadge(compact: true)),
              ],
            ),
            const SizedBox(height: 10),
            Text(subtitle, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.45)),
            const SizedBox(height: 14),

            // ---------- Hero banner
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1B1F2A), Color(0xFF12161D), Color(0xFF101A21)],
                ),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.amber.withValues(alpha: 0.35)),
                        ),
                        child: Icon(heroIcon, color: AppColors.amber, size: 21),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(heroStatement,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.35)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final chip in highlightChips)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.cardAlt,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(chip,
                              style: const TextStyle(fontSize: 10.5, color: AppColors.text, fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ---------- Tool groups
            for (final group in groups) ...[
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 8),
                child: Row(
                  children: [
                    Text(group.key.toUpperCase(),
                        style: const TextStyle(
                            fontSize: 10.5, letterSpacing: 1.4, color: AppColors.muted, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 8),
                    Text('${group.value.length}',
                        style: TextStyle(
                            fontSize: 10.5, color: AppColors.muted.withValues(alpha: 0.7), fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              if (wide)
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final t in group.value)
                      SizedBox(
                        width: (constraints.maxWidth - pad * 2 - 10) / 2,
                        child: _ToolCard(tool: t, index: allTools.indexOf(t) + 1),
                      ),
                  ],
                )
              else
                for (final t in group.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: _ToolCard(tool: t, index: allTools.indexOf(t) + 1),
                  ),
              const SizedBox(height: 12),
            ],

            // ---------- Footer
            if (total > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.green.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.green.withValues(alpha: 0.22)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_open_rounded, size: 16, color: AppColors.green),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        '$total tools · No subscriptions, no paywalls, no accounts, no ads, no tracking. Everything runs on your device and every export up to 4K is unlocked.',
                        style: TextStyle(fontSize: 11, color: AppColors.green.withValues(alpha: 0.92), height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      }),
    );
  }
}

class _ToolCard extends StatelessWidget {
  final ToolInfo tool;
  final int index;
  const _ToolCard({required this.tool, required this.index});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      onTap: () => context.push('/tool/${tool.id}'),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: tool.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tool.accent.withValues(alpha: 0.28)),
            ),
            child: Icon(tool.icon, color: tool.accent, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tool.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -0.1)),
                const SizedBox(height: 2),
                Text(tool.desc,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.2, color: AppColors.muted, height: 1.35)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
        ],
      ),
    );
  }
}
