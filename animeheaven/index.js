// @ts-check
/// <reference path="../extension-api.d.ts" />

const BASE_URL = 'https://animeheaven.me';
const SEARCH_SEPARATORS = /[^\p{L}\p{N}]+/gu;
const EPISODE_KEY = /^[0-9a-f]{32}$/;
const RAW_EPISODE = /^\d+(?:\.\d+)?\s*raw$/i;
const GATE_ATTEMPTS = 3;

/** The anime id is the query of its `anime.php?<id>` page. @param {string} href */
function animeId(href) {
  const match = /anime\.php\?([^&#]+)/.exec(href);
  return match ? match[1] : null;
}

/** @param {Anime} anime */
const animeUrl = (anime) => `${BASE_URL}/anime.php?${anime.id}`;

/** @param {string} url @param {Context} ctx */
async function fetchDocument(url, ctx, options = {}) {
  const response = await ctx.http.get(url, options);
  return ctx.html.parse(response.body);
}

/** @type {Source} */
const animeheaven = {
  // AnimeHeaven matches every space-separated word literally, so punctuation
  // glued to a word (e.g. `-Starting`) would otherwise hide valid results.
  async search(query, ctx) {
    const document = await fetchDocument(`${BASE_URL}/search.php`, ctx, {
      query: { s: query.replace(SEARCH_SEPARATORS, ' ').trim() },
    });
    const anchors = await document.select('div.similarname > a');
    const results = [];
    for (const anchor of anchors) {
      const id = animeId(anchor.attrs.href ?? '');
      if (id) results.push({ id, title: anchor.text });
    }
    return results;
  },

  // The romaji line may append comma-separated aliases ("Jujutsu Kaisen,
  // jjk"), but romaji titles can contain commas too, so the full line is kept.
  async details(anime, ctx) {
    const document = await fetchDocument(animeUrl(anime), ctx);
    const line = (await document.selectFirst('.infotitlejp'))?.text ?? '';
    if (!line) return { altTitles: [] };
    const aliases = line.split(',').map((alias) => alias.trim()).filter(Boolean);
    return { altTitles: [...new Set([line, ...aliases])] };
  },

  // AnimeHeaven only lists the episodes it hosts, so gaps in long-running
  // series are expected.
  async episodes(anime, _range, ctx) {
    const document = await fetchDocument(animeUrl(anime), ctx);
    const rows = await document.select('a[onclick^="gatea"]', {
      fields: { label: '.watch2' },
    });
    const episodes = [];
    for (const row of rows) {
      const key = row.attrs.id ?? '';
      const label = row.fields.label ?? '';
      // Raw releases have no subtitles and are outside the subbed catalogue.
      if (EPISODE_KEY.test(key) && RAW_EPISODE.test(label)) continue;
      const number = Number(label);
      if (!EPISODE_KEY.test(key) || label === '' || !Number.isFinite(number)) {
        throw new SourceError('Could not parse AnimeHeaven episode row', {
          anime: anime.id,
          key,
          label,
        });
      }
      episodes.push({ number, id: key });
    }
    ctx.log.fine('Fetched episodes', { anime: anime.id, count: episodes.length });
    return episodes;
  },

  // The gate page renders whichever episode the `key` cookie names, so the
  // app's cookie jar must stay out of it.
  async links(_anime, episode, ctx) {
    for (let attempt = 1; ; attempt++) {
      try {
        const document = await fetchDocument(`${BASE_URL}/gate.php`, ctx, {
          headers: { Cookie: `key=${episode.id}` },
          cookies: false,
        });
        const anchors = await document.select('a[href*="video.mp4"]');
        const url = anchors
          .map((anchor) => anchor.attrs.href ?? '')
          .find((href) => /^https?:\/\//.test(href));
        if (!url) {
          throw new SourceError('Could not find AnimeHeaven download link', {
            episode: episode.number,
            title: (await document.selectFirst('title'))?.text ?? null,
          });
        }
        return [{ id: 'sub', url, audio: 'ja' }];
      } catch (error) {
        const retryable =
          error instanceof Error && error.name === 'HostError';
        if (!retryable || attempt >= GATE_ATTEMPTS) throw error;
        ctx.log.warning('Retrying AnimeHeaven episode lookup', {
          episode: episode.number,
          attempt,
          error: String(error.message),
        });
        await ctx.sleep(500 * attempt);
      }
    }
  },
};

registerExtension({ sources: { animeheaven } });
