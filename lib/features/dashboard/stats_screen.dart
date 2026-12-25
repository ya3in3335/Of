import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n_ext.dart';
import '../../core/providers.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../data/models/activity.dart';
import '../../domain/directory_controller.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/glass_nav_bar.dart';
import '../../shared/widgets/states.dart';
import 'employee_home_screen.dart';

/// Counters for the statistics tab. Kept here (not on the dashboard) so the
/// dashboard never pays for the query.
final dashboardStatsProvider = FutureProvider.autoDispose<DashboardStats>(
  (ref) => ref.read(activityRepositoryProvider).dashboardStats(),
);

/// Admin statistics tab: the counters that used to sit on the dashboard, with
/// pull-to-refresh and a shortcut to the customers missing a GPS point.
class AdminStatsScreen extends ConsumerWidget {
  const AdminStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final stats = ref.watch(dashboardStatsProvider);
    final unread = ref.watch(notificationsProvider.select((s) => s.unread));

    // Another admin's edit changes the counters: refresh when the directory does.
    ref.listen(directoryProvider.select((s) => s.lastSyncedAt), (prev, next) {
      if (prev != null && next != prev) ref.invalidate(dashboardStatsProvider);
    });

    Future<void> refresh() async {
      ref.invalidate(dashboardStatsProvider);
      await ref.read(directoryProvider.notifier).sync();
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            padding: EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, navBarClearance(context)),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.statsTitle, style: text.headlineSmall),
                        const SizedBox(height: 2),
                        Text(l10n.statsSubtitle, style: text.bodySmall?.copyWith(color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  NotificationBell(unread: unread),
                ],
              ),
              const SizedBox(height: Space.sm),
              const Align(alignment: AlignmentDirectional.centerStart, child: SyncStatusBadge()),
              const SizedBox(height: Space.lg),
              stats.when(
                loading: () => const StatsSkeleton(),
                error: (e, _) => SectionCard(
                  child: ErrorState(error: e, onRetry: () => ref.invalidate(dashboardStatsProvider)),
                ),
                data: (s) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.statsCustomersSection, style: text.titleMedium),
                    const SizedBox(height: Space.sm),
                    StatsGrid(stats: s),
                    const SizedBox(height: Space.lg),
                    Text(l10n.statsGapsSection, style: text.titleMedium),
                    const SizedBox(height: Space.sm),
                    GapsGrid(stats: s),
                    const SizedBox(height: Space.lg),
                    Text(l10n.statsTeamSection, style: text.titleMedium),
                    const SizedBox(height: Space.sm),
                    PendingSignupsCard(pending: s.signupsPending),
                    if (s.customersNoLocation > 0) ...[
                      const SizedBox(height: Space.md),
                      SectionCard(
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.location_off_rounded, color: AppColors.warning),
                          title: Text(l10n.statMissingLocation(s.customersNoLocation), style: text.bodyMedium),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.go(Routes.customers),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Four counter cards: customers, active, employees, newly added.
class StatsGrid extends StatelessWidget {
  const StatsGrid({super.key, required this.stats});
  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _StatCard(
                icon: Icons.groups_rounded,
                color: AppColors.navy,
                value: stats.customersTotal,
                label: l10n.statTotalCustomers,
                footer: l10n.statAddedThisWeek(stats.customersLast7d),
                emphasis: true,
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: _StatCard(
                icon: Icons.check_circle_rounded,
                color: AppColors.success,
                value: stats.customersActive,
                label: l10n.statActiveCustomers,
                footer: l10n.statArchived(stats.customersArchived),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.sm),
        Row(
          children: [
            Expanded(
              child: _StatCard(
                icon: Icons.badge_rounded,
                color: AppColors.blue,
                value: stats.employeesTotal,
                label: l10n.statEmployees,
                footer: l10n.statEmployeesActive(stats.employeesActive),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: _StatCard(
                icon: Icons.fiber_new_rounded,
                color: const Color(0xFF0E8C9B),
                value: stats.customersLast30d,
                label: l10n.statAdded30Days,
                footer: l10n.statAddedThisWeek(stats.customersLast7d),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// What is missing on the active customers: the GPS point the map needs, and
/// the WhatsApp number the WhatsApp button needs. The phone itself is never
/// missing: the database refuses a customer without one.
class GapsGrid extends StatelessWidget {
  const GapsGrid({super.key, required this.stats});
  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final active = stats.customersActive;
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            icon: Icons.location_off_rounded,
            color: AppColors.warning,
            value: stats.customersNoLocation,
            label: l10n.statNoGps,
            footer: stats.customersNoLocation > 0 ? l10n.statOfActive(active) : l10n.statAllLocated,
            footerWarning: stats.customersNoLocation > 0,
          ),
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: _StatCard(
            icon: Icons.chat_bubble_outline_rounded,
            color: const Color(0xFF25D366),
            value: stats.customersNoWhatsapp,
            label: l10n.statNoWhatsapp,
            footer: stats.customersNoWhatsapp > 0 ? l10n.statOfActive(active) : l10n.statAllHaveWhatsapp,
            footerWarning: stats.customersNoWhatsapp > 0,
          ),
        ),
      ],
    );
  }
}

/// People who signed up with their own email and are waiting to be let in.
/// Tapping goes to the employees tab, where the queue is.
class PendingSignupsCard extends StatelessWidget {
  const PendingSignupsCard({super.key, required this.pending});
  final int pending;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    if (pending == 0) {
      return SectionCard(
        child: Row(
          children: [
            const Icon(Icons.how_to_reg_outlined, color: AppColors.textTertiary),
            const SizedBox(width: Space.sm),
            Expanded(child: Text(l10n.statNobodyWaiting, style: text.bodyMedium)),
          ],
        ),
      );
    }
    return SectionCard(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.how_to_reg_rounded, color: AppColors.warning),
        title: Text('${l10n.statPendingSignups}: $pending', style: text.bodyMedium),
        subtitle: Text(l10n.approvalsTitle, style: text.bodySmall),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => context.go(Routes.employees),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
    required this.footer,
    this.emphasis = false,
    this.footerWarning = false,
  });
  final IconData icon;
  final Color color;
  final int value;
  final String label;
  final String footer;
  final bool emphasis;
  final bool footerWarning;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final fg = emphasis ? Colors.white : AppColors.textPrimary;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: emphasis
          ? BoxDecoration(color: AppColors.navy, borderRadius: Radii.card, boxShadow: Shadows.card)
          : AppDecorations.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: emphasis ? const Color(0x22FFFFFF) : color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(Radii.sm),
            ),
            child: Icon(icon, size: 20, color: emphasis ? AppColors.cyan : color),
          ),
          const SizedBox(height: Space.sm),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value.toDouble()),
            duration: Motion.slow,
            curve: Motion.curve,
            builder: (context, v, _) => Text('${v.round()}', style: text.headlineMedium?.copyWith(color: fg)),
          ),
          Text(
            label,
            style: text.labelMedium?.copyWith(color: emphasis ? const Color(0xFFD5E2F3) : AppColors.textSecondary),
          ),
          const SizedBox(height: Space.xs),
          Text(
            footer,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(
              color: emphasis ? AppColors.cyan : (footerWarning ? AppColors.warning : AppColors.textTertiary),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Placeholder grid shown while the counters load.
class StatsSkeleton extends StatelessWidget {
  const StatsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget card() => Expanded(
      child: Container(
        height: 150,
        padding: const EdgeInsets.all(Space.md),
        decoration: AppDecorations.card(),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Skeleton(width: 36, height: 36, radius: 10),
            SizedBox(height: Space.sm),
            Skeleton(width: 60, height: 26),
            SizedBox(height: Space.xs),
            Skeleton(width: 100, height: 12),
          ],
        ),
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            card(),
            const SizedBox(width: Space.sm),
            card(),
          ],
        ),
        const SizedBox(height: Space.sm),
        Row(
          children: [
            card(),
            const SizedBox(width: Space.sm),
            card(),
          ],
        ),
      ],
    );
  }
}
