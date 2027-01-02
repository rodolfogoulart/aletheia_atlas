#!/usr/bin/env python3
"""
Builds compact, offline-ready place knowledge assets for aletheia_atlas from:
  - Viz.Bible (theographic-bible-metadata, CC BY-SA 4.0 + Easton's PD):
      tool/raw_data/viz_bible/{places,events,people,books}.json
  - Pleiades Gazetteer (CC BY 3.0):
      tool/raw_data/pleiades/pleiades_cache.json (cached locally once fetched)

Outputs:
  - assets/data/place_knowledge_en.json
  - assets/data/place_knowledge_pt.json
"""

import concurrent.futures
import json
import math
import re
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW_VIZ = ROOT / "tool" / "raw_data" / "viz_bible"
RAW_PLEIADES = ROOT / "tool" / "raw_data" / "pleiades"
RAW_PLEIADES.mkdir(parents=True, exist_ok=True)
PLEIADES_CACHE_FILE = RAW_PLEIADES / "pleiades_cache.json"

PLACES_JSON = ROOT / "assets" / "data" / "places.json"
OUT_EN = ROOT / "assets" / "data" / "place_knowledge_en.json"
OUT_PEOPLE = ROOT / "assets" / "data" / "people.json"

HEADERS = {"User-Agent": "AletheiaAtlasBuilder/0.6 (biblical-atlas; open-data)"}
TRAILING_NUM_RE = re.compile(r"\s+\d+$")
WHITESPACE_RE = re.compile(r"\s+")
MD_LINK_RE = re.compile(r"\[([^\]]+)\]\([^)]+\)")

# Complete 66-book Portuguese Bible names
BOOKS_PT = {
    "Genesis": "Gênesis", "Exodus": "Êxodo", "Leviticus": "Levítico",
    "Numbers": "Números", "Deuteronomy": "Deuteronômio", "Joshua": "Josué",
    "Judges": "Juízes", "Ruth": "Rute", "1 Samuel": "1 Samuel", "2 Samuel": "2 Samuel",
    "1 Kings": "1 Reis", "2 Kings": "2 Reis", "1 Chronicles": "1 Crônicas",
    "2 Chronicles": "2 Crônicas", "Ezra": "Esdras", "Nehemiah": "Neemias",
    "Esther": "Ester", "Job": "Jó", "Psalms": "Salmos", "Proverbs": "Provérbios",
    "Ecclesiastes": "Eclesiastes", "Song of Solomon": "Cânticos",
    "Isaiah": "Isaías", "Jeremiah": "Jeremias", "Lamentations": "Lamentações",
    "Ezekiel": "Ezequiel", "Daniel": "Daniel", "Hosea": "Oséias", "Joel": "Joel",
    "Amos": "Amós", "Obadiah": "Obadias", "Jonah": "Jonas", "Micah": "Miquéias",
    "Nahum": "Naum", "Habakkuk": "Habacuque", "Zephaniah": "Sofonias",
    "Haggai": "Ageu", "Zechariah": "Zacarias", "Malachi": "Malaquias",
    "Matthew": "Mateus", "Mark": "Marcos", "Luke": "Lucas", "John": "João",
    "Acts": "Atos", "Romans": "Romanos", "1 Corinthians": "1 Coríntios",
    "2 Corinthians": "2 Coríntios", "Galatians": "Gálatas", "Ephesians": "Efésios",
    "Philippians": "Filipenses", "Colossians": "Colossenses",
    "1 Thessalonians": "1 Tessalonicenses", "2 Thessalonians": "2 Tessalonicenses",
    "1 Timothy": "1 Timóteo", "2 Timothy": "2 Timóteo", "Titus": "Tito",
    "Philemon": "Filemom", "Hebrews": "Hebreus", "James": "Tiago",
    "1 Peter": "1 Pedro", "2 Peter": "2 Pedro", "1 John": "1 João",
    "2 John": "2 João", "3 John": "3 João", "Jude": "Judas", "Revelation": "Apocalipse",
}

