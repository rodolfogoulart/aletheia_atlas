"""One-time migration & reusable exporter for multi-language Atlas overlays.

Seeds `tool/raw_data/l10n/pt/` from the legacy PT-BR fields/files
(`assets/data/l10n_pt.json`, `assets/data/place_knowledge_pt.json`,
`eras.json`, `journeys.json`, `rivers.json`, `basemaps.json`),
and exports clean minified runtime overlays into `assets/data/l10n/<lang>/`.

Can also be imported by `tool/translation/server.py` to publish any language.
"""
from __future__ import annotations

import datetime as dt
import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "assets" / "data"
RAW_L10N_DIR = ROOT / "tool" / "raw_data" / "l10n"
ASSET_L10N_DIR = DATA_DIR / "l10n"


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


def seed_pt_from_legacy() -> Path:
    """Seeds `tool/raw_data/l10n/pt/translations.json` from existing PT data."""
    out_path = RAW_L10N_DIR / "pt" / "translations.json"
    if out_path.exists():
        print(f"Raw PT translations already exist at {out_path}, skipping seed.")
        return out_path

    now = _now_iso()

    def entry(value: str, status: str = "reviewed") -> dict[str, Any]:
        return {"value": value, "status": status, "updatedAt": now}

    places_map: dict[str, dict[str, Any]] = {}
    l10n_pt_path = DATA_DIR / "l10n_pt.json"
    if l10n_pt_path.exists():
        raw_pt = _read_json(l10n_pt_path)
        for pid, name in (raw_pt.get("places") or {}).items():
            if isinstance(name, str) and name.strip():
                places_map[pid] = entry(name.strip(), "reviewed")

    # Knowledge: extract already-translated books & people (and any translated summaries/events)
    summaries_map: dict[str, dict[str, Any]] = {}
    events_map: dict[str, dict[str, Any]] = {}
    people_map: dict[str, dict[str, Any]] = {}
    books_map: dict[str, dict[str, Any]] = {}

    know_en_path = DATA_DIR / "place_knowledge_en.json"
    know_pt_path = DATA_DIR / "place_knowledge_pt.json"
    if know_en_path.exists() and know_pt_path.exists():
        k_en = _read_json(know_en_path).get("places") or {}
        k_pt = _read_json(know_pt_path).get("places") or {}
        for pid, en_obj in k_en.items():
            pt_obj = k_pt.get(pid) or {}
            en_sum = en_obj.get("summary") or ""
            pt_sum = pt_obj.get("summary") or ""
            if pt_sum and pt_sum != en_sum:
                summaries_map[pid] = entry(pt_sum, "reviewed")

            en_ev = en_obj.get("events") or []
            pt_ev = pt_obj.get("events") or []
            for e1, e2 in zip(en_ev, pt_ev):
                t1 = (e1.get("title") or "").strip()
                t2 = (e2.get("title") or "").strip()
                if t1 and t2 and t1 != t2:
                    events_map[t1] = entry(t2, "reviewed")

            for field in ("peopleBorn", "peopleDied", "peopleVisited"):
                for p1, p2 in zip(en_obj.get(field) or [], pt_obj.get(field) or []):
                    if p1 and p2 and p1 != p2:
                        people_map[p1] = entry(p2, "reviewed")

            for b1, b2 in zip(
                en_obj.get("booksWritten") or [], pt_obj.get("booksWritten") or []
            ):
                if b1 and b2:
                    books_map[b1] = entry(b2, "reviewed")

    # Eras & polygons
    eras_map: dict[str, dict[str, Any]] = {}
    eras_path = DATA_DIR / "eras.json"
    if eras_path.exists():
        for era in _read_json(eras_path).get("eras") or []:
            eid = era["id"]
            era_tr: dict[str, Any] = {}
            if era.get("namePt"):
                era_tr["name"] = entry(era["namePt"], "reviewed")
            if era.get("descriptionPt"):
                era_tr["description"] = entry(era["descriptionPt"], "reviewed")
            polys_tr: dict[str, dict[str, Any]] = {}
            for poly in era.get("polygons") or []:
                lbl = (poly.get("label") or "").strip()
                lbl_pt = (poly.get("labelPt") or "").strip()
                if lbl and lbl_pt:
                    polys_tr[lbl] = entry(lbl_pt, "reviewed")
            if polys_tr:
                era_tr["polygons"] = polys_tr
            if era_tr:
                eras_map[eid] = era_tr

    # Journeys & stops
    journeys_map: dict[str, dict[str, Any]] = {}
    journeys_path = DATA_DIR / "journeys.json"
    if journeys_path.exists():
        for j in _read_json(journeys_path).get("journeys") or []:
            jid = j["id"]
            j_tr: dict[str, Any] = {}
            if j.get("namePt"):
                j_tr["name"] = entry(j["namePt"], "reviewed")
            if j.get("descriptionPt"):
                j_tr["description"] = entry(j["descriptionPt"], "reviewed")
            stops_tr: dict[str, dict[str, Any]] = {}
            for idx, st in enumerate(j.get("stops") or []):
                st_tr: dict[str, Any] = {}
                if st.get("namePt"):
                    st_tr["name"] = entry(st["namePt"], "reviewed")
                if st.get("notePt"):
                    st_tr["note"] = entry(st["notePt"], "reviewed")
                if st_tr:
                    stops_tr[str(idx)] = st_tr
            if stops_tr:
                j_tr["stops"] = stops_tr
            if j_tr:
                journeys_map[jid] = j_tr

    # Rivers
    rivers_map: dict[str, dict[str, Any]] = {}
    rivers_path = DATA_DIR / "rivers.json"
    if rivers_path.exists():
        for r in _read_json(rivers_path).get("rivers") or []:
            rn = (r.get("name") or "").strip()
            rn_pt = (r.get("namePt") or "").strip()
            if rn and rn_pt and rn not in rivers_map:
                rivers_map[rn] = entry(rn_pt, "reviewed")

    # Basemaps
    basemaps_map: dict[str, dict[str, Any]] = {}
    basemaps_path = DATA_DIR / "basemaps.json"
    if basemaps_path.exists():
        for bm in _read_json(basemaps_path).get("basemaps") or []:
            if bm.get("namePt"):
                basemaps_map[bm["id"]] = entry(bm["namePt"], "reviewed")

    payload = {
        "lang": "pt",
        "name": "Português (Brasil)",
        "updatedAt": now,
        "places": places_map,
        "summaries": summaries_map,
        "events": events_map,
        "people": people_map,
        "books": books_map,
        "eras": eras_map,
        "journeys": journeys_map,
        "rivers": rivers_map,
        "basemaps": basemaps_map,
    }
    _write_json(out_path, payload, minify=False)
    print(
        f"Seeded {out_path}: places={len(places_map)}, summaries={len(summaries_map)}, "
        f"events={len(events_map)}, people={len(people_map)}, books={len(books_map)}, "
        f"eras={len(eras_map)}, journeys={len(journeys_map)}, rivers={len(rivers_map)}"
    )
    return out_path


