#!/usr/bin/env python3
"""Downloads and integrates CC BY 4.0 open datasets from History Globe
(https://historyglobe.app/api/v1/, by Vadym Arnaut, CC BY 4.0).

Strictly uses ONLY the CC BY 4.0 data endpoints (never `questions.json` or
place articles which are CC BY-NC-ND 4.0).

Caches raw downloads under `tool/raw_data/history_globe/` so subsequent runs
are 100% offline.

Produces:
  - Enriches `tool/raw_data/l10n/pt/translations.json` with missing PT-BR
    place names (never overwriting manual edits!) and re-exports `assets/data/l10n/pt/`.
  - `assets/data/battles.json` (EN base) + `assets/data/l10n/pt/battles.json`
  - `assets/data/ancient_sources.json` (EN base) + `assets/data/l10n/pt/ancient_sources.json`
"""
from __future__ import annotations

import concurrent.futures
import datetime as dt
import json
import sys
import urllib.request
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
RAW_HG = ROOT / "tool" / "raw_data" / "history_globe"
RAW_HG.mkdir(parents=True, exist_ok=True)
DATA_DIR = ROOT / "assets" / "data"
RAW_L10N_PT = ROOT / "tool" / "raw_data" / "l10n" / "pt" / "translations.json"
ASSET_L10N_PT = DATA_DIR / "l10n" / "pt"

sys.path.insert(0, str(ROOT / "tool"))
from migrate_l10n import export_language  # noqa: E402

HEADERS = {"User-Agent": "AletheiaAtlasBuilder/0.7 (CC-BY-4.0; open-data)"}
BASE_URL = "https://historyglobe.app/api/v1"

# Strictly CC BY 4.0 endpoints only
ENDPOINTS = [
    "places.json",
    "battles.json",
    "ancient.json",
    "events.json",
    "tours.json",
    "people.json",
]

OSIS_TO_USFM = {
    "Gen": "GEN", "Exod": "EXO", "Lev": "LEV", "Num": "NUM", "Deut": "DEU",
    "Josh": "JOS", "Judg": "JDG", "Ruth": "RUT", "1Sam": "1SA", "2Sam": "2SA",
    "1Kgs": "1KI", "2Kgs": "2KI", "1Chr": "1CH", "2Chr": "2CH", "Ezra": "EZR",
    "Neh": "NEH", "Esth": "EST", "Job": "JOB", "Ps": "PSA", "Prov": "PRO",
    "Eccl": "ECC", "Song": "SNG", "Isa": "ISA", "Jer": "JER", "Lam": "LAM",
    "Ezek": "EZK", "Dan": "DAN", "Hos": "HOS", "Joel": "JOL", "Amos": "AMO",
    "Obad": "OBA", "Jonah": "JON", "Mic": "MIC", "Nah": "NAM", "Hab": "HAB",
    "Zeph": "ZEP", "Hag": "HAG", "Zech": "ZEC", "Mal": "MAL", "Matt": "MAT",
    "Mark": "MRK", "Luke": "LUK", "John": "JHN", "Acts": "ACT", "Rom": "ROM",
    "1Cor": "1CO", "2Cor": "2CO", "Gal": "GAL", "Eph": "EPH", "Phil": "PHP",
    "Col": "COL", "1Thess": "1TH", "2Thess": "2TH", "1Tim": "1TI", "2Tim": "2TI",
    "Titus": "TIT", "Phlm": "PHM", "Heb": "HEB", "Jas": "JAS", "1Pet": "1PE",
    "2Pet": "2PE", "1John": "1JN", "2John": "2JN", "3John": "3JN", "Jude": "JUD",
    "Rev": "REV",
}

USFM_ORDER = {code: idx for idx, code in enumerate(OSIS_TO_USFM.values())}

TOUR_PALETTE = [
    "#9C4A2F", "#2D6A7B", "#6D4C7D", "#3B7A4A", "#B06C28",
    "#8E3B46", "#3E5C8A", "#7A6332", "#4B7B6B", "#9A4E6E",
]