# Curated PT-BR biblical people names
PEOPLE_PT = {
    "God": "Deus", "Jesus": "Jesus", "Jesus Christ": "Jesus Cristo",
    "Adam": "Adão", "Eve": "Eva", "Cain": "Caim", "Abel": "Abel", "Seth": "Sete",
    "Enoch": "Enoque", "Noah": "Noé", "Shem": "Sem", "Ham": "Cam", "Japheth": "Jafé",
    "Abraham": "Abraão", "Abram": "Abrão", "Sarah": "Sara", "Sarai": "Sarai",
    "Lot": "Ló", "Hagar": "Agar", "Ishmael": "Ismael", "Isaac": "Isaque",
    "Rebekah": "Rebeca", "Esau": "Esaú", "Jacob": "Jacó", "Israel": "Israel",
    "Leah": "Lia", "Rachel": "Raquel", "Reuben": "Rúben", "Simeon": "Simeão",
    "Levi": "Levi", "Judah": "Judá", "Joseph": "José", "Benjamin": "Benjamim",
    "Job": "Jó", "Moses": "Moisés", "Aaron": "Arão", "Miriam": "Miriã",
    "Pharaoh": "Faraó", "Jethro": "Jetro", "Joshua": "Josué", "Caleb": "Calebe",
    "Balaam": "Balaão", "Rahab": "Raabe", "Deborah": "Débora", "Barak": "Baraque",
    "Gideon": "Gideão", "Jephthah": "Jefté", "Samson": "Sansão", "Delilah": "Dalila",
    "Ruth": "Rute", "Naomi": "Noemi", "Boaz": "Boaz", "Hannah": "Ana",
    "Eli": "Eli", "Samuel": "Samuel", "Saul": "Saul", "Jonathan": "Jônatas",
    "David": "Davi", "Goliath": "Golias", "Bathsheba": "Bate-Seba", "Absalom": "Absalão",
    "Joab": "Joabe", "Nathan": "Natã", "Solomon": "Salomão", "Rehoboam": "Roboão",
    "Jeroboam": "Jeroboão", "Asa": "Asa", "Jehoshaphat": "Josafá", "Ahab": "Acabe",
    "Jezebel": "Jezabel", "Elijah": "Elias", "Elisha": "Eliseu", "Naaman": "Naamã",
    "Jehu": "Jeú", "Joash": "Joás", "Uzziah": "Uzias", "Hezekiah": "Ezequias",
    "Sennacherib": "Senaqueribe", "Manasseh": "Manassés", "Josiah": "Josias",
    "Zedekiah": "Zedequias", "Nebuchadnezzar": "Nabucodonosor", "Cyrus": "Ciro",
    "Darius": "Dario", "Artaxerxes": "Artaxerxes", "Xerxes": "Assuero",
    "Isaiah": "Isaías", "Jeremiah": "Jeremias", "Ezekiel": "Ezequiel",
    "Daniel": "Daniel", "Hosea": "Oséias", "Joel": "Joel", "Amos": "Amós",
    "Jonah": "Jonas", "Micah": "Miquéias", "Habakkuk": "Habacuque",
    "Haggai": "Ageu", "Zechariah": "Zacarias", "Malachi": "Malaquias",
    "Ezra": "Esdras", "Nehemiah": "Neemias", "Esther": "Ester",
    "Mordecai": "Mardoqueu", "Zerubbabel": "Zorobabel",
    "Mary": "Maria", "Mary Magdalene": "Maria Madalena", "Martha": "Marta",
    "Lazarus": "Lázaro", "Elizabeth": "Isabel", "John the Baptist": "João Batista",
    "Herod": "Herodes", "Herod the Great": "Herodes, o Grande",
    "Herod Antipas": "Herodes Antipas", "Pontius Pilate": "Pôncio Pilatos",
    "Pilate": "Pilatos", "Caiaphas": "Caifás", "Nicodemus": "Nicodemos",
    "Zacchaeus": "Zaqueu", "Peter": "Pedro", "Simon Peter": "Simão Pedro",
    "Andrew": "André", "James": "Tiago", "John": "João", "Philip": "Filipe",
    "Bartholomew": "Bartolomeu", "Matthew": "Mateus", "Thomas": "Tomé",
    "Judas Iscariot": "Judas Iscariotes", "Judas": "Judas", "Mark": "Marcos",
    "Luke": "Lucas", "Stephen": "Estêvão", "Barnabas": "Barnabé",
    "Paul": "Paulo", "Silas": "Silas", "Timothy": "Timóteo", "Titus": "Tito",
    "Cornelius": "Cornélio", "Lydia": "Lídia", "Aquila": "Áquila",
    "Priscilla": "Priscila", "Apollos": "Apolo", "Philemon": "Filemom",
    "Onesimus": "Onésimo", "Agrippa": "Agripa", "Felix": "Félix", "Festus": "Festo",
    "Jesse": "Jessé", "Zipporah": "Zípora", "Jochebed": "Joquebede",
    "Amram": "Anrão", "Gershom": "Gérson", "Eliezer": "Eliézer",
    "Abigail": "Abigail", "Tamar": "Tamar", "Michal": "Mical", "Ahinoam": "Ainoã",
    "Naamah": "Naamá", "Basmath": "Basemate", "Taphath": "Tafate",
    "Eglah": "Eglá", "Haggith": "Hagite", "Abital": "Abital",
    "Amnon": "Amnom", "Adonijah": "Adonias", "Mephibosheth": "Mefibosete",
    "Obed": "Obede", "Laban": "Labão", "Dinah": "Diná", "Dan": "Dã",
    "Naphtali": "Naftali", "Gad": "Gade", "Asher": "Aser", "Issachar": "Issacar",
    "Zebulun": "Zebulom", "Ephraim": "Efraim", "Asenath": "Azenate",
    "Terah": "Terá", "Nahor": "Naor", "Haran": "Harã", "Keturah": "Quetura",
    "Elisheba": "Eliseba", "Nadab": "Nadabe", "Abihu": "Abiú",
    "Eleazar": "Eleazar", "Ithamar": "Itamar", "Phinehas": "Fineias",
    "Uriah": "Urias", "Asahel": "Asael", "Abishai": "Abisai", "Zeruiah": "Zeruia",
    "Abner": "Abner", "Athaliah": "Atalia", "Ahaz": "Acaz", "Amaziah": "Amazias",
    "Jotham": "Jotão", "Ahaziah": "Acazias", "Jehoram": "Jeorão",
    "Jehoahaz": "Jeoacaz", "Jehoiakim": "Jeoaquim", "Jehoiachin": "Joaquim",
    "Elkanah": "Elcana", "Kish": "Quis", "Zebedee": "Zebedeu",
    "Salome": "Salomé", "Herodias": "Herodias", "Drusilla": "Drusila",
    "Bernice": "Berenice", "Eunice": "Eunice", "Lois": "Loide",
}


