import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/app_config.dart';
import '../../core/errors/app_exception.dart';
import '../../core/l10n_ext.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/formatters.dart';
import '../../shared/widgets/buttons.dart';
import '../../shared/widgets/common.dart';
import 'auth_controller.dart';
import 'google_button.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Sign-up with the person's own email. The account it creates can read
/// nothing: the server keeps it inactive until an administrator approves it,
/// and this screen says so before anyone fills it in.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _error = null;
      _notice = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .signUp(email: _email.text, password: _password.text, fullName: _name.text);
      // Either the router moves to the waiting screen, or the project asks for
      // an email confirmation first and we stay here to say so.
      if (mounted && ref.read(authControllerProvider).phase == AuthPhase.signedOut) {
        setState(() => _notice = context.l10n.signupCheckEmail);
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _error = errorMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: Text(l10n.signupTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: BrandLogo(size: 96)),
                      const SizedBox(height: Space.lg),
                      Container(
                        padding: const EdgeInsets.all(Space.sm),
                        decoration: BoxDecoration(color: AppColors.infoSoft, borderRadius: Radii.field),
                        child: Row(
                          children: [
                            const Icon(Icons.how_to_reg_outlined, size: 20, color: AppColors.blue),
                            const SizedBox(width: Space.xs),
                            Expanded(child: Text(l10n.signupSubtitle, style: text.bodySmall)),
                          ],
                        ),
                      ),
                      if (_error != null || _notice != null) ...[
                        const SizedBox(height: Space.md),
                        Container(
                          padding: const EdgeInsets.all(Space.sm),
                          decoration: BoxDecoration(
                            color: _error != null ? AppColors.errorSoft : AppColors.successSoft,
                            borderRadius: Radii.field,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _error != null ? Icons.error_outline_rounded : Icons.mark_email_unread_outlined,
                                size: 20,
                                color: _error != null ? AppColors.error : AppColors.success,
                              ),
                              const SizedBox(width: Space.xs),
                              Expanded(child: Text(_error ?? _notice!, style: text.bodySmall)),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.lg),
                      TextFormField(
                        controller: _name,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.name],
                        decoration: InputDecoration(
                          labelText: l10n.signupFullName,
                          prefixIcon: const Icon(Icons.badge_outlined),
                        ),
                        validator: (v) => (v == null || v.trim().length < 2) ? l10n.validationRequired : null,
                      ),
                      const SizedBox(height: Space.md),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [AutofillHints.email],
                        decoration: InputDecoration(
                          labelText: l10n.signupEmail,
                          prefixIcon: const Icon(Icons.alternate_email_rounded),
                        ),
                        validator: (v) =>
                            _emailPattern.hasMatch((v ?? '').trim()) ? null : l10n.validationEmail,
                      ),
                      const SizedBox(height: Space.md),
                      TextFormField(
                        controller: _password,
                        obscureText: _obscure,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.newPassword],
                        decoration: InputDecoration(
                          labelText: l10n.signupPassword,
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            tooltip: _obscure ? l10n.actionShowPassword : l10n.actionHidePassword,
                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                        validator: (v) => (v ?? '').length < 8 ? l10n.validationPasswordShort : null,
                      ),
                      const SizedBox(height: Space.md),
                      TextFormField(
                        controller: _confirm,
                        obscureText: _obscure,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: l10n.signupConfirm,
                          prefixIcon: const Icon(Icons.lock_reset_rounded),
                        ),
                        validator: (v) => v == _password.text ? null : l10n.validationPasswordMatch,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: Space.xl),
                      AsyncButton(label: l10n.signupButton, icon: Icons.send_rounded, onPressed: _submit),
                      if (AppConfig.googleSignIn) ...[
                        const OrDivider(),
                        GoogleSignInButton(onError: (m) => setState(() => _error = m)),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.googleNewAccount,
                          style: text.bodySmall?.copyWith(color: AppColors.textTertiary),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      const SizedBox(height: Space.sm),
                      TextButton(
                        onPressed: () => context.go(Routes.login),
                        child: Text(l10n.signupHaveAccount),
                      ),
                    ],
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