def _read_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def _write_json(path: Path, data: Any, *, minify: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if minify:
        text = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    else:
        text = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
    path.write_text(text, encoding="utf-8")


def _now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")


def download_all() -> None:
    for ep in ENDPOINTS:
        dest = RAW_HG / ep
        if dest.exists() and dest.stat().st_size > 100:
            print(f"[history_globe] Cached: {ep} ({dest.stat().st_size / 1024:.1f} KB)")
            continue
        url = f"{BASE_URL}/{ep}"
        print(f"[history_globe] Downloading {url} ...")
        req = urllib.request.Request(url, headers=HEADERS)
        with urllib.request.urlopen(req, timeout=60) as resp:
            raw = resp.read()
        dest.write_bytes(raw)
        print(f"  -> saved {dest.name} ({len(raw) / 1024:.1f} KB)")


def _loc(val: Any, lang: str = "en") -> str:
    if isinstance(val, dict):
        return str(val.get(lang) or val.get("en") or "").strip()
    if isinstance(val, str):
        return val.strip()
    return ""


def enrich_pt_places() -> int:
    """Fills missing PT-BR place names in `tool/raw_data/l10n/pt/translations.json`
    using History Globe's CC BY 4.0 `places.json` (`names.pt`), without ever
    overwriting existing entries.
    """
    our_places = {p["id"] for p in _read_json(DATA_DIR / "places.json")["places"]}
    hg_places_raw = _read_json(RAW_HG / "places.json")
    hg_list = (
        hg_places_raw
        if isinstance(hg_places_raw, list)
        else (hg_places_raw.get("places") or list(hg_places_raw.values()))
    )

    tr = _read_json(RAW_L10N_PT)
    places_tr = tr.setdefault("places", {})
    now = _now_iso()
    added = 0

    for item in hg_list:
        if not isinstance(item, dict):
            continue
        pid = str(item.get("id") or "").strip()
        if pid not in our_places:
            continue
        existing = places_tr.get(pid)
        if isinstance(existing, dict) and (existing.get("value") or "").strip():
            continue
        if isinstance(existing, str) and existing.strip():
            continue
        names = item.get("names") or {}
        pt_name = str(names.get("pt") or "").strip()
        if not pt_name:
            continue
        places_tr[pid] = {
            "value": pt_name,
            "status": "reviewed",
            "source": "history_globe_cc_by_4",
            "updatedAt": now,
        }
        added += 1

    tr["updatedAt"] = now
    _write_json(RAW_L10N_PT, tr, minify=False)
    return added


def build_battles_assets() -> tuple[int, int]:
    our_places = {p["id"] for p in _read_json(DATA_DIR / "places.json")["places"]}
    raw_battles = _read_json(RAW_HG / "battles.json")
    if not isinstance(raw_battles, list):
        raw_battles = list(raw_battles.values())

    base_out: list[dict[str, Any]] = []
    pt_out: dict[str, dict[str, str]] = {}

    for b in raw_battles:
        if not isinstance(b, dict):
            continue
        bid = str(b.get("id") or "").strip()
        place_id = str(b.get("place") or "").strip()
        if not bid or not place_id or place_id not in our_places:
            continue
        # History Globe uses astronomical years (1 BC = 0, 586 BC = -585);
        # convert negative astronomical years to historical BC (-1 = 1 BC).
        raw_yr = b.get("year")
        yr = None
        if isinstance(raw_yr, (int, float)):
            y_int = int(raw_yr)
            yr = y_int - 1 if y_int <= 0 else y_int

        title_en = _loc(b.get("title"), "en")
        title_pt = _loc(b.get("title"), "pt")
        sides_en = _loc(b.get("sides"), "en")
        sides_pt = _loc(b.get("sides"), "pt")
        outcome_en = _loc(b.get("outcome"), "en")
        outcome_pt = _loc(b.get("outcome"), "pt")
        ref = str(b.get("ref") or "").strip()

        rec: dict[str, Any] = {
            "id": bid,
            "placeId": place_id,
            "title": title_en,
        }
        if yr is not None:
            rec["year"] = yr
        if sides_en:
            rec["sides"] = sides_en
        if outcome_en:
            rec["outcome"] = outcome_en
        if ref:
            rec["ref"] = ref
        base_out.append(rec)

        pt_rec: dict[str, str] = {}
        if title_pt and title_pt != title_en:
            pt_rec["title"] = title_pt
        if sides_pt and sides_pt != sides_en:
            pt_rec["sides"] = sides_pt
        if outcome_pt and outcome_pt != outcome_en:
            pt_rec["outcome"] = outcome_pt
        if pt_rec:
            pt_out[bid] = pt_rec

    base_out.sort(key=lambda x: (x.get("year") is None, x.get("year") or 0, x["id"]))
    _write_json(DATA_DIR / "battles.json", {"battles": base_out}, minify=True)
    _write_json(
        ASSET_L10N_PT / "battles.json",
        {"lang": "pt", "battles": pt_out},
        minify=True,
    )
    return len(base_out), len(pt_out)


def build_ancient_sources_assets() -> tuple[int, int]:
    our_places = {p["id"] for p in _read_json(DATA_DIR / "places.json")["places"]}
    raw_ancient = _read_json(RAW_HG / "ancient.json")

    base_by_place: dict[str, list[dict[str, Any]]] = {}
    pt_by_place: dict[str, list[dict[str, str]]] = {}
    total_quotes = 0

    for pid, entries in raw_ancient.items():
        if pid not in our_places or not isinstance(entries, list):
            continue
        en_list: list[dict[str, Any]] = []
        pt_list: list[dict[str, str]] = []
        for item in entries[:6]:
            if not isinstance(item, dict):
                continue
            author_en = _loc(item.get("author"), "en")
            author_pt = _loc(item.get("author"), "pt")
            work_en = _loc(item.get("work"), "en")
            work_pt = _loc(item.get("work"), "pt")
            summary_en = _loc(item.get("note") or item.get("summary"), "en")
            summary_pt = _loc(item.get("note") or item.get("summary"), "pt")
            passage = str(item.get("passage") or "").strip()
            url = str(item.get("url") or "").strip()
            if not author_en and not summary_en:
                continue

            rec_en: dict[str, Any] = {
                "author": author_en,
                "work": work_en,
                "summary": summary_en,
            }
            if passage:
                rec_en["passage"] = passage
            if url:
                rec_en["url"] = url
            en_list.append(rec_en)

            pt_list.append(
                {
                    "author": author_pt or author_en,
                    "work": work_pt or work_en,
                    "summary": summary_pt or summary_en,
                }
            )
            total_quotes += 1

        if en_list:
            base_by_place[pid] = en_list
            pt_by_place[pid] = pt_list

    _write_json(
        DATA_DIR / "ancient_sources.json",
        {"places": base_by_place},
        minify=True,
    )
    _write_json(
        ASSET_L10N_PT / "ancient_sources.json",
        {"lang": "pt", "places": pt_by_place},
        minify=True,
    )
    return len(base_by_place), total_quotes


def _to_hist_year(raw_yr: Any) -> int | None:
    if isinstance(raw_yr, (int, float)):
        y_int = int(raw_yr)
        return y_int - 1 if y_int <= 0 else y_int
    return None


def _osis_to_usfm_tuple(osis_ref: str) -> tuple[str, int, int] | None:
    first = osis_ref.split("-")[0].strip()
    parts = first.split(".")
    if len(parts) < 3:
        return None
    usfm = OSIS_TO_USFM.get(parts[0])
    if not usfm:
        return None
    try:
        return usfm, int(parts[1]), int(parts[2])
    except ValueError:
        return None


def _find_era_for_year(year: int | None, eras: list[dict[str, Any]]) -> str:
    if year is None or not eras:
        return eras[0]["id"] if eras else "patriarchs"
    for e in eras:
        if e["yearStart"] <= year <= e["yearEnd"]:
            return e["id"]
    best = min(eras, key=lambda e: abs((e["yearStart"] + e["yearEnd"]) / 2 - year))
    return best["id"]


def _download_chapters() -> dict[str, dict[str, Any]]:
    """Downloads History Globe's 66 tiny CC BY 4.0 chapter index files
    (`chapters/{OsisBook}.json`) into `tool/raw_data/history_globe/chapters/`
    and returns `{osis_book: {chapter_key: {places: [...], people: [...]}}}`.
    """
    ch_dir = RAW_HG / "chapters"
    ch_dir.mkdir(parents=True, exist_ok=True)
    books = list(OSIS_TO_USFM.keys())

    def fetch_one(book: str) -> tuple[str, dict[str, Any]]:
        dest = ch_dir / f"{book}.json"
        if dest.exists() and dest.stat().st_size > 10:
            return book, _read_json(dest)
        url = f"{BASE_URL}/chapters/{book}.json"
        try:
            req = urllib.request.Request(url, headers=HEADERS)
            with urllib.request.urlopen(req, timeout=25) as resp:
                raw = resp.read()
            dest.write_bytes(raw)
            return book, json.loads(raw.decode("utf-8"))
        except Exception:
            return book, {}

    result: dict[str, dict[str, Any]] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
        for book, data in pool.map(fetch_one, books):
            if isinstance(data, dict):
                result[book] = data
    return result


def enrich_people_lived_places() -> int:
    """Enriches `assets/data/people.json` with `livedPlaces: [{placeId, ref}]`
    by combining:
      1. History Globe's CC BY 4.0 `tours.json` stops (exact verse refs!),
      2. History Globe's CC BY 4.0 `chapters/{Book}.json` (person TIPNR ID × place co-occurrence),
      3. Existing `birthPlaceId` / `deathPlaceId`.
    Also fills missing PT-BR person names from History Globe `people.json`.
    """
    people_path = DATA_DIR / "people.json"
    if not people_path.exists():
        return 0
    people_data = _read_json(people_path)
    people_map: dict[str, dict[str, Any]] = people_data.get("people") or {}
    our_places = {p["id"] for p in _read_json(DATA_DIR / "places.json")["places"]}
    hg_people_raw = _read_json(RAW_HG / "people.json")
    hg_people = (
        hg_people_raw
        if isinstance(hg_people_raw, list)
        else (hg_people_raw.get("people") or list(hg_people_raw.values()))
    )

    hg_by_name: dict[str, list[dict[str, Any]]] = {}
    for hp in hg_people:
        if not isinstance(hp, dict):
            continue
        nm = str(hp.get("name") or "").strip().lower()
        if nm:
            hg_by_name.setdefault(nm, []).append(hp)

    # 1. Collect tour stops per person TIPNR/name from tours.json
    tours = _read_json(RAW_HG / "tours.json")
    tour_places_by_id: dict[str, list[tuple[str, str]]] = {}
    tour_places_by_name: dict[str, list[tuple[str, str]]] = {}
    for t in tours:
        t_people = [str(x).strip() for x in (t.get("people") or [])]
        for st in t.get("stops") or []:
            pl = str(st.get("place") or "").strip()
            ref = str(st.get("ref") or "").strip()
            if pl not in our_places:
                continue
            tup = _osis_to_usfm_tuple(ref)
            usfm_ref = f"{tup[0]} {tup[1]}:{tup[2]}" if tup else ""
            for tp in t_people:
                tour_places_by_id.setdefault(tp, []).append((pl, usfm_ref))
                base_nm = tp.split("@")[0].split("_")[0].strip().lower()
                if base_nm:
                    tour_places_by_name.setdefault(base_nm, []).append((pl, usfm_ref))

    # 2. Index chapters/{Book}.json: person_tipnr_id -> {place_id: (sort_key, "USFM ch")}
    chapters_by_book = _download_chapters()
    chapter_places_by_tipnr: dict[str, dict[str, tuple[tuple[int, int, int], str]]] = {}
    for osis_book, ch_map in chapters_by_book.items():
        usfm = OSIS_TO_USFM.get(osis_book)
        if not usfm:
            continue
        b_ord = USFM_ORDER.get(usfm, 99)
        for ch_key, ch_obj in ch_map.items():
            if not isinstance(ch_obj, dict):
                continue
            pls = [p for p in (ch_obj.get("places") or []) if p in our_places]
            peeps = ch_obj.get("people") or []
            if not pls or not peeps:
                continue
            try:
                ch_num = int(str(ch_key).split(".")[-1])
            except ValueError:
                continue
            sk = (b_ord, ch_num, 0)
            ref_str = f"{usfm} {ch_num}"
            # Only link chapters with reasonably focused geography (<= 14 places)
            if len(pls) > 14:
                continue
            for tp_id in peeps:
                pmap = chapter_places_by_tipnr.setdefault(str(tp_id), {})
                for pl_id in pls:
                    prev = pmap.get(pl_id)
                    if prev is None or sk < prev[0]:
                        pmap[pl_id] = (sk, ref_str)

    # 3. Fill missing PT-BR person names & assemble livedPlaces
    tr = _read_json(RAW_L10N_PT)
    people_tr = tr.setdefault("people", {})
    now = _now_iso()
    enriched = 0
    pt_added = 0

    for pid, prec in people_map.items():
        nm_lower = str(prec.get("name") or "").strip().lower()
        cands = hg_by_name.get(nm_lower) or []
        best_hp = None
        if cands:
            target_vc = int(prec.get("verseCount") or 0)
            best_hp = min(
                cands,
                key=lambda c: abs(int(c.get("verses") or 0) - target_vc),
            )
            pt_nm = str((best_hp.get("names") or {}).get("pt") or "").strip()
            cur_tr = people_tr.get(pid)
            has_pt = (
                isinstance(cur_tr, dict)
                and isinstance(cur_tr.get("name"), dict)
                and (cur_tr["name"].get("value") or "").strip()
            )
            if pt_nm and not has_pt:
                cur_obj = cur_tr if isinstance(cur_tr, dict) else {}
                cur_obj["name"] = {
                    "value": pt_nm,
                    "status": "reviewed",
                    "source": "history_globe_cc_by_4",
                    "updatedAt": now,
                }
                people_tr[pid] = cur_obj
                pt_added += 1

        # Priority 1: Tour stops (exact verse refs & curated narrative places!)
        lived: dict[str, tuple[tuple[int, int, int], str]] = {}
        hp_id = str(best_hp.get("id") or "") if best_hp else ""
        tour_hits = (
            tour_places_by_id.get(hp_id)
            or tour_places_by_name.get(nm_lower)
            or []
        )
        for pl_id, usfm_str in tour_hits:
            tup = None
            if usfm_str:
                parts = usfm_str.split()
                if len(parts) == 2 and ":" in parts[1]:
                    ch_s, vs_s = parts[1].split(":", 1)
                    tup = (USFM_ORDER.get(parts[0], 99), int(ch_s), int(vs_s))
            sk = tup or (98, 0, 0)
            if pl_id not in lived or sk < lived[pl_id][0]:
                lived[pl_id] = (sk, usfm_str)

        # Priority 2: Chapter co-occurrences for this exact TIPNR person ID
        if hp_id and hp_id in chapter_places_by_tipnr:
            for pl_id, (sk, ref_s) in chapter_places_by_tipnr[hp_id].items():
                if pl_id not in lived:
                    lived[pl_id] = (sk, ref_s)

        # Priority 3: Birth / death places
        for extra_pl in (prec.get("birthPlaceId"), prec.get("deathPlaceId")):
            if extra_pl and extra_pl in our_places and extra_pl not in lived:
                lived[extra_pl] = ((99, 0, 0), "")

        if lived:
            ordered = sorted(lived.items(), key=lambda x: x[1][0])
            prec["livedPlaces"] = [
                {"placeId": pl_id, **({"ref": ref_s} if ref_s else {})}
                for pl_id, (_, ref_s) in ordered[:24]
            ]
            existing_ids = list(
                dict.fromkeys(
                    [pl_id for pl_id, _ in ordered[:24]]
                    + list(prec.get("placeIds") or [])
                )
            )
            prec["placeIds"] = existing_ids[:28]
            enriched += 1

    _write_json(people_path, people_data, minify=True)
    if pt_added:
        tr["updatedAt"] = now
        _write_json(RAW_L10N_PT, tr, minify=False)
    print(f"[history_globe] Enriched {enriched} people with livedPlaces (+{pt_added} PT names)")
    return enriched


def import_tours_into_journeys() -> int:
    """Appends History Globe's CC BY 4.0 tours (that aren't already in our curated
    13 journeys) into `assets/data/journeys.json` and `tool/raw_data/l10n/pt/translations.json`.
    """
    our_places_by_id = {
        p["id"]: p for p in _read_json(DATA_DIR / "places.json")["places"]
    }
    eras = _read_json(DATA_DIR / "eras.json")["eras"]
    journeys_doc = _read_json(DATA_DIR / "journeys.json")
    existing_journeys: list[dict[str, Any]] = journeys_doc.get("journeys") or []
    existing_ids = {j["id"] for j in existing_journeys}

    tr = _read_json(RAW_L10N_PT)
    journeys_tr = tr.setdefault("journeys", {})
    places_pt = tr.get("places") or {}
    now = _now_iso()

    hg_tours = _read_json(RAW_HG / "tours.json")
    added = 0
    for idx_t, t in enumerate(hg_tours):
        tid = f"hg_{t.get('id')}"
        if tid in existing_ids:
            continue
        stops_en: list[dict[str, Any]] = []
        stops_pt: dict[str, dict[str, Any]] = {}
        for st in t.get("stops") or []:
            pl_id = str(st.get("place") or "").strip()
            pl = our_places_by_id.get(pl_id)
            if not pl:
                continue
            s_idx = str(len(stops_en))
            note_en = _loc(st.get("note"), "en")
            note_pt = _loc(st.get("note"), "pt")
            ref_raw = str(st.get("ref") or "").strip()
            tup = _osis_to_usfm_tuple(ref_raw)
            ref_usfm = f"{tup[0]} {tup[1]}:{tup[2]}" if tup else ref_raw
            stops_en.append(
                {
                    "placeId": pl_id,
                    "name": pl["name"],
                    "lat": pl["lat"],
                    "lon": pl["lon"],
                    "note": note_en,
                    "ref": ref_usfm,
                }
            )
            pl_pt_obj = places_pt.get(pl_id)
            pl_pt = (
                pl_pt_obj.get("value")
                if isinstance(pl_pt_obj, dict)
                else (pl_pt_obj if isinstance(pl_pt_obj, str) else "")
            )
            st_tr: dict[str, Any] = {}
            if pl_pt:
                st_tr["name"] = {"value": pl_pt, "status": "reviewed", "updatedAt": now}
            if note_pt:
                st_tr["note"] = {"value": note_pt, "status": "reviewed", "updatedAt": now}
            if st_tr:
                stops_pt[s_idx] = st_tr

        if len(stops_en) < 2:
            continue

        yr = _to_hist_year(t.get("year"))
        era_id = _find_era_for_year(yr, eras)
        title_en = _loc(t.get("title"), "en")
        title_pt = _loc(t.get("title"), "pt")
        color = TOUR_PALETTE[idx_t % len(TOUR_PALETTE)]

        existing_journeys.append(
            {
                "id": tid,
                "name": title_en,
                "eraId": era_id,
                "color": color,
                "description": "",
                "stops": stops_en,
            }
        )
        existing_ids.add(tid)
        journeys_tr[tid] = {
            "name": {"value": title_pt or title_en, "status": "reviewed", "updatedAt": now},
            "stops": stops_pt,
        }
        added += 1

    journeys_doc["journeys"] = existing_journeys
    _write_json(DATA_DIR / "journeys.json", journeys_doc, minify=True)
    tr["updatedAt"] = now
    _write_json(RAW_L10N_PT, tr, minify=False)
    print(f"[history_globe] Added {added} tours -> total journeys: {len(existing_journeys)}")
    return added


def build_timeline_events_assets() -> int:
    """Builds compact `assets/data/timeline_events.json` + PT overlay from
    History Globe's 329 dated events + 58 battles within our atlas span (-2150..150).
    """
    raw_events = _read_json(RAW_HG / "events.json")
    raw_battles = _read_json(RAW_HG / "battles.json")

    events_en: list[dict[str, Any]] = []
    events_pt: dict[str, str] = {}

    for ev in raw_events:
        if not isinstance(ev, dict):
            continue
        yr = _to_hist_year(ev.get("year"))
        if yr is None or yr < -2150 or yr > 150:
            continue
        eid = str(ev.get("id") or "").strip()
        t_en = _loc(ev.get("title"), "en")
        t_pt = _loc(ev.get("title"), "pt")
        if not eid or not t_en:
            continue
        rec: dict[str, Any] = {"id": eid, "year": yr, "title": t_en}
        if ev.get("place"):
            rec["placeId"] = str(ev["place"])
        events_en.append(rec)
        if t_pt and t_pt != t_en:
            events_pt[eid] = t_pt

    for b in raw_battles:
        if not isinstance(b, dict):
            continue
        yr = _to_hist_year(b.get("year"))
        if yr is None or yr < -2150 or yr > 150:
            continue
        bid = f"battle_{b.get('id')}"
        t_en = _loc(b.get("title"), "en")
        t_pt = _loc(b.get("title"), "pt")
        if not t_en:
            continue
        rec = {"id": bid, "year": yr, "title": t_en, "isBattle": True}
        if b.get("place"):
            rec["placeId"] = str(b["place"])
        events_en.append(rec)
        if t_pt and t_pt != t_en:
            events_pt[bid] = t_pt

    events_en.sort(key=lambda x: (x["year"], x["id"]))
    _write_json(
        DATA_DIR / "timeline_events.json", {"events": events_en}, minify=True
    )
    _write_json(
        ASSET_L10N_PT / "timeline_events.json",
        {"lang": "pt", "events": events_pt},
        minify=True,
    )
    print(f"[history_globe] Timeline events: {len(events_en)} ({len(events_pt)} PT) -> assets/data/timeline_events.json")
    return len(events_en)


def main() -> None:
    download_all()
    added_places = enrich_pt_places()
    enrich_people_lived_places()
    import_tours_into_journeys()
    stats = export_language("pt")
    n_battles, n_battles_pt = build_battles_assets()
    n_anc_places, n_anc_quotes = build_ancient_sources_assets()
    build_timeline_events_assets()
    print(f"[history_globe] Enriched PT-BR places: +{added_places} (total PT places: {stats['places']})")
    print(f"[history_globe] Battles: {n_battles} ({n_battles_pt} PT) -> assets/data/battles.json ({(DATA_DIR / 'battles.json').stat().st_size / 1024:.1f} KB)")
    print(f"[history_globe] Ancient sources: {n_anc_places} places / {n_anc_quotes} quotes -> assets/data/ancient_sources.json ({(DATA_DIR / 'ancient_sources.json').stat().st_size / 1024:.1f} KB)")


if __name__ == "__main__":
    main()