def clean_summary(text, max_len: int = 320) -> str:
    if not text:
        return ""
    if isinstance(text, list):
        text = " ".join(str(x) for x in text if x)
    text = str(text)
    s = MD_LINK_RE.sub(r"\1", text)
    s = s.replace("\r", " ").replace("\n", " ")
    s = WHITESPACE_RE.sub(" ", s).strip()
    if len(s) <= max_len:
        return s
    # Trim on sentence boundary if possible
    cut = s[:max_len]
    last_dot = max(cut.rfind(". "), cut.rfind("! "), cut.rfind("? "))
    if last_dot > 120:
        return cut[: last_dot + 1].strip()
    last_space = cut.rfind(" ")
    return (cut[:last_space] if last_space > 100 else cut).rstrip(" ,;:") + "..."


def parse_year(val) -> int | None:
    if val is None:
        return None
    try:
        return int(str(val).strip())
    except ValueError:
        return None


def translate_person_pt(name: str) -> str:
    clean = TRAILING_NUM_RE.sub("", name).strip()
    return PEOPLE_PT.get(clean, clean)


def fetch_pleiades_entry(pleiades_id: str) -> tuple[str, dict | None]:
    url = f"https://pleiades.stoa.org/places/{pleiades_id}/json"
    req = urllib.request.Request(url, headers=HEADERS)
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            d = json.loads(resp.read().decode("utf-8"))
        names = []
        seen = set()
        for n in d.get("names") or []:
            rom = (n.get("romanized") or n.get("attested") or "").strip()
            if not rom or rom.lower() in seen:
                continue
            seen.add(rom.lower())
            names.append(rom)
            if len(names) >= 5:
                break
        # Extract min/max date from locations/names
        min_d, max_d = None, None
        for item in (d.get("locations") or []) + (d.get("names") or []):
            s = item.get("start")
            e = item.get("end")
            if isinstance(s, (int, float)):
                min_d = int(s) if min_d is None else min(min_d, int(s))
            if isinstance(e, (int, float)):
                max_d = int(e) if max_d is None else max(max_d, int(e))
        return pleiades_id, {
            "id": pleiades_id,
            "uri": f"https://pleiades.stoa.org/places/{pleiades_id}",
            "description": clean_summary(d.get("description") or "", max_len=240),
            "ancientNames": names,
            "minDate": min_d,
            "maxDate": max_d,
        }
    except Exception:
        return pleiades_id, None


