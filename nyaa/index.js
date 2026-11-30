// @ts-check
/// <reference path="../extension-api.d.ts" />

const BASE_URL = 'https://nyaa.si';
/** The `category` setting → Nyaa's category id and the label rows carry. */
const CATEGORIES = {
  english: { id: '1_2', label: 'Anime - English-translated' },
  nonEnglish: { id: '1_3', label: 'Anime - Non-English-translated' },
  raw: { id: '1_4', label: 'Anime - Raw' },
};
const UNIT_BYTES = { TiB: 1024 ** 4, GiB: 1024 ** 3, MiB: 1024 ** 2, KiB: 1024, iB: 1, B: 1 };

/** "1.3 GiB" → bytes, or null for an unknown unit. @param {string} text */
function parseSize(text) {
  const [quantity, unit] = text.trim().split(/\s+/);
  const bytes = UNIT_BYTES[/** @type {keyof typeof UNIT_BYTES} */ (unit)];
  const value = Number(quantity);
  return bytes === undefined || !Number.isFinite(value) ? null : Math.round(value * bytes);
}

/** @param {string | undefined} text */
const count = (text) => Number.parseInt(text ?? '', 10);

/** @type {Source} */
const nyaa = {
  // The first page, most seeded first. Matching and file selection stay in
  // the app.
  async searchTorrents(query, ctx) {
    const category =
      CATEGORIES[/** @type {keyof typeof CATEGORIES} */ (ctx.settings.category)] ??
      CATEGORIES.english;
    const extraTerms = String(ctx.settings.extraTerms ?? '').trim();
    const response = await ctx.http.get(BASE_URL, {
      query: {
        q: extraTerms ? `${query} ${extraTerms}` : query,
        c: category.id,
        f: ctx.settings.trustedOnly ? 2 : 0,
        s: 'seeders',
        o: 'desc',
        p: 1,
      },
      cache: 'liveSearch',
    });
    const document = await ctx.html.parse(response.body);
    const rows = (
      await document.select('table tbody tr', {
        fields: {
          category: 'a@title',
          title: 'a[href^="/view/"]:not(.comments)',
          torrent: 'a[href$=".torrent"]@href',
          magnet: 'a[href^="magnet:"]@href',
          timestamp: 'td[data-timestamp]@data-timestamp',
        },
      })
    ).filter((row) => row.fields.category === category.label);
    const cells = await Promise.all(rows.map((row) => row.select('td')));
    /** @type {TorrentResult[]} */
    const results = [];
    let malformed = 0;
    rows.forEach((row, index) => {
      const { title, torrent, magnet, timestamp } = row.fields;
      const columns = cells[index].map((cell) => cell.text);
      const sizeBytes = parseSize(columns[3] ?? '');
      const seeders = count(columns[5]);
      const leechers = count(columns[6]);
      const downloads = count(columns[7]);
      if (
        !title ||
        !torrent ||
        !timestamp ||
        columns.length < 8 ||
        sizeBytes == null ||
        !Number.isInteger(seeders) ||
        !Number.isInteger(leechers)
      ) {
        malformed++;
        return;
      }
      /** @type {TorrentResult} */
      const result = {
        title,
        torrentUrl: `${BASE_URL}${torrent}`,
        sizeBytes,
        publishedAt: Number(timestamp) * 1000,
        seeders,
        leechers,
      };
      if (magnet) result.magnet = magnet;
      if (Number.isInteger(downloads)) result.downloads = downloads;
      results.push(result);
    });
    if (malformed > 0) ctx.log.warning('Skipped malformed Nyaa rows', { malformed });
    return results;
  },
};

registerExtension({ sources: { nyaa } });