def _val(obj: Any) -> str:
    if isinstance(obj, dict):
        return str(obj.get("value") or "").strip()
    if isinstance(obj, str):
        return obj.strip()
    return ""


def export_language(lang: str) -> dict[str, int]:
    """Compiles `tool/raw_data/l10n/<lang>/translations.json` into minified
    runtime overlay files under `assets/data/l10n/<lang>/`.
    """
    raw_path = RAW_L10N_DIR / lang / "translations.json"
    if not raw_path.exists():
        raise FileNotFoundError(f"Raw translation file not found: {raw_path}")

    raw = _read_json(raw_path)
    out_dir = ASSET_L10N_DIR / lang
    out_dir.mkdir(parents=True, exist_ok=True)

    # 1. places.json
    places = {
        k: v
        for k, obj in (raw.get("places") or {}).items()
        if (v := _val(obj))
    }
    _write_json(out_dir / "places.json", {"lang": lang, "places": places}, minify=True)

    # 2. knowledge.json
    summaries = {
        k: v
        for k, obj in (raw.get("summaries") or {}).items()
        if (v := _val(obj))
    }
    events = {
        k: v
        for k, obj in (raw.get("events") or {}).items()
        if (v := _val(obj))
    }
    # People can be keyed by personId with {name, summary} OR flat string entry
    people_flat: dict[str, str] = {}
    people_rich: dict[str, dict[str, str]] = {}
    for k, obj in (raw.get("people") or {}).items():
        if isinstance(obj, dict) and ("name" in obj or "summary" in obj):
            clean_p: dict[str, str] = {}
            if nv := _val(obj.get("name")):
                clean_p["name"] = nv
                people_flat[k] = nv
            if sv := _val(obj.get("summary")):
                clean_p["summary"] = sv
            if clean_p:
                people_rich[k] = clean_p
        elif v := _val(obj):
            people_flat[k] = v
            people_rich[k] = {"name": v}

    books = {
        k: v
        for k, obj in (raw.get("books") or {}).items()
        if (v := _val(obj))
    }
    _write_json(
        out_dir / "knowledge.json",
        {
            "lang": lang,
            "summaries": summaries,
            "events": events,
            "people": people_flat,
            "books": books,
        },
        minify=True,
    )
    _write_json(
        out_dir / "people.json",
        {"lang": lang, "people": people_rich},
        minify=True,
    )

    # 3. eras.json
    eras_out: dict[str, Any] = {}
    for eid, eobj in (raw.get("eras") or {}).items():
        clean: dict[str, Any] = {}
        if v := _val(eobj.get("name")):
            clean["name"] = v
        if v := _val(eobj.get("description")):
            clean["description"] = v
        polys = {
            pk: pv
            for pk, pobj in (eobj.get("polygons") or {}).items()
            if (pv := _val(pobj))
        }
        if polys:
            clean["polygons"] = polys
        if clean:
            eras_out[eid] = clean
    _write_json(out_dir / "eras.json", {"lang": lang, "eras": eras_out}, minify=True)

    # 4. journeys.json
    journeys_out: dict[str, Any] = {}
    for jid, jobj in (raw.get("journeys") or {}).items():
        clean_j: dict[str, Any] = {}
        if v := _val(jobj.get("name")):
            clean_j["name"] = v
        if v := _val(jobj.get("description")):
            clean_j["description"] = v
        stops_out: dict[str, Any] = {}
        for sidx, sobj in (jobj.get("stops") or {}).items():
            clean_s: dict[str, Any] = {}
            if v := _val(sobj.get("name")):
                clean_s["name"] = v
            if v := _val(sobj.get("note")):
                clean_s["note"] = v
            if clean_s:
                stops_out[str(sidx)] = clean_s
        if stops_out:
            clean_j["stops"] = stops_out
        if clean_j:
            journeys_out[jid] = clean_j
    _write_json(
        out_dir / "journeys.json",
        {"lang": lang, "journeys": journeys_out},
        minify=True,
    )

    # 5. rivers.json
    rivers = {
        k: v
        for k, obj in (raw.get("rivers") or {}).items()
        if (v := _val(obj))
    }
    _write_json(out_dir / "rivers.json", {"lang": lang, "rivers": rivers}, minify=True)

    # 6. basemaps.json
    basemaps = {
        k: v
        for k, obj in (raw.get("basemaps") or {}).items()
        if (v := _val(obj))
    }
    _write_json(
        out_dir / "basemaps.json", {"lang": lang, "basemaps": basemaps}, minify=True
    )

    # 7. battles.json
    battles_out: dict[str, dict[str, str]] = {}
    for bid, bobj in (raw.get("battles") or {}).items():
        if not isinstance(bobj, dict):
            continue
        clean_b: dict[str, str] = {}
        for f in ("title", "sides", "outcome"):
            if v := _val(bobj.get(f)):
                clean_b[f] = v
        if clean_b:
            battles_out[bid] = clean_b
    _write_json(
        out_dir / "battles.json",
        {"lang": lang, "battles": battles_out},
        minify=True,
    )

    # 8. ancient_sources.json (reconstruct list per placeId matching base order)
    base_ancient = (
        _read_json(DATA_DIR / "ancient_sources.json").get("places") or {}
        if (DATA_DIR / "ancient_sources.json").exists()
        else {}
    )
    raw_anc = raw.get("ancient_sources") or {}
    ancient_out: dict[str, list[dict[str, str]]] = {}
    for pid, base_list in base_ancient.items():
        out_list: list[dict[str, str]] = []
        any_tr = False
        for idx, b_item in enumerate(base_list):
            key = f"{pid}#{idx}"
            tr_obj = raw_anc.get(key) if isinstance(raw_anc.get(key), dict) else {}
            author = _val(tr_obj.get("author")) or str(b_item.get("author") or "")
            work = _val(tr_obj.get("work")) or str(b_item.get("work") or "")
            summary = _val(tr_obj.get("summary")) or str(b_item.get("summary") or "")
            if tr_obj:
                any_tr = True
            out_list.append({"author": author, "work": work, "summary": summary})
        if any_tr and out_list:
            ancient_out[pid] = out_list
    _write_json(
        out_dir / "ancient_sources.json",
        {"lang": lang, "places": ancient_out},
        minify=True,
    )

    # 9. timeline_events.json
    timeline_events = {
        k: v
        for k, obj in (raw.get("timeline_events") or {}).items()
        if (v := _val(obj))
    }
    _write_json(
        out_dir / "timeline_events.json",
        {"lang": lang, "events": timeline_events},
        minify=True,
    )

    ensure_pubspec_asset(lang)

    return {
        "places": len(places),
        "summaries": len(summaries),
        "events": len(events),
        "people": len(people_rich),
        "books": len(books),
        "eras": len(eras_out),
        "journeys": len(journeys_out),
        "rivers": len(rivers),
        "battles": len(battles_out),
        "ancient_sources": sum(len(v) for v in ancient_out.values()),
        "timeline_events": len(timeline_events),
    }


