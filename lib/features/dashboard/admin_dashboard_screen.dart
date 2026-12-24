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
import '../../shared/widgets/glass_nav_bar.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/states.dart';
import '../auth/auth_controller.dart';
import '../customers/widgets/customer_tile.dart';
import '../settings/activity_log_screen.dart';
import '../settings/app_settings_controller.dart';
import 'employee_home_screen.dart';

final recentActivityProvider = FutureProvider.autoDispose<List<ActivityLog>>(
  (ref) => ref.read(activityRepositoryProvider).recent(limit: 6),
);

class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final profile = ref.watch(currentProfileProvider);
    final company = ref.watch(appSettingsProvider).value?.companyName ?? 'OUTIFOR';
    final unread = ref.watch(notificationsProvider.select((s) => s.unread));
    final activity = ref.watch(recentActivityProvider);
    final customers = ref.watch(directoryProvider.select((s) => s.customers));
    final recent = [...customers]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    // Refresh the counters when the directory changes (another admin's edit).
    ref.listen(directoryProvider.select((s) => s.lastSyncedAt), (prev, next) {
      if (prev != null && next != prev) ref.invalidate(recentActivityProvider);
    });

    Future<void> refresh() async {
      ref.invalidate(recentActivityProvider);
      await ref.read(directoryProvider.notifier).sync();
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            padding: EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, navBarClearance(context, fab: true)),
            children: [
              Row(
                children: [
                  const BrandLogo(size: 44),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(company, style: text.labelSmall),
                        Text(l10n.homeGreeting((profile?.fullName ?? '').split(' ').first), style: text.titleLarge),
                      ],
                    ),
                  ),
                  NotificationBell(unread: unread),
                ],
              ),
              const SizedBox(height: Space.md),
              SearchField(
                controller: null,
                readOnly: true,
                hint: l10n.searchHint,
                onTap: () => context.push(Routes.search),
              ),
              const SizedBox(height: Space.sm),
              const Align(alignment: AlignmentDirectional.centerStart, child: SyncStatusBadge()),
              const SizedBox(height: Space.lg),
              Text(l10n.dashboardQuickActions, style: text.titleMedium),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  _QuickAction(
                    icon: Icons.person_add_alt_1_rounded,
                    label: l10n.customerNew,
                    color: AppColors.blue,
                    onTap: () => context.push(Routes.newCustomer),
                  ),
                  const SizedBox(width: Space.xs),
                  _QuickAction(
                    icon: Icons.badge_rounded,
                    label: l10n.navEmployees,
                    color: AppColors.navy,
                    onTap: () => context.go(Routes.employees),
                  ),
                  const SizedBox(width: Space.xs),
                  _QuickAction(
                    icon: Icons.people_alt_rounded,
                    label: l10n.dashboardDirectory,
                    color: const Color(0xFF0E8C9B),
                    onTap: () => context.go(Routes.customers),
                  ),
                  const SizedBox(width: Space.xs),
                  _QuickAction(
                    icon: Icons.content_copy_rounded,
                    label: l10n.duplicatesShort,
                    color: AppColors.warning,
                    onTap: () => context.push(Routes.duplicates),
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),
              SectionCard(
                title: l10n.dashboardRecentCustomers,
                trailing: TextButton(onPressed: () => context.go(Routes.customers), child: Text(l10n.actionSeeAll)),
                child: recent.isEmpty
                    ? EmptyState(
                        compact: true,
                        icon: Icons.person_add_alt_outlined,
                        title: l10n.directoryEmptyTitle,
                        message: l10n.directoryEmptyAdmin,
                      )
                    : Column(
                        children: [
                          for (final c in recent.take(4)) ...[
                            CustomerTile(customer: c, onTap: () => context.push(Routes.customer(c.id))),
                            const SizedBox(height: Space.xs),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: Space.md),
              SectionCard(
                title: l10n.dashboardRecentActivity,
                trailing: TextButton(onPressed: () => context.push(Routes.activity), child: Text(l10n.actionSeeAll)),
                child: activity.when(
                  loading: () =>
                      const Column(children: [Skeleton(height: 40), SizedBox(height: 8), Skeleton(height: 40)]),
                  error: (e, _) =>
                      ErrorState(error: e, compact: true, onRetry: () => ref.invalidate(recentActivityProvider)),
                  data: (logs) => logs.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: Space.md),
                          child: Text(l10n.activityEmpty, style: text.bodySmall),
                        )
                      : Column(children: [for (final log in logs) ActivityTile(log: log, dense: true)]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: AppColors.surface,
        borderRadius: Radii.card,
        child: InkWell(
          borderRadius: Radii.card,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: Space.md, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: Radii.card,
              border: Border.all(color: AppColors.divider),
            ),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.textPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
