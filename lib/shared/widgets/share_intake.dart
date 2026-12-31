import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n_ext.dart';
import '../../core/providers.dart';
import '../../core/router/app_router.dart';
import '../../data/services/shared_place_service.dart';
import 'feedback.dart';
import 'maps_point_resolver.dart';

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

  /// Set while a business link is being opened out of sight to read its point.
  Uri? _resolving;
  String? _resolvingName;
  String? _resolvingText;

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
    final read = await ref.read(sharedPlaceServiceProvider).read(text);
    if (!mounted) return;

    if (read.place != null) {
      _deliver(read.place!);
      return;
    }
    if (read.needsBrowser) {
      setState(() {
        _resolving = read.pageUrl;
        _resolvingName = read.name;
        _resolvingText = text;
      });
      // Open the form straight away rather than holding the user on a banner:
      // reading the page takes a few seconds, and the point drops into the
      // form by itself the moment it is known.
      _openForm();
      return;
    }
    _reportUnreadable(text);
  }

  void _onResolved(LatLng? point) {
    final name = _resolvingName;
    final text = _resolvingText;
    setState(() {
      _resolving = null;
      _resolvingName = null;
      _resolvingText = null;
    });
    if (point == null) {
      _reportUnreadable(text ?? '');
      return;
    }
    _deliver(SharedPlace(point: point, name: name, rawText: text));
  }

  void _reportUnreadable(String text) {
    // Shared text that is not a Maps link is not an error worth a message;
    // the user may simply have shared something else into the app.
    if (SharedPlaceService.mapsLinkIn(text) == null) return;
    showToast(context, context.l10n.shareLinkUnreadable, kind: ToastKind.error);
  }

  void _deliver(SharedPlace place) {
    ref.read(pendingSharedPlaceProvider.notifier).put(place);
    _openForm();
  }

  void _openForm() {
    final router = ref.read(routerProvider);
    final here = router.routerDelegate.currentConfiguration.uri.path;
    // A form already on screen picks the place up itself; pushing another one
    // would throw away whatever has been typed into it.
    final onForm = here.startsWith(Routes.newCustomer) || here.contains('/edit');
    if (!onForm) router.go(Routes.newCustomer);
  }

  @override
  Widget build(BuildContext context) {
    final url = _resolving;
    if (url == null) return widget.child;

    return Stack(
      children: [
        widget.child,
        // One pixel, out of sight. It has to be in the tree to run at all,
        // but the user is already filling the form and never sees it.
        Positioned(left: -4, top: -4, child: MapsPointResolver(url: url, onResolved: _onResolved)),
      ],
    );
  }
}
