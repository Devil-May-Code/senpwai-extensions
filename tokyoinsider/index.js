// @ts-check
/// <reference path="../extension-api.d.ts" />

const BASE_URL = 'https://www.tokyoinsider.com';
const CATALOGUE_TTL_MS = 24 * 60 * 60 * 1000;
const LEGACY_ROWS = 'div.c_h2 > div > a, div.c_h2b > div > a';
const ENCODED_EPISODE_ROWS = 'div.episode span.download-link[data-a][data-b]';
const ENCODED_FILE_ROWS =
  'div.c_h2 > div > span.dlk[data-a][data-b], div.c_h2b > div > span.dlk[data-a][data-b]';

/** @type {{ loadedAt: number, entries: Anime[] } | null} */
let catalogue = null;
/** Shared by the parallel searches for each title candidate. @type {Promise<Anime[]> | null} */
let catalogueLoad = null;

/** @param {string} href */
function resolveUrl(href) {
  if (/^https?:\/\//.test(href)) return href;
  return href.startsWith('/') ? `${BASE_URL}${href}` : `${BASE_URL}/${href}`;
}

/** The anime id is its path under `/anime/`. @param {string} href */
function animeId(href) {
  const match = /\/anime\/(.+)$/.exec(resolveUrl(href));
  return match ? match[1] : null;
}

/** @param {string} value */
const reverse = (value) => [...value].reverse().join('');

/** @param {string} value */
const rot13 = (value) =>
  value.replace(/[a-zA-Z]/g, (char) => {
    const code = char.charCodeAt(0);
    const base = code <= 90 ? 65 : 97;
    return String.fromCharCode(((code - base + 13) % 26) + base);
  });

/**
 * Links are XOR-encoded with a key seeded in an inline script.
 * @param {HtmlNode} document
 * @returns {Promise<(payload: string) => string>}
 */
async function linkDecoder(document) {
  const scripts = (await document.select('script')).map((s) => s.text).join('\n');
  const seed = /var\s+K\s*=\s*r13\(\s*"([^"]+)"/.exec(scripts)?.[1];
  if (!seed) throw new SourceError('Could not find TokyoInsider download decoder key');
  const key = [...rot13(reverse(seed))].map((char) => char.charCodeAt(0));
  return (payload) => {
    let bytes;
    try {
      bytes = atob(rot13(reverse(payload)));
    } catch (error) {
      throw new SourceError('Could not decode TokyoInsider download url', {
        error: String(error),
      });
    }
    let decoded = '';
    for (let index = 0; index < bytes.length; index++) {
      decoded += String.fromCharCode(bytes.charCodeAt(index) ^ key[index % key.length]);
    }
    return decoded;
  };
}

/** @param {string} url @param {Context} ctx */
async function fetchDocument(url, ctx) {
  const response = await ctx.http.get(url);
  return ctx.html.parse(response.body);
}

/** TokyoInsider has no search, so the whole catalogue is the result set. @param {Context} ctx */
function loadCatalogue(ctx) {
  if (catalogue && Date.now() - catalogue.loadedAt < CATALOGUE_TTL_MS) {
    return Promise.resolve(catalogue.entries);
  }
  catalogueLoad ??= fetchCatalogue(ctx).finally(() => {
    catalogueLoad = null;
  });
  return catalogueLoad;
}

/** @param {Context} ctx */
async function fetchCatalogue(ctx) {
  const response = await ctx.http.get(`${BASE_URL}/anime/list`, { cache: 'reference' });
  const document = await ctx.html.parse(response.body);
  /** @type {Anime[]} */
  const entries = [];
  for (const anchor of await document.select('div.c_h2 > a, div.c_h2b > a')) {
    const id = animeId(anchor.attrs.href ?? '');
    if (id && anchor.text) entries.push({ id, title: anchor.text });
  }
  if (entries.length === 0) throw new SourceError('TokyoInsider anime list is empty');
  catalogue = { loadedAt: Date.now(), entries };
  ctx.log.fine('Loaded catalogue', { entries: entries.length });
  return entries;
}