def ensure_pubspec_asset(lang: str) -> bool:
    """Ensures `assets/data/l10n/<lang>/` is listed in `pubspec.yaml`."""
    pubspec = ROOT / "pubspec.yaml"
    if not pubspec.exists():
        return False
    asset_line = f"    - assets/data/l10n/{lang}/"
    text = pubspec.read_text(encoding="utf-8")
    if asset_line in text:
        return False
    lines = text.splitlines()
    insert_idx = len(lines)
    for i, line in enumerate(lines):
        if line.strip().startswith("- assets/data/"):
            insert_idx = i + 1
    lines.insert(insert_idx, asset_line)
    pubspec.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return True


def strip_legacy_pt_fields_from_base() -> None:
    """Removes inline `*Pt` fields from base files now that overlays hold them."""
    # eras.json
    p = DATA_DIR / "eras.json"
    if p.exists():
        d = _read_json(p)
        for era in d.get("eras") or []:
            era.pop("namePt", None)
            era.pop("descriptionPt", None)
            for poly in era.get("polygons") or []:
                poly.pop("labelPt", None)
        _write_json(p, d, minify=True)

    # journeys.json
    p = DATA_DIR / "journeys.json"
    if p.exists():
        d = _read_json(p)
        for j in d.get("journeys") or []:
            j.pop("namePt", None)
            j.pop("descriptionPt", None)
            for st in j.get("stops") or []:
                st.pop("namePt", None)
                st.pop("notePt", None)
        _write_json(p, d, minify=True)

    # rivers.json
    p = DATA_DIR / "rivers.json"
    if p.exists():
        d = _read_json(p)
        for r in d.get("rivers") or []:
            r.pop("namePt", None)
        _write_json(p, d, minify=True)

    # basemaps.json
    p = DATA_DIR / "basemaps.json"
    if p.exists():
        d = _read_json(p)
        for bm in d.get("basemaps") or []:
            bm.pop("namePt", None)
        _write_json(p, d, minify=True)

    # Remove obsolete legacy PT files
    for legacy in (DATA_DIR / "l10n_pt.json", DATA_DIR / "place_knowledge_pt.json"):
        if legacy.exists():
            legacy.unlink()
            print(f"Removed legacy file: {legacy.name}")


