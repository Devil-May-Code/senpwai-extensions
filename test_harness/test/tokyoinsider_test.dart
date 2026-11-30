import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import 'support/harness.dart';

const _base = 'https://www.tokyoinsider.com';
const _animePath = 'B/Boku_no_Hero_Academia_2nd_Season_(TV)';
const _animeUrl = '$_base/anime/$_animePath';
const _episodeUrl = '$_animeUrl/episode/3';

void main() {
  late FixtureSite site;
  late ExtensionSourceClient source;

  setUp(() {
    site = FixtureSite();
    source = sourceOf(loadExtension('tokyoinsider', site: site));
  });

  const anime = ExtensionAnime(id: _animePath, title: 'Boku no Hero Academia');
  const episode = ExtensionEpisode(number: 3, id: _episodeUrl);

  group('search', () {
    const catalogue = '''
      <div class="c_h2"><a href="/anime/A/Show_A_(TV)">Show A</a></div>
      <div class="c_h2b"><a href="/anime/B/Show_B_(Movie)">Show B</a></div>
      <div class="c_h2"><a href="/anime/C/Untitled"></a></div>
      <div class="other"><a href="/anime/D/Ignored">Ignored</a></div>
    ''';

    test('returns the catalogue from both row styles', () async {
      site.on('$_base/anime/list', catalogue);

      final results = await source.search('Show');

      expect(results.map((r) => r.id), ['A/Show_A_(TV)', 'B/Show_B_(Movie)']);
      expect(results.map((r) => r.title), ['Show A', 'Show B']);
    });

    test('loads the catalogue once for parallel searches', () async {
      site.on('$_base/anime/list', catalogue);

      final results = await Future.wait([
        source.search('Show A'),
        source.search('Show B'),
      ]);
      await source.search('Show C');

      expect(results.map((r) => r.length), [2, 2]);
      expect(site.requests, hasLength(1));
    });

    test('fails on an empty catalogue', () async {
      site.on('$_base/anime/list', '<div></div>');

      await expectLater(
        source.search('Show'),
        throwsFailure('TokyoInsider anime list is empty'),
      );
    });
  });

  group('episodes', () {
    test('decode encoded rows and keep only episodes', () async {
      final encode = _encoder('Qrpbqre-Frrq');
      site.on(_animeUrl, '''
        <script>var K = r13("Qrpbqre-Frrq"); function r13(s) { return s; }</script>
        ${_episodeRow('episode', 1, encode('/anime/$_animePath/episode/1'))}
        ${_episodeRow('Episode', 2, encode('/anime/$_animePath/episode/2'))}
        ${_episodeRow('ova', 1, encode('/anime/$_animePath/ova/1'))}
      ''');

      final episodes = await source.episodes(anime, from: 1, to: 2);

      expect(episodes.map((e) => e.number), [1, 2]);
      expect(episodes.first.id, '$_animeUrl/episode/1');
    });

    test('refuse a decoded url that is not an episode page', () async {
      final encode = _encoder('Frrq');
      site.on(_animeUrl, '''
        <script>var K = r13("Frrq");</script>
        ${_episodeRow('episode', 1, encode('/somewhere/else'))}
      ''');

      await expectLater(
        source.episodes(anime, from: 1, to: 1),
        throwsFailure('Decoded TokyoInsider episode url is invalid'),
      );
    });

    test('fail without the decoder key', () async {
      site.on(_animeUrl, _episodeRow('episode', 1, ('abc', 'def')));

      await expectLater(
        source.episodes(anime, from: 1, to: 1),
        throwsFailure('Could not find TokyoInsider download decoder key'),
      );
    });

    test('read legacy rows and their episode numbers', () async {
      site.on(_animeUrl, '''
        <div class="c_h2"><div><a href="/anime/$_animePath/episode/1">Boku no Hero Academia 2nd Season episode 1</a></div></div>
        <div class="c_h2b"><div><a href="/anime/$_animePath/episode/2">Boku no Hero Academia 2nd Season Ep. 2</a></div></div>
        <div class="c_h2"><div><a href="/anime/$_animePath/episode/25">Boku no Hero Academia 2nd Season 25</a></div></div>
      ''');

      final episodes = await source.episodes(anime, from: 1, to: 25);

      expect(episodes.map((e) => e.number), [1, 2, 25]);
      expect(episodes.last.id, '$_animeUrl/episode/25');
    });
  });

  group('links', () {
    const file = '[HorribleSubs] Boku no Hero Academia - 16 [1080p].mkv';
    final fileUrl =
        'https://media.tokyoinsider.com:8080/B/Boku_no_Hero/${Uri.encodeComponent(file)}';

    test('decode one link per file, named after it', () async {
      final encode = _encoder('Frrq');
      site.on(_episodeUrl, '''
        <script>var K = r13("Frrq");</script>
        ${_fileRow('c_h2', encode(fileUrl))}
        ${_fileRow('c_h2b', encode('$fileUrl?mirror=2'))}
        ${_fileRow('c_h2', encode('https://media.tokyoinsider.com:8080/B/Boku_no_Hero/Boku%20no%20Hero%2016%20%5BDub%5D%20720p.mp4'))}
      ''');

      final links = await source.links(anime, episode);

      expect(links.map((l) => l.id), [file, 'Boku no Hero 16 [Dub] 720p.mp4']);
      expect(links.first.url, fileUrl);
      expect(links.first.fileName, file);
      expect(links.map((l) => l.resolution?.value), [1080, 720]);
    });

    test('refuse a decoded url without a file name', () async {
      final encode = _encoder('Frrq');
      site.on(_episodeUrl, '''
        <script>var K = r13("Frrq");</script>
        ${_fileRow('c_h2', encode('not a url'))}
      ''');

      await expectLater(
        source.links(anime, episode),
        throwsFailure('Decoded TokyoInsider download url is invalid'),
      );
    });

    test('read legacy rows', () async {
      site.on(_episodeUrl, '''
        <div class="c_h2"><div><a href="https://media.tokyoinsider.com:8080/a.mkv">$file</a></div></div>
        <div class="c_h2b"><div><a href="/download/b.mkv">Boku no Hero Academia - 16 [480p].mkv</a></div></div>
      ''');

      final links = await source.links(anime, episode);

      expect(links.map((l) => l.url), [
        'https://media.tokyoinsider.com:8080/a.mkv',
        '$_base/download/b.mkv',
      ]);
      expect(links.map((l) => l.resolution?.value), [1080, 480]);
    });
  });
}