def load_or_fetch_pleiades(pleiades_ids: list[str]) -> dict[str, dict]:
    cache: dict[str, dict] = {}
    if PLEIADES_CACHE_FILE.exists():
        cache = json.loads(PLEIADES_CACHE_FILE.read_text(encoding="utf-8"))

    missing = [pid for pid in pleiades_ids if pid not in cache]
    if missing:
        print(f"[pleiades] Fetching {len(missing)} linked Pleiades records (caching to tool/raw_data/pleiades/)...")
        with concurrent.futures.ThreadPoolExecutor(max_workers=10) as pool:
            for pid, rec in pool.map(fetch_pleiades_entry, missing):
                if rec is not None:
                    cache[pid] = rec
                else:
                    cache[pid] = {}
        PLEIADES_CACHE_FILE.write_text(
            json.dumps(cache, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        valid = sum(1 for v in cache.values() if v)
        print(f"[pleiades] Cached {valid}/{len(cache)} valid Pleiades entries.")
    else:
        valid = sum(1 for v in cache.values() if v)
        print(f"[pleiades] Using cached Pleiades entries ({valid} valid).")
    return cache


def norm_key(s: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", TRAILING_NUM_RE.sub("", s).lower())


def main():
    our_places = json.loads(PLACES_JSON.read_text(encoding="utf-8"))["places"]
    viz_places = json.loads((RAW_VIZ / "places.json").read_text(encoding="utf-8"))
    viz_events = json.loads((RAW_VIZ / "events.json").read_text(encoding="utf-8"))
    viz_people = json.loads((RAW_VIZ / "people.json").read_text(encoding="utf-8"))
    viz_books = json.loads((RAW_VIZ / "books.json").read_text(encoding="utf-8"))

    events_by_id = {e["id"]: e["fields"] for e in viz_events}
    people_by_rec_id = {p["id"]: p["fields"] for p in viz_people}
    books_by_id = {b["id"]: b["fields"] for b in viz_books}

    # Index viz_places by slug & normalized name (keeping Airtable record id)
    viz_by_key: dict[str, list[tuple[str, dict]]] = {}
    pleiades_ids_needed: set[str] = set()
    for vp in viz_places:
        rec_id = vp["id"]
        f = vp["fields"]
        keys = set()
        for k in ("slug", "displayTitle", "esvName", "kjvName"):
            if f.get(k):
                keys.add(norm_key(str(f[k])))
        for k in keys:
            viz_by_key.setdefault(k, []).append((rec_id, f))
        puri = f.get("pleiadesUri") or ""
        if "/places/" in puri:
            pid_num = puri.rstrip("/").split("/")[-1]
            if pid_num.isdigit():
                pleiades_ids_needed.add(pid_num)

    pleiades_cache = load_or_fetch_pleiades(sorted(pleiades_ids_needed))

    # First pass: match our places to Viz.Bible places so we have rec_id -> our_place_id
    our_to_viz: dict[str, tuple[str, dict]] = {}
    viz_rec_to_our_id: dict[str, str] = {}
    for p in our_places:
        pid = p["id"]
        lat, lon = p["lat"], p["lon"]
        candidates = (
            viz_by_key.get(norm_key(p["slug"]))
            or viz_by_key.get(norm_key(p["name"]))
            or []
        )
        best_pair = None
        best_dist = 999.0
        for rec_id, cand in candidates:
            try:
                clat = float(cand.get("latitude") or cand.get("openBibleLat") or 999)
                clon = float(cand.get("longitude") or cand.get("openBibleLong") or 999)
                dist = math.hypot(lat - clat, lon - clon)
            except (TypeError, ValueError):
                dist = 0.5
            if dist < best_dist:
                best_dist = dist
                best_pair = (rec_id, cand)
        if best_pair is not None and best_dist <= 1.5:
            our_to_viz[pid] = best_pair
            viz_rec_to_our_id.setdefault(best_pair[0], pid)

    knowledge_en: dict[str, dict] = {}
    linked_people_rec_ids: set[str] = set()
    person_places_map: dict[str, set[str]] = {}  # person_rec_id -> set of our place_ids

    matched = len(our_to_viz)
    with_events = 0
    with_people = 0
    with_books = 0
    with_pleiades = 0

    for p in our_places:
        pid = p["id"]
        pair = our_to_viz.get(pid)
        if pair is None:
            continue
        _, best_vp = pair

        # 1. Summary (Easton's dictText or Pleiades description)
        easton_summary = clean_summary(
            best_vp.get("dictText") or best_vp.get("dictionaryText") or "", max_len=320
        )

        # 2. Pleiades enrichment
        pleiades_rec = None
        puri = best_vp.get("pleiadesUri") or ""
        if "/places/" in puri:
            pl_id = puri.rstrip("/").split("/")[-1]
            cand_pl = pleiades_cache.get(pl_id)
            if cand_pl:
                pleiades_rec = cand_pl
                with_pleiades += 1

        summary_en = easton_summary or (
            pleiades_rec["description"] if pleiades_rec else ""
        )

        # 3. Events here + event participants
        ev_list_en = []
        ev_participant_recs: list[str] = []
        ev_ids = best_vp.get("eventsHere") or []
        for eid in ev_ids:
            ef = events_by_id.get(eid)
            if not ef or not ef.get("title"):
                continue
            yr = parse_year(ef.get("startDate"))
            ev_list_en.append({"title": ef["title"].strip(), "year": yr})
            for part_rid in ef.get("participants") or []:
                ev_participant_recs.append(part_rid)
        ev_list_en.sort(key=lambda e: (e["year"] is None, e["year"] or 0))
        ev_list_en = ev_list_en[:10]
        if ev_list_en:
            with_events += 1

        # 4. People linked (born, died, visited/events) by canonical personLookup ID
        def resolve_person_ids(rec_ids: list[str], limit: int) -> list[str]:
            items: list[tuple[int, str, str]] = []
            seen_lookup: set[str] = set()
            for rid in rec_ids:
                pf = people_by_rec_id.get(rid)
                if not pf or not pf.get("name"):
                    continue
                lookup = str(pf.get("personLookup") or rid).strip()
                if lookup in seen_lookup:
                    continue
                seen_lookup.add(lookup)
                items.append((-(int(pf.get("verseCount") or 0)), lookup, rid))
            items.sort()
            out_ids: list[str] = []
            for _, lookup, rid in items[:limit]:
                linked_people_rec_ids.add(rid)
                person_places_map.setdefault(rid, set()).add(pid)
                out_ids.append(lookup)
            return out_ids

        born_ids = resolve_person_ids(best_vp.get("peopleBorn") or [], 8)
        died_ids = resolve_person_ids(best_vp.get("peopleDied") or [], 8)
        visited_pool = list(best_vp.get("hasBeenHere") or []) + ev_participant_recs
        visited_ids = resolve_person_ids(visited_pool, 14)
        # Keep visited separate from born/died so chips show distinct roles cleanly
        born_died_set = set(born_ids) | set(died_ids)
        visited_ids = [x for x in visited_ids if x not in born_died_set][:10]
        if born_ids or died_ids or visited_ids:
            with_people += 1

        # 5. Books written here
        books_en = []
        for bid in best_vp.get("booksWritten") or []:
            bf = books_by_id.get(bid)
            if bf and bf.get("bookName"):
                books_en.append(bf["bookName"])
        if books_en:
            with_books += 1

        entry_en: dict = {}
        if summary_en:
            entry_en["summary"] = summary_en
        if ev_list_en:
            entry_en["events"] = ev_list_en
        if born_ids:
            entry_en["peopleBorn"] = born_ids
        if died_ids:
            entry_en["peopleDied"] = died_ids
        if visited_ids:
            entry_en["peopleVisited"] = visited_ids
        if books_en:
            entry_en["booksWritten"] = books_en
        if pleiades_rec:
            if pleiades_rec.get("ancientNames"):
                entry_en["ancientNames"] = pleiades_rec["ancientNames"]
            entry_en["pleiadesUrl"] = pleiades_rec["uri"]

        if entry_en:
            knowledge_en[pid] = entry_en

    # Also ensure every person in viz_people whose birthPlace or deathPlace maps to our atlas is included
    for vp_rec in viz_people:
        rid = vp_rec["id"]
        pf = vp_rec["fields"]
        for field in ("birthPlace", "deathPlace"):
            for pl_rid in pf.get(field) or []:
                our_pid = viz_rec_to_our_id.get(pl_rid)
                if our_pid:
                    linked_people_rec_ids.add(rid)
                    person_places_map.setdefault(rid, set()).add(our_pid)

    # Expand 1-hop immediate relatives (father, mother, ALL partners, ALL children) so every
    # relative chip in the modal has full bio, hover tooltip, clickable profile, and l10n
    one_hop_relatives: set[str] = set()
    for rid in list(linked_people_rec_ids):
        pf = people_by_rec_id.get(rid)
        if not pf:
            continue
        for field in ("father", "mother", "partners", "children"):
            for rel_rid in pf.get(field) or []:
                if rel_rid in people_by_rec_id:
                    one_hop_relatives.add(rel_rid)
    linked_people_rec_ids.update(one_hop_relatives)

    # Build compact assets/data/people.json for all linked biblical people + 1-hop relatives
    linked_lookup_by_rec: dict[str, str] = {}
    for rid in linked_people_rec_ids:
        pf = people_by_rec_id.get(rid)
        if pf and pf.get("name"):
            linked_lookup_by_rec[rid] = str(pf.get("personLookup") or rid).strip()

    def _rel_name(rid: str) -> str | None:
        pf = people_by_rec_id.get(rid)
        if not pf or not pf.get("name"):
            return None
        return TRAILING_NUM_RE.sub("", str(pf["name"])).strip()

    def _rel_list(rec_ids: list[str] | None, limit: int = 8) -> list[dict]:
        out = []
        seen = set()
        for rid in rec_ids or []:
            nm = _rel_name(rid)
            if not nm or nm.lower() in seen:
                continue
            seen.add(nm.lower())
            item = {"name": nm}
            if rid in linked_lookup_by_rec:
                item["id"] = linked_lookup_by_rec[rid]
            out.append(item)
            if len(out) >= limit:
                break
        return out

    people_out: dict[str, dict] = {}
    for rid in sorted(
        linked_people_rec_ids,
        key=lambda r: (
            -(int((people_by_rec_id.get(r) or {}).get("verseCount") or 0)),
            str((people_by_rec_id.get(r) or {}).get("name") or ""),
        ),
    ):
        pf = people_by_rec_id.get(rid)
        if not pf or not pf.get("name"):
            continue
        lookup = linked_lookup_by_rec[rid]
        clean_name = TRAILING_NUM_RE.sub("", str(pf["name"])).strip()
        display_title = str(pf.get("displayTitle") or clean_name).strip()
        also_called = [
            s.strip()
            for s in str(pf.get("alsoCalled") or "").split(",")
            if s.strip() and s.strip().lower() != clean_name.lower()
        ]
        gender_raw = str(pf.get("gender") or "").strip().lower()
        gender = "M" if gender_raw == "male" else ("F" if gender_raw == "female" else "")

        birth_place_id = None
        for bp_rid in pf.get("birthPlace") or []:
            if bp_rid in viz_rec_to_our_id:
                birth_place_id = viz_rec_to_our_id[bp_rid]
                break
        death_place_id = None
        for dp_rid in pf.get("deathPlace") or []:
            if dp_rid in viz_rec_to_our_id:
                death_place_id = viz_rec_to_our_id[dp_rid]
                break

        bio = clean_summary(
            pf.get("dictText") or pf.get("dictionaryText") or "", max_len=520
        )

        rec: dict = {
            "id": lookup,
            "id_viz": rid,
            "name": clean_name,
        }
        if display_title and display_title != clean_name:
            rec["displayTitle"] = display_title
        if also_called:
            rec["alsoCalled"] = also_called[:4]
        if gender:
            rec["gender"] = gender
        vc = int(pf.get("verseCount") or 0)
        if vc:
            rec["verseCount"] = vc
        by = parse_year(pf.get("birthYear"))
        dy = parse_year(pf.get("deathYear"))
        if by is not None:
            rec["birthYear"] = by
        if dy is not None:
            rec["deathYear"] = dy
        if birth_place_id:
            rec["birthPlaceId"] = birth_place_id
        if death_place_id:
            rec["deathPlaceId"] = death_place_id

        fathers = _rel_list(pf.get("father"), 1)
        if fathers:
            rec["father"] = fathers[0]
        mothers = _rel_list(pf.get("mother"), 1)
        if mothers:
            rec["mother"] = mothers[0]
        partners = _rel_list(pf.get("partners"), 30)
        if partners:
            rec["partners"] = partners
        children = _rel_list(pf.get("children"), 40)
        if children:
            rec["children"] = children

        # Full patrilineal lineage chain (walking `father` upward to Adam)
        chain: list[dict] = []
        cur_f = pf
        seen_chain = {rid}
        while cur_f.get("father") and len(chain) < 60:
            f_rid = cur_f["father"][0]
            if f_rid in seen_chain or f_rid not in people_by_rec_id:
                break
            seen_chain.add(f_rid)
            cur_f = people_by_rec_id[f_rid]
            fnm = _rel_name(f_rid)
            if not fnm or fnm.lower() == "god":
                break
            node: dict = {"name": fnm}
            if f_rid in linked_lookup_by_rec:
                node["id"] = linked_lookup_by_rec[f_rid]
            chain.append(node)
        if len(chain) >= 2:
            # Ordered from earliest ancestor -> immediate father
            ordered = list(reversed(chain))
            if len(ordered) > 6:
                rec["lineage"] = [ordered[0]] + ordered[-5:]
                rec["lineageSkipped"] = len(ordered) - 6
            else:
                rec["lineage"] = ordered

        if bio:
            rec["summary"] = bio
        related_places = sorted(person_places_map.get(rid) or set())
        if related_places:
            rec["placeIds"] = related_places[:24]

        people_out[lookup] = rec

    OUT_EN.write_text(
        json.dumps({"places": knowledge_en}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    OUT_PEOPLE.write_text(
        json.dumps({"people": people_out}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(
        f"[knowledge] Matched {matched}/{len(our_places)} places "
        f"(events={with_events}, people_places={with_people}, books={with_books}, pleiades={with_pleiades})"
    )
    print(f"[people] Exported {len(people_out)} linked biblical people -> {OUT_PEOPLE.name} ({OUT_PEOPLE.stat().st_size / 1024:.1f} KB)")
    print(f"  -> {OUT_EN.name}: {OUT_EN.stat().st_size / 1024:.1f} KB")


if __name__ == "__main__":
    main()
