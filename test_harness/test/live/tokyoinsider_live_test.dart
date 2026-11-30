// www.tokyoinsider.com is a browserHost: the app routes it through its
// WebView session, which a test process doesn't have. Run from here requests
// go out natively and only pass while the site isn't challenging clients.
// Run with: flutter test --tags browser --run-skipped
@Tags(['browser'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import '../support/harness.dart';
import '../support/live.dart';

const _anime = ExtensionAnime(
  id: 'B/Boku_no_Hero_Academia_2nd_Season_(TV)',
  title: 'Boku no Hero Academia 2nd Season',
);

void main() {
  late ExtensionSourceClient source;

  setUp(() => source = sourceOf(loadExtension('tokyoinsider')));

  test('search returns the catalogue', () async {
    expect(await source.search('My Hero Academia'), isNotEmpty);
  });

  test('episodes and links of a season', () async {
    final episodes = await source.episodes(_anime, from: 1, to: 25);
    expect(episodes.map((e) => e.number), contains(25));
    final links = await source.links(
      _anime,
      episodes.firstWhere((e) => e.number == 25),
    );
    expect(links, isNotEmpty);
  });

  group('matching AniList entries', () {
    for (final id in [
      21459, 16498, 1535, 9253, 21507, 113415, 101922, // TV
      21519, 199, 20954, // movies
      20958, // a sequel
      21355, 14813, // long titles
    ]) {
      test('$id', () => expectMatch(source, id));
    }
  });
}
