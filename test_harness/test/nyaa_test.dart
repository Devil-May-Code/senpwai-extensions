import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/downloads/torrent_search.dart';
import 'package:senpwai/extensions/js/extension_source.dart';
import 'package:senpwai/extensions/js/js_extension.dart';

import 'support/harness.dart';

const _base = 'https://nyaa.si';

void main() {
  late FixtureSite site;
  late JsExtension extension;
  late TorrentSearch nyaa;

  setUp(() {
    site = FixtureSite();
    extension = loadExtension('nyaa', site: site);
    nyaa = ExtensionTorrentSearch(sourceOf(extension));
  });

  Future<List<TorrentResult>> search(String rows) {
    site.on(_base, '<table><tbody>$rows</tbody></table>');
    return nyaa.search('Frieren');
  }

  test('asks for the first page, most seeded first', () async {
    await search('');

    expect(site.requests.single.uri.queryParameters, {
      'q': 'Frieren',
      'c': '1_2',
      'f': '0',
      's': 'seeders',
      'o': 'desc',
      'p': '1',
    });
  });

  test('settings pick the category, trusted filter and extra terms', () async {
    extension.settings = extension.manifest.settingValues({
      'category': 'raw',
      'trustedOnly': true,
      'extraTerms': ' SubsPlease ',
    });

    final results = await search('''
      ${_row(category: 'Anime - English-translated')}
      ${_row(category: 'Anime - Raw', id: 2)}
    ''');

    expect(site.requests.single.uri.queryParameters, {
      'q': 'Frieren SubsPlease',
      'c': '1_4',
      'f': '2',
      's': 'seeders',
      'o': 'desc',
      'p': '1',
    });
    expect(results.map((r) => r.torrentUrl), [
      'https://nyaa.si/download/2.torrent',
    ]);
  });

  test('reads every column and binary size units', () async {
    final results = await search('''
      ${_row(size: '1.5 GiB', timestamp: 1700000000)}
      ${_row(size: '512 MiB', timestamp: 1700000100, id: 2)}
      ${_row(size: '2 KiB', timestamp: 1700000200, id: 3)}
      ${_row(size: '1.1 TiB', id: 4)}
      ${_row(size: '900.0 B', id: 5)}
    ''');

    expect(results.map((r) => r.sizeBytes), [
      1610612736,
      512 * 1024 * 1024,
      2 * 1024,
      (1.1 * 1024 * 1024 * 1024 * 1024).round(),
      900,
    ]);
    final first = results.first;
    expect(first.title, '[Group] Frieren - 01 [1080p]');
    expect(first.torrentUrl, 'https://nyaa.si/download/1.torrent');
    expect(first.magnetUrl, 'magnet:?xt=urn:btih:1');
    expect(first.seeders, 20);
    expect(first.leechers, 3);
    expect(first.downloads, 99);
    expect(first.publishedAt.millisecondsSinceEpoch, 1700000000000);
  });

  test('includes trusted and remake rows and skips comment links', () async {
    final results = await search('''
      ${_row(id: 1, title: '[SubsPlease] Tongari Boushi no Atelier - 01 (1080p) [0D8AE311].mkv', rowClass: 'success', comments: 4)}
      ${_row(id: 2, title: '[ASW] Tongari Boushi no Atelier - 01 [1080p HEVC x265 10Bit][AAC]', rowClass: 'danger', size: '363.1 MiB')}
    ''');

    expect(results.map((r) => r.title), [
      '[SubsPlease] Tongari Boushi no Atelier - 01 (1080p) [0D8AE311].mkv',
      '[ASW] Tongari Boushi no Atelier - 01 [1080p HEVC x265 10Bit][AAC]',
    ]);
    expect(results.last.torrentUrl, 'https://nyaa.si/download/2.torrent');
  });

  test('keeps only English-translated anime', () async {
    final results = await search('''
      ${_row(category: 'Anime - Non-English-translated')}
      ${_row(category: 'Literature - English-translated', id: 2)}
      ${_row(category: 'Anime - Raw', id: 3)}
    ''');

    expect(results, isEmpty);
  });

  test('skips malformed rows and keeps their neighbours', () async {
    final results = await search('''
      <tr><td><a title="Anime - English-translated"></a></td></tr>
      ${_row()}
      <tr>
        <td><a title="Anime - English-translated"></a></td>
        <td><a>Missing downloads</a></td>
        <td></td><td>1 GiB</td><td data-timestamp="1"></td>
        <td>1</td><td>0</td><td>1</td>
      </tr>
      ${_row(size: '1.5 GB', id: 2)}
    ''');

    // Including the unknown "GB" unit, which Nyaa never uses.
    expect(results, hasLength(1));
    expect(results.single.seeders, 20);
  });

  test('leaves out a missing magnet and download count', () async {
    final results = await search(
      _row()
          .replaceAll(RegExp(r'<a href="magnet:[^>]*>magnet</a>'), '')
          .replaceAll('>99<', '>-<'),
    );

    expect(results.single.magnetUrl, isNull);
    expect(results.single.downloads, isNull);
  });
}

/// A row as nyaa.si renders it.
String _row({
  String size = '1.5 GiB',
  int timestamp = 1700000000,
  int id = 1,
  String category = 'Anime - English-translated',
  String title = '[Group] Frieren - 01 [1080p]',
  String rowClass = 'default',
  int? comments,
}) =>
    '''
  <tr class="$rowClass">
    <td><a href="/?c=1_2" title="$category"><img src="/static/img/icons/nyaa/1_2.png" alt="$category"></a></td>
    <td colspan="2">
      ${comments == null ? '' : '<a href="/view/$id#comments" class="comments" title="$comments comments"><i class="fa fa-comments-o"></i>$comments</a>'}
      <a href="/view/$id" title="$title">$title</a>
    </td>
    <td class="text-center">
      <a href="/download/$id.torrent"><i class="fa fa-fw fa-download"></i>torrent</a>
      <a href="magnet:?xt=urn:btih:$id">magnet</a>
    </td>
    <td class="text-center">$size</td>
    <td class="text-center" data-timestamp="$timestamp">2023-11-14 22:13</td>
    <td class="text-center">20</td><td class="text-center">3</td><td class="text-center">99</td>
  </tr>
''';