/** @param {string} title @param {number | null} parsed */
function legacyEpisodeNumber(title, parsed) {
  if (parsed != null) return parsed;
  const labelled = /(?:episode|ep\.?)\s*(\d+)/i.exec(title);
  if (labelled) return Number(labelled[1]);
  const plain = /\b(\d{1,4})\b/.exec(title);
  return plain ? Number(plain[1]) : null;
}

/** @type {Source} */
const tokyoinsider = {
  // Scoring stays in the app, which sees every catalogue entry.
  search: (_query, ctx) => loadCatalogue(ctx),

  async episodes(anime, _range, ctx) {
    const document = await fetchDocument(`${BASE_URL}/anime/${anime.id}`, ctx);
    const encoded = await document.select(ENCODED_EPISODE_ROWS, {
      fields: { type: 'em', number: 'strong' },
    });
    /** @type {Episode[]} */
    const episodes = [];
    if (encoded.length > 0) {
      const decode = await linkDecoder(document);
      for (const row of encoded) {
        if (row.fields.type?.toLowerCase() !== 'episode') continue;
        const number = Number.parseInt(row.fields.number ?? '', 10);
        const dataA = row.attrs['data-a'];
        const dataB = row.attrs['data-b'];
        if (!Number.isInteger(number) || !dataA || !dataB) {
          throw new SourceError('Could not parse encoded episode row', {
            anime: anime.id,
            number: row.fields.number ?? null,
          });
        }
        const path = decode(dataA + dataB);
        if (!path.includes('/episode/')) {
          throw new SourceError('Decoded TokyoInsider episode url is invalid', {
            anime: anime.id,
            number,
            decoded: path,
          });
        }
        episodes.push({ number, id: resolveUrl(path) });
      }
    } else {
      const rows = await document.select(LEGACY_ROWS);
      const parsed = await ctx.media.parseFileNames(rows.map((row) => row.text));
      rows.forEach((row, index) => {
        const href = row.attrs.href;
        if (!href) throw new SourceError('Could not find episode url', { anime: anime.id });
        const number = legacyEpisodeNumber(row.text, parsed[index].episode) ?? index + 1;
        episodes.push({ number, id: resolveUrl(href) });
      });
    }
    ctx.log.fine('Fetched episodes', { anime: anime.id, count: episodes.length });
    return episodes;
  },

  // One link per file; the file name is its stable id.
  async links(_anime, episode, ctx) {
    const document = await fetchDocument(episode.id, ctx);
    const encoded = await document.select(ENCODED_FILE_ROWS);
    /** @type {{ url: string, fileName: string }[]} */
    const files = [];
    if (encoded.length > 0) {
      const decode = await linkDecoder(document);
      for (const row of encoded) {
        const dataA = row.attrs['data-a'];
        const dataB = row.attrs['data-b'];
        if (!dataA || !dataB) {
          throw new SourceError('Could not parse encoded download row', {
            episode: episode.number,
          });
        }
        const url = decode(dataA + dataB);
        const segment = /^https?:\/\/[^/]+\/(?:.*\/)?([^/?#]+)(?:[?#].*)?$/.exec(url)?.[1];
        if (!segment) {
          throw new SourceError('Decoded TokyoInsider download url is invalid', {
            episode: episode.number,
            decoded: url,
          });
        }
        files.push({ url, fileName: decodeURIComponent(segment) });
      }
    } else {
      for (const row of await document.select(LEGACY_ROWS)) {
        const href = row.attrs.href;
        if (!href) throw new SourceError('Failed to find episode url', { episode: episode.number });
        files.push({ url: resolveUrl(href), fileName: row.text });
      }
    }
    const unique = files.filter(
      (file, index) => files.findIndex((other) => other.fileName === file.fileName) === index,
    );
    const parsed = await ctx.media.parseFileNames(unique.map((file) => file.fileName));
    return unique.map((file, index) => {
      /** @type {Link} */
      const link = { id: file.fileName, url: file.url, fileName: file.fileName };
      const { resolution, audio } = parsed[index];
      if (resolution != null) link.resolution = resolution;
      if (audio != null) link.audio = audio;
      return link;
    });
  },
};

registerExtension({ sources: { tokyoinsider } });
