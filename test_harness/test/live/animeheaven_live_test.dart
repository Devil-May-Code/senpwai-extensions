@Tags(['network'])
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import '../support/harness.dart';
import '../support/live.dart';

const _frieren = ExtensionAnime(
  id: 'ak2gr',
  title: "Frieren: Beyond Journey's End",
);

void main() {
  late ExtensionSourceClient source;

  setUp(() => source = sourceOf(loadExtension('animeheaven')));

  test('search finds romaji titles', () async {
    final results = await source.search('Sousou no Frieren');
    expect(results.map((r) => r.id), contains(_frieren.id));
  });

  test('episodes list a whole season', () async {
    final episodes = await source.episodes(_frieren, from: 1, to: 28);
    expect(
      episodes.map((e) => e.number).toSet(),
      containsAll([for (var n = 1; n <= 28; n++) n]),
    );
  });

  test('episodes of a long series include the first', () async {
    final episodes = await source.episodes(
      const ExtensionAnime(id: '1ht8d', title: 'One Piece'),
      from: 1,
      to: 1,
    );
    expect(episodes.map((e) => e.number), contains(1));
    expect(episodes.length, greaterThan(100));
  });

  test('links resolve to a downloadable file', () async {
    final episodes = await source.episodes(_frieren, from: 8, to: 8);
    final episode = episodes.firstWhere((e) => e.number == 8);
    final direct = await source.resolve(
      (await source.links(_frieren, episode)).single,
    );
    expect(Uri.parse(direct.url).host, endsWith('animeheaven.me'));

    // The server answers a range with the rest of the file, so only the
    // headers are read.
    final cancel = CancelToken();
    final response = await liveDio().get<ResponseBody>(
      direct.url,
      cancelToken: cancel,
      options: Options(
        headers: {...direct.headers, 'Range': 'bytes=0-0'},
        responseType: ResponseType.stream,
      ),
    );
    cancel.cancel();
    expect(response.statusCode, 206);
    final total = response.headers.value('content-range')!.split('/').last;
    expect(int.parse(total), greaterThan(50 * 1024 * 1024));
    expect(
      response.headers.value('content-disposition'),
      allOf(contains('Sousou no Frieren'), contains('- 08')),
    );
  });

  // Each AniList entry must resolve to the expected AnimeHeaven title.
  group('matching AniList entries', () {
    final expected = {
      154587: "Frieren: Beyond Journey's End",
      21: 'One Piece',
      101922: 'Demon Slayer: Kimetsu no Yaiba',
      16498: 'Attack on Titan',
      // Sequels must not collapse onto the first season.
      108632: 'Re:ZERO: Starting Life in Another World Season 2',
      101338: 'Mob Psycho 100 II',
      // Punctuation-heavy titles.
      9253: 'Steins;Gate',
      150672: '[Oshi no Ko]',
      140960: 'SPY x FAMILY',
      // A movie.
      21519: 'your name.',
      // Only match through the anime page's romaji title.
      113415: 'Sorcery Fight',
      14813: 'My Teen Romantic Comedy SNAFU',
    };
    for (final MapEntry(key: id, value: title) in expected.entries) {
      test(title, () => expectMatch(source, id, title: title));
    }
  });
}
