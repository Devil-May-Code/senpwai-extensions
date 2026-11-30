@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/downloads/torrent_search.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import '../support/harness.dart';

void main() {
  late TorrentSearch nyaa;

  setUp(() => nyaa = ExtensionTorrentSearch(sourceOf(loadExtension('nyaa'))));

  test('search returns complete results', () async {
    final results = await nyaa.search('My Hero Academia');

    expect(results, isNotEmpty);
    for (final result in results) {
      expect(result.title, isNotEmpty);
      expect(result.torrentUrl, startsWith('https://nyaa.si/download/'));
      expect(result.sizeBytes, greaterThan(0));
      expect(result.seeders, greaterThanOrEqualTo(0));
      expect(result.leechers, greaterThanOrEqualTo(0));
    }
    expect(results.first.magnetUrl, startsWith('magnet:?'));
    // Sorted by seeders, as requested.
    expect(results.first.seeders, greaterThanOrEqualTo(results.last.seeders));
  });

  test('search without matches is empty', () async {
    expect(await nyaa.search('xyznonexistentanimexyz12345'), isEmpty);
  });

  // The queries the app builds for season packs, movies and episodes. Scoring
  // and file selection stay in the app; the index only has to return seeded
  // candidates.
  for (final query in [
    'Death Note',
    'Fullmetal Alchemist Brotherhood',
    'Steins;Gate',
    'Kimi no Na wa',
    'Koe no Katachi',
    'Spy x Family 01',
  ]) {
    test('finds seeded results for "$query"', () async {
      final results = await nyaa.search(query);
      expect(results.where((r) => r.seeders > 0), isNotEmpty);
    });
  }
}
