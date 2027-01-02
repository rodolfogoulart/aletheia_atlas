#!/usr/bin/env python3
"""Aletheia Atlas — Local Web Translation Studio (zero external dependencies).

Run:
    python tool/translation/server.py
    python tool/translation/server.py --port 8765 --no-browser

Reads base datasets from `assets/data/`, edits persistent source-of-truth
translations in `tool/raw_data/l10n/<lang>/translations.json`, and publishes
clean minified runtime overlays to `assets/data/l10n/<lang>/`.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import math
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

TOOL_DIR = Path(__file__).resolve().parent
PKG_ROOT = TOOL_DIR.parent.parent
DATA_DIR = PKG_ROOT / "assets" / "data"
RAW_L10N_DIR = PKG_ROOT / "tool" / "raw_data" / "l10n"
VIZ_PEOPLE_FILE = PKG_ROOT / "tool" / "raw_data" / "viz_bible" / "people.json"
NE_RIVERS_FILE = (
    PKG_ROOT / "tool" / "raw_data" / "natural_earth" / "ne_10m_rivers.geojson"
)
BASEMAP_OVERVIEW_FILE = PKG_ROOT / "assets" / "basemaps" / "world_overview.webp"
BIBLE_VERSES_FILE = TOOL_DIR / "bible_verses.json"


def _haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371.0
    dlat = math.radians(lat2 - lat1)
    dlon = math.radians(lon2 - lon1)
    a = (
        math.sin(dlat / 2) ** 2
        + math.cos(math.radians(lat1))
        * math.cos(math.radians(lat2))
        * math.sin(dlon / 2) ** 2
    )
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))

# 66 canonical books: (num, osis, usfm, pt_name, extra_aliases)
_BIBLE_BOOKS: list[tuple[int, str, str, str, tuple[str, ...]]] = [
    (1, "Gen", "GEN", "Gênesis", ("genesis", "gn")),
    (2, "Exod", "EXO", "Êxodo", ("exodus", "ex")),
    (3, "Lev", "LEV", "Levítico", ("leviticus", "lv")),
    (4, "Num", "NUM", "Números", ("numbers", "nm")),
    (5, "Deut", "DEU", "Deuteronômio", ("deuteronomy", "dt")),
    (6, "Josh", "JOS", "Josué", ("joshua", "js")),
    (7, "Judg", "JDG", "Juízes", ("judges", "jz")),
    (8, "Ruth", "RUT", "Rute", ("rt",)),
    (9, "1Sam", "1SA", "1 Samuel", ("1 samuel", "1sm")),
    (10, "2Sam", "2SA", "2 Samuel", ("2 samuel", "2sm")),
    (11, "1Kgs", "1KI", "1 Reis", ("1 kings", "1rs", "1ki")),
    (12, "2Kgs", "2KI", "2 Reis", ("2 kings", "2rs", "2ki")),
    (13, "1Chr", "1CH", "1 Crônicas", ("1 chronicles", "1cr")),
    (14, "2Chr", "2CH", "2 Crônicas", ("2 chronicles", "2cr")),
    (15, "Ezra", "EZR", "Esdras", ("ed",)),
    (16, "Neh", "NEH", "Neemias", ("nehemiah", "ne")),
    (17, "Esth", "EST", "Ester", ("esther", "et")),
    (18, "Job", "JOB", "Jó", ("jo",)),
    (19, "Ps", "PSA", "Salmos", ("psalm", "psalms", "sl")),
    (20, "Prov", "PRO", "Provérbios", ("proverbs", "pv")),
    (21, "Eccl", "ECC", "Eclesiastes", ("ecclesiastes", "ec")),
    (22, "Song", "SNG", "Cânticos", ("song of solomon", "ct", "sos")),
    (23, "Isa", "ISA", "Isaías", ("isaiah", "is")),
    (24, "Jer", "JER", "Jeremias", ("jeremiah", "jr")),
    (25, "Lam", "LAM", "Lamentações", ("lamentations", "lm")),
    (26, "Ezek", "EZK", "Ezequiel", ("ezekiel", "ez")),
    (27, "Dan", "DAN", "Daniel", ("dn",)),
    (28, "Hos", "HOS", "Oseias", ("hosea", "os")),
    (29, "Joel", "JOL", "Joel", ("jl",)),
    (30, "Amos", "AMO", "Amós", ("am",)),
    (31, "Obad", "OBA", "Obadias", ("obadiah", "ob")),
    (32, "Jonah", "JON", "Jonas", ("jn",)),
    (33, "Mic", "MIC", "Miqueias", ("micah", "mq")),
    (34, "Nah", "NAM", "Naum", ("nahum", "na")),
    (35, "Hab", "HAB", "Habacuque", ("habakkuk", "hc")),
    (36, "Zeph", "ZEP", "Sofonias", ("zephaniah", "sf")),
    (37, "Hag", "HAG", "Ageu", ("haggai", "ag")),
    (38, "Zech", "ZEC", "Zacarias", ("zechariah", "zc")),
    (39, "Mal", "MAL", "Malaquias", ("malachi", "ml")),
    (40, "Matt", "MAT", "Mateus", ("matthew", "mt")),
    (41, "Mark", "MRK", "Marcos", ("mc", "mk")),
    (42, "Luke", "LUK", "Lucas", ("lc", "lk")),
    (43, "John", "JHN", "João", ("joao",)),
    (44, "Acts", "ACT", "Atos", ("at",)),
    (45, "Rom", "ROM", "Romanos", ("romans", "rm")),
    (46, "1Cor", "1CO", "1 Coríntios", ("1 corinthians",)),
    (47, "2Cor", "2CO", "2 Coríntios", ("2 corinthians",)),
    (48, "Gal", "GAL", "Gálatas", ("galatians", "gl")),
    (49, "Eph", "EPH", "Efésios", ("ephesians", "ef")),
    (50, "Phil", "PHP", "Filipenses", ("philippians", "fp")),
    (51, "Col", "COL", "Colossenses", ("colossians", "cl")),
    (52, "1Thess", "1TH", "1 Tessalonicenses", ("1 thessalonians", "1ts")),
    (53, "2Thess", "2TH", "2 Tessalonicenses", ("2 thessalonians", "2ts")),
    (54, "1Tim", "1TI", "1 Timóteo", ("1 timothy", "1tm")),
    (55, "2Tim", "2TI", "2 Timóteo", ("2 timothy", "2tm")),
    (56, "Titus", "TIT", "Tito", ("tt",)),
    (57, "Phlm", "PHM", "Filemom", ("philemon", "fm")),
    (58, "Heb", "HEB", "Hebreus", ("hebrews", "hb")),
    (59, "Jas", "JAS", "Tiago", ("james", "tg")),
    (60, "1Pet", "1PE", "1 Pedro", ("1 peter",)),
    (61, "2Pet", "2PE", "2 Pedro", ("2 peter",)),
    (62, "1John", "1JN", "1 João", ("1 john", "1jo")),
    (63, "2John", "2JN", "2 João", ("2 john", "2jo")),
    (64, "3John", "3JN", "3 João", ("3 john", "3jo")),
    (65, "Jude", "JUD", "Judas", ("jd",)),
    (66, "Rev", "REV", "Apocalipse", ("revelation", "ap")),
]

_BOOK_LOOKUP: dict[str, tuple[int, str]] = {}
_BOOK_PT_BY_NUM: dict[int, str] = {}
for _num, _osis, _usfm, _pt, _aliases in _BIBLE_BOOKS:
    _BOOK_PT_BY_NUM[_num] = _pt
    for _tok in (_osis, _usfm, str(_num), _pt, *_aliases):
        _clean = re.sub(r"[^a-z0-9]", "", _tok.lower())
        if _clean:
            _BOOK_LOOKUP[_clean] = (_num, _pt)


class BibleVerseIndex:
    """In-memory index of `tool/translation/bible_verses.json` sorted by chapter/verse."""

    def __init__(self) -> None:
        self.available = False
        self._chapters: dict[tuple[int, int], list[tuple[int, str]]] = {}
        self._load()

    def _load(self) -> None:
        if not BIBLE_VERSES_FILE.exists():
            return
        try:
            raw = _read_json(BIBLE_VERSES_FILE)
            if not isinstance(raw, list):
                return
            buckets: dict[tuple[int, int], dict[int, str]] = {}
            for row in raw:
                ref = str(row.get("ref") or "").strip()
                text = str(row.get("text") or "").strip()
                m = re.match(r"^(\d+)\s+(\d+)\.(\d+)$", ref)
                if not m or not text:
                    continue
                b, c, v = int(m.group(1)), int(m.group(2)), int(m.group(3))
                buckets.setdefault((b, c), {})[v] = text
            self._chapters = {
                k: sorted(vmap.items(), key=lambda x: x[0])
                for k, vmap in buckets.items()
            }
            self.available = bool(self._chapters)
        except Exception as exc:
            print(f"Aviso: falha ao carregar {BIBLE_VERSES_FILE}: {exc}")

    def parse_ref(self, ref_str: str) -> tuple[int, str, int, int] | None:
        s = ref_str.strip()
        if not s:
            return None
        # Numeric format "7 19.12"
        m_num = re.match(r"^(\d+)\s+(\d+)[.:](\d+)", s)
        if m_num:
            b = int(m_num.group(1))
            if b in _BOOK_PT_BY_NUM:
                return b, _BOOK_PT_BY_NUM[b], int(m_num.group(2)), int(m_num.group(3))
        # OSIS / USFM / English: "Judg.19.12", "1Sam.6.9", "GEN 12:10", "Acts 13:4-5"
        m = re.match(r"^([1-3]?\s*[A-Za-zÀ-ÿ]+)[.\s]+(\d+)[.:](\d+)", s)
        if not m:
            # Chapter-only fallback like "Gen 12"
            m_ch = re.match(r"^([1-3]?\s*[A-Za-zÀ-ÿ]+)[.\s]+(\d+)$", s)
            if not m_ch:
                return None
            book_tok = re.sub(r"[^a-z0-9]", "", m_ch.group(1).lower())
            hit = _BOOK_LOOKUP.get(book_tok)
            if not hit:
                return None
            return hit[0], hit[1], int(m_ch.group(2)), 1
        book_tok = re.sub(r"[^a-z0-9]", "", m.group(1).lower())
        hit = _BOOK_LOOKUP.get(book_tok)
        if not hit:
            return None
        return hit[0], hit[1], int(m.group(2)), int(m.group(3))

    def lookup(self, ref_str: str, context: int = 3) -> dict[str, Any]:
        if not self.available:
            return {"available": False, "error": "bible_verses.json não encontrado."}
        parsed = self.parse_ref(ref_str)
        if not parsed:
            return {"available": True, "error": f"Referência não reconhecida: {ref_str}"}
        book_num, book_pt, chapter, target_v = parsed
        ch_list = self._chapters.get((book_num, chapter))
        if not ch_list:
            return {
                "available": True,
                "error": f"Capítulo não encontrado: {book_pt} {chapter}",
            }
        idx = next((i for i, (v, _) in enumerate(ch_list) if v == target_v), None)
        if idx is None:
            idx = 0
            target_v = ch_list[0][0]
        start = max(0, idx - context)
        end = min(len(ch_list), idx + context + 1)
        verses = [
            {"verse": v, "text": txt, "isTarget": v == target_v}
            for v, txt in ch_list[start:end]
        ]
        return {
            "available": True,
            "ref": ref_str,
            "displayRef": f"{book_pt} {chapter}:{target_v}",
            "bookNum": book_num,
            "bookNamePt": book_pt,
            "chapter": chapter,
            "targetVerse": target_v,
            "verses": verses,
        }

sys.path.insert(0, str(PKG_ROOT / "tool"))
from migrate_l10n import export_language, seed_pt_from_legacy  # noqa: E402


def _now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")


def _read_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def _write_json_atomic(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    os.replace(tmp, path)


class AtlasDatasetCache:
    """Loads and cross-links all base English datasets from `assets/data/`."""

    def __init__(self) -> None:
        self.places: list[dict[str, Any]] = []
        self.summaries: list[dict[str, Any]] = []
        self.events: list[dict[str, Any]] = []
        self.people: list[dict[str, Any]] = []
        self.books: list[dict[str, Any]] = []
        self.eras: list[dict[str, Any]] = []
        self.journeys: list[dict[str, Any]] = []
        self.rivers: list[dict[str, Any]] = []
        self.basemaps: list[dict[str, Any]] = []
        self.battles: list[dict[str, Any]] = []
        self.ancient_sources: list[dict[str, Any]] = []
        self.timeline_events: list[dict[str, Any]] = []
        self.reload()

    def reload(self) -> None:
        raw_places = _read_json(DATA_DIR / "places.json").get("places") or []
        raw_know = (
            _read_json(DATA_DIR / "place_knowledge_en.json").get("places") or {}
        )
        raw_photos = _read_json(DATA_DIR / "place_photos.json")
        images_map = raw_photos.get("images") or {}
        by_place_photos = raw_photos.get("byPlace") or {}

        places_by_id: dict[str, dict[str, Any]] = {}
        self.places = []
        self.summaries = []

        events_acc: dict[str, dict[str, Any]] = {}
        people_acc: dict[str, dict[str, Any]] = {}
        books_acc: dict[str, dict[str, Any]] = {}

        for p in raw_places:
            pid = p["id"]
            k = raw_know.get(pid) or {}
            photo_url = None
            photo_list = by_place_photos.get(pid) or []
            if photo_list:
                img_id = photo_list[0][0]
                img_obj = images_map.get(img_id)
                if img_obj:
                    photo_url = img_obj.get("url")

            item = {
                "id": pid,
                "name": p.get("name") or "",
                "slug": p.get("slug") or pid,
                "modernName": p.get("modernName") or "",
                "type": p.get("type") or "",
                "subtype": p.get("subtype") or "",
                "verseCount": int(p.get("verseCount") or 0),
                "verses": (p.get("verses") or [])[:12],
                "altNames": p.get("altNames") or [],
                "lat": p.get("lat"),
                "lon": p.get("lon"),
                "photoUrl": photo_url,
                "summary": k.get("summary") or "",
                "events": [e.get("title") for e in (k.get("events") or []) if e.get("title")],
                "ancientNames": k.get("ancientNames") or [],
                "pleiadesUrl": k.get("pleiadesUrl") or "",
            }
            self.places.append(item)
            places_by_id[pid] = item

            if item["summary"]:
                self.summaries.append(
                    {
                        "id": pid,
                        "placeName": item["name"],
                        "modernName": item["modernName"],
                        "verseCount": item["verseCount"],
                        "verses": item["verses"],
                        "photoUrl": photo_url,
                        "summary": item["summary"],
                    }
                )

            for ev in k.get("events") or []:
                title = (ev.get("title") or "").strip()
                if not title:
                    continue
                acc = events_acc.setdefault(
                    title,
                    {
                        "key": title,
                        "year": ev.get("year"),
                        "places": [],
                        "maxVerseCount": 0,
                    },
                )
                acc["places"].append({"id": pid, "name": item["name"]})
                acc["maxVerseCount"] = max(acc["maxVerseCount"], item["verseCount"])

            for role, field in (
                ("born", "peopleBorn"),
                ("died", "peopleDied"),
                ("visited", "peopleVisited"),
            ):
                for person in k.get(field) or []:
                    pn = person.strip()
                    if not pn:
                        continue
                    acc = people_acc.setdefault(
                        pn, {"key": pn, "places": [], "roles": set()}
                    )
                    acc["places"].append(
                        {
                            "id": pid,
                            "name": item["name"],
                            "role": role,
                            "summary": item["summary"],
                            "events": item["events"],
                            "verses": item["verses"][:6],
                        }
                    )
                    acc["roles"].add(role)

            for bk in k.get("booksWritten") or []:
                bn = bk.strip()
                if not bn:
                    continue
                acc = books_acc.setdefault(bn, {"key": bn, "places": []})
                acc["places"].append({"id": pid, "name": item["name"]})

        # Build enriched people list directly from assets/data/people.json
        raw_people_map = (
            _read_json(DATA_DIR / "people.json").get("people") or {}
            if (DATA_DIR / "people.json").exists()
            else {}
        )
        self.places.sort(key=lambda x: (-x["verseCount"], x["name"]))
        self.summaries.sort(key=lambda x: (-x["verseCount"], x["placeName"]))

        self.events = sorted(
            events_acc.values(), key=lambda x: (-x["maxVerseCount"], x["key"])
        )
        self.people = []
        for pid, prec in raw_people_map.items():
            p_acc = people_acc.get(pid) or {"places": [], "roles": set()}
            bp_id = prec.get("birthPlaceId") or ""
            dp_id = prec.get("deathPlaceId") or ""
            self.people.append(
                {
                    "id": pid,
                    "idViz": prec.get("id_viz") or "",
                    "key": pid,
                    "name": prec.get("name") or pid,
                    "displayTitle": prec.get("displayTitle") or "",
                    "alsoCalled": prec.get("alsoCalled") or [],
                    "gender": prec.get("gender") or "",
                    "verseCount": int(prec.get("verseCount") or 0),
                    "birthYear": prec.get("birthYear"),
                    "deathYear": prec.get("deathYear"),
                    "birthPlace": (
                        {"id": bp_id, "name": places_by_id[bp_id]["name"]}
                        if bp_id in places_by_id
                        else None
                    ),
                    "deathPlace": (
                        {"id": dp_id, "name": places_by_id[dp_id]["name"]}
                        if dp_id in places_by_id
                        else None
                    ),
                    "father": prec.get("father"),
                    "mother": prec.get("mother"),
                    "partners": prec.get("partners") or [],
                    "children": prec.get("children") or [],
                    "summary": prec.get("summary") or "",
                    "bio": prec.get("summary") or "",
                    "places": p_acc["places"],
                    "roles": sorted(p_acc["roles"]),
                }
            )
        self.people.sort(key=lambda x: (-x["verseCount"], x["name"]))
        self.books = sorted(books_acc.values(), key=lambda x: x["key"])

        # Eras
        raw_eras = _read_json(DATA_DIR / "eras.json").get("eras") or []
        self.eras = []
        for era in raw_eras:
            seen_polys: list[str] = []
            for poly in era.get("polygons") or []:
                lbl = (poly.get("label") or "").strip()
                if lbl and lbl not in seen_polys:
                    seen_polys.append(lbl)
            self.eras.append(
                {
                    "id": era["id"],
                    "name": era.get("name") or "",
                    "description": era.get("description") or "",
                    "yearStart": era.get("yearStart"),
                    "yearEnd": era.get("yearEnd"),
                    "polygons": seen_polys,
                }
            )

        # Journeys
        raw_journeys = _read_json(DATA_DIR / "journeys.json").get("journeys") or []
        self.journeys = []
        for j in raw_journeys:
            stops = []
            for idx, st in enumerate(j.get("stops") or []):
                stops.append(
                    {
                        "index": str(idx),
                        "placeId": st.get("placeId") or "",
                        "name": st.get("name") or "",
                        "note": st.get("note") or "",
                        "ref": st.get("ref") or "",
                    }
                )
            self.journeys.append(
                {
                    "id": j["id"],
                    "name": j.get("name") or "",
                    "description": j.get("description") or "",
                    "eraId": j.get("eraId") or "",
                    "stops": stops,
                }
            )

        # Rivers (deduplicated by English name, enriched with geometry, NE metadata & nearest places)
        ne_meta: dict[str, dict[str, str]] = {}
        if NE_RIVERS_FILE.exists():
            try:
                ne_raw = _read_json(NE_RIVERS_FILE)
                for feat in ne_raw.get("features") or []:
                    pr = feat.get("properties") or {}
                    nm = str(pr.get("name") or "").strip()
                    if nm and nm not in ne_meta:
                        ne_meta[nm] = {
                            "altName": str(pr.get("name_alt") or "").strip(),
                            "featurecla": str(pr.get("featurecla") or "").strip(),
                            "note": str(pr.get("note") or "").strip(),
                        }
            except Exception:
                pass

        places_by_lower = {p["name"].lower(): p for p in self.places}
        raw_rivers = _read_json(DATA_DIR / "rivers.json").get("rivers") or []
        rivers_acc: dict[str, dict[str, Any]] = {}
        for r in raw_rivers:
            rn = (r.get("name") or "").strip()
            if not rn:
                continue
            rank = int(r.get("rank") or 5)
            pts = r.get("p") or []
            acc = rivers_acc.setdefault(
                rn,
                {
                    "key": rn,
                    "rank": rank,
                    "segments": 0,
                    "paths": [],
                    "lengthKm": 0.0,
                    "samplePts": [],
                },
            )
            acc["rank"] = min(acc["rank"], rank)
            acc["segments"] += 1
            if pts:
                # Accumulate approximate length
                for i in range(1, len(pts)):
                    acc["lengthKm"] += _haversine_km(
                        pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1]
                    )
                # Keep lightweight path for mini-map rendering (max ~40 pts per segment)
                step = max(1, len(pts) // 40)
                thin = pts[::step]
                if thin[-1] != pts[-1]:
                    thin.append(pts[-1])
                acc["paths"].append(
                    [[round(pt[0], 3), round(pt[1], 3)] for pt in thin]
                )
                # Sample up to 6 points per segment for nearest-place lookup
                s_step = max(1, len(pts) // 6)
                acc["samplePts"].extend(pts[::s_step])

        self.rivers = []
        for rn, acc in rivers_acc.items():
            spts = acc["samplePts"]
            if spts:
                mid = spts[len(spts) // 2]
                clat, clon = round(mid[0], 3), round(mid[1], 3)
                # Bounding box filter for fast nearest-place search
                min_la = min(pt[0] for pt in spts) - 4.0
                max_la = max(pt[0] for pt in spts) + 4.0
                min_lo = min(pt[1] for pt in spts) - 4.0
                max_lo = max(pt[1] for pt in spts) + 4.0
                scored: list[tuple[float, dict[str, Any]]] = []
                for p in self.places:
                    plat, plon = p["lat"], p["lon"]
                    if not (min_la <= plat <= max_la and min_lo <= plon <= max_lo):
                        continue
                    best_d = min(
                        _haversine_km(plat, plon, pt[0], pt[1]) for pt in spts
                    )
                    scored.append((best_d, p))
                scored.sort(key=lambda x: x[0])
                nearby = [
                    {
                        "id": p["id"],
                        "name": p["name"],
                        "distKm": round(d, 1),
                    }
                    for d, p in scored[:5]
                ]
            else:
                clat, clon, nearby = 0.0, 0.0, []

            matched = places_by_lower.get(rn.lower()) or places_by_lower.get(
                f"{rn.lower()} river"
            )
            nm_meta = ne_meta.get(rn) or {}
            self.rivers.append(
                {
                    "key": rn,
                    "rank": acc["rank"],
                    "segments": acc["segments"],
                    "lengthKm": round(acc["lengthKm"]),
                    "centerLat": clat,
                    "centerLon": clon,
                    "altName": nm_meta.get("altName") or "",
                    "featurecla": nm_meta.get("featurecla") or "",
                    "paths": acc["paths"],
                    "nearbyPlaces": nearby,
                    "matchedPlaceId": matched["id"] if matched else "",
                    "matchedSummary": matched["summary"] if matched else "",
                    "matchedVerses": matched["verses"][:8] if matched else [],
                }
            )
        self.rivers.sort(key=lambda x: (x["rank"], -x["segments"], x["key"]))

        # Basemaps
        raw_bm = _read_json(DATA_DIR / "basemaps.json").get("basemaps") or []
        self.basemaps = [
            {"id": bm["id"], "name": bm.get("name") or ""} for bm in raw_bm
        ]

        # Battles
        raw_battles = (
            _read_json(DATA_DIR / "battles.json").get("battles") or []
            if (DATA_DIR / "battles.json").exists()
            else []
        )
        self.battles = []
        for b in raw_battles:
            pl_id = b.get("placeId") or ""
            pl = places_by_id.get(pl_id)
            self.battles.append(
                {
                    "id": b["id"],
                    "placeId": pl_id,
                    "placeName": pl["name"] if pl else pl_id,
                    "year": b.get("year"),
                    "title": b.get("title") or "",
                    "sides": b.get("sides") or "",
                    "outcome": b.get("outcome") or "",
                    "ref": b.get("ref") or "",
                }
            )

        # Ancient sources (flattened as "<placeId>#<index>" for clean editing)
        raw_anc = (
            _read_json(DATA_DIR / "ancient_sources.json").get("places") or {}
            if (DATA_DIR / "ancient_sources.json").exists()
            else {}
        )
        self.ancient_sources = []
        for pid, lst in raw_anc.items():
            pl = places_by_id.get(pid)
            p_name = pl["name"] if pl else pid
            vc = pl["verseCount"] if pl else 0
            for idx, item in enumerate(lst or []):
                self.ancient_sources.append(
                    {
                        "id": f"{pid}#{idx}",
                        "placeId": pid,
                        "placeName": p_name,
                        "verseCount": vc,
                        "author": item.get("author") or "",
                        "work": item.get("work") or "",
                        "passage": item.get("passage") or "",
                        "summary": item.get("summary") or "",
                        "url": item.get("url") or "",
                    }
                )
        self.ancient_sources.sort(
            key=lambda x: (-x["verseCount"], x["placeName"], x["author"])
        )

        # Timeline events
        raw_te = (
            _read_json(DATA_DIR / "timeline_events.json").get("events") or []
            if (DATA_DIR / "timeline_events.json").exists()
            else []
        )
        self.timeline_events = []
        for ev in raw_te:
            pl_id = ev.get("placeId") or ""
            pl = places_by_id.get(pl_id)
            self.timeline_events.append(
                {
                    "id": ev["id"],
                    "key": ev["id"],
                    "year": ev.get("year"),
                    "title": ev.get("title") or "",
                    "isBattle": bool(ev.get("isBattle")),
                    "placeId": pl_id,
                    "placeName": pl["name"] if pl else "",
                }
            )


BASE_DATA = AtlasDatasetCache()
BIBLE_VERSES = BibleVerseIndex()


def _lang_file(lang: str) -> Path:
    if not re.fullmatch(r"[a-z]{2,3}(_[A-Za-z]{2,4})?", lang):
        raise ValueError(f"Invalid language code: {lang}")
    return RAW_L10N_DIR / lang / "translations.json"


def _load_lang(lang: str) -> dict[str, Any]:
    path = _lang_file(lang)
    if not path.exists():
        raise FileNotFoundError(f"Language '{lang}' not found")
    return _read_json(path)


def _create_lang(lang: str, display_name: str) -> dict[str, Any]:
    path = _lang_file(lang)
    if path.exists():
        return _read_json(path)
    payload = {
        "lang": lang,
        "name": display_name or lang,
        "updatedAt": _now_iso(),
        "places": {},
        "summaries": {},
        "events": {},
        "people": {},
        "books": {},
        "eras": {},
        "journeys": {},
        "rivers": {},
        "basemaps": {},
        "battles": {},
        "ancient_sources": {},
        "timeline_events": {},
    }
    _write_json_atomic(path, payload)
    return payload


def _has_val(obj: Any) -> bool:
    if isinstance(obj, dict):
        return bool((obj.get("value") or "").strip())
    if isinstance(obj, str):
        return bool(obj.strip())
    return False


def _compute_stats(tr: dict[str, Any]) -> dict[str, dict[str, int]]:
    def count_flat(cat: str, total: int) -> dict[str, int]:
        m = tr.get(cat) or {}
        done = sum(1 for v in m.values() if _has_val(v))
        reviewed = sum(
            1
            for v in m.values()
            if isinstance(v, dict)
            and _has_val(v)
            and v.get("status") == "reviewed"
        )
        return {"total": total, "done": done, "reviewed": reviewed}

    eras_done = sum(
        1
        for era in BASE_DATA.eras
        if _has_val((tr.get("eras") or {}).get(era["id"], {}).get("name"))
    )
    journeys_done = sum(
        1
        for j in BASE_DATA.journeys
        if _has_val((tr.get("journeys") or {}).get(j["id"], {}).get("name"))
    )
    people_map = tr.get("people") or {}
    people_done = sum(
        1
        for p in BASE_DATA.people
        if _has_val(
            people_map.get(p["id"], {}).get("name")
            if isinstance(people_map.get(p["id"]), dict)
            and "name" in people_map.get(p["id"], {})
            else people_map.get(p["id"])
        )
    )
    battles_done = sum(
        1
        for b in BASE_DATA.battles
        if _has_val((tr.get("battles") or {}).get(b["id"], {}).get("title"))
    )
    anc_done = sum(
        1
        for a in BASE_DATA.ancient_sources
        if _has_val((tr.get("ancient_sources") or {}).get(a["id"], {}).get("summary"))
        or _has_val((tr.get("ancient_sources") or {}).get(a["id"], {}).get("author"))
    )
    return {
        "places": count_flat("places", len(BASE_DATA.places)),
        "summaries": count_flat("summaries", len(BASE_DATA.summaries)),
        "events": count_flat("events", len(BASE_DATA.events)),
        "people": {
            "total": len(BASE_DATA.people),
            "done": people_done,
            "reviewed": people_done,
        },
        "books": count_flat("books", len(BASE_DATA.books)),
        "eras": {"total": len(BASE_DATA.eras), "done": eras_done, "reviewed": eras_done},
        "journeys": {
            "total": len(BASE_DATA.journeys),
            "done": journeys_done,
            "reviewed": journeys_done,
        },
        "rivers": count_flat("rivers", len(BASE_DATA.rivers)),
        "battles": {"total": len(BASE_DATA.battles), "done": battles_done, "reviewed": battles_done},
        "ancient_sources": {"total": len(BASE_DATA.ancient_sources), "done": anc_done, "reviewed": anc_done},
        "timeline_events": count_flat("timeline_events", len(BASE_DATA.timeline_events)),
    }


def _apply_edit(tr: dict[str, Any], edit: dict[str, Any]) -> None:
    cat = edit["category"]
    key = str(edit["key"])
    value = str(edit.get("value") or "").strip()
    status = str(edit.get("status") or "reviewed")
    now = _now_iso()
    entry = {"value": value, "status": status, "updatedAt": now}

    if cat in ("places", "summaries", "events", "books", "rivers", "basemaps", "timeline_events"):
        bucket = tr.setdefault(cat, {})
        if value:
            bucket[key] = entry
        else:
            bucket.pop(key, None)
    elif cat in ("battles", "ancient_sources"):
        bucket = tr.setdefault(cat, {})
        cur = bucket.setdefault(key, {})
        field = edit.get("field") or ("title" if cat == "battles" else "summary")
        if value:
            cur[field] = entry
        else:
            cur.pop(field, None)
        if not cur:
            bucket.pop(key, None)
    elif cat == "people":
        bucket = tr.setdefault("people", {})
        cur = bucket.get(key)
        if not isinstance(cur, dict) or "value" in cur:
            cur = {"name": cur} if isinstance(cur, dict) and cur.get("value") else {}
        field = edit.get("field") or "name"
        if value:
            cur[field] = entry
        else:
            cur.pop(field, None)
        if cur:
            bucket[key] = cur
        else:
            bucket.pop(key, None)
    elif cat == "eras":
        bucket = tr.setdefault("eras", {})
        era_obj = bucket.setdefault(key, {})
        field = edit.get("field") or "name"
        subkey = edit.get("subkey")
        if field == "polygon" and subkey is not None:
            polys = era_obj.setdefault("polygons", {})
            if value:
                polys[str(subkey)] = entry
            else:
                polys.pop(str(subkey), None)
        else:
            if value:
                era_obj[field] = entry
            else:
                era_obj.pop(field, None)
    elif cat == "journeys":
        bucket = tr.setdefault("journeys", {})
        j_obj = bucket.setdefault(key, {})
        field = edit.get("field") or "name"
        subkey = edit.get("subkey")
        if field in ("stop_name", "stop_note") and subkey is not None:
            stops = j_obj.setdefault("stops", {})
            st_obj = stops.setdefault(str(subkey), {})
            sf = "name" if field == "stop_name" else "note"
            if value:
                st_obj[sf] = entry
            else:
                st_obj.pop(sf, None)
        else:
            if value:
                j_obj[field] = entry
            else:
                j_obj.pop(field, None)
    tr["updatedAt"] = now


def _build_batch_export(
    lang: str, category: str, limit: int, only_pending: bool
) -> dict[str, Any]:
    tr = _load_lang(lang)
    bucket = tr.get(category) or {}
    items: list[dict[str, Any]] = []

    if category == "places":
        for p in BASE_DATA.places:
            if only_pending and _has_val(bucket.get(p["id"])):
                continue
            items.append(
                {
                    "key": p["id"],
                    "source": p["name"],
                    "modernName": p["modernName"],
                    "subtype": p["subtype"],
                    "verses": p["verses"][:4],
                }
            )
            if len(items) >= limit:
                break
    elif category == "summaries":
        for s in BASE_DATA.summaries:
            if only_pending and _has_val(bucket.get(s["id"])):
                continue
            items.append(
                {
                    "key": s["id"],
                    "place": s["placeName"],
                    "source": s["summary"],
                }
            )
            if len(items) >= limit:
                break
    elif category == "events":
        for ev in BASE_DATA.events:
            if only_pending and _has_val(bucket.get(ev["key"])):
                continue
            items.append(
                {
                    "key": ev["key"],
                    "source": ev["key"],
                    "year": ev["year"],
                }
            )
            if len(items) >= limit:
                break
    elif category == "people":
        for pe in BASE_DATA.people:
            cur = bucket.get(pe["id"])
            has_name = _has_val(cur.get("name") if isinstance(cur, dict) and "name" in cur else cur)
            if only_pending and has_name:
                continue
            items.append(
                {
                    "key": pe["id"],
                    "source": pe["name"],
                    "roles": pe["roles"],
                    "bio": (pe["summary"] or "")[:180],
                }
            )
            if len(items) >= limit:
                break
    elif category == "rivers":
        for rv in BASE_DATA.rivers:
            if only_pending and _has_val(bucket.get(rv["key"])):
                continue
            items.append({"key": rv["key"], "source": rv["key"]})
            if len(items) >= limit:
                break
    elif category == "timeline_events":
        for ev in BASE_DATA.timeline_events:
            if only_pending and _has_val(bucket.get(ev["id"])):
                continue
            items.append({"key": ev["id"], "source": ev["title"], "year": ev["year"]})
            if len(items) >= limit:
                break

    lang_name = tr.get("name") or lang
    prompt = (
        f"Translate the following biblical atlas '{category}' items from English "
        f"to {lang_name} ({lang}). Use standard biblical terminology and spelling "
        f"(for pt-BR, follow ARA/NVI/NAA biblical conventions). "
        f"Return ONLY a valid JSON object mapping each item's `key` to its translated string."
    )
    return {
        "lang": lang,
        "category": category,
        "count": len(items),
        "prompt": prompt,
        "items": items,
    }


def _call_ai_translate(payload: dict[str, Any]) -> dict[str, str]:
    """Server-side proxy for optional API-assisted translation (avoids CORS).
    API key is received per request and never stored on disk.
    """
    provider = str(payload.get("provider") or "gemini").lower()
    api_key = str(payload.get("apiKey") or "").strip()
    model = str(payload.get("model") or "").strip()
    base_url = str(payload.get("baseUrl") or "").strip()
    lang = str(payload.get("lang") or "pt")
    lang_name = str(payload.get("langName") or lang)
    category = str(payload.get("category") or "places")
    items: list[dict[str, Any]] = payload.get("items") or []

    if not api_key and provider != "openai_compat":
        raise ValueError("API key is required.")
    if not items:
        return {}

    if provider == "deepl":
        endpoint = base_url or (
            "https://api-free.deepl.com/v2/translate"
            if api_key.endswith(":fx")
            else "https://api.deepl.com/v2/translate"
        )
        target_lang = "PT-BR" if lang.lower().startswith("pt") else lang.upper()
        body = json.dumps(
            {
                "text": [str(it.get("source") or "") for it in items],
                "target_lang": target_lang,
            }
        ).encode("utf-8")
        req = urllib.request.Request(
            endpoint,
            data=body,
            headers={
                "Authorization": f"DeepL-Auth-Key {api_key}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        out: dict[str, str] = {}
        for it, tr_obj in zip(items, data.get("translations") or []):
            out[str(it["key"])] = str(tr_obj.get("text") or "").strip()
        return out

    system_msg = (
        f"You are an expert biblical cartographer, geographer, and translator translating from English "
        f"to {lang_name} ({lang}). Use established biblical and geographical names in {lang_name} "
        f"(for Portuguese, follow ARA/NVI/NAA for biblical names and standard Portuguese exonyms for rivers/regions, "
        f"e.g. Tiber -> Tibre, Danube -> Danúbio, Euphrates -> Eufrates, Jordan -> Jordão). "
        f"Each item may include extra context fields (such as `nearbyPlaces`, `altName`, `coords`, `modernName`, "
        f"`subtype`, `places`, `bio`, `year`): use them ONLY to disambiguate the exact entity and return the "
        f"clean translated name/text for `source`. "
        f"Return ONLY a valid JSON object mapping each `key` to its translated string, with no markdown fences."
    )
    user_msg = json.dumps(
        {"category": category, "items": items}, ensure_ascii=False
    )

    if provider == "gemini":
        mdl = model or "gemini-2.5-flash"
        endpoint = (
            f"https://generativelanguage.googleapis.com/v1beta/models/"
            f"{urllib.parse.quote(mdl)}:generateContent?key={urllib.parse.quote(api_key)}"
        )
        body = json.dumps(
            {
                "systemInstruction": {"parts": [{"text": system_msg}]},
                "contents": [{"role": "user", "parts": [{"text": user_msg}]}],
                "generationConfig": {
                    "temperature": 0.2,
                    "responseMimeType": "application/json",
                },
            }
        ).encode("utf-8")
        req = urllib.request.Request(
            endpoint,
            data=body,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=90) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        raw_text = (
            data["candidates"][0]["content"]["parts"][0]["text"].strip()
        )
    else:
        # OpenAI or OpenAI-compatible (OpenRouter, Ollama, Azure, etc.)
        endpoint = base_url or "https://api.openai.com/v1/chat/completions"
        mdl = model or "gpt-4o-mini"
        headers = {"Content-Type": "application/json"}
        if api_key:
            headers["Authorization"] = f"Bearer {api_key}"
        # Omit `temperature` so newer OpenAI/reasoning models (e.g. o-series,
        # gpt-5*, gpt-6-luna) that only allow the default value work seamlessly.
        body = json.dumps(
            {
                "model": mdl,
                "response_format": {"type": "json_object"},
                "messages": [
                    {"role": "system", "content": system_msg},
                    {"role": "user", "content": user_msg},
                ],
            }
        ).encode("utf-8")
        req = urllib.request.Request(
            endpoint, data=body, headers=headers, method="POST"
        )
        with urllib.request.urlopen(req, timeout=90) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        raw_text = data["choices"][0]["message"]["content"].strip()

    # Strip accidental markdown code fences
    raw_text = re.sub(r"^```(?:json)?\s*", "", raw_text)
    raw_text = re.sub(r"\s*```$", "", raw_text)
    parsed = json.loads(raw_text)
    if not isinstance(parsed, dict):
        raise ValueError("Model response was not a JSON object mapping key -> translation.")
    return {str(k): str(v).strip() for k, v in parsed.items() if str(v).strip()}


class TranslationStudioHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt: str, *args: Any) -> None:
        pass  # Keep terminal output clean

    def _send_json(self, status: int, data: Any) -> None:
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _send_html(self, path: Path) -> None:
        body = path.read_bytes()
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _read_body_json(self) -> dict[str, Any]:
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length > 0 else b"{}"
        return json.loads(raw.decode("utf-8"))

    def do_GET(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        qs = urllib.parse.parse_qs(parsed.query)
        try:
            if parsed.path in ("/", "/index.html"):
                self._send_html(TOOL_DIR / "index.html")
                return

            if parsed.path == "/assets/world_overview.webp":
                if BASEMAP_OVERVIEW_FILE.exists():
                    body = BASEMAP_OVERVIEW_FILE.read_bytes()
                    self.send_response(HTTPStatus.OK)
                    self.send_header("Content-Type", "image/webp")
                    self.send_header("Content-Length", str(len(body)))
                    self.send_header("Cache-Control", "public, max-age=86400")
                    self.end_headers()
                    self.wfile.write(body)
                else:
                    self._send_json(HTTPStatus.NOT_FOUND, {"error": "Basemap not found"})
                return

            if parsed.path == "/api/languages":
                langs = []
                if RAW_L10N_DIR.exists():
                    for d in sorted(RAW_L10N_DIR.iterdir()):
                        f = d / "translations.json"
                        if d.is_dir() and f.exists():
                            tr = _read_json(f)
                            langs.append(
                                {
                                    "lang": d.name,
                                    "name": tr.get("name") or d.name,
                                    "updatedAt": tr.get("updatedAt") or "",
                                    "stats": _compute_stats(tr),
                                }
                            )
                self._send_json(HTTPStatus.OK, {"languages": langs})
                return

            if parsed.path == "/api/verse":
                ref = (qs.get("ref") or [""])[0]
                ctx = max(0, min(10, int((qs.get("context") or ["3"])[0])))
                self._send_json(HTTPStatus.OK, BIBLE_VERSES.lookup(ref, context=ctx))
                return

            if parsed.path == "/api/data":
                lang = (qs.get("lang") or ["pt"])[0]
                tr = _load_lang(lang)
                self._send_json(
                    HTTPStatus.OK,
                    {
                        "lang": lang,
                        "langName": tr.get("name") or lang,
                        "hasBibleVerses": BIBLE_VERSES.available,
                        "stats": _compute_stats(tr),
                        "base": {
                            "places": BASE_DATA.places,
                            "summaries": BASE_DATA.summaries,
                            "events": BASE_DATA.events,
                            "people": BASE_DATA.people,
                            "books": BASE_DATA.books,
                            "eras": BASE_DATA.eras,
                            "journeys": BASE_DATA.journeys,
                            "rivers": BASE_DATA.rivers,
                            "basemaps": BASE_DATA.basemaps,
                            "battles": BASE_DATA.battles,
                            "ancient_sources": BASE_DATA.ancient_sources,
                            "timeline_events": BASE_DATA.timeline_events,
                        },
                        "translations": tr,
                    },
                )
                return

            self._send_json(HTTPStatus.NOT_FOUND, {"error": "Not found"})
        except Exception as exc:
            self._send_json(HTTPStatus.INTERNAL_SERVER_ERROR, {"error": str(exc)})

    def do_POST(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        try:
            body = self._read_body_json()

            if parsed.path == "/api/languages":
                lang = str(body.get("lang") or "").strip().lower()
                name = str(body.get("name") or lang).strip()
                tr = _create_lang(lang, name)
                self._send_json(
                    HTTPStatus.OK,
                    {"lang": lang, "name": tr["name"], "stats": _compute_stats(tr)},
                )
                return

            if parsed.path == "/api/save":
                lang = str(body.get("lang") or "pt")
                edits = body.get("edits")
                if edits is None:
                    edits = [body]
                tr = _load_lang(lang)
                for ed in edits:
                    _apply_edit(tr, ed)
                _write_json_atomic(_lang_file(lang), tr)
                self._send_json(
                    HTTPStatus.OK, {"ok": True, "stats": _compute_stats(tr)}
                )
                return

            if parsed.path == "/api/export":
                lang = str(body.get("lang") or "pt")
                counts = export_language(lang)
                self._send_json(
                    HTTPStatus.OK,
                    {
                        "ok": True,
                        "lang": lang,
                        "outputDir": f"assets/data/l10n/{lang}/",
                        "counts": counts,
                    },
                )
                return

            if parsed.path == "/api/batch/export":
                lang = str(body.get("lang") or "pt")
                category = str(body.get("category") or "places")
                limit = max(1, min(500, int(body.get("limit") or 50)))
                only_pending = bool(body.get("onlyPending", True))
                batch = _build_batch_export(lang, category, limit, only_pending)
                self._send_json(HTTPStatus.OK, batch)
                return

            if parsed.path == "/api/batch/import":
                lang = str(body.get("lang") or "pt")
                category = str(body.get("category") or "places")
                status = str(body.get("status") or "machine")
                mapping = body.get("mapping")
                if not isinstance(mapping, dict):
                    raise ValueError("`mapping` must be a JSON object {key: translatedText}.")
                tr = _load_lang(lang)
                applied = 0
                for k, v in mapping.items():
                    if isinstance(v, str) and v.strip():
                        _apply_edit(
                            tr,
                            {
                                "category": category,
                                "key": str(k),
                                "value": v.strip(),
                                "status": status,
                            },
                        )
                        applied += 1
                _write_json_atomic(_lang_file(lang), tr)
                self._send_json(
                    HTTPStatus.OK,
                    {"ok": True, "applied": applied, "stats": _compute_stats(tr)},
                )
                return

            if parsed.path == "/api/ai/translate":
                result = _call_ai_translate(body)
                self._send_json(HTTPStatus.OK, {"ok": True, "translations": result})
                return

            self._send_json(HTTPStatus.NOT_FOUND, {"error": "Not found"})
        except urllib.error.HTTPError as http_err:
            detail = http_err.read().decode("utf-8", errors="replace")[:500]
            self._send_json(
                HTTPStatus.BAD_GATEWAY,
                {"error": f"API HTTP {http_err.code}: {detail}"},
            )
        except Exception as exc:
            self._send_json(HTTPStatus.BAD_REQUEST, {"error": str(exc)})


def main() -> None:
    parser = argparse.ArgumentParser(description="Aletheia Atlas Translation Studio")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--no-browser", action="store_true")
    args = parser.parse_args()

    # Ensure pt seed exists on first launch
    if not (RAW_L10N_DIR / "pt" / "translations.json").exists():
        seed_pt_from_legacy()

    server = ThreadingHTTPServer((args.host, args.port), TranslationStudioHandler)
    url = f"http://{args.host}:{args.port}"
    print(f"Aletheia Atlas Translation Studio rodando em: {url}")
    print(f"Editando: {RAW_L10N_DIR}")
    print(f"Publica em: {DATA_DIR / 'l10n'}")
    print("Pressione Ctrl+C para encerrar.")
    if not args.no_browser:
        webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nEncerrado.")
        server.server_close()


if __name__ == "__main__":
    main()
