import 'package:cinefinder/api.dart';
import 'package:cinefinder/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hash-only stream preserved and marked unsupported', () {
    final s = StreamItem.fromJson('Addon', {
      'name': 'Addon 1080p',
      'title': 'Movie.2026.1080p\n👤 42 💾 1.4 GB',
      'infoHash': 'abc123',
      'fileIdx': 2,
      'sources': ['tracker:udp://x'],
    });
    expect(s.isDirect, isFalse);
    expect(s.isHashOnly, isTrue);
    expect(s.infoHash, 'abc123');
    expect(s.fileIdx, 2);
    expect(s.quality, '1080P');
    expect(s.sizeText, '1.4 GB');
    expect(s.detailText, contains('not supported'));
  });

  test('direct stream plays/downloads', () {
    final s = StreamItem.fromJson('Addon', {
      'url': 'https://example.com/Movie%202026.mkv',
      'behaviorHints': {'filename': 'Movie 2026.mkv'},
    });
    expect(s.isDirect, isTrue);
    expect(s.fileNameHint, 'Movie 2026.mkv');
  });

  test('m3u parse with logos and groups', () {
    final channels = Api.parseM3u('''
#EXTM3U
#EXTINF:-1 tvg-logo="https://x/logo.png" group-title="News",Channel One
https://x/one.m3u8
#EXTINF:-1,Channel Two
https://x/two.m3u8
''');
    expect(channels.length, 2);
    expect(channels.first.logo, 'https://x/logo.png');
    expect(channels.first.group, 'News');
  });

  test('manifest url normalisation', () {
    expect(Api.normalizeManifestUrl('example.com/addon'),
        'https://example.com/addon/manifest.json');
    expect(Api.normalizeManifestUrl('https://x/manifest.json'),
        'https://x/manifest.json');
  });
}
