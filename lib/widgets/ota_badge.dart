import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../tokens.g.dart';
import 'status_pill.dart';

/// Small badge for a device's firmware-update state; hidden when up to date.
class OtaBadge extends StatelessWidget {
  const OtaBadge({
    super.key,
    required this.summary,
    this.onTap,
    this.compact = false,
  });

  final OtaSummary? summary;

  /// Icon only, for tight rows; screen readers still hear the full label.
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ota = summary;
    if (ota == null || !ota.needsAttention) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final (label, background, foreground, icon) = switch (ota.status) {
      OtaStatus.updateAvailable => (
        'Update available',
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
        Icons.system_update,
      ),
      OtaStatus.approved => (
        'Update queued',
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        Icons.schedule,
      ),
      OtaStatus.downloading || OtaStatus.installing => (
        'Updating ${ota.progress ?? 0}%',
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        Icons.downloading,
      ),
      OtaStatus.failed => (
        'Update failed',
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.error_outline,
      ),
      _ => (
        'Update',
        scheme.surfaceContainerHighest,
        scheme.onSurface,
        Icons.info_outline,
      ),
    };
    final badge = StatusPill(
      label: label,
      icon: icon,
      background: background,
      foreground: foreground,
      iconOnly: compact,
    );
    return Semantics(
      button: onTap != null,
      label: ota.version == null ? label : '$label, version ${ota.version}',
      excludeSemantics: true,
      child: onTap == null
          ? badge
          : InkWell(
              borderRadius: BorderRadius.circular(AiqRadii.md),
              onTap: onTap,
              child: badge,
            ),
    );
  }
}
