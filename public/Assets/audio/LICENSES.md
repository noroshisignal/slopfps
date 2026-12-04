# Audio licenses and sources

## Freesound recordings

The downloader accepts only Freesound sounds whose API metadata identifies the license as `Creative Commons 0` (CC0 1.0). It downloads the generated public MP3 preview, not the original upload. Each downloaded file is recorded in `manifest.json` with its title, creator, sound ID, source page, license URL, duration, and file size.

CC0 1.0: <https://creativecommons.org/publicdomain/zero/1.0/>

The Freesound API requires an API key for search. The official API documentation specifies the key in a `token` query parameter. Preview URLs do not require OAuth2; original-file download endpoints do.

Official references:
- <https://freesound.org/docs/api/overview.html>
- <https://freesound.org/docs/api/resources_apiv2.html>
- <https://freesound.org/docs/api/authentication.html>

## SFXMint fallback

The HTML contains SFXMint remote fallback URLs used while local Freesound files are absent. The provider states that its sounds are CC0 1.0 and may be used commercially and redistributed. The provider also states that these sounds are AI-generated or procedurally synthesized rather than field recordings.

Provider: <https://sfxmint.com/>