import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../data/services/shared_place_service.dart';

/// Opens a Google Maps page out of sight and waits for its coordinates.
///
/// A business shared from Maps arrives as a link that carries a place id and
/// no position: Maps writes `@lat,lng` into the address bar only after its own
/// JavaScript has run. Loading the page in a WebView lets that happen, which
/// is the only way to read a shop's location without a paid Places key.
///
/// One pixel, behind everything, and gone the moment it answers.
class MapsPointResolver extends StatefulWidget {
  const MapsPointResolver({
    required this.url,
    required this.onResolved,
    this.timeout = const Duration(seconds: 20),
    super.key,
  });

  final Uri url;

  /// The point, or null when the page never showed one.
  final void Function(LatLng?) onResolved;

  final Duration timeout;

  @override
  State<MapsPointResolver> createState() => _MapsPointResolverState();
}

class _MapsPointResolverState extends State<MapsPointResolver> {
  late final WebViewController _controller;
  Timer? _poll;
  Timer? _deadline;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // Maps serves its full site, the one that rewrites the address bar,
      // only to something that looks like a real browser.
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onUrlChange: (change) => _consider(change.url),
          onPageFinished: _consider,
          onWebResourceError: (_) {},
        ),
      )
      ..loadRequest(widget.url);

    // The address bar is rewritten after the page settles, without any
    // navigation event on some versions, so it is also read on a timer.
    _poll = Timer.periodic(const Duration(milliseconds: 700), (_) async {
      if (_done) return;
      try {
        final href = await _controller.runJavaScriptReturningResult('location.href');
        _consider(href.toString());
      } on Object {
        // The page is not ready yet; the next tick will try again.
      }
    });
    _deadline = Timer(widget.timeout, () => _finish(null));
  }

  void _consider(String? url) {
    if (_done || url == null) return;
    final point = SharedPlaceService.pointIn(url);
    if (point != null) _finish(point);
  }

  void _finish(LatLng? point) {
    if (_done) return;
    _done = true;
    _poll?.cancel();
    _deadline?.cancel();
    widget.onResolved(point);
  }

  @override
  void dispose() {
    _done = true;
    _poll?.cancel();
    _deadline?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 1, height: 1, child: WebViewWidget(controller: _controller));
}
