# Senpwai Extensions

Four sources for [Senpwai](https://github.com/SenZmaKi/Senpwai): three that
download episodes straight from the site, and one torrent index. Add the
repository once and Senpwai searches all of them, picks the best match and
keeps them up to date.

This repository is not affiliated with Senpwai or its developers.

## Install

In Senpwai: **Settings → Sources & Search → Manage Extensions → Add
repository → GitHub**, then enter:

```
Devil-May-Code/senpwai-extensions
```

Install the extensions you want. Updates show up on the same page whenever an
extension changes.

Sources are tried in this order, the same as below: **AnimeHeaven, Nyaa,
AnimePahe, TokyoInsider**. To change it, drag them under **Settings → Sources
& Search → Source Priority & Activation**.

## At a glance

|                                                               | Downloads | Audio                  | Quality                               | Settings                            |
| ------------------------------------------------------------- | --------- | ---------------------- | ------------------------------------- | ----------------------------------- |
| <img src="animeheaven/icon.png" width="20"> **AnimeHeaven**   | Episodes  | Sub                    | One MP4 per episode                   | –                                   |
| <img src="nyaa/icon.png" width="20"> **Nyaa**                 | Torrents  | Read from each release | Read from each release                | Category, trusted only, extra terms |
| <img src="animepahe/icon.png" width="20"> **AnimePahe**       | Episodes  | Sub and English dub    | Every quality listed, with file sizes | –                                   |
| <img src="tokyoinsider/icon.png" width="20"> **TokyoInsider** | Episodes  | Read from each file    | Every file the site hosts             | –                                   |

## AnimeHeaven

Simple and quick: one subbed MP4 per episode, no browser needed.

- **Japanese audio with subtitles.** Raw (unsubtitled) uploads are skipped.
- Matches on alternative titles too, so romaji and English names both find
  the show.
- Retries flaky download pages on its own.
- Long-running series may have gaps where the site doesn't host an episode.

## Nyaa

Torrent search for anything the episode sources miss, including finished
series as season packs.

- Searches by seeders, most first. Senpwai does the rest: it scores the
  releases, reads the `.torrent` to pick the right files, handles season
  packs and movies, and lets you review the choice before downloading.
- Comes with settings, under the extension's settings button:

  | Setting                | Default            | What it does                                                    |
  | ---------------------- | ------------------ | --------------------------------------------------------------- |
  | Category               | English-translated | English-translated, non-English-translated or raw releases      |
  | Trusted uploaders only | Off                | Skips releases from uploaders the site hasn't marked as trusted |
  | Extra search terms     | –                  | Added to every search, for example a release group you prefer   |

## AnimePahe

The most complete choice for current shows, but flaky: it needs Senpwai's
built-in browser and its downloads are slow, so it sits below AnimeHeaven and
Nyaa.

- **Sub and English dub** for every episode the site has both for. Senpwai
  uses whichever audio you picked in its settings.
- **Every quality** the site lists (typically 360p to 1080p), each with its
  file size. When two variants share a quality, the smaller one wins.
- **Sequel numbering is fixed:** seasons that continue the previous season's
  count (season 2 starting at episode 14) come out as episode 1, 2, 3…
- Only the variant you actually download is resolved, so batches start fast.
- Uses Senpwai's built-in browser for some pages, which can fail.
- Really slow download speeds.

## TokyoInsider

A deep archive, strongest on older and long-running series.

- **Every file** the site hosts for an episode, often several releases from
  different groups. Resolution and audio are read from each file name, and
  Senpwai picks the one closest to your settings.
- Files keep their original release names.
- The catalogue is cached for a day, so searching many titles at once stays
  quick.
- Uses Senpwai's built-in browser for some pages.

## Something broke?

Sites change their pages without warning, and that breaks the extension that
reads them. Open an issue here, not on Senpwai, with the extension, the anime
and what happened. Fixes ship as an extension update; you don't need a new
version of the app.

Want to fix it yourself or add a source? See [CONTRIBUTING.md](CONTRIBUTING.md).

## Disclaimer

- **Code only.** This repository contains source code and nothing else. It
  doesn't host, upload, store or distribute any video, torrent or other
  media.
- **Runs on your device.** An extension only reads pages and links that a
  site already makes publicly available, and only when you search or download
  in your own copy of Senpwai. Nothing runs on a server we control.
- **No affiliation.** We aren't affiliated with or endorsed by any of the
  sites these extensions reach, and we aren't responsible for what they host.
  Names, logos and trademarks belong to their owners and are only used to
  identify each source.
- **Independent of Senpwai.** These extensions are maintained independently
  of Senpwai. Senpwai doesn't host, endorse or control them or the sites they
  reach.
- **Your responsibility.** You're responsible for how you use these
  extensions and for following the laws where you live and the terms of the
  sites you visit. Only download what you have the right to access.
- **No warranty.** Everything here is provided "as is", without warranty of
  any kind. The maintainers aren't liable for any claim, damages or other
  liability arising from its use.
- **Rights holders.** If you believe an extension infringes your rights, open
  an issue with the details and we'll review it and remove the extension
  where appropriate.
