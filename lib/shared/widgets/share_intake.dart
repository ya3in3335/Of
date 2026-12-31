import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n_ext.dart';
import '../../core/providers.dart';
import '../../core/router/app_router.dart';
import '../../data/services/shared_place_service.dart';
import 'feedback.dart';

/// Catches a place shared in from Google Maps and takes the user to the
/// customer form with the point already set.
///
/// Mounted once, above the router, because a share can arrive at any moment:
/// on a cold start it rides in on the launch intent, and while the app is open
/// it comes through the event channel.
class ShareIntake extends ConsumerStatefulWidget {
  const ShareIntake({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<ShareIntake> createState() => _ShareIntakeState();
}

class _ShareIntakeState extends ConsumerState<ShareIntake> {
  StreamSubscription<String>? _sub;

  @override
  void initState() {
    super.initState();
    final service = ref.read(sharedPlaceServiceProvider);
    _sub = service.incoming.listen(_handle);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await service.takeInitialShare();
      if (initial != null) await _handle(initial);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _handle(String text) async {
    final place = await ref.read(sharedPlaceServiceProvider).resolve(text);
    if (!mounted) return;
    if (place == null) {
      // Shared text that is not a Maps link is not an error worth a dialog;
      // the user may simply have shared something else into the app.
      if (SharedPlaceService.mapsLinkIn(text) != null) {
        showToast(context, context.l10n.shareLinkUnreadable, kind: ToastKind.error);
      }
      return;
    }
    ref.read(pendingSharedPlaceProvider.notifier).state = place;

    final router = ref.read(routerProvider);
    final here = router.routerDelegate.currentConfiguration.uri.path;
    // A form already on screen picks the place up itself; pushing another one
    // would throw away whatever has been typed into it.
    final onForm = here.startsWith(Routes.newCustomer) || here.contains('/edit');
    if (!onForm) router.go(Routes.newCustomer);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
