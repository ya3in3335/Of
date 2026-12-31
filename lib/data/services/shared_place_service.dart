import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// What a share turned out to be.
///
/// Either the point was in the link, or the link leads to a page that only
/// writes its coordinates into the address bar once Maps' own JavaScript has
/// run — which is what a business listing does, and is why [pageUrl] exists.
class ReadShare {
  const ReadShare({this.place, this.pageUrl, this.name});

  final SharedPlace? place;
  final Uri? pageUrl;
  final String? name;

  bool get needsBrowser => place == null && pageUrl != null;
}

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
/// The link format is Google's own and is not a published API, so the reader
/// is deliberately forgiving: several shapes are understood, in the URL and in
/// the page it leads to, and anything else is reported as unreadable rather
/// than guessed at.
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
  ///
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
          host == 'maps.google.com' ||
          host.endsWith('google.com') ||
          host.endsWith('google.dz');
      if (isMaps) return uri;
    }
    return null;
  }

  /// The name Maps put on its own line above the link, if it did.
  static String? _nameFromText(String text) {
    for (final line in text.split('\n')) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('http')) continue;
      return t.length > 120 ? t.substring(0, 120) : t;
    }
    return null;
  }

  // Google writes the chosen place as !3d<lat>!4d<lng>; the ! survives as %21
  // when the link has been encoded on its way through another app.
  static final _pin = RegExp(r'(?:!|%21)3d(-?\d+\.\d+)(?:!|%21)4d(-?\d+\.\d+)');
  static final _at = RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)');
  static final _pair = RegExp(r'(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)');
  // Shapes that only ever turn up inside the page body.
  static final _json = RegExp(r'"latitude"\s*:\s*(-?\d+\.\d+)\s*,\s*"longitude"\s*:\s*(-?\d+\.\d+)');
  static final _array = RegExp(r'\[null,null,(-?\d+\.\d+),(-?\d+\.\d+)\]');

  static LatLng? _valid(String lat, String lng) {
    final a = double.tryParse(lat);
    final b = double.tryParse(lng);
    if (a == null || b == null) return null;
    if (a.abs() > 90 || b.abs() > 180) return null;
    if (a == 0 && b == 0) return null;
    return LatLng(a, b);
  }

  /// Coordinates written anywhere in [source] — a URL or a page body.
  ///
  /// Order matters: the pinned place first, the map's centre only as a last
  /// resort, because the centre can sit a street away from the shop.
  static LatLng? pointIn(String source) {
    final texts = <String>[source];
    try {
      final decoded = Uri.decodeFull(source);
      if (decoded != source) texts.add(decoded);
    } on ArgumentError {
      // Not valid percent-encoding; the raw text is all there is.
    }
    for (final re in [_pin, _json, _array, _at]) {
      for (final text in texts) {
        final m = re.firstMatch(text);
        if (m == null) continue;
        final point = _valid(m.group(1)!, m.group(2)!);
        if (point != null) return point;
      }
    }
    for (final text in texts) {
      final uri = Uri.tryParse(text.trim());
      if (uri == null) continue;
      for (final key in const ['q', 'query', 'destination', 'daddr', 'll', 'center', 'sll', 'viewpoint']) {
        final value = uri.queryParameters[key];
        if (value == null) continue;
        final m = _pair.firstMatch(value);
        if (m == null) continue;
        final point = _valid(m.group(1)!, m.group(2)!);
        if (point != null) return point;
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
    if (rest.isEmpty || rest.startsWith('@')) return null;
    try {
      final name = Uri.decodeComponent(rest.replaceAll('+', ' ')).trim();
      return name.isEmpty ? null : name;
    } on FormatException {
      return null;
    }
  }

  static final _metaRedirect = RegExp(
    '<meta[^>]+http-equiv=["\']?refresh["\']?[^>]+content=["\'][^"\']*url=([^"\'>]+)',
    caseSensitive: false,
  );
  static final _scriptRedirect = RegExp('location(?:\\.href)?\\s*=\\s*["\']([^"\']+)["\']');
  static final _title = RegExp('<title>([^<]{1,160})</title>', caseSensitive: false);

  /// The page title, minus the "- Google Maps" tail.
  static String? _nameInBody(String body) {
    final m = _title.firstMatch(body);
    if (m == null) return null;
    final raw = m.group(1)!.replaceAll(RegExp(r'\s*[-\u2013]\s*Google Maps\s*$'), '').trim();
    return raw.isEmpty ? null : raw;
  }

  /// Reads a share: finds the link, expands it if it is a short one, and pulls
  /// out the point and the name. null when the text holds no Maps link or the
  /// link leads to no coordinates.
  Future<SharedPlace?> resolve(String text) async => (await read(text)).place;

  /// Reads a share: finds the link, expands it, and pulls out the point and
  /// the name. When the page holds the point only behind JavaScript, the URL
  /// to open comes back instead, for the caller to load in a WebView.
  Future<ReadShare> read(String text) async {
    try {
      return await _read(text);
    } on Object {
      return const ReadShare();
    }
  }

  Future<ReadShare> _read(String text) async {
    final link = mapsLinkIn(text);
    if (link == null) return const ReadShare();

    final fallbackName = _nameFromText(text);
    var current = link;

    // A short link redirects, sometimes more than once, to the long URL. A
    // consent page counts as a hop too.
    for (var hop = 0; hop < 8; hop++) {
      final url = current.toString();
      final direct = pointIn(url);
      if (direct != null) {
        return ReadShare(
          place: SharedPlace(point: direct, name: nameInUrl(url) ?? fallbackName, rawText: text),
        );
      }

      // Google's consent page carries the real destination with it.
      final onward = current.queryParameters['continue'];
      if (current.host.contains('consent.google') && onward != null) {
        final next = Uri.tryParse(onward);
        if (next != null) {
          current = next;
          continue;
        }
      }

      final request = http.Request('GET', current)..followRedirects = false;
      request.headers.addAll({
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
        'Accept': 'text/html,application/xhtml+xml',
        'Accept-Language': 'ar,fr;q=0.8,en;q=0.6',
      });
      final response = await _client.send(request).timeout(const Duration(seconds: 15));

      final location = response.headers['location'];
      if (response.statusCode >= 300 && response.statusCode < 400 && location != null) {
        await response.stream.drain<void>();
        current = current.resolve(location);
        continue;
      }

      final body = await response.stream.bytesToString();
      final inBody = pointIn(body);
      final name = nameInUrl(url) ?? _nameInBody(body) ?? fallbackName;
      if (inBody != null) {
        return ReadShare(place: SharedPlace(point: inBody, name: name, rawText: text));
      }

      // Some pages redirect with markup rather than a header.
      final meta = _metaRedirect.firstMatch(body) ?? _scriptRedirect.firstMatch(body);
      if (meta != null) {
        final next = Uri.tryParse(meta.group(1)!.replaceAll('&amp;', '&'));
        if (next != null) {
          current = current.resolve(next.toString());
          continue;
        }
      }

      // A business listing: the point exists, but only once Maps has run.
      return ReadShare(pageUrl: current, name: name);
    }
    return ReadShare(pageUrl: current, name: fallbackName);
  }
}
