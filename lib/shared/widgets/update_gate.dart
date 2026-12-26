import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n_ext.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/update_service.dart';

/// Sits over the whole app. A required release covers the screen and cannot be
/// dismissed, so an old build is not used by mistake; anything else is a strip
/// at the top that can be put away for the session.
class UpdateGate extends ConsumerStatefulWidget {
  const UpdateGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends ConsumerState<UpdateGate> {
  bool _dismissed = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Someone who leaves to install the update comes back to a clean app.
    _lifecycle = AppLifecycleListener(onResume: () => ref.invalidate(appUpdateProvider));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _download(AppUpdate update) async {
    final uri = Uri.parse(update.apkUrl);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final update = ref.watch(appUpdateProvider).value;
    if (update == null) return widget.child;

    return Stack(
      children: [
        widget.child,
        if (update.required)
          _RequiredSheet(update: update, onDownload: () => _download(update))
        else if (!_dismissed)
          SafeArea(
            child: _Strip(
              update: update,
              onDownload: () => _download(update),
              onDismiss: () => setState(() => _dismissed = true),
            ),
          ),
      ],
    );
  }
}

/// The blocking one. No close button, no gesture out: the only way on is the
/// new version.
class _RequiredSheet extends StatelessWidget {
  const _RequiredSheet({required this.update, required this.onDownload});
  final AppUpdate update;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    return Positioned.fill(
      child: PopScope(
        canPop: false,
        child: ColoredBox(
          color: const Color(0xE60B1E3A),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Space.xl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    padding: const EdgeInsets.all(Space.lg),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: Radii.card,
                      boxShadow: Shadows.floating,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(color: AppColors.errorSoft, shape: BoxShape.circle),
                          child: const Icon(Icons.system_update_rounded, size: 30, color: AppColors.error),
                        ),
                        const SizedBox(height: Space.md),
                        Text(l10n.updateRequiredTitle, style: text.headlineSmall, textAlign: TextAlign.center),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.updateRequiredBody,
                          style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Space.sm),
                        Text(
                          l10n.updateVersion(update.versionName),
                          style: text.labelMedium?.copyWith(color: AppColors.textTertiary),
                          textAlign: TextAlign.center,
                        ),
                        if (update.notes.isNotEmpty) ...[
                          const SizedBox(height: Space.md),
                          Container(
                            padding: const EdgeInsets.all(Space.sm),
                            decoration: BoxDecoration(color: AppColors.surface, borderRadius: Radii.field),
                            child: Text(update.notes, style: text.bodySmall),
                          ),
                        ],
                        const SizedBox(height: Space.lg),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                          onPressed: onDownload,
                          icon: const Icon(Icons.download_rounded),
                          label: Text(l10n.updateDownload),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.updateInstallHint,
                          style: text.bodySmall?.copyWith(color: AppColors.textTertiary),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The polite one, for a release that is merely newer.
class _Strip extends StatelessWidget {
  const _Strip({required this.update, required this.onDownload, required this.onDismiss});
  final AppUpdate update;
  final VoidCallback onDownload;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.all(Space.sm),
        child: Material(
          color: AppColors.navy,
          borderRadius: Radii.card,
          elevation: 6,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.sm, 6, 6, 6),
            child: Row(
              children: [
                const Icon(Icons.system_update_rounded, color: AppColors.cyan, size: 20),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    l10n.updateAvailable(update.versionName),
                    style: text.bodySmall?.copyWith(color: Colors.white),
                  ),
                ),
                TextButton(
                  onPressed: onDownload,
                  style: TextButton.styleFrom(foregroundColor: AppColors.cyan),
                  child: Text(l10n.updateDownload),
                ),
                IconButton(
                  tooltip: l10n.actionCancel,
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
