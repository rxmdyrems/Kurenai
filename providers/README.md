# Kurenai own providers

These files are original Kurenai code, released under the MIT License
(see the root `LICENSE` file). They are written against public APIs and
pages. No code was copied from the Zangetsu or other third-party
provider repositories.

- `kurenai-anime.js` — anime search, detail and video sources (kept from
  the proven bundled provider written for this app).
- `kurenai-movie.js` — movie/TV search, detail and HLS sources (kept
  from the proven bundled provider written for this app).
- `mangadex.js` — manga via the MangaDex JSON API.
- `royalroad.js` — novels via Royal Road HTML pages, parsed locally.

Remote extension repos (Zangetsu, CloudStream, Aniyomi, Mihon, LNReader,
Mangayomi) are added by URL only on first run (see
`lib/core/default_repos.dart`). Their code stays in their own
repositories under their own licences; this folder does not copy it.
