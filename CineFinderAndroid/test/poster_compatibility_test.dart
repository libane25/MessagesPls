import 'package:flutter_test/flutter_test.dart';
import 'package:cinefinder/models.dart';

void main() {
  group('MetaItem poster compatibility', () {
    test('reads MovieBox APK-observed cover and banner fields', () {
      // Field names confirmed in the supplied MovieBox APK's DEX strings.
      final item = MetaItem.fromJson({
        'id': 'movie-123',
        'type': 'movie',
        'name': 'Sample Movie',
        'cover': 'https://pacdn.aoneroom.com/poster.jpg',
        'bannerImage': 'https://vacdn.hakunaymatata.com/banner.jpg',
        'logoUrl': 'https://sacdn.hakunaymatata.com/logo.png',
      });

      expect(item.poster, 'https://pacdn.aoneroom.com/poster.jpg');
      expect(item.background, 'https://vacdn.hakunaymatata.com/banner.jpg');
      expect(item.logo, 'https://sacdn.hakunaymatata.com/logo.png');
    });

    test('accepts coverUrl when cover is absent', () {
      final item = MetaItem.fromJson({
        'id': 'movie-456',
        'name': 'Another Movie',
        'coverUrl': 'https://pacdn.aoneroom.com/cover.jpg',
      });

      expect(item.poster, 'https://pacdn.aoneroom.com/cover.jpg');
    });

    test('keeps existing Cinemeta fields higher priority', () {
      final item = MetaItem.fromJson({
        'id': 'tt1234567',
        'name': 'Existing Movie',
        'poster': 'https://images.example/poster.jpg',
        'cover': 'https://pacdn.aoneroom.com/cover.jpg',
        'background': 'https://images.example/background.jpg',
        'bannerImage': 'https://vacdn.hakunaymatata.com/banner.jpg',
        'logo': 'https://images.example/logo.png',
        'logoUrl': 'https://sacdn.hakunaymatata.com/logo.png',
      });

      expect(item.poster, 'https://images.example/poster.jpg');
      expect(item.background, 'https://images.example/background.jpg');
      expect(item.logo, 'https://images.example/logo.png');
    });

    test('keeps missing image fields nullable', () {
      final item = MetaItem.fromJson({
        'id': 'movie-789',
        'name': 'No Artwork',
      });

      expect(item.poster, isNull);
      expect(item.background, isNull);
      expect(item.logo, isNull);
    });
  });
}
