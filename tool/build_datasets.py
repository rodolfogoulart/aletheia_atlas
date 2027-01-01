#!/usr/bin/env python3
"""
Builds compact, offline-ready JSON assets for aletheia_atlas:
  - places.json       (1,290 OpenBible.info places in Biblical World)
  - roads_world.json  (Itiner-e Roman roads reprojected from EPSG:3395 -> EPSG:4326)
  - rivers.json       (Natural Earth 10m rivers with EN + PT names)
  - basemaps.json     (Unified 8192x4760 tiled basemap metadata + land mask)
  - eras.json         (14 biblical eras with EN + PT names, descriptions & organic empires)
  - journeys.json     (13 biblical journeys with EN + PT names, descriptions & stop notes)
"""

import json
import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "tool" / "raw_data"
OUT = ROOT / "assets" / "data"
OUT.mkdir(parents=True, exist_ok=True)

WORLD_BOUNDS = {"minLon": -11.0, "maxLon": 74.0, "minLat": 10.0, "maxLat": 54.0}
HOLY_BOUNDS = {"minLon": 31.0, "maxLon": 38.0, "minLat": 28.0, "maxLat": 34.5}

WGS84_A = 6378137.0
WGS84_E = 0.08181919084262149

RIVER_PT_NAMES = {
    "Nile": "Nilo",
    "Jordan": "Jordão",
    "Euphrates": "Eufrates",
    "Tigris": "Tigre",
    "Orontes": "Orontes",
    "Danube": "Danúbio",
    "Tiber": "Tibre",
    "Po": "Pó",
    "Kizilirmak": "Hális",
    "Kızılırmak": "Hális",
    "Sakarya": "Sangário",
    "Buyuk Menderes": "Meandro",
    "Büyük Menderes": "Meandro",
    "Seyhan": "Saro",
    "Ceyhan": "Píramo",
    "Khabur": "Cabor",
    "Great Zab": "Grande Zabe",
    "Little Zab": "Pequeno Zabe",
    "Diyala": "Diala",
    "Karun": "Carum",
    "Karkheh": "Ulaí",
    "Aras": "Araxes",
    "Kura": "Cura",
    "Maritsa": "Hebro",
    "Vardar": "Áxio",
    "Struma": "Estrimão",
    "Aliakmon": "Haliácmon",
    "Dniester": "Dniestre",
    "Dnieper": "Dniepre",
    "Don": "Dom",
    "Volga": "Volga",
    "Litani": "Litani",
    "Yarmouk": "Jarmuque",
}


def epsg3395_to_lonlat(x: float, y: float) -> tuple[float, float]:
    lon = math.degrees(x / WGS84_A)
    t = math.exp(-y / WGS84_A)
    phi = math.pi / 2.0 - 2.0 * math.atan(t)
    for _ in range(7):
        e_sin = WGS84_E * math.sin(phi)
        phi_next = math.pi / 2.0 - 2.0 * math.atan(
            t * ((1.0 - e_sin) / (1.0 + e_sin)) ** (WGS84_E / 2.0)
        )
        if abs(phi_next - phi) < 1e-11:
            phi = phi_next
            break
        phi = phi_next
    return lon, math.degrees(phi)


def _perp_dist_sq(p: tuple[float, float], a: tuple[float, float], b: tuple[float, float]) -> float:
    dx = b[0] - a[0]
    dy = b[1] - a[1]
    if dx == 0.0 and dy == 0.0:
        return (p[0] - a[0]) ** 2 + (p[1] - a[1]) ** 2
    t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy)
    t = max(0.0, min(1.0, t))
    proj_x = a[0] + t * dx
    proj_y = a[1] + t * dy
    return (p[0] - proj_x) ** 2 + (p[1] - proj_y) ** 2


def douglas_peucker(pts: list[tuple[float, float]], tol: float) -> list[tuple[float, float]]:
    if len(pts) <= 2:
        return pts
    tol_sq = tol * tol
    keep = [False] * len(pts)
    keep[0] = True
    keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        start, end = stack.pop()
        max_d = -1.0
        idx = start
        a = pts[start]
        b = pts[end]
        for i in range(start + 1, end):
            d = _perp_dist_sq(pts[i], a, b)
            if d > max_d:
                max_d = d
                idx = i
        if max_d > tol_sq and idx != start:
            keep[idx] = True
            stack.append((start, idx))
            stack.append((idx, end))
    return [p for p, k in zip(pts, keep) if k]


def chaikin_smooth(pts: list[list[float]], iterations: int = 2) -> list[list[float]]:
    """Rounds sharp polygon corners into smooth organic cartographic contours."""
    out = pts
    for _ in range(iterations):
        nxt = []
        n = len(out)
        for i in range(n):
            p0 = out[i]
            p1 = out[(i + 1) % n]
            q = [round(0.75 * p0[0] + 0.25 * p1[0], 3), round(0.75 * p0[1] + 0.25 * p1[1], 3)]
            r = [round(0.25 * p0[0] + 0.75 * p1[0], 3), round(0.25 * p0[1] + 0.75 * p1[1], 3)]
            nxt.append(q)
            nxt.append(r)
        out = nxt
    return out


def in_bounds(lon: float, lat: float, b: dict, pad: float = 0.0) -> bool:
    return (
        b["minLon"] - pad <= lon <= b["maxLon"] + pad
        and b["minLat"] - pad <= lat <= b["maxLat"] + pad
    )


def normalize_place_type(raw_types: list[str]) -> str:
    if not raw_types:
        return "city"
    t = raw_types[0].lower()
    if t in ("settlement", "campsite", "gate", "structure", "fortification", "altar"):
        return "city"
    if t in ("region", "people group", "tribal territory", "natural area", "desert"):
        return "region"
    if t in ("mountain", "mountain range", "hill", "cliff", "rock", "mountain pass", "mountain ridge"):
        return "mountain"
    if t in ("river", "wadi", "stream", "canal"):
        return "river"
    if t in ("body of water", "spring", "well", "pool", "harbor", "bay"):
        return "water"
    if t in ("valley", "plain", "forest", "wilderness"):
        return "wilderness"
    if t in ("island",):
        return "island"
    return "landmark"


# Chronological era spans by OSIS book (used to infer [yearStart, yearEnd] per place)
BOOK_YEAR_SPANS: dict[str, tuple[int, int]] = {
    "Gen": (-2100, -1800),
    "Job": (-2000, -1700),
    "Exod": (-1800, -1406),
    "Lev": (-1446, -1406),
    "Num": (-1446, -1406),
    "Deut": (-1446, -1406),
    "Josh": (-1406, -1350),
    "Judg": (-1350, -1050),
    "Ruth": (-1200, -1050),
    "1Sam": (-1050, -1010),
    "2Sam": (-1010, -970),
    "1Kgs": (-970, -850),
    "2Kgs": (-850, -586),
    "1Chr": (-1050, -970),
    "2Chr": (-970, -539),
    "Ezra": (-539, -450),
    "Neh": (-450, -400),
    "Esth": (-486, -465),
    "Ps": (-1050, -500),
    "Prov": (-970, -700),
    "Eccl": (-970, -930),
    "Song": (-970, -930),
    "Isa": (-740, -680),
    "Jer": (-627, -580),
    "Lam": (-586, -580),
    "Ezek": (-593, -571),
    "Dan": (-605, -530),
    "Hos": (-755, -715),
    "Joel": (-835, -500),
    "Amos": (-760, -750),
    "Obad": (-586, -550),
    "Jonah": (-780, -750),
    "Mic": (-735, -700),
    "Nah": (-660, -612),
    "Hab": (-610, -600),
    "Zeph": (-630, -620),
    "Hag": (-520, -520),
    "Zech": (-520, -480),
    "Mal": (-450, -420),
    "Matt": (-4, 33),
    "Mark": (-4, 33),
    "Luke": (-4, 33),
    "John": (-4, 33),
    "Acts": (33, 65),
    "Rom": (55, 60),
    "1Cor": (53, 56),
    "2Cor": (55, 57),
    "Gal": (48, 55),
    "Eph": (60, 62),
    "Phil": (60, 62),
    "Col": (60, 62),
    "1Thess": (50, 52),
    "2Thess": (51, 53),
    "1Tim": (62, 65),
    "2Tim": (65, 67),
    "Titus": (62, 65),
    "Phlm": (60, 62),
    "Heb": (60, 70),
    "Jas": (45, 55),
    "1Pet": (60, 65),
    "2Pet": (65, 68),
    "1John": (85, 95),
    "2John": (85, 95),
    "3John": (85, 95),
    "Jude": (65, 80),
    "Rev": (90, 100),
}


