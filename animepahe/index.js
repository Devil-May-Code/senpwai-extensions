// @ts-check
/// <reference path="../extension-api.d.ts" />

const BASE_URL = 'https://animepahe.pw';
const KWIK_HOST = 'kwik.cx';
const MEGABYTE = 1024 * 1024;
const SESSION_SEARCH_PAGES = 5;
const SEASONS = new Set(['winter', 'spring', 'summer', 'fall']);
const KWIK_LINK = /https?:\/\/kwik\.cx\/f\/[^"'\s<>]+/;
const KWIK_PARAMS = /\("(\w+)",\d+,"(\w+)",(\d+),(\d+),(\d+)\)/;
// The Kwik form redirects to the file host: never Kwik itself, and either a
// `file` query or a video extension.
const KWIK_DESTINATION =
  '^https://(?!kwik\\.cx(?:[/:?#]|$))[^/?#]+/' +
  '(?:[^?#]*\\.(?:mp4|mkv|webm|MP4|MKV|WEBM)(?:[?#]|$)|[^?#]*\\?(?:[^#]*&)?file=[^&#]+)';

/** Anime ids are AnimePahe's numeric ids; sessions rotate. @type {Map<string, string>} */
const sessions = new Map();

/** @param {string} path @param {Record<string, string | number>} query @param {Context} ctx */
async function api(path, query, ctx, cache = /** @type {CachePolicy} */ ('none')) {
  const response = await ctx.http.get(`${BASE_URL}/api`, {
    query: { m: path, ...query },
    responseType: 'json',
    cache,
  });
  return response.body;
}

/** @param {any} result @returns {Anime} */
function toAnime(result) {
  /** @type {Anime} */
  const anime = { id: String(result.id), title: result.title, data: { session: result.session } };
  if (Number.isInteger(result.year)) anime.year = result.year;
  const season = String(result.season ?? '').toLowerCase();
  if (SEASONS.has(season)) anime.season = /** @type {Anime['season']} */ (season);
  sessions.set(anime.id, result.session);
  return anime;
}

/**
 * @param {string} query @param {number} page @param {Context} ctx
 * @returns {Promise<{ results: Anime[], lastPage: number }>}
 */
async function searchPage(query, page, ctx) {
  const body = await api('search', { q: query, page }, ctx, 'liveSearch');
  return { results: (body?.data ?? []).map(toAnime), lastPage: body?.last_page ?? 1 };
}

/**
 * A saved download only keeps the numeric id, so its current session is
 * found by searching the title again. Never another anime's session.
 * @param {Anime} anime @param {Context} ctx
 */
async function animeSession(anime, ctx) {
  const known = /** @type {any} */ (anime.data)?.session ?? sessions.get(anime.id);
  if (known) return known;
  for (let page = 1; page <= SESSION_SEARCH_PAGES; page++) {
    const { results, lastPage } = await searchPage(anime.title, page, ctx);
    if (results.some((result) => result.id === anime.id)) return sessions.get(anime.id);
    if (page >= lastPage) break;
  }
  throw new SourceError('Could not find the anime on AnimePahe again', { id: anime.id });
}

/** Parses `content` as digits in base `base`. @param {string} content @param {number} base */
function charCode(content, base) {
  let value = 0;
  [...content].reverse().forEach((digit, index) => {
    value += (Number.parseInt(digit, 10) || 0) * base ** index;
  });
  return value;
}

/** Kwik hides its download form in a packed script. @param {string} page */
function decodeKwikForm(page) {
  const match = KWIK_PARAMS.exec(page);
  if (!match) throw new SourceError('No match found for kwik param');
  const [, packed, key, offsetText, baseText] = match;
  const offset = Number(offsetText);
  const base = Number(baseText);
  const separator = key[base];
  let decoded = '';
  for (let index = 0; index < packed.length; index++) {
    let chunk = '';
    while (index < packed.length && packed[index] !== separator) chunk += packed[index++];
    for (let digit = 0; digit < key.length; digit++) chunk = chunk.replaceAll(key[digit], String(digit));
    decoded += String.fromCharCode(charCode(chunk, base) - offset);
  }
  return decoded;
}

/** @param {string} href @param {string} base */
function absolute(href, base) {
  if (/^https?:\/\//.test(href)) return href;
  const origin = /^https?:\/\/[^/]+/.exec(base)?.[0] ?? base;
  return href.startsWith('/') ? `${origin}${href}` : `${origin}/${href}`;
}

/** @type {Source} */
const animepahe = {
  async search(query, ctx) {
    return (await searchPage(query, 1, ctx)).results;
  },

  // Sequels may continue the previous season's numbering (season 2 starting
  // at 14), so numbers are made relative to the first listed episode.
  async episodes(anime, range, ctx) {
    const session = await animeSession(anime, ctx);
    const first = await api('release', { id: session, sort: 'episode_asc', page: 1 }, ctx);
    const rows = first?.data ?? [];
    if (rows.length === 0) return [];
    const perPage = first.per_page;
    const lastPage = first.last_page ?? 1;
    const offset = rows[0].episode - 1;
    // Pages hold episodes by position; recaps shift it, so read one page
    // either side of the estimate.
    const fromPage = Math.max(1, Math.ceil(range.from / perPage) - 1);
    const toPage = Math.min(lastPage, Math.ceil(range.to / perPage) + 1);
    const pages = [];
    for (let page = Math.max(2, fromPage); page <= toPage; page++) pages.push(page);
    const rest = await Promise.all(
      pages.map((page) => api('release', { id: session, sort: 'episode_asc', page }, ctx)),
    );
    const all = [...(fromPage === 1 ? rows : []), ...rest.flatMap((body) => body?.data ?? [])];
    return all.map((row) => ({
      number: row.episode - offset,
      id: row.session,
      data: { anime: session },
    }));
  },

  // Each variant goes through pahe.win and a Kwik form, so only the chosen
  // one is resolved.
  async links(anime, episode, ctx) {
    const session = /** @type {any} */ (episode.data)?.anime ?? (await animeSession(anime, ctx));
    const pageUrl = `${BASE_URL}/play/${session}/${episode.id}`;
    const document = await ctx.html.parse((await ctx.http.get(pageUrl)).body);
    const rows = (await document.select('a.dropdown-item[target="_blank"]')).filter(
      (row) => row.attrs.href,
    );
    const parsed = await ctx.media.parseFileNames(rows.map((row) => row.text));
    /** @type {Link[]} */
    const links = [];
    rows.forEach((row, index) => {
      const size = /\b(\d+)MB\b/.exec(row.text);
      const resolution = parsed[index].resolution;
      if (!size || resolution == null) {
        ctx.log.warning('Skipping an unreadable AnimePahe download option', { text: row.text });
        return;
      }
      links.push({
        // The size estimate can change for the same release.
        id: row.text.replace(/\(\s*\d+MB\s*\)/, '').replace(/\s+/g, ' ').trim(),
        resolution,
        audio: row.text.trim().endsWith('eng') ? 'en' : 'ja',
        sizeBytes: Number(size[1]) * MEGABYTE,
        data: { url: row.attrs.href, referer: pageUrl },
      });
    });
    // Same quality: prefer the smaller file.
    return links.sort((a, b) => (a.sizeBytes ?? 0) - (b.sizeBytes ?? 0));
  },

  async resolveLink(link, ctx) {
    const { url, referer } = /** @type {any} */ (link.data);
    const bridge = await ctx.http.get(url, { headers: { Referer: referer } });
    const kwikUrl = /^https:\/\/kwik\.cx\/f\//.test(bridge.url)
      ? bridge.url
      : KWIK_LINK.exec(bridge.body)?.[0];
    if (!kwikUrl) throw new SourceError('No match found for kwik page link', { url });

    const kwik = await ctx.http.get(kwikUrl, {
      headers: {
        Accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9',
        Referer: bridge.url,
      },
    });
    const form = await ctx.html.parse(decodeKwikForm(kwik.body));
    const action = (await form.selectFirst('form'))?.attrs.action;
    const token = (await form.selectFirst('input'))?.attrs.value;
    if (!action || !token) throw new SourceError('Could not read the Kwik download form');

    const submitted = await ctx.http.post(absolute(action, kwikUrl), {
      form: { _token: token },
      browserMode: 'submitForm',
      captureNavigation: KWIK_DESTINATION,
      headers: { Origin: `https://${KWIK_HOST}`, Referer: kwikUrl },
    });
    const location = submitted.headers.location;
    if (!location) throw new SourceError('No Location header found in post response');
    return { url: location, headers: { Referer: kwikUrl } };
  },
};

registerExtension({ sources: { animepahe } });