String _episodeRow(String type, int number, (String, String) data) =>
    '<div class="episode"><span class="download-link" '
    'data-a="${data.$1}" data-b="${data.$2}">'
    '<em>$type</em> <strong>$number</strong></span></div>';

String _fileRow(String rowClass, (String, String) data) =>
    '<div class="$rowClass"><div><span class="dlk" '
    'data-a="${data.$1}" data-b="${data.$2}">Download</span></div></div>';

/// Encodes links the way TokyoInsider's pages do: XOR with
/// `rot13(reverse(seed))`, base64, rot13 and reversed, split across
/// `data-a` and `data-b`.
(String, String) Function(String) _encoder(String seed) {
  final key = _rot13(_reverse(seed)).codeUnits;
  return (plain) {
    final bytes = [
      for (final (index, unit) in plain.codeUnits.indexed)
        unit ^ key[index % key.length],
    ];
    final payload = _reverse(_rot13(base64.encode(bytes)));
    final split = payload.length ~/ 3;
    return (payload.substring(0, split), payload.substring(split));
  };
}

String _reverse(String value) => value.split('').reversed.join();

String _rot13(String value) => value.replaceAllMapped(RegExp('[a-zA-Z]'), (m) {
  final code = m[0]!.codeUnitAt(0);
  final base = code <= 90 ? 65 : 97;
  return String.fromCharCode((code - base + 13) % 26 + base);
});
