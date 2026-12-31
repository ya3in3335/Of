import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// A place the user picked in Google Maps and shared into OUTIFOR.
class SharedPlace {
  const SharedPlace({required this.point, this.name, this.rawText});

  final LatLng point;

  /// The shop's name, when the shared link carried one.
  final String? name;

  /// Everything Maps sent, kept so the form can show what was shared.
  final String? rawText;
}

/// Turns the text shared from Google Maps into a point on the map.
///
/// Maps cannot return a result to an app, so this is the way round it: the
/// user searches in Maps, taps Share, picks OUTIFOR, and the link that arrives
/// pins the exact spot. It costs nothing and needs no API key.
///
/// The link format is Google's own and is not a published API, so parsing is
/// deliberately forgiving: four shapes are understood, and anything else is
/// simply reported as unreadable rather than guessed at.
class SharedPlaceService {
  SharedPlaceService({http.Client? client}) : _client = client ?? http.Client();

  static const _method = MethodChannel('dz.outifor/share');
  static const _events = EventChannel('dz.outifor/share-events');

  final http.Client _client;

  /// Text shared while the app was closed. Returns null on anything but
  /// Android, and only once per share.
  Future<String?> takeInitialShare() async {
    try {
      return await _method.invokeMethod<String>('takeInitialShare');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Text shared while the app is running.
  /// Errors are swallowed: on a platform with no such channel the app simply
  /// never receives a share, which is not a failure worth surfacing.
  Stream<String> get incoming => _events
      .receiveBroadcastStream()
      .handleError((Object _) {})
      .map((e) => e as String)
      .where((s) => s.trim().isNotEmpty);

  static final _url = RegExp(r'https?://[^\s<>"]+');

  /// The first Google Maps link in [text], if any.
  static Uri? mapsLinkIn(String text) {
    for (final match in _url.allMatches(text)) {
      final uri = Uri.tryParse(match.group(0)!);
      if (uri == null) continue;
      final host = uri.host.toLowerCase();
      final isMaps =
          host == 'maps.app.goo.gl' ||
          host == 'goo.gl' ||
          host.endsWith('google.com') ||
          host.endsWith('google.dz') ||
          host == 'maps.google.com';
      if (isMaps) return uri;
    }
    return null;
  }

  /// The name Maps put on its own line above the link, if it did.
  static String? _nameFromText(String text) {
    for (final line in text.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (t.startsWith('http')) continue;
      // Maps writes the place name first and the address second; the name is
      // the useful one, and an address line is recognisable by its commas.
      return t.length > 120 ? t.substring(0, 120) : t;
    }
    return null;
  }

  static final _pin = RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)');
  static final _at = RegExp(r'/@(-?\d+\.\d+),(-?\d+\.\d+)');
  static final _pair = RegExp(r'^\s*(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)\s*$');

  /// Coordinates written anywhere in [source] — a URL or a page body.
  static LatLng? pointIn(String source) {
    final pin = _pin.firstMatch(source);
    if (pin != null) return LatLng(double.parse(pin.group(1)!), double.parse(pin.group(2)!));
    final at = _at.firstMatch(source);
    if (at != null) return LatLng(double.parse(at.group(1)!), double.parse(at.group(2)!));
    final uri = Uri.tryParse(source.trim());
    if (uri != null) {
      for (final key in const ['q', 'query', 'destination', 'll', 'center']) {
        final value = uri.queryParameters[key];
        if (value == null) continue;
        final m = _pair.firstMatch(value);
        if (m != null) return LatLng(double.parse(m.group(1)!), double.parse(m.group(2)!));
      }
    }
    return null;
  }

  /// The place name Maps puts in the path: `/maps/place/<name>/@…`
  static String? nameInUrl(String url) {
    final i = url.indexOf('/place/');
    if (i < 0) return null;
    var rest = url.substring(i + 7);
    final end = rest.indexOf('/');
    if (end >= 0) rest = rest.substring(0, end);
    if (rest.isEmpty) return null;
    try {
      return Uri.decodeComponent(rest.replaceAll('+', ' ')).trim();
    } on FormatException {
      return null;
    }
  }

  /// Reads a share: finds the link, expands it if it is a short one, and
  /// pulls out the point and the name. null when the text holds no Maps link
  /// or the link carries no coordinates.
  Future<SharedPlace?> resolve(String text) async {
    final link = mapsLinkIn(text);
    if (link == null) return null;

    final fallbackName = _nameFromText(text);
    var current = link;

    // Short links redirect to the long one that carries the coordinates.
    for (var hop = 0; hop < 5; hop++) {
      final direct = pointIn(current.toString());
      if (direct != null) {
        return SharedPlace(
          point: direct,
          name: nameInUrl(current.toString()) ?? fallbackName,
          rawText: text,
        );
      }
      final request = http.Request('GET', current)..followRedirects = false;
      request.headers['User-Agent'] = 'Mozilla/5.0 (Android) OUTIFOR';
      http.StreamedResponse response;
      try {
        response = await _client.send(request).timeout(const Duration(seconds: 12));
      } on Exception {
        return null;
      }
      final location = response.headers['location'];
      if (response.isRedirect && location != null) {
        current = current.resolve(location);
        await response.stream.drain<void>();
        continue;
      }
      // Last hop: the coordinates may only be in the page itself.
      final body = await response.stream.bytesToString();
      final inBody = pointIn(body);
      if (inBody == null) return null;
      return SharedPlace(
        point: inBody,
        name: nameInUrl(current.toString()) ?? fallbackName,
        rawText: text,
      );
    }
    return null;
  }
}
