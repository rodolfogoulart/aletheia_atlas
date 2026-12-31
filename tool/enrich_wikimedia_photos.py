#!/usr/bin/env python3
"""
Enriches major biblical places (that have < 3 photos in OpenBible's image.jsonl)
with additional public Wikimedia Commons photographs via the official Wikimedia
Commons API (`commons.wikimedia.org/w/api.php`), caching results permanently in:
  tool/raw_data/images/wikimedia_cache.json
"""

import json
import re
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW_OPENBIBLE = ROOT / "tool" / "raw_data" / "openbible"
CACHE_DIR = ROOT / "tool" / "raw_data" / "images"
CACHE_DIR.mkdir(parents=True, exist_ok=True)
CACHE_FILE = CACHE_DIR / "wikimedia_cache.json"

HTML_TAG_RE = re.compile(r"<[^>]+>")
HEADERS = {"User-Agent": "AletheiaAtlasBuilder/0.5 (biblical-atlas; open-data)"}


def fetch_commons_geosearch_photos(lat: float, lon: float, limit: int = 5) -> list[dict]:
    """Queries official Wikimedia Commons API for georeferenced JPG photos near (lat, lon)."""
    params = urllib.parse.urlencode(
        {
            "action": "query",
            "generator": "geosearch",
            "ggsprimary": "all",
            "ggsnamespace": "6",  # File: namespace
            "ggscoord": f"{lat:.5f}|{lon:.5f}",
            "ggsradius": "3000",
            "ggslimit": str(limit * 3),
            "prop": "imageinfo",
            "iiprop": "url|extmetadata|mime",
            "format": "json",
        }
    )
    url = f"https://commons.wikimedia.org/w/api.php?{params}"
    req = urllib.request.Request(url, headers=HEADERS)
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
    except Exception as exc:
        print(f"  [wikimedia] warning ({lat:.2f},{lon:.2f}): {exc}")
        return []

    pages = (data.get("query") or {}).get("pages") or {}
    photos = []
    for page in pages.values():
        infos = page.get("imageinfo") or []
        if not infos:
            continue
        info = infos[0]
        mime = (info.get("mime") or "").lower()
        file_url = info.get("url") or ""
        if mime not in ("image/jpeg", "image/webp") or not file_url:
            continue
        meta = info.get("extmetadata") or {}
        artist_raw = (meta.get("Artist") or {}).get("value") or "Wikimedia Commons"
        license_raw = (meta.get("LicenseShortName") or {}).get("value") or ""
        desc_raw = (meta.get("ImageDescription") or {}).get("value") or ""

        credit = HTML_TAG_RE.sub("", artist_raw).strip()
        if len(credit) > 80:
            credit = credit[:77] + "..."
        desc = HTML_TAG_RE.sub("", desc_raw).strip()
        if len(desc) > 180:
            desc = desc[:177] + "..."

        photos.append(
            {
                "url": file_url,
                "credit": credit or "Wikimedia Commons",
                "license": license_raw.strip(),
                "description": desc,
            }
        )
        if len(photos) >= limit:
            break
    return photos


def main():
    cache: dict[str, list[dict]] = {}
    if CACHE_FILE.exists():
        cache = json.loads(CACHE_FILE.read_text(encoding="utf-8"))
        print(f"[wikimedia] Loaded existing cache with {len(cache)} places.")

    # Count existing images per modern_id from OpenBible image.jsonl
    imgs_by_modern: dict[str, int] = {}
    with (RAW_OPENBIBLE / "image.jsonl").open(encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            d = json.loads(line)
            for mid in (d.get("descriptions") or {}).keys():
                imgs_by_modern[mid] = imgs_by_modern.get(mid, 0) + 1

    # Select major biblical places (verseCount >= 18) that have < 3 OpenBible photos
    targets = []
    with (RAW_OPENBIBLE / "ancient.jsonl").open(encoding="utf-8") as f:
        for line in f:
            d = json.loads(line)
            verses = d.get("verses") or []
            if len(verses) < 18:
                continue
            pid = d["id"]
            if pid in cache:
                continue
            existing = sum(
                imgs_by_modern.get(mid, 0)
                for mid in (d.get("modern_associations") or {}).keys()
            )
            if existing >= 3:
                continue
            idents = d.get("identifications") or []
            if not idents:
                continue
            lonlat = None
            for res in idents[0].get("resolutions", []):
                if res.get("lonlat"):
                    lon, lat = [float(x) for x in res["lonlat"].split(",")]
                    lonlat = (lat, lon)
                    break
            if lonlat:
                targets.append((pid, d.get("friendly_id", pid), lonlat[0], lonlat[1], len(verses)))

    targets.sort(key=lambda t: -t[4])
    targets = targets[:60]  # top 60 major biblical places needing extra photos
    print(f"[wikimedia] Enriching {len(targets)} major biblical places via Wikimedia Commons API...")

    added = 0
    for pid, name, lat, lon, vc in targets:
        photos = fetch_commons_geosearch_photos(lat, lon, limit=4)
        cache[pid] = photos
        added += len(photos)
        time.sleep(0.15)

    CACHE_FILE.write_text(
        json.dumps(cache, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(
        f"[wikimedia] Cached {len(cache)} places (+{added} photos) -> {CACHE_FILE.name} "
        f"({CACHE_FILE.stat().st_size / 1024:.1f} KB)"
    )


if __name__ == "__main__":
    main()