def infer_place_years(books: list[str]) -> tuple[int, int] | None:
    starts = []
    ends = []
    for b in books:
        span = BOOK_YEAR_SPANS.get(b)
        if span:
            starts.append(span[0])
            ends.append(span[1])
    if not starts:
        return None
    return min(starts), max(ends)


HTML_TAG_RE = re.compile(r"<[^>]+>")


def load_openbible_images() -> tuple[dict[str, dict], dict[str, list[tuple[str, str]]]]:
    """
    Loads all 2,424 Wikimedia Commons images from OpenBible's image.jsonl.
    Returns:
      - images_by_id: { image_id: { url (file_url), credit, license } }
      - images_by_modern: { modern_id: [(image_id, clean_description), ...] }
    """
    img_path = RAW / "openbible" / "image.jsonl"
    if not img_path.exists():
        return {}, {}
    by_id: dict[str, dict] = {}
    by_modern: dict[str, list[tuple[str, str]]] = {}
    with img_path.open(encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            d = json.loads(line)
            iid = d.get("id")
            file_url = d.get("file_url") or ""
            if not iid or not file_url:
                continue
            rec = {
                "url": file_url,
                "credit": d.get("credit") or d.get("author") or "Wikimedia Commons",
            }
            if d.get("license"):
                rec["license"] = d["license"]
            by_id[iid] = rec

            descs = d.get("descriptions") or {}
            thumbs = d.get("thumbnails") or {}
            modern_ids = set(descs.keys()) | set(thumbs.keys())
            for mid in modern_ids:
                raw_desc = descs.get(mid) or (
                    thumbs.get(mid, {}).get("description")
                    if isinstance(thumbs.get(mid), dict)
                    else ""
                ) or ""
                clean_desc = HTML_TAG_RE.sub("", raw_desc).strip()
                by_modern.setdefault(mid, []).append((iid, clean_desc))
    return by_id, by_modern


def load_wikimedia_cache() -> dict[str, list[dict]]:
    cache_path = RAW / "images" / "wikimedia_cache.json"
    if not cache_path.exists():
        return {}
    return json.loads(cache_path.read_text(encoding="utf-8"))


def build_places() -> dict[str, dict]:
    src = RAW / "openbible" / "ancient.jsonl"
    images_by_id, images_by_modern = load_openbible_images()
    wm_cache = load_wikimedia_cache()
    places = []
    by_slug = {}
    # Deduplicated photo store: place_photos.json -> {"images": {id: {...}}, "byPlace": {pid: [[imgId, desc], ...]}}
    used_images: dict[str, dict] = {}
    photos_by_place: dict[str, list] = {}
    extra_img_counter = 0
    biblemapper_count = 0
    # verse_index: { USFM_BOOK: { "chapter": { "verse": [placeIds...] } } }
    verse_index: dict[str, dict[str, dict[str, list[str]]]] = {}

    with src.open(encoding="utf-8") as f:
        for line in f:
            d = json.loads(line)
            idents = d.get("identifications") or []
            if not idents:
                continue

            first = idents[0]
            score = first.get("score", {}).get("time_total", 0) or 0
            lonlat = None
            modern_name = None
            for res in first.get("resolutions", []):
                if res.get("lonlat"):
                    lon, lat = [float(x) for x in res["lonlat"].split(",")]
                    lonlat = (lon, lat)
                    break

            if not lonlat:
                continue
            lon, lat = lonlat
            if not in_bounds(lon, lat, WORLD_BOUNDS):
                continue

            mod_assoc = d.get("modern_associations") or {}
            if mod_assoc:
                best_mod = max(mod_assoc.values(), key=lambda m: m.get("score", 0))
                modern_name = best_mod.get("name")

            if score >= 700:
                conf = "secure"
            elif score >= 300:
                conf = "probable"
            else:
                conf = "proposed"

            verses_raw = d.get("verses") or []
            osis_list = [v["osis"] for v in verses_raw if "osis" in v]
            books = sorted({o.split(".")[0] for o in osis_list if "." in o})

            # Populate full untruncated USFM/USX verse index (e.g. "GEN 12:10")
            pid = d["id"]
            for v in verses_raw:
                usx = v.get("usx")
                if not usx or " " not in usx:
                    continue
                book_usfm, ch_v = usx.split(" ", 1)
                if ":" not in ch_v:
                    continue
                ch_str, v_str = ch_v.split(":", 1)
                book_map = verse_index.setdefault(book_usfm, {})
                ch_map = book_map.setdefault(ch_str, {})
                p_list = ch_map.setdefault(v_str, [])
                if pid not in p_list:
                    p_list.append(pid)

            wikidata_id = None
            for v in (d.get("linked_data") or {}).values():
                if isinstance(v, dict) and str(v.get("id", "")).startswith("Q"):
                    wikidata_id = v["id"]
                    break

            name = d.get("friendly_id") or d.get("url_slug", "")
            alt_names = [
                k for k in (d.get("translation_name_counts") or {}).keys() if k != name
            ][:4]

            raw_types = d.get("types") or []
            subtype = raw_types[0].lower() if raw_types else "settlement"
            years = infer_place_years(books)
            entry = {
                "id": d["id"],
                "slug": d.get("url_slug", d["id"]),
                "name": name,
                "lat": round(lat, 5),
                "lon": round(lon, 5),
                "type": normalize_place_type(raw_types),
                "subtype": subtype,
                "confidence": conf,
                "score": int(score),
                "verseCount": len(osis_list),
                "books": books,
                "verses": osis_list[:25],
            }
            if years:
                entry["yearStart"] = years[0]
                entry["yearEnd"] = years[1]

            # BibleMapper locid (for external ImageFinder link when onOpenLink is provided)
            bm_link = (d.get("linked_data") or {}).get("s85af0b")
            if isinstance(bm_link, dict):
                bm_ids = bm_link.get("biblemapper_locids_parameters")
                if isinstance(bm_ids, list) and bm_ids:
                    entry["bibleMapperLocId"] = int(bm_ids[0])
                    biblemapper_count += 1

            # Collect ALL Wikimedia Commons photos for this place (no cap!)
            place_photo_entries = []
            seen_urls: set[str] = set()

            def add_openbible_img(img_id: str, desc: str):
                img_info = images_by_id.get(img_id)
                if not img_info or img_info["url"] in seen_urls:
                    return
                seen_urls.add(img_info["url"])
                used_images[img_id] = img_info
                place_photo_entries.append([img_id, desc] if desc else [img_id])

            # 1. Primary thumbnail first (if present)
            thumb_meta = (d.get("media") or {}).get("thumbnail") or (
                (first.get("media") or {}).get("thumbnail")
            )
            if isinstance(thumb_meta, dict) and thumb_meta.get("image_id"):
                raw_desc = thumb_meta.get("description") or ""
                add_openbible_img(
                    thumb_meta["image_id"], HTML_TAG_RE.sub("", raw_desc).strip()
                )

            # 2. All images linked via modern_associations (sorted by association score desc)
            sorted_mods = sorted(
                (mod_assoc or {}).items(),
                key=lambda kv: -(kv[1].get("score", 0) or 0),
            )
            for mid, _ in sorted_mods:
                for img_id, desc in images_by_modern.get(mid, ()):
                    add_openbible_img(img_id, desc)

            # 3. Enriched Wikimedia Commons API photos (cached in tool/raw_data/images/)
            for extra in wm_cache.get(pid, ()):
                u = extra.get("url") or ""
                if not u or u in seen_urls:
                    continue
                seen_urls.add(u)
                extra_img_counter += 1
                eid = f"wm{extra_img_counter}"
                rec = {
                    "url": u,
                    "credit": extra.get("credit") or "Wikimedia Commons",
                }
                if extra.get("license"):
                    rec["license"] = extra["license"]
                used_images[eid] = rec
                desc = (extra.get("description") or "").strip()
                place_photo_entries.append([eid, desc] if desc else [eid])

            if place_photo_entries:
                photos_by_place[pid] = place_photo_entries
            if alt_names:
                entry["altNames"] = alt_names
            if modern_name and modern_name != name:
                entry["modernName"] = modern_name
            if wikidata_id:
                entry["wikidataId"] = wikidata_id

            places.append(entry)
            by_slug[entry["slug"]] = entry

    places.sort(key=lambda p: (-p["verseCount"], -p["score"], p["name"]))

    out_path = OUT / "places.json"
    out_path.write_text(
        json.dumps({"places": places}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(
        f"[places] Wrote {len(places)} places ({biblemapper_count} with BibleMapper ID) "
        f"-> {out_path.name} ({out_path.stat().st_size / 1024:.1f} KB)"
    )

    photos_path = OUT / "place_photos.json"
    photos_path.write_text(
        json.dumps(
            {"images": used_images, "byPlace": photos_by_place},
            ensure_ascii=False,
            separators=(",", ":"),
        ),
        encoding="utf-8",
    )
    total_links = sum(len(v) for v in photos_by_place.values())
    print(
        f"[photos] Wrote {len(used_images)} unique Wikimedia photos across "
        f"{len(photos_by_place)} places ({total_links} total links) "
        f"-> {photos_path.name} ({photos_path.stat().st_size / 1024:.1f} KB)"
    )

    vi_path = OUT / "verse_index.json"
    vi_path.write_text(
        json.dumps({"books": verse_index}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    total_chapters = sum(len(ch) for ch in verse_index.values())
    total_verses = sum(len(vs) for ch in verse_index.values() for vs in ch.values())
    print(
        f"[verses] Wrote {len(verse_index)} USFM books, {total_chapters} chapters, "
        f"{total_verses} verses -> {vi_path.name} ({vi_path.stat().st_size / 1024:.1f} KB)"
    )
    return by_slug


def build_roads():
    src = RAW / "itiner_e" / "itinere_roads.geojson"
    with src.open(encoding="utf-8") as f:
        gj = json.load(f)

    world_roads = []

    for ft in gj.get("features", []):
        geom = ft.get("geometry")
        if not geom:
            continue
        props = ft.get("properties") or {}
        road_type = "m" if props.get("Type") == "Main Road" else "s"
        seg = props.get("Segment_s") or ""
        cert = "c" if seg == "Certain" else ("h" if seg == "Hypothetical" else "g")

        lines = (
            [geom["coordinates"]]
            if geom["type"] == "LineString"
            else geom["coordinates"]
        )

        for raw_line in lines:
            if len(raw_line) < 2:
                continue
            ll_line = [epsg3395_to_lonlat(pt[0], pt[1]) for pt in raw_line]
            if not any(in_bounds(lon, lat, WORLD_BOUNDS, pad=0.5) for lon, lat in ll_line):
                continue

            clipped = [p for p in ll_line if in_bounds(p[0], p[1], WORLD_BOUNDS, pad=1.0)]
            if len(clipped) < 2:
                continue

            # Keep finer tolerance in the Holy Land for deep zoom clarity
            in_holy = any(in_bounds(lon, lat, HOLY_BOUNDS) for lon, lat in clipped)
            tol = 0.005 if in_holy else (0.025 if road_type == "s" else 0.015)
            simp = douglas_peucker(clipped, tol=tol)
            if len(simp) >= 2:
                world_roads.append({
                    "t": road_type,
                    "c": cert,
                    "p": [[round(lat, 4), round(lon, 4)] for lon, lat in simp],
                })

    out_path = OUT / "roads_world.json"
    out_path.write_text(
        json.dumps({"roads": world_roads}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    # Remove legacy separate holy land roads file if present
    legacy = OUT / "roads_holy_land.json"
    if legacy.exists():
        legacy.unlink()
    print(f"[roads] Wrote {len(world_roads)} segments -> {out_path.name} ({out_path.stat().st_size / 1024:.1f} KB)")


def build_rivers():
    src = RAW / "natural_earth" / "ne_10m_rivers.geojson"
    with src.open(encoding="utf-8") as f:
        gj = json.load(f)

    rivers = []
    for ft in gj.get("features", []):
        geom = ft.get("geometry")
        if not geom:
            continue
        props = ft.get("properties") or {}
        name = props.get("name") or ""
        scalerank = props.get("scalerank", 5) or 5

        lines = (
            [geom["coordinates"]]
            if geom["type"] == "LineString"
            else (geom["coordinates"] if geom["type"] == "MultiLineString" else [])
        )
        for line in lines:
            if len(line) < 2:
                continue
            pts = [(pt[0], pt[1]) for pt in line]
            if not any(in_bounds(lon, lat, WORLD_BOUNDS, pad=1.0) for lon, lat in pts):
                continue
            clipped = [p for p in pts if in_bounds(p[0], p[1], WORLD_BOUNDS, pad=1.5)]
            if len(clipped) < 2:
                continue
            simp = douglas_peucker(clipped, tol=0.01)
            if len(simp) >= 2:
                item = {
                    "name": name,
                    "rank": int(scalerank),
                    "p": [[round(lat, 4), round(lon, 4)] for lon, lat in simp],
                }
                if name in RIVER_PT_NAMES:
                    item["namePt"] = RIVER_PT_NAMES[name]
                rivers.append(item)

    out_path = OUT / "rivers.json"
    out_path.write_text(
        json.dumps({"rivers": rivers}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(f"[rivers] Wrote {len(rivers)} segments -> {out_path.name} ({out_path.stat().st_size / 1024:.1f} KB)")


def poly(label: str, label_pt: str, color: str, pts: list[list[float]], smooth: int = 2) -> dict:
    return {
        "label": label,
        "labelPt": label_pt,
        "color": color,
        "points": chaikin_smooth(pts, iterations=smooth) if smooth > 0 else pts,
    }


def build_curated_metadata(places_by_slug: dict[str, dict]):
    # 1. Unified single high-res tiled basemap
    basemaps = {
        "basemaps": [
            {
                "id": "biblical_world",
                "name": "The Biblical World",
                "namePt": "O Mundo Bíblico",
                "assetPath": "packages/aletheia_atlas/assets/basemaps/world_overview.webp",
                "landMaskAssetPath": "packages/aletheia_atlas/assets/basemaps/world_land_mask.png",
                "tileAssetTemplate": "packages/aletheia_atlas/assets/basemaps/tiles/tile_{col}_{row}.webp",
                "tileCols": 12,
                "tileRows": 8,
                "detailLayer": {
                    "id": "holy_land_detail",
                    "tileAssetTemplate": "packages/aletheia_atlas/assets/basemaps/tiles_detail/tile_{col}_{row}.webp",
                    "tileCols": 6,
                    "tileRows": 6,
                    "minZoomScale": 1.0,
                    "bounds": {"minLon": 30.5, "maxLon": 37.5, "minLat": 28.0, "maxLat": 34.5},
                },
                "width": 15360,
                "height": 9728,
                "bounds": WORLD_BOUNDS,
                "defaultCenter": {"lat": 31.8, "lon": 35.2},
                "defaultZoom": 3.4,
            }
        ]
    }
    (OUT / "basemaps.json").write_text(
        json.dumps(basemaps, ensure_ascii=False, indent=2), encoding="utf-8"
    )

    # 2. 14 Historical Eras with organic empire territories (clipped to 10m coastline at render time!)
    # Because territories are clipped by world_land_mask.png, coastal edges automatically follow
    # the real Mediterranean, Red Sea, Dead Sea, Black Sea, Aegean, and Persian Gulf shorelines!
    egypt_poly = [[31.8, 25.0], [31.6, 33.0], [29.8, 33.0], [22.0, 36.8], [22.0, 25.0]]
    canaan_poly = [[33.4, 34.8], [33.3, 36.2], [31.0, 35.8], [30.5, 34.2], [31.4, 34.0]]
    shinar_poly = [[34.2, 42.5], [33.5, 47.0], [30.0, 48.8], [29.6, 44.8], [32.5, 42.8]]
    elam_poly = [[34.0, 46.8], [33.5, 51.5], [29.2, 51.5], [29.5, 47.5]]
    paddan_aram_poly = [[37.8, 37.2], [37.5, 41.2], [35.6, 41.0], [35.8, 37.0]]
    hittites_poly = [[42.2, 27.5], [41.5, 39.0], [36.0, 38.5], [36.2, 28.0]]
    midian_poly = [[29.6, 34.7], [29.5, 37.8], [25.5, 38.5], [25.5, 34.8]]
    goshen_poly = [[31.6, 31.1], [31.5, 32.6], [30.1, 32.5], [30.2, 31.2]]
    edom_poly = [[31.0, 34.7], [31.0, 36.4], [29.3, 36.2], [29.4, 34.8]]
    moab_poly = [[31.9, 35.4], [31.9, 36.6], [30.9, 36.4], [30.9, 35.4]]
    ammon_poly = [[32.4, 35.6], [32.4, 36.9], [31.8, 36.8], [31.8, 35.6]]
    philistia_poly = [[32.1, 34.2], [32.0, 34.95], [31.15, 34.65], [31.2, 34.0]]
    aram_poly = [[35.8, 35.8], [35.5, 39.5], [32.5, 38.0], [32.7, 35.8]]
    phoenicia_poly = [[35.2, 35.0], [35.0, 36.1], [32.9, 35.5], [33.0, 34.8]]
    israel_north_poly = [[33.3, 34.9], [33.2, 36.1], [31.9, 36.0], [31.9, 34.8]]
    judah_south_poly = [[31.95, 34.7], [31.95, 35.6], [30.8, 35.5], [30.9, 34.4]]

    assyrian_empire = [
        [39.5, 33.0], [39.0, 46.5], [30.0, 49.0], [29.5, 44.0],
        [32.5, 38.5], [30.8, 35.2], [31.5, 34.0], [36.5, 32.5],
    ]
    babylonian_empire = [
        [38.5, 33.5], [36.5, 46.5], [29.5, 49.5], [27.5, 43.0],
        [29.5, 34.5], [32.0, 34.0], [37.0, 32.5],
    ]
    media_poly = [[40.0, 44.5], [39.5, 55.5], [32.5, 55.5], [33.5, 46.0]]
    persian_empire = [
        [43.0, 21.0], [43.5, 68.0], [36.0, 73.0], [23.0, 70.0],
        [25.0, 56.0], [29.0, 48.0], [28.0, 35.0], [16.0, 36.0],
        [16.0, 24.0], [34.0, 22.0], [40.0, 20.0],
    ]
    seleucid_empire = [
        [41.5, 26.5], [40.5, 69.0], [25.0, 70.0], [25.0, 56.0],
        [29.5, 46.0], [33.0, 36.2], [36.0, 35.5], [36.2, 26.5],
    ]
    ptolemaic_empire = [
        [33.2, 20.0], [33.5, 36.2], [29.5, 35.8], [16.0, 38.0], [16.0, 20.0],
    ]
    macedon_greece = [
        [43.0, 19.0], [42.0, 26.5], [36.0, 26.0], [36.0, 19.5],
    ]
    parthia_empire = [
        [41.0, 45.0], [41.0, 68.0], [25.0, 66.0], [25.0, 56.0], [29.0, 47.0], [35.0, 43.0],
    ]
    nabataea_poly = [
        [32.2, 35.7], [31.5, 38.2], [27.5, 38.2], [28.0, 34.4], [30.8, 34.5],
    ]
    cush_poly = [
        [22.5, 28.0], [22.5, 39.0], [11.0, 40.0], [11.0, 28.0],
    ]
    sheba_poly = [
        [20.5, 40.5], [20.5, 49.0], [12.0, 48.0], [12.5, 41.0],
    ]
    roman_west = [
        [53.5, -10.0], [51.0, 8.0], [47.5, 28.0], [31.0, 28.0], [31.0, -10.0],
    ]
    roman_asia_syria = [
        [42.5, 26.0], [42.0, 40.5], [33.2, 38.5], [33.0, 35.0], [36.0, 26.0],
    ]
    roman_egypt = [
        [32.0, 20.0], [31.8, 34.4], [21.5, 36.8], [21.5, 20.0],
    ]
    herod_kingdom = [
        [33.4, 34.9], [33.2, 36.3], [31.0, 35.8], [30.8, 34.2], [32.2, 34.5],
    ]

    eras = {
        "eras": [
            {
                "id": "patriarchs",
                "name": "The Patriarchs",
                "namePt": "Os Patriarcas",
                "yearStart": -2100,
                "yearEnd": -1800,
                "books": ["Gen", "Job"],
                "description": "Journeys of Abraham, Isaac, and Jacob from Mesopotamia through Canaan to Egypt.",
                "descriptionPt": "Jornadas de Abraão, Isaque e Jacó da Mesopotâmia por Canaã até o Egito.",
                "polygons": [
                    poly("Egypt", "Egito", "#C49A52", egypt_poly),
                    poly("Canaan", "Canaã", "#8B9A5B", canaan_poly),
                    poly("Shinar", "Sinar", "#A66A52", shinar_poly),
                    poly("Elam", "Elão", "#8E6D96", elam_poly),
                    poly("Paddan-aram", "Padã-Arã", "#6D8EA0", paddan_aram_poly),
                ],
            },
            {
                "id": "israel_in_egypt",
                "name": "Israel in Egypt",
                "namePt": "Israel no Egito",
                "yearStart": -1800,
                "yearEnd": -1446,
                "books": ["Gen", "Exod"],
                "description": "Jacob's descendants sojourn in Goshen while great Bronze Age powers rise.",
                "descriptionPt": "Descendentes de Jacó habitam em Gósen enquanto grandes impérios da Idade do Bronze se erguem.",
                "polygons": [
                    poly("Egypt", "Egito", "#C49A52", egypt_poly),
                    poly("Goshen", "Gósen", "#6D8F63", goshen_poly),
                    poly("Canaan", "Canaã", "#8B9A5B", canaan_poly),
                    poly("Hittites", "Hititas", "#9B6854", hittites_poly),
                    poly("Babylonia", "Babilônia", "#8E6182", shinar_poly),
                    poly("Midian", "Midiã", "#B88450", midian_poly),
                ],
            },
            {
                "id": "exodus_wilderness",
                "name": "Exodus & Wilderness",
                "namePt": "Êxodo e Deserto",
                "yearStart": -1446,
                "yearEnd": -1406,
                "books": ["Exod", "Lev", "Num", "Deut"],
                "description": "Deliverance from Egypt, Sinai covenant, and forty years toward the Promised Land.",
                "descriptionPt": "Libertação do Egito, aliança no Sinai e quarenta anos rumo à Terra Prometida.",
                "polygons": [
                    poly("Egypt", "Egito", "#C49A52", egypt_poly),
                    poly("Goshen", "Gósen", "#6D8F63", goshen_poly),
                    poly("Midian", "Midiã", "#B88450", midian_poly),
                    poly("Edom", "Edom", "#B06D52", edom_poly),
                    poly("Moab", "Moabe", "#9B7B56", moab_poly),
                    poly("Ammon", "Amom", "#7D8B68", ammon_poly),
                    poly("Canaan", "Canaã", "#6F8A5B", canaan_poly),
                ],
            },
            {
                "id": "tribes_in_land",
                "name": "The Tribes in the Land",
                "namePt": "As Tribos na Terra",
                "yearStart": -1406,
                "yearEnd": -1050,
                "books": ["Josh", "Judg", "Ruth"],
                "description": "Tribal allotments under Joshua and the era of the Judges.",
                "descriptionPt": "Divisão das tribos sob Josué e o período dos Juízes.",
                "polygons": [
                    poly("Judah & Simeon", "Judá e Simeão", "#A86C52", judah_south_poly),
                    poly("Ephraim & Manasseh", "Efraim e Manassés", "#6D8F73", [[32.6, 34.8], [32.6, 36.1], [31.9, 35.9], [31.9, 34.8]]),
                    poly("Galilee Tribes", "Tribos da Galileia", "#5D8794", [[33.3, 35.0], [33.3, 36.0], [32.6, 35.9], [32.6, 34.9]]),
                    poly("Philistia", "Filístia", "#9E5B5B", philistia_poly),
                    poly("Phoenicia", "Fenícia", "#886D96", phoenicia_poly),
                    poly("Aram", "Arã", "#7B8C68", aram_poly),
                    poly("Ammon", "Amom", "#7D8B68", ammon_poly),
                    poly("Moab", "Moabe", "#9B7B56", moab_poly),
                    poly("Edom", "Edom", "#B06D52", edom_poly),
                ],
            },
            {
                "id": "united_kingdom",
                "name": "The United Kingdom",
                "namePt": "O Reino Unido",
                "yearStart": -1050,
                "yearEnd": -930,
                "books": ["1Sam", "2Sam", "1Kgs", "1Chr", "2Chr", "Ps", "Prov", "Eccl", "Song"],
                "description": "Israel united under Saul, David, and Solomon from Dan to Beersheba.",
                "descriptionPt": "Israel unido sob Saul, Davi e Salomão, de Dã a Berseba.",
                "polygons": [
                    poly("Kingdom of Israel", "Reino de Israel", "#5A7D9A", [[33.7, 35.1], [33.6, 36.4], [31.6, 36.2], [30.1, 35.3], [30.8, 34.3], [32.2, 34.6]]),
                    poly("Philistia", "Filístia", "#9E5B5B", philistia_poly),
                    poly("Tyre & Sidon", "Tiro e Sidom", "#886D96", phoenicia_poly),
                    poly("Aram", "Arã", "#7B8C68", aram_poly),
                    poly("Egypt", "Egito", "#C49A52", egypt_poly),
                    poly("Sheba & Ophir", "Sabá e Ofir", "#C98D4F", sheba_poly),
                ],
            },
            {
                "id": "divided_kingdom",
                "name": "The Divided Kingdom",
                "namePt": "O Reino Dividido",
                "yearStart": -930,
                "yearEnd": -722,
                "books": ["1Kgs", "2Kgs", "2Chr", "Hos", "Amos", "Jonah", "Mic", "Isa"],
                "description": "Northern Kingdom of Israel (Samaria) and Southern Kingdom of Judah (Jerusalem).",
                "descriptionPt": "Reino do Norte (Israel, Samaria) e Reino do Sul (Judá, Jerusalém).",
                "polygons": [
                    poly("Israel", "Israel", "#5F8D76", israel_north_poly),
                    poly("Judah", "Judá", "#A86A50", judah_south_poly),
                    poly("Assyria", "Assíria", "#7E5D84", [[38.0, 39.0], [37.5, 45.5], [34.0, 45.5], [34.5, 39.0]]),
                    poly("Aram", "Arã", "#7B8C68", aram_poly),
                    poly("Philistia", "Filístia", "#9E5B5B", philistia_poly),
                    poly("Moab", "Moabe", "#9B7B56", moab_poly),
                    poly("Edom", "Edom", "#B06D52", edom_poly),
                    poly("Egypt", "Egito", "#C49A52", egypt_poly),
                    poly("Sheba & Ophir", "Sabá e Ofir", "#C98D4F", sheba_poly),
                ],
            },
            {
                "id": "judah_under_assyria",
                "name": "Judah under Assyria",
                "namePt": "Judá sob a Assíria",
                "yearStart": -722,
                "yearEnd": -612,
                "books": ["2Kgs", "2Chr", "Isa", "Mic", "Nah", "Zeph"],
                "description": "After Samaria's fall in 722 BC, Judah stands alone under Assyrian hegemony.",
                "descriptionPt": "Após a queda de Samaria em 722 a.C., Judá permanece só sob hegemonia assíria.",
                "polygons": [
                    poly("Assyrian Empire", "Império Assírio", "#7E5D84", assyrian_empire),
                    poly("Judah", "Judá", "#B56A48", judah_south_poly),
                    poly("Egypt & Cush", "Egito e Cuxe", "#C49A52", egypt_poly),
                    poly("Media", "Média", "#5F8A8B", media_poly),
                    poly("Elam", "Elão", "#9B745B", elam_poly),
                ],
            },
            {
                "id": "babylonian_empire",
                "name": "The Babylonian Empire",
                "namePt": "O Império Babilônico",
                "yearStart": -612,
                "yearEnd": -539,
                "books": ["2Kgs", "Jer", "Lam", "Ezek", "Dan", "Hab", "Obad"],
                "description": "Neo-Babylonian dominance under Nebuchadnezzar and the exile of Judah.",
                "descriptionPt": "Domínio neobabilônico sob Nabucodonosor e o exílio de Judá.",
                "polygons": [
                    poly("Babylonian Empire", "Império Babilônico", "#8E5A7B", babylonian_empire),
                    poly("Egypt", "Egito", "#C49A52", egypt_poly),
                    poly("Media", "Média", "#5F8A8B", media_poly),
                    poly("Lydia", "Lídia", "#B08050", [[40.8, 26.0], [40.5, 34.5], [36.2, 33.0], [36.5, 26.0]]),
                ],
            },
            {
                "id": "persian_empire",
                "name": "The Persian Empire",
                "namePt": "O Império Persa",
                "yearStart": -539,
                "yearEnd": -331,
                "books": ["Ezra", "Neh", "Esth", "Hag", "Zech", "Mal", "Dan"],
                "description": "Cyrus's decree and the return to Yehud (Judah) within the Achaemenid Empire.",
                "descriptionPt": "Decreto de Ciro e o retorno a Judá (Yehud) sob o Império Aquemênida.",
                "polygons": [
                    poly("Persian Empire", "Império Persa", "#5A858C", persian_empire),
                    poly("Judah (Yehud)", "Judá (Yehud)", "#B56A48", [[32.0, 34.8], [32.0, 35.5], [31.2, 35.4], [31.2, 34.8]]),
                    poly("Greece & Macedon", "Grécia e Macedônia", "#96765C", macedon_greece),
                    poly("Cush (Ethiopia)", "Cuxe (Etiópia)", "#B88450", cush_poly),
                ],
            },
            {
                "id": "greek_kingdoms",
                "name": "Alexander & Greek Kingdoms",
                "namePt": "Alexandre e Reinos Gregos",
                "yearStart": -331,
                "yearEnd": -167,
                "books": ["Dan"],
                "description": "Hellenistic successor kingdoms: Seleucids in Syria/Mesopotamia and Ptolemies in Egypt.",
                "descriptionPt": "Reinos helenísticos sucessores: Selêucidas na Síria/Mesopotâmia e Ptolomeus no Egito.",
                "polygons": [
                    poly("Seleucid Empire", "Império Selêucida", "#6E7F9C", seleucid_empire),
                    poly("Ptolemaic Kingdom", "Reino Ptolomaico", "#C49A52", ptolemaic_empire),
                    poly("Macedon & Greece", "Macedônia e Grécia", "#8E6D82", macedon_greece),
                ],
            },
            {
                "id": "maccabees_hasmoneans",
                "name": "Maccabees & Hasmoneans",
                "namePt": "Macabeus e Asmoneus",
                "yearStart": -167,
                "yearEnd": -63,
                "books": [],
                "description": "Independent Hasmonean Judea between rising Rome, Parthia, and fading Hellenistic realms.",
                "descriptionPt": "Judeia asmoneia independente entre a ascensão de Roma, Pártia e os reinos helenísticos.",
                "polygons": [
                    poly("Rome", "Roma", "#A6544E", roman_west),
                    poly("Seleucid Syria", "Síria Selêucida", "#6E7F9C", [[38.0, 34.5], [37.5, 42.0], [33.0, 40.0], [33.2, 35.0]]),
                    poly("Ptolemaic Egypt", "Egito Ptolomaico", "#C49A52", roman_egypt),
                    poly("Hasmonean Judea", "Judeia Asmoneia", "#5E8C6A", herod_kingdom),
                    poly("Parthia", "Pártia", "#7C638A", parthia_empire),
                    poly("Nabataea", "Nabateia", "#B88450", nabataea_poly),
                ],
            },
            {
                "id": "rome_and_herod",
                "name": "Rome & Herod",
                "namePt": "Roma e Herodes",
                "yearStart": -63,
                "yearEnd": -4,
                "books": ["Matt", "Luke"],
                "description": "Roman arrival under Pompey (63 BC) and the client Kingdom of Herod the Great.",
                "descriptionPt": "Chegada de Roma com Pompeu (63 a.C.) e o reino cliente de Herodes, o Grande.",
                "polygons": [
                    poly("Roman Empire", "Império Romano", "#A6544E", roman_west),
                    poly("Roman Asia & Syria", "Ásia e Síria Romanas", "#A6544E", roman_asia_syria),
                    poly("Roman Egypt", "Egito Romano", "#B56A58", roman_egypt),
                    poly("Kingdom of Herod", "Reino de Herodes", "#5E8C6A", herod_kingdom),
                    poly("Nabataea", "Nabateia", "#B88450", nabataea_poly),
                    poly("Parthia", "Pártia", "#7C638A", parthia_empire),
                ],
            },
            {
                "id": "time_of_jesus",
                "name": "The Time of Jesus",
                "namePt": "O Tempo de Jesus",
                "yearStart": -4,
                "yearEnd": 33,
                "books": ["Matt", "Mark", "Luke", "John"],
                "description": "Roman Judea, Galilee under Herod Antipas, Tetrarchy of Philip, and the Decapolis.",
                "descriptionPt": "Judeia romana, Galileia sob Herodes Antipas, Tetrarquia de Filipe e Decápolis.",
                "polygons": [
                    poly("Roman Empire", "Império Romano", "#A6544E", roman_west),
                    poly("Roman Asia & Syria", "Ásia e Síria Romanas", "#A6544E", roman_asia_syria),
                    poly("Roman Egypt", "Egito Romano", "#B56A58", roman_egypt),
                    poly("Galilee", "Galileia", "#4F8A7B", [[33.15, 35.0], [33.15, 35.65], [32.5, 35.6], [32.6, 35.0]]),
                    poly("Tetrarchy of Philip", "Tetrarquia de Filipe", "#6A7EA6", [[33.4, 35.65], [33.3, 36.6], [32.6, 36.4], [32.65, 35.65]]),
                    poly("Judea & Samaria", "Judeia e Samaria", "#9A624E", [[32.55, 34.6], [32.55, 35.55], [31.1, 35.45], [31.2, 34.3]]),
                    poly("Nabataea", "Nabateia", "#B88450", nabataea_poly),
                    poly("Parthia", "Pártia", "#7C638A", parthia_empire),
                ],
            },
            {
                "id": "apostles_world",
                "name": "The Apostles' World",
                "namePt": "O Mundo dos Apóstolos",
                "yearStart": 33,
                "yearEnd": 100,
                "books": [
                    "Acts", "Rom", "1Cor", "2Cor", "Gal", "Eph", "Phil", "Col",
                    "1Thess", "2Thess", "1Tim", "2Tim", "Titus", "Phlm", "Heb",
                    "Jas", "1Pet", "2Pet", "1John", "2John", "3John", "Jude", "Rev",
                ],
                "description": "Expansion of the early church across the Roman provinces from Jerusalem to Rome.",
                "descriptionPt": "Expansão da igreja primitiva pelas províncias romanas, de Jerusalém até Roma.",
                "polygons": [
                    poly("Italy & Achaia", "Itália e Acaia", "#A6544E", roman_west),
                    poly("Asia & Galatia", "Ásia e Galácia", "#B06154", [[42.0, 26.0], [41.8, 36.5], [36.0, 36.2], [36.2, 26.0]]),
                    poly("Syria & Judea", "Síria e Judeia", "#9E584B", [[37.2, 35.0], [37.0, 40.2], [31.0, 36.2], [31.2, 34.2]]),
                    poly("Roman Egypt", "Egito Romano", "#B56A58", roman_egypt),
                    poly("Nabataea", "Nabateia", "#B88450", nabataea_poly),
                    poly("Parthia", "Pártia", "#7C638A", parthia_empire),
                ],
            },
        ]
    }
    (OUT / "eras.json").write_text(
        json.dumps(eras, ensure_ascii=False, indent=2), encoding="utf-8"
    )

    # 3. 13 Complete Biblical Journeys (EN + PT)
    def stop(
        slug: str,
        en_name: str,
        pt_name: str,
        lat: float,
        lon: float,
        note_en: str,
        note_pt: str,
        ref: str,
    ):
        p = places_by_slug.get(slug)
        return {
            "placeId": p["id"] if p else slug,
            "name": p["name"] if p else en_name,
            "namePt": pt_name,
            "lat": p["lat"] if p else lat,
            "lon": p["lon"] if p else lon,
            "note": note_en,
            "notePt": note_pt,
            "ref": ref,
        }

    journeys = {
        "journeys": [
            {
                "id": "abraham_call",
                "name": "Abraham's Journey",
                "namePt": "Jornada de Abraão",
                "eraId": "patriarchs",
                "color": "#9C4A2F",
                "description": "From Ur of the Chaldeans through Haran to Canaan and Egypt.",
                "descriptionPt": "De Ur dos Caldeus passando por Harã até Canaã e o Egito.",
                "stops": [
                    stop("ur", "Ur", "Ur", 30.9628, 46.1031, "Departure from Ur", "Partida de Ur dos Caldeus", "Gen.11.31"),
                    stop("haran", "Haran", "Harã", 36.8650, 39.0310, "Call of Abraham", "Chamado de Abraão", "Gen.12.1"),
                    stop("shechem", "Shechem", "Siquém", 32.2136, 35.2819, "First altar in Canaan", "Primeiro altar em Canaã", "Gen.12.6"),
                    stop("bethel", "Bethel", "Betel", 31.9306, 35.2219, "Altar between Bethel and Ai", "Altar entre Betel e Ai", "Gen.12.8"),
                    stop("memphis", "Memphis", "Mênfis", 29.8447, 31.2508, "Sojourn in Egypt", "Estadia no Egito", "Gen.12.10"),
                    stop("hebron", "Hebron", "Hebrom", 31.5247, 35.1107, "Oaks of Mamre", "Carvalhos de Manre", "Gen.13.18"),
                ],
            },
            {
                "id": "the_exodus",
                "name": "The Exodus",
                "namePt": "O Êxodo",
                "eraId": "exodus_wilderness",
                "color": "#B86B25",
                "description": "Israel's deliverance from Egypt through Sinai to the Jordan.",
                "descriptionPt": "Libertação de Israel do Egito pelo Sinai até o Jordão.",
                "stops": [
                    stop("rameses", "Rameses", "Ramessés", 30.7875, 31.8214, "Departure from Egypt", "Partida do Egito", "Exod.12.37"),
                    stop("marah", "Marah", "Mara", 29.3500, 32.9333, "Bitter waters made sweet", "Águas amargas tornadas doces", "Exod.15.23"),
                    stop("mount-sinai", "Mount Sinai", "Monte Sinai", 28.5392, 33.9750, "Giving of the Law", "Entrega da Lei", "Exod.19.1"),
                    stop("kadesh-barnea", "Kadesh-barnea", "Cades-Barneia", 30.6486, 34.4222, "Twelve spies sent", "Envio dos doze espias", "Num.13.26"),
                    stop("mount-nebo", "Mount Nebo", "Monte Nebo", 31.7683, 35.7253, "Moses views the Promised Land", "Moisés contempla a Terra Prometida", "Deut.34.1"),
                    stop("jericho", "Jericho", "Jericó", 31.8711, 35.4444, "Crossing into Canaan", "Entrada em Canaã", "Josh.3.16"),
                ],
            },
            {
                "id": "davids_rise",
                "name": "David's Rise",
                "namePt": "Ascensão de Davi",
                "eraId": "united_kingdom",
                "color": "#3C6E71",
                "description": "From Bethlehem through wilderness exile to kingship in Hebron and Jerusalem.",
                "descriptionPt": "De Belém pelo deserto até o reinado em Hebrom e Jerusalém.",
                "stops": [
                    stop("bethlehem", "Bethlehem", "Belém", 31.7044, 35.2075, "Anointed by Samuel", "Ungido por Samuel", "1Sam.16.13"),
                    stop("valley-of-elah", "Valley of Elah", "Vale de Elá", 31.6897, 34.9539, "Victory over Goliath", "Vitória sobre Golias", "1Sam.17.2"),
                    stop("adullam", "Adullam", "Adulão", 31.6442, 35.0022, "Cave of Adullam", "Caverna de Adulão", "1Sam.22.1"),
                    stop("en-gedi", "En-gedi", "En-Gedi", 31.4622, 35.3881, "Spares Saul's life", "Poupa a vida de Saul", "1Sam.24.1"),
                    stop("ziklag", "Ziklag", "Ziclague", 31.3878, 34.6872, "Base in Philistine territory", "Base em território filisteu", "1Sam.27.6"),
                    stop("hebron", "Hebron", "Hebrom", 31.5247, 35.1107, "Crowned king over Judah", "Coroado rei sobre Judá", "2Sam.2.4"),
                    stop("jerusalem", "Jerusalem", "Jerusalém", 31.7767, 35.2345, "City of David", "Cidade de Davi", "2Sam.5.7"),
                ],
            },
            {
                "id": "elijahs_flight",
                "name": "Elijah's Flight",
                "namePt": "Fuga de Elias",
                "eraId": "divided_kingdom",
                "color": "#7D5BA6",
                "description": "From the brook Cherith and Mount Carmel to Mount Horeb (Sinai).",
                "descriptionPt": "Do riacho de Querite e Monte Carmelo até o Monte Horebe (Sinai).",
                "stops": [
                    stop("cherith", "Brook Cherith", "Riacho de Querite", 32.3300, 35.6000, "Fed by ravens", "Alimentado por corvos", "1Kgs.17.3"),
                    stop("zarephath", "Zarephath", "Sarepta", 33.4508, 35.2914, "Widow of Zarephath", "Viúva de Sarepta", "1Kgs.17.9"),
                    stop("mount-carmel", "Mount Carmel", "Monte Carmelo", 32.7333, 35.0417, "Contest with prophets of Baal", "Desafio aos profetas de Baal", "1Kgs.18.19"),
                    stop("jezreel", "Jezreel", "Jezreel", 32.5578, 35.3278, "Flees Jezebel's threat", "Foge da ameaça de Jezabel", "1Kgs.19.1"),
                    stop("beersheba", "Beersheba", "Berseba", 31.2450, 34.8408, "Leaves his servant", "Deixa seu servo", "1Kgs.19.3"),
                    stop("mount-sinai", "Horeb (Sinai)", "Horebe (Sinai)", 28.5392, 33.9750, "Still small voice", "Voz mansa e delicada", "1Kgs.19.8"),
                ],
            },
            {
                "id": "exile_to_babylon",
                "name": "Exile to Babylon",
                "namePt": "Exílio para a Babilônia",
                "eraId": "babylonian_empire",
                "color": "#8E3B46",
                "description": "Deportation of Judah along the Fertile Crescent to Babylon.",
                "descriptionPt": "Deportação de Judá pelo Crescente Fértil até a Babilônia.",
                "stops": [
                    stop("jerusalem", "Jerusalem", "Jerusalém", 31.7767, 35.2345, "Fall of Jerusalem (586 BC)", "Queda de Jerusalém (586 a.C.)", "2Kgs.25.8"),
                    stop("riblah", "Riblah", "Ribla", 34.4500, 36.5500, "Nebuchadnezzar's headquarters", "Quartel de Nabucodonosor", "2Kgs.25.6"),
                    stop("carchemish", "Carchemish", "Carquemis", 36.8297, 38.0156, "Crossing the Euphrates", "Travessia do Eufrates", "Jer.46.2"),
                    stop("babylon", "Babylon", "Babilônia", 32.5422, 44.4211, "By the rivers of Babylon", "Junto aos rios da Babilônia", "Ps.137.1"),
                ],
            },
            {
                "id": "return_from_exile",
                "name": "Return from Exile",
                "namePt": "Retorno do Exílio",
                "eraId": "persian_empire",
                "color": "#4F7D63",
                "description": "Return of Zerubbabel, Ezra, and Nehemiah from Persia and Babylon to Jerusalem.",
                "descriptionPt": "Retorno de Zorobabel, Esdras e Neemias da Pérsia e Babilônia a Jerusalém.",
                "stops": [
                    stop("susa", "Susa", "Susã", 32.1892, 48.2578, "Nehemiah sent by Artaxerxes", "Neemias enviado por Artaxerxes", "Neh.2.1"),
                    stop("babylon", "Babylon", "Babilônia", 32.5422, 44.4211, "Gathering of exiles", "Reunião dos exilados", "Ezra.2.1"),
                    stop("carchemish", "Carchemish", "Carquemis", 36.8297, 38.0156, "Northern river route", "Rota norte do Eufrates", "Ezra.8.31"),
                    stop("damascus", "Damascus", "Damasco", 33.5102, 36.2913, "Southward through Syria", "Rumo ao sul pela Síria", "Neh.2.9"),
                    stop("jerusalem", "Jerusalem", "Jerusalém", 31.7767, 35.2345, "Rebuilding Temple and walls", "Reconstrução do Templo e muros", "Ezra.3.8"),
                ],
            },
            {
                "id": "flight_to_egypt",
                "name": "Flight to Egypt & Return",
                "namePt": "Fuga para o Egito e Retorno",
                "eraId": "rome_and_herod",
                "color": "#B57F35",
                "description": "Joseph and Mary flee Herod's decree from Bethlehem to Egypt and settle in Nazareth.",
                "descriptionPt": "José e Maria fogem do decreto de Herodes de Belém ao Egito e se estabelecem em Nazaré.",
                "stops": [
                    stop("bethlehem", "Bethlehem", "Belém", 31.7044, 35.2075, "Birth of Jesus; warning in a dream", "Nascimento de Jesus; aviso em sonho", "Matt.2.13"),
                    stop("gaza", "Gaza", "Gaza", 31.5017, 34.4668, "Coastal road to Egypt", "Estrada costeira ao Egito", "Matt.2.14"),
                    stop("memphis", "Egypt", "Egito", 30.0444, 31.2357, "Refuge until Herod's death", "Refúgio até a morte de Herodes", "Matt.2.15"),
                    stop("nazareth", "Nazareth", "Nazaré", 32.7019, 35.2978, "Settled in Galilee", "Estabelecidos na Galileia", "Matt.2.23"),
                ],
            },
            {
                "id": "jesus_ministry",
                "name": "Ministry of Jesus",
                "namePt": "Ministério de Jesus",
                "eraId": "time_of_jesus",
                "color": "#2C6B7C",
                "description": "Key locations in the Galilean, Samaritan, and Judean ministry of Jesus.",
                "descriptionPt": "Locais centrais do ministério de Jesus na Galileia, Samaria e Judeia.",
                "stops": [
                    stop("nazareth", "Nazareth", "Nazaré", 32.7019, 35.2978, "Early years and synagogue reading", "Infância e leitura na sinagoga", "Luke.4.16"),
                    stop("cana", "Cana", "Caná", 32.7469, 35.3392, "First sign at the wedding", "Primeiro sinal nas bodas", "John.2.1"),
                    stop("capernaum", "Capernaum", "Cafarnaum", 32.8806, 35.5750, "Center of Galilean ministry", "Centro do ministério na Galileia", "Matt.4.13"),
                    stop("caesarea-philippi", "Caesarea Philippi", "Cesareia de Filipe", 33.2483, 35.6942, "Peter's confession", "Confissão de Pedro", "Matt.16.13"),
                    stop("sychar", "Sychar", "Sicar", 32.2122, 35.2847, "Woman at Jacob's well", "Mulher junto ao poço de Jacó", "John.4.5"),
                    stop("jericho", "Jericho", "Jericó", 31.8711, 35.4444, "Zacchaeus and Bartimaeus", "Zaqueu e Bartimeu", "Luke.19.1"),
                    stop("jerusalem", "Jerusalem", "Jerusalém", 31.7767, 35.2345, "Triumphal entry", "Entrada triunfal", "Luke.19.28"),
                ],
            },
            {
                "id": "passion_week",
                "name": "Passion Week",
                "namePt": "Semana da Paixão",
                "eraId": "time_of_jesus",
                "color": "#9B2938",
                "description": "Jesus' final week from Bethany across the Mount of Olives to Jerusalem and Emmaus.",
                "descriptionPt": "Última semana de Jesus, de Betânia pelo Monte das Oliveiras a Jerusalém e Emaús.",
                "stops": [
                    stop("bethany", "Bethany", "Betânia", 31.7717, 35.2614, "Anointing at Bethany", "Unção em Betânia", "John.12.1"),
                    stop("bethphage", "Bethphage", "Betfagé", 31.7775, 35.2508, "Colt brought for Triumphal Entry", "Jumentinho para a entrada triunfal", "Matt.21.1"),
                    stop("mount-of-olives", "Mount of Olives", "Monte das Oliveiras", 31.7781, 35.2450, "Olivet Discourse & Gethsemane", "Sermão profético e Getsêmani", "Luke.22.39"),
                    stop("jerusalem", "Jerusalem", "Jerusalém", 31.7767, 35.2345, "Crucifixion and Resurrection", "Crucificação e Ressurreição", "Luke.23.33"),
                    stop("emmaus", "Emmaus", "Emaús", 31.8392, 34.9894, "Risen Lord revealed on the road", "Cristo ressurreto no caminho", "Luke.24.13"),
                ],
            },
            {
                "id": "paul_first_journey",
                "name": "Paul's First Journey",
                "namePt": "1ª Viagem de Paulo",
                "eraId": "apostles_world",
                "color": "#6E3F7E",
                "description": "Paul and Barnabas sent from Antioch to Cyprus and Galatia (Acts 13–14).",
                "descriptionPt": "Paulo e Barnabé enviados de Antioquia a Chipre e Galácia (Atos 13–14).",
                "stops": [
                    stop("antioch", "Antioch", "Antioquia", 36.2025, 36.1606, "Commissioned by the church", "Enviados pela igreja", "Acts.13.1"),
                    stop("salamis", "Salamis", "Salamina", 35.1847, 33.9025, "Preaching in Cyprus", "Pregação em Chipre", "Acts.13.5"),
                    stop("paphos", "Paphos", "Pafos", 34.7575, 32.4050, "Sergius Paulus believes", "Sérgio Paulo crê", "Acts.13.6"),
                    stop("perga", "Perga", "Perge", 36.9608, 30.8533, "Arrival in Pamphylia", "Chegada à Panfília", "Acts.13.13"),
                    stop("pisidian-antioch", "Pisidian Antioch", "Antioquia da Pisídia", 38.3056, 31.1897, "Synagogue sermon", "Sermão na sinagoga", "Acts.13.14"),
                    stop("iconium", "Iconium", "Icônio", 37.8714, 32.4847, "Ministry in Iconium", "Ministério em Icônio", "Acts.14.1"),
                    stop("lystra", "Lystra", "Listra", 37.5778, 32.4533, "Healing of the lame man", "Cura do paralítico", "Acts.14.8"),
                    stop("derbe", "Derbe", "Derbe", 37.3547, 33.1636, "Turning point of journey", "Ponto mais distante", "Acts.14.20"),
                ],
            },
            {
                "id": "paul_second_journey",
                "name": "Paul's Second Journey",
                "namePt": "2ª Viagem de Paulo",
                "eraId": "apostles_world",
                "color": "#2E7D6F",
                "description": "Gospel enters Europe: Philippi, Thessalonica, Athens, and Corinth (Acts 15–18).",
                "descriptionPt": "O Evangelho chega à Europa: Filipos, Tessalônica, Atenas e Corinto (Atos 15–18).",
                "stops": [
                    stop("antioch", "Antioch", "Antioquia", 36.2025, 36.1606, "Departure with Silas", "Partida com Silas", "Acts.15.40"),
                    stop("lystra", "Lystra", "Listra", 37.5778, 32.4533, "Timothy joins the mission", "Timóteo une-se à missão", "Acts.16.1"),
                    stop("troas", "Troas", "Trôade", 39.7519, 26.1536, "Macedonian call vision", "Visão do varão macedônio", "Acts.16.9"),
                    stop("philippi", "Philippi", "Filipos", 41.0131, 24.2869, "Lydia and the jailer", "Lídia e o carcereiro", "Acts.16.12"),
                    stop("thessalonica", "Thessalonica", "Tessalônica", 40.6401, 22.9444, "Three Sabbaths in synagogue", "Três sábados na sinagoga", "Acts.17.1"),
                    stop("berea", "Berea", "Bereia", 40.5244, 22.2024, "Noble Bereans examine Scripture", "Bereianos examinam as Escrituras", "Acts.17.10"),
                    stop("athens", "Athens", "Atenas", 37.9715, 23.7267, "Areopagus address", "Discurso no Areópago", "Acts.17.22"),
                    stop("corinth", "Corinth", "Corinto", 37.9058, 22.8803, "18 months with Aquila & Priscilla", "18 meses com Áquila e Priscila", "Acts.18.1"),
                    stop("ephesus", "Ephesus", "Éfeso", 37.9411, 27.3419, "Brief stop on return", "Breve parada no retorno", "Acts.18.19"),
                ],
            },
            {
                "id": "paul_third_journey",
                "name": "Paul's Third Journey",
                "namePt": "3ª Viagem de Paulo",
                "eraId": "apostles_world",
                "color": "#A35A2A",
                "description": "Three years in Ephesus, revisiting Macedonia and Greece before Jerusalem (Acts 18–21).",
                "descriptionPt": "Três anos em Éfeso, revisita à Macedônia e Grécia antes de Jerusalém (Atos 18–21).",
                "stops": [
                    stop("antioch", "Antioch", "Antioquia", 36.2025, 36.1606, "Strengthening disciples", "Fortalecendo discípulos", "Acts.18.23"),
                    stop("ephesus", "Ephesus", "Éfeso", 37.9411, 27.3419, "Hall of Tyrannus; 3 years", "Escola de Tirano; 3 anos", "Acts.19.1"),
                    stop("philippi", "Philippi", "Filipos", 41.0131, 24.2869, "Encouraging Macedonia", "Encorajando a Macedônia", "Acts.20.1"),
                    stop("corinth", "Corinth", "Corinto", 37.9058, 22.8803, "Writes letter to the Romans", "Escreve a carta aos Romanos", "Acts.20.2"),
                    stop("troas", "Troas", "Trôade", 39.7519, 26.1536, "Eutychus raised", "Êutico restaurado", "Acts.20.6"),
                    stop("miletus", "Miletus", "Mileto", 37.5303, 27.2783, "Farewell to Ephesian elders", "Despedida aos presbíteros de Éfeso", "Acts.20.17"),
                    stop("tyre", "Tyre", "Tiro", 33.2705, 35.1967, "Seven days with believers", "Sete dias com os irmãos", "Acts.21.3"),
                    stop("caesarea", "Caesarea", "Cesareia", 32.5000, 34.8917, "Prophecy of Agabus", "Profecia de Ágabo", "Acts.21.8"),
                    stop("jerusalem", "Jerusalem", "Jerusalém", 31.7767, 35.2345, "Arrest at the Temple", "Prisão no Templo", "Acts.21.17"),
                ],
            },
            {
                "id": "paul_voyage_rome",
                "name": "Journey to Rome",
                "namePt": "Viagem a Roma",
                "eraId": "apostles_world",
                "color": "#395D8F",
                "description": "Sea voyage from Caesarea via Crete and Malta to Rome (Acts 27–28).",
                "descriptionPt": "Viagem marítima de Cesareia via Creta e Malta até Roma (Atos 27–28).",
                "stops": [
                    stop("caesarea", "Caesarea", "Cesareia", 32.5000, 34.8917, "Sets sail as prisoner", "Parte como prisioneiro", "Acts.27.1"),
                    stop("sidon", "Sidon", "Sidom", 33.5606, 35.3714, "Allowed to visit friends", "Permissão para visitar amigos", "Acts.27.3"),
                    stop("myra", "Myra", "Mirra", 36.2592, 29.9853, "Boarded Alexandrian ship", "Embarca em navio alexandrino", "Acts.27.5"),
                    stop("fair-havens", "Fair Havens", "Bons Portos", 34.9278, 24.8056, "Warning of winter storm", "Aviso sobre a tempestade", "Acts.27.8"),
                    stop("malta", "Malta", "Malta", 35.9375, 14.3754, "Shipwrecked and wintered", "Naufrágio e inverno", "Acts.28.1"),
                    stop("syracuse", "Syracuse", "Siracusa", 37.0755, 15.2866, "Three days in Sicily", "Três dias na Sicília", "Acts.28.12"),
                    stop("puteoli", "Puteoli", "Putéoli", 40.8242, 14.1219, "Met by believers in Italy", "Recebido por irmãos na Itália", "Acts.28.13"),
                    stop("rome", "Rome", "Roma", 41.8902, 12.4922, "Proclaiming the kingdom", "Pregando o Reino de Deus", "Acts.28.16"),
                ],
            },
        ]
    }
    (OUT / "journeys.json").write_text(
        json.dumps(journeys, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(f"[curated] Wrote basemaps.json (1 unified tiled map), eras.json ({len(eras['eras'])} eras), journeys.json ({len(journeys['journeys'])} journeys)")


if __name__ == "__main__":
    places_by_slug = build_places()
    build_roads()
    build_rivers()
    build_curated_metadata(places_by_slug)
    print("Done!")
