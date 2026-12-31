import 'package:flutter_test/flutter_test.dart';
import 'package:outifor/data/services/shared_place_service.dart';

void main() {
  group('reading a share from Google Maps', () {
    test('finds the link inside the text Maps sends', () {
      const text = 'Quincaillerie El Amir\nGhardaïa\nhttps://maps.app.goo.gl/aBcD1234';
      expect(SharedPlaceService.mapsLinkIn(text)?.host, 'maps.app.goo.gl');
    });

    test('ignores a link that is not Google Maps', () {
      expect(SharedPlaceService.mapsLinkIn('see https://example.com/place'), isNull);
      expect(SharedPlaceService.mapsLinkIn('no link at all'), isNull);
    });

    test('prefers the pinned point over the viewport centre', () {
      // !3d/!4d is the place itself; /@ is wherever the map happened to sit.
      const url =
          'https://www.google.com/maps/place/Shop/@36.4800000,2.8200000,17z/data=!4m6!3m5!1s0x0:0x0!8m2!3d36.4812345!4d2.8301234';
      final point = SharedPlaceService.pointIn(url);
      expect(point!.latitude, closeTo(36.4812345, 1e-7));
      expect(point.longitude, closeTo(2.8301234, 1e-7));
    });

    test('falls back to the viewport centre when there is no pin', () {
      const url = 'https://www.google.com/maps/@36.75,3.06,15z';
      final point = SharedPlaceService.pointIn(url);
      expect(point!.latitude, closeTo(36.75, 1e-7));
      expect(point.longitude, closeTo(3.06, 1e-7));
    });

    test('reads a plain coordinate query', () {
      final point = SharedPlaceService.pointIn('https://maps.google.com/?q=35.6971,-0.6308');
      expect(point!.latitude, closeTo(35.6971, 1e-7));
      expect(point.longitude, closeTo(-0.6308, 1e-7));
    });

    test('a short link alone carries no point', () {
      expect(SharedPlaceService.pointIn('https://maps.app.goo.gl/aBcD1234'), isNull);
    });

    test('reads the place name out of the path', () {
      const url = 'https://www.google.com/maps/place/Quincaillerie+El+Amir/@36.48,2.83,17z';
      expect(SharedPlaceService.nameInUrl(url), 'Quincaillerie El Amir');
    });

    test('decodes a name written in Arabic', () {
      const url = 'https://www.google.com/maps/place/%D9%85%D8%AD%D9%84/@36.48,2.83,17z';
      expect(SharedPlaceService.nameInUrl(url), 'محل');
    });

    test('a url with no place segment has no name', () {
      expect(SharedPlaceService.nameInUrl('https://www.google.com/maps/@36.48,2.83,17z'), isNull);
    });
  });

  group('more shapes', () {
    test('reads a pin whose exclamation marks were percent-encoded', () {
      // A link that travelled through another app can arrive encoded.
      const url = 'https://www.google.com/maps/place/Shop/data=%213m1%214b1%213d36.4812345%214d2.8301234';
      final point = SharedPlaceService.pointIn(url);
      expect(point!.latitude, closeTo(36.4812345, 1e-7));
      expect(point.longitude, closeTo(2.8301234, 1e-7));
    });

    test('reads coordinates out of a page body', () {
      expect(
        SharedPlaceService.pointIn('{"latitude":36.4812,"longitude":2.8301}')!.latitude,
        closeTo(36.4812, 1e-6),
      );
      expect(
        SharedPlaceService.pointIn('[null,null,35.6971,-0.6308]')!.longitude,
        closeTo(-0.6308, 1e-6),
      );
    });

    test('refuses an impossible or empty point', () {
      expect(SharedPlaceService.pointIn('https://maps.google.com/?q=0,0'), isNull);
      expect(SharedPlaceService.pointIn('https://maps.google.com/?q=200.5,2.0'), isNull);
    });
  });
}
