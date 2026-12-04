#!/usr/bin/env python3
"""Download CC0 Freesound MP3 previews for SLOPSHOOTER.

Freesound APIv2 search uses the documented ``token`` query parameter.
Preview URLs are public and do not require OAuth2. Only CC0 sounds are kept.
"""
from __future__ import annotations

import json
import os
import re
import sys
import time
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parent
MANIFEST = ROOT / "manifest.json"
REPORT = ROOT / "download-report.json"
API = "https://freesound.org/apiv2/search/"
USER_AGENT = "SLOPSHOOTER-AudioPack/1.2"
TOKEN = os.environ.get("FREESOUND_API_TOKEN", "").strip()
FIELDS = ",".join((
    "id", "name", "username", "license", "url", "duration", "previews",
    "tags", "description", "avg_rating", "num_downloads", "gen_ai_preference",
))

# Freesound treats terms separated by spaces as AND conditions. Keep the first
# attempts broad, then widen the search when a narrow tag/name is uncommon.
ROLE_QUERIES: dict[str, tuple[tuple[str, ...], float]] = {
    "rifle": (("rifle", "gunshot", "gunfire", "weapon"), 1.2),
    "machineGun": (("machinegun", "machine gun", "automatic", "gunfire", "gun"), 1.0),
    "shotgun": (("shotgun", "gunshot", "gunfire", "weapon"), 1.0),
    "sniper": (("sniper", "rifle", "gunshot", "gun"), 2.5),
    "distant": (("distant", "far", "gunshot", "gunfire"), 2.5),
    "fleshHit": (("flesh", "body", "punch", "impact", "thud"), 0.35),
    "headImpact": (("head", "impact", "punch", "thud", "hit"), 0.35),
    "metalHit": (("metal", "clang", "impact", "hit"), 0.6),
    "wallImpact": (("concrete", "wall", "impact", "stone", "hit"), 0.6),
    "ricochet": (("ricochet", "bullet", "metal", "ping"), 0.8),
    "reload": (("reload", "weapon", "magazine", "gun", "handling"), 1.5),
    "casing": (("casing", "brass", "shell", "metal", "drop"), 1.0),
    "explosion": (("explosion", "blast", "grenade", "boom"), 2.5),
    "hitmarker": (("hitmarker", "click", "impact", "confirmation"), 0.3),
    "jetpack": (("jetpack", "thruster", "rocket", "flamethrower", "whoosh", "engine"), 1.25),
    "damageHit": (("bodyhit", "impact", "thud", "punch", "armor", "flesh"), 0.28),
}

SEARCH_CACHE: dict[str, tuple[list[dict], dict]] = {}


def request_bytes(url: str, *, accept: str = "*/*", timeout: int = 45) -> tuple[bytes, str]:
    request = Request(url, headers={"User-Agent": USER_AGENT, "Accept": accept})
    with urlopen(request, timeout=timeout) as response:
        return response.read(), response.headers.get("Content-Type", "application/octet-stream")


def is_cc0(item: dict) -> bool:
    license_name = str(item.get("license", "")).strip().lower()
    license_url = str(item.get("license_url", "")).strip().lower()
    return (
        license_name in {"creative commons 0", "cc0", "cc0 1.0"}
        or "publicdomain/zero/1.0" in license_name
        or "publicdomain/zero/1.0" in license_url
    )


def get_mp3_preview(item: dict) -> str | None:
    previews = item.get("previews") or {}
    for key in ("preview-hq-mp3", "preview-lq-mp3"):
        value = previews.get(key)
        if isinstance(value, str) and value.startswith("https://"):
            return value
    return None


def search_sounds(query: str) -> tuple[list[dict], dict]:
    if query in SEARCH_CACHE:
        return SEARCH_CACHE[query]

    # Official Freesound APIv2 documentation specifies the API key as the
    # `token` query parameter, not an Authorization: Token header.
    params = urlencode({
        "query": query,
        "filter": 'license:"Creative Commons 0"',
        "fields": FIELDS,
        "page_size": 150,
        "sort": "score",
        "token": TOKEN,
    })
    request = Request(API + "?" + params, headers={
        "User-Agent": USER_AGENT,
        "Accept": "application/json",
    })
    try:
        with urlopen(request, timeout=35) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except HTTPError as exc:
        if exc.code == 401:
            raise RuntimeError(
                "Freesound API returned 401 Unauthorized. Check that the API key is active and pasted correctly."
            ) from exc
        if exc.code == 403:
            raise RuntimeError(
                "Freesound API returned 403 Forbidden. Check API access permissions or usage limits."
            ) from exc
        if exc.code == 429:
            raise RuntimeError("Freesound rate limit reached. Wait a little and retry.") from exc
        raise RuntimeError(f"Freesound search failed with HTTP {exc.code}: {exc.reason}") from exc
    except URLError as exc:
        raise RuntimeError(f"Could not reach Freesound: {exc.reason}") from exc

    raw_results = payload.get("results") or []
    eligible = []
    for item in raw_results:
        if not is_cc0(item):
            continue
        preview = get_mp3_preview(item)
        if not preview:
            continue
        duration = float(item.get("duration") or 0)
        if not 0.08 <= duration <= 45:
            continue
        item["_preview_url"] = preview
        eligible.append(item)

    diagnostics = {
        "query": query,
        "api_total": payload.get("count", len(raw_results)),
        "page_results": len(raw_results),
        "cc0_with_mp3_preview_and_duration": len(eligible),
    }
    SEARCH_CACHE[query] = (eligible, diagnostics)
    return eligible, diagnostics


