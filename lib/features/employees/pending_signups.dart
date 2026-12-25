import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n_ext.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/profile.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/feedback.dart';
import 'employees_screen.dart';

/// Accounts that signed up with their own email and are waiting at the door.
final pendingSignupsProvider = FutureProvider.autoDispose<List<Profile>>(
  (ref) => ref.read(employeeRepositoryProvider).pendingSignups(),
);

/// The queue, shown above the staff list. It is hidden when empty, so the
/// administrator only sees it when somebody is actually waiting.
class PendingSignupsSection extends ConsumerWidget {
  const PendingSignupsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final pending = ref.watch(pendingSignupsProvider);

    return pending.maybeWhen(
      orElse: () => const SizedBox.shrink(),
      data: (people) {
        if (people.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.sm),
          child: Container(
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(color: AppColors.warningSoft, borderRadius: Radii.card),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.how_to_reg_outlined, color: AppColors.warning, size: 20),
                    const SizedBox(width: Space.xs),
                    Expanded(child: Text(l10n.approvalsTitle, style: text.titleSmall)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: const BoxDecoration(color: AppColors.warning, shape: BoxShape.circle),
                      child: Text(
                        '${people.length}',
                        style: text.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                for (final person in people) ...[
                  const SizedBox(height: Space.sm),
                  _PendingRow(person: person),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PendingRow extends ConsumerStatefulWidget {
  const _PendingRow({required this.person});
  final Profile person;

  @override
  ConsumerState<_PendingRow> createState() => _PendingRowState();
}

class _PendingRowState extends ConsumerState<_PendingRow> {
  UserRole _role = UserRole.employee;
  bool _busy = false;

  Future<void> _review({required bool approve}) async {
    final l10n = context.l10n;
    if (!approve) {
      final confirmed = await showConfirmDialog(
        context,
        title: l10n.approvalsReject,
        message: l10n.approvalsConfirmReject,
        confirmLabel: l10n.approvalsReject,
        destructive: true,
      );
      if (!confirmed) return;
    }

    setState(() => _busy = true);
    try {
      await ref
          .read(employeeRepositoryProvider)
          .reviewSignup(widget.person.id, approve: approve, role: _role);
      if (!mounted) return;
      ref.invalidate(pendingSignupsProvider);
      ref.invalidate(employeesProvider);
      showToast(context, approve ? l10n.approvalsApproved : l10n.approvalsRejected, kind: ToastKind.success);
    } catch (e) {
      if (mounted) showErrorToast(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final person = widget.person;

    return Container(
      padding: const EdgeInsets.all(Space.sm),
      decoration: BoxDecoration(color: Colors.white, borderRadius: Radii.field),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              InitialsAvatar(initials: person.initials, seed: person.id, size: 36),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(person.fullName, style: text.titleSmall, overflow: TextOverflow.ellipsis),
                    Text(
                      person.username,
                      textDirection: TextDirection.ltr,
                      style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Text(
                Formatters.relative(context, person.createdAt),
                style: text.labelSmall?.copyWith(color: AppColors.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Text(l10n.approvalsAsRole, style: text.labelMedium),
              const SizedBox(width: Space.xs),
              Expanded(
                child: SegmentedButton<UserRole>(
                  style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
                  segments: [
                    ButtonSegment(value: UserRole.employee, label: Text(l10n.roleEmployee)),
                    ButtonSegment(value: UserRole.admin, label: Text(l10n.roleAdmin)),
                  ],
                  selected: {_role},
                  onSelectionChanged: _busy ? null : (s) => setState(() => _role = s.first),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
                  onPressed: _busy ? null : () => _review(approve: false),
                  child: Text(l10n.approvalsReject),
                ),
              ),
              const SizedBox(width: Space.xs),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => _review(approve: true),
                  icon: _busy
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text(l10n.approvalsApprove),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