def sync_people_pt_seed() -> int:
    """Migrates flat EN-name people entries to canonical `personId` entries in
    `tool/raw_data/l10n/pt/translations.json` and seeds missing PT-BR names
    from `build_knowledge.PEOPLE_PT` without overwriting user edits.
    """
    people_path = DATA_DIR / "people.json"
    pt_path = RAW_L10N_DIR / "pt" / "translations.json"
    if not people_path.exists() or not pt_path.exists():
        return 0

    from build_knowledge import PEOPLE_PT

    people_base = _read_json(people_path).get("people") or {}
    raw = _read_json(pt_path)
    existing = raw.get("people") or {}
    now = _now_iso()

    # Collect any existing flat translations by English name
    by_en_name: dict[str, dict[str, Any]] = {}
    migrated: dict[str, dict[str, Any]] = {}
    for k, v in existing.items():
        if k in people_base:
            if isinstance(v, dict) and ("name" in v or "summary" in v):
                migrated[k] = v
            elif isinstance(v, dict) and "value" in v:
                migrated[k] = {"name": v}
            elif isinstance(v, str) and v.strip():
                migrated[k] = {"name": {"value": v.strip(), "status": "reviewed", "updatedAt": now}}
        elif isinstance(v, dict) and "value" in v:
            by_en_name[k] = v
        elif isinstance(v, str) and v.strip():
            by_en_name[k] = {"value": v.strip(), "status": "reviewed", "updatedAt": now}

    added = 0
    for pid, p in people_base.items():
        en_name = p.get("name") or ""
        cur = migrated.setdefault(pid, {})
        if not _val(cur.get("name")):
            if en_name in by_en_name:
                cur["name"] = by_en_name[en_name]
                added += 1
            elif en_name in PEOPLE_PT:
                cur["name"] = {
                    "value": PEOPLE_PT[en_name],
                    "status": "reviewed",
                    "updatedAt": now,
                }
                added += 1
        if not cur:
            migrated.pop(pid, None)

    raw["people"] = migrated
    raw["updatedAt"] = now
    _write_json(pt_path, raw, minify=False)
    return added