def safe_stem(value: str) -> str:
    value = re.sub(r"[^a-zA-Z0-9._-]+", "-", value).strip("-._")
    return value[:80] or "sound"


def choose_result(results: list[dict], target_duration: float, used_ids: set[int]) -> dict:
    def score(item: dict) -> tuple[int, float, float, float]:
        duration = float(item.get("duration") or 0)
        rating = float(item.get("avg_rating") or 0)
        downloads = float(item.get("num_downloads") or 0)
        return (
            int(item.get("id") in used_ids),
            abs(duration - target_duration),
            -rating,
            -min(downloads, 100000),
        )
    return min(results, key=score)


def download_preview(item: dict, role: str) -> tuple[str, int]:
    data, content_type = request_bytes(item["_preview_url"])
    if len(data) < 1024:
        raise RuntimeError(f"Preview for {role} was unexpectedly small ({len(data)} bytes)")
    if not (content_type.startswith("audio/") or data[:3] == b"ID3" or data[:2] == b"\xff\xfb"):
        raise RuntimeError(f"Preview for {role} was not audio (Content-Type: {content_type})")
    filename = f"{role}.mp3"
    (ROOT / filename).write_bytes(data)
    return filename, len(data)


def main() -> int:
    if not TOKEN:
        print(
            "Freesound API key is missing. Request one at https://freesound.org/apiv2/apply "
            "and rerun download_freesound_assets.ps1.",
            file=sys.stderr,
        )
        return 2

    # Preserve existing downloads and manifest entries. Re-running after an update
    # only searches for roles that are missing locally.
    previous_manifest = {"assets": {}}
    if MANIFEST.exists():
        try:
            previous_manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            previous_manifest = {"assets": {}}
    manifest = {
        "license": "CC0 1.0",
        "source": "Freesound APIv2 public MP3 previews",
        "assets": dict(previous_manifest.get("assets") or {}),
    }
    report: dict = {"downloaded": [], "kept": [], "missing": [], "errors": [], "searches": []}
    used_ids: set[int] = set()
    total_roles = len(ROLE_QUERIES)

    print("Searching Freesound using broad CC0 queries. Search counts are shown for diagnosis.\n")
    for role, (queries, target_duration) in ROLE_QUERIES.items():
        existing = manifest["assets"].get(role) or {}
        existing_file = existing.get("file")
        if existing_file:
            existing_path = ROOT / Path(existing_file).name
            if existing_path.is_file() and existing_path.stat().st_size > 1024:
                report["kept"].append({"role": role, "file": str(existing_path.name), "bytes": existing_path.stat().st_size})
                used_ids.add(existing.get("sound_id")) if isinstance(existing.get("sound_id"), int) else None
                print(f"[KEEP] {role}: {existing_path.name} ({existing_path.stat().st_size:,} bytes)")
                continue
        selected = None
        last_diagnostics = None
        try:
            for query in queries:
                results, diagnostics = search_sounds(query)
                if not any(d.get("query") == query for d in report["searches"]):
                    report["searches"].append(diagnostics)
                last_diagnostics = diagnostics
                print(
                    f"[SEARCH] {role:<12} query={query!r} "
                    f"matches={diagnostics['api_total']} "
                    f"CC0+preview={diagnostics['cc0_with_mp3_preview_and_duration']}"
                )
                if results:
                    selected = choose_result(results, target_duration, used_ids)
                    break
                time.sleep(0.25)

            if selected is None:
                report["missing"].append({
                    "role": role,
                    "tried_queries": list(queries),
                    "last_search": last_diagnostics,
                    "reason": "No CC0 MP3 preview found in any fallback query",
                })
                print(f"[MISS] {role}: no CC0 candidate after {len(queries)} broad searches")
                continue

            sound_id = int(selected["id"])
            filename, size = download_preview(selected, role)
            used_ids.add(sound_id)
            asset = {
                "file": f"Assets/audio/{filename}",
                "title": selected.get("name", "Untitled"),
                "creator": selected.get("username", "Unknown"),
                "license": "CC0 1.0",
                "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
                "source": "Freesound",
                "source_page": selected.get("url", f"https://freesound.org/s/{sound_id}/"),
                "sound_id": sound_id,
                "duration_seconds": selected.get("duration"),
                "gen_ai_preference": selected.get("gen_ai_preference"),
                "preview_variant": "hq-mp3 or lq-mp3",
                "bytes": size,
            }
            manifest["assets"][role] = asset
            report["downloaded"].append({"role": role, **asset})
            print(f"[OK] {role}: {asset['title']} by {asset['creator']} ({size:,} bytes)")
        except (HTTPError, URLError, TimeoutError, RuntimeError, ValueError, KeyError) as exc:
            message = str(exc)
            report["errors"].append({"role": role, "error": message})
            print(f"[ERROR] {role}: {message}", file=sys.stderr)
            if "401 Unauthorized" in message or "403 Forbidden" in message or "429" in message:
                break
        time.sleep(0.3)

    MANIFEST.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    REPORT.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    count = len(report["downloaded"])
    kept_count = len(report["kept"])
    print(f"\nDownloaded {count} new previews, kept {kept_count} existing assets ({count + kept_count}/{total_roles} ready).")
    print(f"Manifest: {MANIFEST}")
    print(f"Report: {REPORT}")
    if count == 0:
        print(
            "No audio was downloaded. Check the [SEARCH] counts above. "
            "If matches=0 for every query, verify the API key and token access. "
            "If matches>0 but CC0+preview=0, Freesound returned no eligible CC0 previews for those results."
        )
    return 0 if count else 1


if __name__ == "__main__":
    raise SystemExit(main())