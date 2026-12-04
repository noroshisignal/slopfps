# SLOPSHOOTER audio assets

## Download CC0 sound recordings from Freesound

Run `download_freesound_assets.ps1` in PowerShell. It prompts for your Freesound API key without echoing it. The downloader sends the key using Freesound APIv2's documented `token` query parameter, searches broad one-word queries first, and then tries fallback terms for each sound role.

Freesound search treats words separated by spaces as AND conditions. This is why overly specific searches such as `rifle gunshot` or `automatic rifle burst gunfire` can return no results even when suitable sounds exist. The updated script avoids that by trying `rifle`, `gunshot`, `gunfire`, etc. individually.

The script accepts only records whose API license is `Creative Commons 0` and that have an MP3 preview. It writes audio files here and records creator, title, sound ID, Freesound page, CC0 license, duration, and selected preview type in `manifest.json`. Diagnostic search totals and misses are saved to `download-report.json`.

### Setup

1. Request an API key at <https://freesound.org/apiv2/apply>.
2. Run `download_freesound_assets.ps1` from PowerShell.
3. Paste the API key at the hidden prompt.
4. Read `[SEARCH]` lines. `matches` is Freesound's total result count; `CC0+preview` is the count eligible for download.

If `matches=0` for all queries, check API key activation/access. If `matches` is positive but `CC0+preview=0`, those result pages did not contain suitable CC0 MP3 previews. The script displays the difference instead of silently reporting only `[MISS]`.

### Authentication

Freesound's APIv2 documentation specifies the API key as a `token` query parameter for basic API requests. Downloading generated MP3 preview URLs does not require OAuth2. Original-file downloads use a separate OAuth2-protected endpoint.

Official references:
- API overview and authentication: <https://freesound.org/docs/api/overview.html>
- Search parameters, filters, fields, and response structure: <https://freesound.org/docs/api/resources_apiv2.html>
- CC0 1.0: <https://creativecommons.org/publicdomain/zero/1.0/>

### Run the game

Use HTTP so the browser can fetch local assets:

```powershell
py -m http.server 8000
```

Open <http://localhost:8000/>.