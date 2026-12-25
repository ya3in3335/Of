import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n_ext.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../data/models/profile.dart';
import '../../shared/widgets/buttons.dart';
import '../../shared/widgets/common.dart';
import 'auth_controller.dart';

/// The only screen an account sees between signing up and being approved. It
/// shows what the server says about this one account and nothing else, because
/// that is all a pending account is allowed to read.
class PendingApprovalScreen extends ConsumerStatefulWidget {
  const PendingApprovalScreen({super.key});

  @override
  ConsumerState<PendingApprovalScreen> createState() => _PendingApprovalScreenState();
}

class _PendingApprovalScreenState extends ConsumerState<PendingApprovalScreen> {
  bool _checked = false;

  Future<void> _recheck() async {
    await ref.read(authControllerProvider.notifier).recheckApproval();
    if (mounted) setState(() => _checked = true);
  }

  Future<void> _mailAdmin(String email) async {
    final uri = Uri(scheme: 'mailto', path: email);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final account = ref.watch(authControllerProvider.select((s) => s.account));
    final rejected = account?.isRejected ?? false;
    final adminEmail = account?.adminContactEmail;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandLogo(size: 96)),
                  const SizedBox(height: Space.xl),
                  Container(
                    width: 72,
                    height: 72,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: rejected ? AppColors.errorSoft : AppColors.warningSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      rejected ? Icons.block_rounded : Icons.hourglass_top_rounded,
                      size: 34,
                      color: rejected ? AppColors.error : AppColors.warning,
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  Text(
                    rejected ? l10n.rejectedTitle : l10n.pendingTitle,
                    style: text.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    rejected ? l10n.rejectedBody : l10n.pendingBody,
                    style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  if (account != null) ...[
                    const SizedBox(height: Space.lg),
                    Container(
                      padding: const EdgeInsets.all(Space.md),
                      decoration: AppDecorations.card(),
                      child: Row(
                        children: [
                          InitialsAvatar(
                            initials: _initials(account),
                            seed: account.username,
                            size: 40,
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(account.fullName, style: text.titleSmall),
                                Text(
                                  account.username,
                                  textDirection: TextDirection.ltr,
                                  style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_checked && !rejected) ...[
                    const SizedBox(height: Space.sm),
                    Text(
                      l10n.pendingStillWaiting,
                      style: text.bodySmall?.copyWith(color: AppColors.textTertiary),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: Space.xl),
                  if (!rejected)
                    AsyncButton(
                      label: l10n.pendingRecheck,
                      icon: Icons.refresh_rounded,
                      onPressed: _recheck,
                    ),
                  if (adminEmail != null && adminEmail.isNotEmpty) ...[
                    const SizedBox(height: Space.sm),
                    OutlinedButton.icon(
                      onPressed: () => _mailAdmin(adminEmail),
                      icon: const Icon(Icons.mail_outline_rounded, size: 18),
                      label: Text(l10n.pendingAsk),
                    ),
                  ],
                  const SizedBox(height: Space.sm),
                  TextButton.icon(
                    onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: Text(l10n.actionSignOut),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _initials(AccountStatus account) {
    final letters = initialLetters(account.fullName);
    if (letters.isEmpty) return '?';
    return (letters.first + (letters.length > 1 ? letters.last : '')).toUpperCase();
  }
}
