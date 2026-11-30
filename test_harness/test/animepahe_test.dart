import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import 'support/harness.dart';

const _base = 'https://animepahe.pw';
const _api = '$_base/api';

void main() {
  late FixtureSite site;
  late ExtensionSourceClient source;

  setUp(() {
    site = FixtureSite();
    source = sourceOf(loadExtension('animepahe', site: site));
  });

  /// Serves `release` pages of [perPage] rows numbered from [first].
  void serveReleases({
    required int first,
    required int count,
    int perPage = 30,
  }) {
    final lastPage = (count / perPage).ceil();
    site.on(_api, (request) {
      final query = request.uri.queryParameters;
      if (query['m'] == 'search') return _search;
      expect(query, containsPair('m', 'release'));
      expect(query, containsPair('id', 'anime-session'));
      final page = int.parse(query['page']!);
      final start = (page - 1) * perPage;
      return {
        'per_page': perPage,
        'last_page': lastPage,
        'data': [
          for (var i = start; i < start + perPage && i < count; i++)
            {'episode': first + i, 'session': 'session-${first + i}'},
        ],
      };
    });
  }

  const frieren = ExtensionAnime(
    id: '5309',
    title: 'Sousou no Frieren',
    data: {'session': 'anime-session'},
  );

  test('search reads ids, release metadata and sessions', () async {
    site.on(_api, _search);

    final results = await source.search('Frieren');

    expect(results.map((r) => r.id), ['5309', '5310']);
    expect(results.first.title, 'Sousou no Frieren');
    expect(results.first.year, 2023);
    expect(results.first.season, 'fall');
    expect(results.first.data, {'session': 'anime-session'});
    // An unknown season is left out rather than refused.
    expect(results.last.season, isNull);
    expect(site.requests.single.uri.queryParameters, {
      'm': 'search',
      'q': 'Frieren',
      'page': '1',
    });
  });

  group('episodes', () {
    test('number a sequel from its first listed episode', () async {
      serveReleases(first: 14, count: 12);

      final episodes = await source.episodes(frieren, from: 1, to: 12);

      expect(episodes.map((e) => e.number), List.generate(12, (i) => i + 1));
      expect(
        episodes.map((e) => e.id),
        List.generate(12, (i) => 'session-${i + 14}'),
      );
      expect(episodes.first.data, {'anime': 'anime-session'});
    });

    test('keep the first episode offset on later pages', () async {
      serveReleases(first: 14, count: 12, perPage: 3);

      final episodes = await source.episodes(frieren, from: 10, to: 12);

      final pages = site.requests.map((r) => r.uri.queryParameters['page']);
      expect(pages.toSet(), {'1', '3', '4'});
      expect({
        for (final e in episodes) e.number: e.id,
      }, containsPair(10, 'session-23'));
      expect(episodes.map((e) => e.number), containsAll([10, 11, 12]));
      expect(episodes.map((e) => e.number), isNot(contains(1)));
    });

    test('leave ordinary numbering unchanged', () async {
      serveReleases(first: 1, count: 3);

      final episodes = await source.episodes(frieren, from: 2, to: 3);

      expect(episodes.map((e) => e.number), [1, 2, 3]);
      expect(episodes.map((e) => e.id), [
        'session-1',
        'session-2',
        'session-3',
      ]);
    });

    test('find the session of a saved anime by searching again', () async {
      serveReleases(first: 1, count: 2);

      final episodes = await source.episodes(
        const ExtensionAnime(id: '5309', title: 'Sousou no Frieren'),
        from: 1,
        to: 2,
      );

      expect(episodes, hasLength(2));
      expect(site.requests.first.uri.queryParameters['q'], 'Sousou no Frieren');
    });

    test('never borrow another anime\'s session', () async {
      site.on(_api, _search);

      await expectLater(
        source.episodes(
          const ExtensionAnime(id: '1', title: 'Sousou no Frieren'),
          from: 1,
          to: 1,
        ),
        throwsFailure('Could not find the anime on AnimePahe again'),
      );
    });
  });

  group('links', () {
    const episode = ExtensionEpisode(
      number: 1,
      id: 'ep-session',
      data: {'anime': 'anime-session'},
    );

    test('list every variant without resolving it, smaller first', () async {
      site.on('$_base/play/anime-session/ep-session', _playPage);

      final links = await source.links(frieren, episode);

      expect(links.map((l) => l.id), [
        'SubsPlease · 720p',
        'SubsPlease · 1080p',
        'Yameii · 1080p eng',
      ]);
      expect(links.map((l) => l.resolution?.value), [720, 1080, 1080]);
      expect(links.map((l) => l.toJson()['audio']), ['ja', 'ja', 'en']);
      expect(links.first.sizeBytes, 89 * 1024 * 1024);
      expect(links.every((l) => l.url == null), isTrue);
      expect(links.first.data, {
        'url': 'https://pahe.win/AbCd',
        'referer': '$_base/play/anime-session/ep-session',
      });
    });
  });

  group('resolveLink', () {
    const link = ExtensionLink(
      id: 'SubsPlease · 1080p',
      data: {'url': 'https://pahe.win/AbCd', 'referer': '$_base/play/a/e'},
    );
    const file =
        'https://eu-11.files.nextcdn.org/get/x/AnimePahe_Sousou_no_Frieren_-_01_1080p_SubsPlease.mp4';

    void serveKwik({required String action}) {
      site.on('https://kwik.cx/f/xYz123', (request) {
        expect(request.headers['Referer'], isNotNull);
        return '<html><script>${packKwik(_form(action))}</script></html>';
      });
      site.onSubmitForm = (target, form) {
        expect(target.toString(), 'https://kwik.cx/d/xYz123');
        expect(form, {'_token': 'tok-42'});
        return file;
      };
    }

    test('decodes the Kwik form and captures its destination', () async {
      site.on('https://pahe.win/AbCd', (request) {
        expect(request.headers['Referer'], '$_base/play/a/e');
        return '<script>location = "https://kwik.cx/f/xYz123"</script>';
      });
      serveKwik(action: '/d/xYz123');

      final direct = await source.resolve(link);

      expect(direct.url, file);
      expect(direct.headers['Referer'], 'https://kwik.cx/f/xYz123');
    });

    test('follows a bridge that redirects straight to Kwik', () async {
      site.on(
        'https://pahe.win/AbCd',
        FixtureResponse.redirect('https://kwik.cx/f/xYz123'),
      );
      serveKwik(action: 'https://kwik.cx/d/xYz123');

      expect((await source.resolve(link)).url, file);
    });

    test('refuses a form that leads back to Kwik', () async {
      site.on('https://pahe.win/AbCd', 'https://kwik.cx/f/xYz123');
      serveKwik(action: '/d/xYz123');
      site.onSubmitForm = (_, _) => 'https://kwik.cx/f/xYz123';

      await expectLater(source.resolve(link), throwsFailure('not captured'));
    });

    test('fails clearly when Kwik changes its packing', () async {
      site.on('https://pahe.win/AbCd', 'https://kwik.cx/f/xYz123');
      site.on('https://kwik.cx/f/xYz123', '<html></html>');

      await expectLater(
        source.resolve(link),
        throwsFailure('No match found for kwik param'),
      );
    });
  });
}

