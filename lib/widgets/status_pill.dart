import 'package:flutter/material.dart';

import '../tokens.g.dart';

/// A small rounded label for a state: an update badge, the Bluetooth
/// connection, an email's "Primary" tag.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
    this.iconOnly = false,
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;

  /// Shows only [icon], for tight rows. Screen readers still hear [label]
  /// from the surrounding Semantics.
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: foreground,
      fontWeight: FontWeight.w600,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AiqRadii.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: iconOnly ? 16 : 14, color: foreground),
          if (!iconOnly) ...[
            if (icon != null) const SizedBox(width: 4),
            Text(label, style: text),
          ],
        ],
      ),
    );
  }
}
