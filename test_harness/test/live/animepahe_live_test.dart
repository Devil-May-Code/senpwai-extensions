// AnimePahe, pahe.win and Kwik are browserHosts: the app routes them through
// its WebView session, which a test process doesn't have. Run from here they
// go out natively and only pass while the sites aren't challenging clients.
// Run with: flutter test --tags browser --run-skipped
@Tags(['browser'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import '../support/harness.dart';
import '../support/live.dart';

void main() {
  late ExtensionSourceClient source;

  setUp(() => source = sourceOf(loadExtension('animepahe')));

  test('lists episodes and links of a search result', () async {
    final anime = (await source.search('My Hero Academia')).first;
    final episodes = await source.episodes(anime, from: 1, to: 10);
    expect(
      episodes.map((e) => e.number),
      containsAll([for (var n = 1; n <= 10; n++) n]),
    );
    final links = await source.links(anime, episodes.first);
    expect(links.where((l) => l.resolution?.value == 720), isNotEmpty);
  });

  // Needs a real form submission, so it can only pass inside the app.
  test('resolves a link through Kwik', () async {
    final anime = (await source.search('My Hero Academia')).first;
    final episode = (await source.episodes(anime, from: 1, to: 1)).first;
    final link = (await source.links(anime, episode)).first;
    expect((await source.resolve(link)).url, isNotEmpty);
  });

  group('matching AniList entries', () {
    for (final id in [
      21459, 16498, 1535, 9253, 21507, 113415, 101922, // TV
      21519, 199, 20954, // movies
      120377, // ONA
      20958, // a sequel
      21355, 14813, // long titles
    ]) {
      test('$id', () => expectMatch(source, id));
    }
  });
}
