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
OUT_PT = ROOT / "assets" / "data" / "place_knowledge_pt.json"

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
    people_by_id = {p["id"]: p["fields"] for p in viz_people}
    books_by_id = {b["id"]: b["fields"] for b in viz_books}

    # Index viz_places by slug & normalized name
    viz_by_key: dict[str, list[dict]] = {}
    pleiades_ids_needed: set[str] = set()
    for vp in viz_places:
        f = vp["fields"]
        keys = set()
        for k in ("slug", "displayTitle", "esvName", "kjvName"):
            if f.get(k):
                keys.add(norm_key(str(f[k])))
        for k in keys:
            viz_by_key.setdefault(k, []).append(f)
        puri = f.get("pleiadesUri") or ""
        if "/places/" in puri:
            pid_num = puri.rstrip("/").split("/")[-1]
            if pid_num.isdigit():
                pleiades_ids_needed.add(pid_num)

    pleiades_cache = load_or_fetch_pleiades(sorted(pleiades_ids_needed))

    knowledge_en: dict[str, dict] = {}
    knowledge_pt: dict[str, dict] = {}
    matched = 0
    with_events = 0
    with_people = 0
    with_books = 0
    with_pleiades = 0

    for p in our_places:
        pid = p["id"]
        lat, lon = p["lat"], p["lon"]
        candidates = viz_by_key.get(norm_key(p["slug"])) or viz_by_key.get(norm_key(p["name"])) or []
        best_vp = None
        best_dist = 999.0
        for cand in candidates:
            try:
                clat = float(cand.get("latitude") or cand.get("openBibleLat") or 999)
                clon = float(cand.get("longitude") or cand.get("openBibleLong") or 999)
                dist = math.hypot(lat - clat, lon - clon)
            except (TypeError, ValueError):
                dist = 0.5
            if dist < best_dist:
                best_dist = dist
                best_vp = cand

        if best_vp is None or best_dist > 1.5:
            continue
        matched += 1

        # 1. Summary (Easton's dictText or Pleiades description)
        easton_summary = clean_summary(best_vp.get("dictText") or best_vp.get("dictionaryText") or "", max_len=320)

        # 2. Pleiades enrichment
        pleiades_rec = None
        puri = best_vp.get("pleiadesUri") or ""
        if "/places/" in puri:
            pl_id = puri.rstrip("/").split("/")[-1]
            cand_pl = pleiades_cache.get(pl_id)
            if cand_pl:
                pleiades_rec = cand_pl
                with_pleiades += 1

        summary_en = easton_summary or (pleiades_rec["description"] if pleiades_rec else "")

        # 3. Events here
        ev_list_en = []
        ev_ids = best_vp.get("eventsHere") or []
        for eid in ev_ids:
            ef = events_by_id.get(eid)
            if not ef or not ef.get("title"):
                continue
            yr = parse_year(ef.get("startDate"))
            ev_list_en.append({"title": ef["title"].strip(), "year": yr})
        ev_list_en.sort(key=lambda e: (e["year"] is None, e["year"] or 0))
        ev_list_en = ev_list_en[:10]
        if ev_list_en:
            with_events += 1

        # 4. People linked (born, died, visited)
        def resolve_people(rec_ids: list[str], limit: int) -> list[str]:
            items = []
            seen_n = set()
            for rid in rec_ids:
                pf = people_by_id.get(rid)
                if not pf or not pf.get("name"):
                    continue
                nm = TRAILING_NUM_RE.sub("", pf["name"]).strip()
                if nm.lower() in seen_n:
                    continue
                seen_n.add(nm.lower())
                items.append((-(pf.get("verseCount") or 0), nm))
            items.sort()
            return [nm for _, nm in items[:limit]]

        born_en = resolve_people(best_vp.get("peopleBorn") or [], 6)
        died_en = resolve_people(best_vp.get("peopleDied") or [], 6)
        visited_en = resolve_people(best_vp.get("hasBeenHere") or [], 10)
        # Deduplicate visited against born/died
        already = {x.lower() for x in born_en + died_en}
        visited_en = [x for x in visited_en if x.lower() not in already][:8]
        if born_en or died_en or visited_en:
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
        entry_pt: dict = {}

        if summary_en:
            entry_en["summary"] = summary_en
            entry_pt["summary"] = summary_en  # fallback EN until localized/overridden by host DB
        if ev_list_en:
            entry_en["events"] = ev_list_en
            entry_pt["events"] = ev_list_en
        if born_en:
            entry_en["peopleBorn"] = born_en
            entry_pt["peopleBorn"] = [translate_person_pt(x) for x in born_en]
        if died_en:
            entry_en["peopleDied"] = died_en
            entry_pt["peopleDied"] = [translate_person_pt(x) for x in died_en]
        if visited_en:
            entry_en["peopleVisited"] = visited_en
            entry_pt["peopleVisited"] = [translate_person_pt(x) for x in visited_en]
        if books_en:
            entry_en["booksWritten"] = books_en
            entry_pt["booksWritten"] = [BOOKS_PT.get(b, b) for b in books_en]
        if pleiades_rec:
            if pleiades_rec.get("ancientNames"):
                entry_en["ancientNames"] = pleiades_rec["ancientNames"]
                entry_pt["ancientNames"] = pleiades_rec["ancientNames"]
            entry_en["pleiadesUrl"] = pleiades_rec["uri"]
            entry_pt["pleiadesUrl"] = pleiades_rec["uri"]

        if entry_en:
            knowledge_en[pid] = entry_en
            knowledge_pt[pid] = entry_pt

    OUT_EN.write_text(
        json.dumps({"places": knowledge_en}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    OUT_PT.write_text(
        json.dumps({"places": knowledge_pt}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(
        f"[knowledge] Matched {matched}/{len(our_places)} places "
        f"(events={with_events}, people={with_people}, books={with_books}, pleiades={with_pleiades})"
    )
    print(f"  -> {OUT_EN.name}: {OUT_EN.stat().st_size / 1024:.1f} KB")
    print(f"  -> {OUT_PT.name}: {OUT_PT.stat().st_size / 1024:.1f} KB")


if __name__ == "__main__":
    main()
