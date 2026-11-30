import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import 'support/harness.dart';

const _base = 'https://animeheaven.me';

void main() {
  late FixtureSite site;
  late ExtensionSourceClient source;

  setUp(() {
    site = FixtureSite();
    source = sourceOf(loadExtension('animeheaven', site: site));
  });

  const frieren = ExtensionAnime(id: 'ak2gr', title: 'Frieren');

  group('search', () {
    test('reads result anchors and their anime ids', () async {
      site.on('$_base/search.php', '''
        <div class='similarimg'><div class='p1'>
          <a href='anime.php?ak2gr'><img class='coverimg' alt='Frieren'></a>
          <div class='similarname c'><a href='anime.php?ak2gr' class='c'>Frieren: Beyond Journey&#039;s End</a></div>
        </div></div>
        <div class='similarimg'><div class='p1'>
          <div class='similarname c'><a href='anime.php?hgj3i' class='c'>Frieren: Beyond Journey&#039;s End Season 2</a></div>
        </div></div>
      ''');

      final results = await source.search('Frieren');

      expect(results.map((r) => r.id), ['ak2gr', 'hgj3i']);
      expect(results.map((r) => r.title), [
        "Frieren: Beyond Journey's End",
        "Frieren: Beyond Journey's End Season 2",
      ]);
    });

    // AnimeHeaven matches each word literally.
    test('sends punctuation as word breaks', () async {
      site.on('$_base/search.php', '<div></div>');

      expect(await source.search('Re:Zero -Starting Life-'), isEmpty);
      expect(
        site.requestsTo('$_base/search.php').single.uri.queryParameters['s'],
        'Re Zero Starting Life',
      );
    });
  });

  group('details', () {
    test('keeps the romaji line and its comma-separated aliases', () async {
      site.on('$_base/anime.php', '''
        <div class='infotitle c'>Sorcery Fight</div>
        <div class='infotitlejp c'>Jujutsu Kaisen, jjk</div>
      ''');

      final detailed = await source.details(frieren);

      expect(detailed.altTitles, [
        'Jujutsu Kaisen, jjk',
        'Jujutsu Kaisen',
        'jjk',
      ]);
      expect(site.requests.single.uri.query, 'ak2gr');
    });

    test('has no aliases without a romaji line', () async {
      site.on('$_base/anime.php', '<div></div>');

      expect((await source.details(frieren)).altTitles, isEmpty);
    });
  });

  group('episodes', () {
    test('reads gate rows, keeping recaps and skipping raws', () async {
      site.on('$_base/anime.php', """
        <a class='c' id ="680ea372280bdd55690558b57faace72" onclick='gatea( "680ea372280bdd55690558b57faace72")' href= 'gate.php'>
          <div class='trackep0 watch bc2'><div class='trackep watchb bc'>
            <div class='watch1 bc c'>Episode</div><div class= ' watch2 bc f25 '>1180</div><div class='watch1 bc c'>2 d ago</div>
          </div></div>
        </a>
        <a class='c' id ="1455db037f49cc515027fa5a1f6a9aab" onclick='gatea( "1455db037f49cc515027fa5a1f6a9aab")' href= 'gate.php'>
          <div class='trackep0 watch bc2'><div class='trackep watchb bc'>
            <div class='watch1 bc c'>Episode</div><div class= ' watch2 bc '>01</div>
          </div></div>
        </a>
        <a class='c' id ="3e19b872c5592d23f222951bb707e9b4" onclick='gatea( "3e19b872c5592d23f222951bb707e9b4")' href= 'gate.php'>
          <div class= ' watch2 bc f25 '>1150.5</div>
        </a>
        <a class='c' id ="9b0f2d8e3c1a4b5d6e7f8091a2b3c4d5" onclick='gatea( "9b0f2d8e3c1a4b5d6e7f8091a2b3c4d5")' href= 'gate.php'>
          <div class= ' watch2 bc '>12 RAW</div>
        </a>
        <a href='gate.php' onclick='gate("ed8a11327a2047a6f1633ddb6ce28f90")'>Episode 7</a>
      """);

      final episodes = await source.episodes(frieren, from: 1, to: 1180);

      // The app ignores fractional numbers.
      expect(episodes.map((e) => e.number), [1180, 1, 1150.5]);
      expect(episodes[1].id, '1455db037f49cc515027fa5a1f6a9aab');
    });

    test('fails on a row without an episode number', () async {
      site.on('$_base/anime.php', """
        <a id="1455db037f49cc515027fa5a1f6a9aab" onclick='gatea("x")'><div class='watch2'>OVA</div></a>
      """);

      await expectLater(
        source.episodes(frieren, from: 1, to: 1),
        throwsFailure('Could not parse AnimeHeaven episode row'),
      );
    });
  });

  group('links', () {
    const episode = ExtensionEpisode(
      number: 8,
      id: '1455db037f49cc515027fa5a1f6a9aab',
    );
    const gate = """
      <video id='vid'>
        <source src='https://ci.animeheaven.me/video.mp4?5c5f&f5b6' type='video/mp4'>
      </video>
      <a href='gate.php' onclick='gate("ed8a")'><div>Episode 7</div></a>
      <div class='linetitle2 c'><a href='https://ci.animeheaven.me/video.mp4?5c5f&d'><div onclick='dwn()'>Download Episode 8</div></a></div>
    """;

    test('reads the download link the episode key cookie selects', () async {
      site.on('$_base/gate.php', gate);

      final links = await source.links(frieren, episode);

      expect(links.single.toJson(), containsPair('id', 'sub'));
      expect(links.single.url, 'https://ci.animeheaven.me/video.mp4?5c5f&d');
      expect(links.single.toJson()['audio'], 'ja');
      expect(
        site.requests.single.headers['Cookie'],
        'key=1455db037f49cc515027fa5a1f6a9aab',
      );
    });

    test('retries the gate page after a network failure', () async {
      var attempts = 0;
      site.on('$_base/gate.php', (RequestOptions request) {
        if (attempts++ == 0) FixtureSite.fail(request);
        return gate;
      });

      final links = await source.links(frieren, episode);

      expect(attempts, 2);
      expect(links.single.url, endsWith('video.mp4?5c5f&d'));
    });

    test('fails when the gate page has no download link', () async {
      site.on('$_base/gate.php', '<title>Gate</title>');

      await expectLater(
        source.links(frieren, episode),
        throwsFailure('Could not find AnimeHeaven download link'),
      );
      expect(site.requests, hasLength(1));
    });
  });
}
