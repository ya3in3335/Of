import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/errors/app_exception.dart';
import '../../core/l10n_ext.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/formatters.dart';
import 'auth_controller.dart';

/// Hands over to Google in the browser. Nothing happens on this screen after
/// the tap: the session comes back through the deep link and the router moves
/// on by itself, to the app or to the waiting screen.
class GoogleSignInButton extends ConsumerStatefulWidget {
  const GoogleSignInButton({super.key, this.onError});

  /// Shown on the calling screen, next to its own errors.
  final ValueChanged<String>? onError;

  @override
  ConsumerState<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends ConsumerState<GoogleSignInButton> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).signInWithGoogle();
    } on AppException catch (e) {
      if (mounted) widget.onError?.call(errorMessage(context, e));
    } finally {
      // The browser is open now; the button goes back to normal so a cancelled
      // sign-in does not leave it spinning for ever.
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
      onPressed: _busy ? null : _start,
      icon: _busy
          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.g_mobiledata_rounded, size: 26),
      label: Text(l10n.loginWithGoogle),
    );
  }
}

/// A thin "or" rule between the password form and the Google button.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Container(height: 1, color: AppColors.divider));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.sm),
            child: Text(
              context.l10n.loginOr,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: AppColors.textTertiary),
            ),
          ),
          line,
        ],
      ),
    );
  }
}
