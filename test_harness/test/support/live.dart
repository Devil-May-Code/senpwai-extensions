import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/anilist/enums.dart';
import 'package:senpwai/anilist/models.dart';
import 'package:senpwai/downloads/source_resolver/extension.dart';
import 'package:senpwai/extensions/js/extension_source.dart';

import 'harness.dart';

const _query = r'''
query ($id: Int) {
  Media(id: $id, type: ANIME) {
    title { romaji english native }
    season
    seasonYear
    format
  }
}
''';

/// The AniList entry the app would match, with only what matching reads.
Future<AnilistAnime> fetchAnilist(int id) async {
  final response = await liveDio().post<Map<String, Object?>>(
    'https://graphql.anilist.co',
    data: {
      'query': _query,
      'variables': {'id': id},
    },
  );
  final media = (response.data!['data'] as Map)['Media'] as Map;
  final title = media['title'] as Map;
  return AnilistAnime(
    id: id,
    title: AnilistTitle(
      romaji: title['romaji'] as String?,
      english: title['english'] as String?,
      native: title['native'] as String?,
    ),
    season: AnilistSeason.values
        .asNameMap()[(media['season'] as String?)?.toLowerCase()],
    seasonYear: media['seasonYear'] as int?,
    format: media['format'] == 'MOVIE' ? AnilistFormat.movie : AnilistFormat.tv,
    genres: const [],
  );
}

/// Matches AniList entry [anilistId] through the app's resolver and returns
/// the source's anime it picked.
Future<ExtensionAnime> expectMatch(
  ExtensionSourceClient source,
  int anilistId, {
  String? title,
}) async {
  final anime = await fetchAnilist(anilistId);
  final state = await ExtensionSourceResolver(source).resolve(anime);
  expect(
    state.isMatched,
    isTrue,
    reason: '${anime.title.display}: ${state.error}',
  );
  final match = state.result!.result;
  if (title != null) expect(match.title, title);
  return match;
}