const _search = {
  'last_page': 1,
  'data': [
    {
      'id': 5309,
      'title': 'Sousou no Frieren',
      'session': 'anime-session',
      'year': 2023,
      'season': 'Fall',
    },
    {
      'id': 5310,
      'title': 'Sousou no Frieren: Marumaru no Mahou',
      'session': 'other-session',
      'year': 2023,
      'season': 'Unknown',
    },
  ],
};

const _playPage = '''
<div id="pickDownload" class="dropdown-menu">
  <a href="https://pahe.win/EfGh" class="dropdown-item" target="_blank">SubsPlease &middot; 1080p (153MB) </a>
  <a href="https://pahe.win/AbCd" class="dropdown-item" target="_blank">SubsPlease &middot; 720p (89MB) </a>
  <a href="https://pahe.win/IjKl" class="dropdown-item" target="_blank">Yameii &middot; 1080p (201MB) <span class="badge badge-warning">eng</span></a>
  <a href="https://pahe.win/MnOp" class="dropdown-item" target="_blank">Unknown release</a>
  <a class="dropdown-item" target="_blank">No link</a>
</div>
''';

String _form(String action) =>
    '<form action="$action" method="POST" id="download">'
    '<input type="hidden" name="_token" value="tok-42">'
    '<button type="submit">Download</button></form>';

/// Packs [plain] the way Kwik's obfuscator does: each character's code plus
/// [offset], written in base [base] with [key] as digits and `key[base]` as
/// the separator.
String packKwik(
  String plain, {
  String key = 'qwertyuiopZ',
  int offset = 23,
  int base = 7,
}) {
  final packed = StringBuffer();
  for (final code in plain.codeUnits) {
    packed
      ..write(
        (code + offset)
            .toRadixString(base)
            .split('')
            .map((digit) => key[int.parse(digit)])
            .join(),
      )
      ..write(key[base]);
  }
  return 'eval(function(h,u,n,t,e,r){r="";return decodeURIComponent(escape(r))}'
      '("$packed",68,"$key",$offset,$base,24))';
}