def sync_history_globe_pt_seed() -> dict[str, int]:
    """Seeds `battles`, `ancient_sources`, and `timeline_events` into
    `tool/raw_data/l10n/pt/translations.json` from `assets/data/l10n/pt/`
    without overwriting any existing entries.
    """
    pt_path = RAW_L10N_DIR / "pt" / "translations.json"
    if not pt_path.exists():
        return {}
    raw = _read_json(pt_path)
    now = _now_iso()
    counts = {"battles": 0, "ancient_sources": 0, "timeline_events": 0}

    def ent(val: str) -> dict[str, Any]:
        return {"value": val.strip(), "status": "reviewed", "updatedAt": now}

    # Battles
    bp = ASSET_L10N_DIR / "pt" / "battles.json"
    if bp.exists():
        b_map = raw.setdefault("battles", {})
        for bid, bobj in (_read_json(bp).get("battles") or {}).items():
            cur = b_map.setdefault(bid, {})
            for f in ("title", "sides", "outcome"):
                if bobj.get(f) and not _val(cur.get(f)):
                    cur[f] = ent(bobj[f])
            counts["battles"] += 1

    # Ancient sources (keyed by "<placeId>#<index>")
    ap = ASSET_L10N_DIR / "pt" / "ancient_sources.json"
    if ap.exists():
        a_map = raw.setdefault("ancient_sources", {})
        for pid, lst in (_read_json(ap).get("places") or {}).items():
            for idx, item in enumerate(lst or []):
                key = f"{pid}#{idx}"
                cur = a_map.setdefault(key, {})
                for f in ("author", "work", "summary"):
                    if item.get(f) and not _val(cur.get(f)):
                        cur[f] = ent(item[f])
                counts["ancient_sources"] += 1

    # Timeline events
    tp = ASSET_L10N_DIR / "pt" / "timeline_events.json"
    if tp.exists():
        t_map = raw.setdefault("timeline_events", {})
        for eid, title in (_read_json(tp).get("events") or {}).items():
            if title and not _val(t_map.get(eid)):
                t_map[eid] = ent(title)
                counts["timeline_events"] += 1

    raw["updatedAt"] = now
    _write_json(pt_path, raw, minify=False)
    return counts


if __name__ == "__main__":
    seed_pt_from_legacy()
    added = sync_people_pt_seed()
    hg_counts = sync_history_globe_pt_seed()
    stats = export_language("pt")
    strip_legacy_pt_fields_from_base()
    print(f"Synced PT people (+{added}) & HG ({hg_counts}). Exported assets/data/l10n/pt/:", stats)
