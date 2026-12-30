#!/usr/bin/env python3
"""
Generates assets/data/l10n_pt.json containing Portuguese (PT-BR) names for
biblical places by combining:
  1. Automatic Wikidata PT / PT-BR label lookup for places with wikidataId (~655 places)
  2. Curated traditional biblical Portuguese overrides (ensuring accurate Bible spelling)
"""

import json
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLACES_JSON = ROOT / "assets" / "data" / "places.json"
OUT_L10N_PT = ROOT / "assets" / "data" / "l10n_pt.json"

# Traditional biblical Portuguese (ARA / NVI / ACF) names for major places
CURATED_PT_OVERRIDES = {
    "jerusalem": "Jerusalém",
    "israel": "Israel",
    "judah": "Judá",
    "egypt": "Egito",
    "babylon": "Babilônia",
    "babylonia": "Babilônia",
    "jordan": "Rio Jordão",
    "jordan-river": "Rio Jordão",
    "canaan": "Canaã",
    "samaria": "Samaria",
    "galilee": "Galileia",
    "judea": "Judeia",
    "bethlehem": "Belém",
    "nazareth": "Nazaré",
    "capernaum": "Cafarnaum",
    "jericho": "Jericó",
    "hebron": "Hebrom",
    "shechem": "Siquém",
    "bethel": "Betel",
    "beersheba": "Berseba",
    "shiloh": "Siló",
    "gilgal": "Gilgal",
    "damascus": "Damasco",
    "tyre": "Tiro",
    "sidon": "Sidom",
    "gaza": "Gaza",
    "ashdod": "Asdode",
    "ashkelon": "Ascalom",
    "ekron": "Ecrom",
    "gath": "Gate",
    "philistia": "Filístia",
    "moab": "Moabe",
    "edom": "Edom",
    "ammon": "Amom",
    "assyria": "Assíria",
    "nineveh": "Nínive",
    "syria": "Síria",
    "aram": "Arã",
    "persia": "Pérsia",
    "media": "Média",
    "elam": "Elão",
    "ur": "Ur dos Caldeus",
    "haran": "Harã",
    "memphis": "Mênfis",
    "thebes": "Tebas",
    "alexandria": "Alexandria",
    "goshen": "Gósen",
    "rameses": "Ramessés",
    "sinai": "Sinai",
    "mount-sinai": "Monte Sinai",
    "horeb": "Horebe",
    "kadesh-barnea": "Cades-Barneia",
    "kadesh": "Cades",
    "mount-nebo": "Monte Nebo",
    "mount-carmel": "Monte Carmelo",
    "mount-hermon": "Monte Hermom",
    "mount-tabor": "Monte Tabor",
    "mount-olives": "Monte das Oliveiras",
    "mount-of-olives": "Monte das Oliveiras",
    "mount-zion": "Monte Sião",
    "zion": "Sião",
    "mount-ebal": "Monte Ebal",
    "mount-gerizim": "Monte Gerizim",
    "dead-sea": "Mar Morto",
    "salt-sea": "Mar Morto",
    "sea-of-galilee": "Mar da Galileia",
    "mediterranean-sea": "Mar Mediterrâneo",
    "great-sea": "Mar Mediterrâneo",
    "red-sea": "Mar Vermelho",
    "euphrates": "Rio Eufrates",
    "tigris": "Rio Tigre",
    "nile": "Rio Nilo",
    "caesarea": "Cesareia Marítima",
    "caesarea-philippi": "Cesareia de Filipe",
    "bethany": "Betânia",
    "bethphage": "Betfagé",
    "emmaus": "Emaús",
    "cana": "Caná",
    "bethsaida": "Betsaida",
    "chorazin": "Corazim",
    "tiberias": "Tiberíades",
    "magdala": "Magdala",
    "nain": "Naim",
    "sychar": "Sicar",
    "joppa": "Jope",
    "lydda": "Lida",
    "sharon": "Sarom",
    "megiddo": "Megido",
    "jezreel": "Jezreel",
    "hazor": "Hazor",
    "dan": "Dã",
    "ramoth-gilead": "Ramote-Gileade",
    "gilead": "Gileade",
    "bashan": "Basã",
    "negev": "Neguebe",
    "midian": "Midiã",
    "amalek": "Amaleque",
    "sodom": "Sodoma",
    "gomorrah": "Gomorra",
    "ai": "Ai",
    "gibeon": "Gibeom",
    "gibeah": "Gibeá",
    "ramah": "Ramá",
    "mizpah": "Mispá",
    "lachish": "Laquis",
    "gezer": "Gezer",
    "en-gedi": "En-Gedi",
    "adullam": "Adulão",
    "ziklag": "Ziclague",
    "carmel": "Carmelo",
    "mahanaim": "Maanaim",
    "penuel": "Peniel",
    "succoth": "Sucote",
    "jabesh-gilead": "Jabes-Gileade",
    "rabbah": "Rabá",
    "bozrah": "Bozra",
    "ezion-geber": "Eziom-Geber",
    "elim": "Elim",
    "marah": "Mara",
    "rephidim": "Refidim",
    "antioch": "Antioquia da Síria",
    "pisidian-antioch": "Antioquia da Pisídia",
    "tarsus": "Tarso",
    "seleucia": "Selêucia",
    "cyprus": "Chipre",
    "salamis": "Salamina",
    "paphos": "Pafos",
    "perga": "Perge",
    "iconium": "Icônio",
    "lystra": "Listra",
    "derbe": "Derbe",
    "galatia": "Galácia",
    "phrygia": "Frígia",
    "pamphylia": "Panfília",
    "cilicia": "Cilícia",
    "cappadocia": "Capadócia",
    "pontus": "Ponto",
    "bithynia": "Bitínia",
    "asia": "Ásia",
    "ephesus": "Éfeso",
    "smyrna": "Esmirna",
    "pergamum": "Pérgamo",
    "thyatira": "Tiatira",
    "sardis": "Sardes",
    "philadelphia": "Filadélfia",
    "laodicea": "Laodiceia",
    "colossae": "Colossos",
    "hierapolis": "Hierápolis",
    "miletus": "Mileto",
    "troas": "Trôade",
    "patmos": "Patmos",
    "rhodes": "Rodes",
    "crete": "Creta",
    "fair-havens": "Bons Portos",
    "myra": "Mirra",
    "macedonia": "Macedônia",
    "philippi": "Filipos",
    "thessalonica": "Tessalônica",
    "berea": "Bereia",
    "neapolis": "Neápolis",
    "achaia": "Acaia",
    "greece": "Grécia",
    "athens": "Atenas",
    "corinth": "Corinto",
    "cenchreae": "Cencreia",
    "malta": "Malta",
    "syracuse": "Siracusa",
    "rhegium": "Régio",
    "puteoli": "Putéoli",
    "rome": "Roma",
    "italy": "Itália",
    "spain": "Espanha",
    "tarshish": "Társis",
    "tarshish-1": "Társis",
    "tartessos": "Tartessos",
    "ophir": "Ofir",
    "sheba": "Sabá",
    "sheba-1": "Sabá",
    "india": "Índia",
    "punt": "Punte",
    "uphaz": "Ufaz",
    "sephar": "Sefar",
    "uzal": "Uzal",
    "raamah": "Raamá",
    "parvaim": "Parvaim",
    "cyrene": "Cirene",
    "libya": "Líbia",
    "ethiopia": "Etiópia",
    "cush": "Cuxe",
    "susa": "Susã",
    "ecbatana": "Ecbátana",
    "carchemish": "Carquemis",
    "lebanon": "Líbano",
    "phoenicia": "Fenícia",
    "decapolis": "Decápolis",
    "perea": "Pereia",
    "idumea": "Idumeia",
    "gethsemane": "Getsêmani",
    "golgotha": "Gólgota",
    "temple-mount": "Monte do Templo",
    "brook-kidron": "Vale do Cedrom",
    "kidron-valley": "Vale do Cedrom",
    "valley-of-elah": "Vale de Elá",
    "ephraim": "Efraim",
    "manasseh": "Manassés",
    "benjamin": "Benjamim",
    "reuben": "Rúben",
    "gad": "Gade",
    "issachar": "Issacar",
    "zebulun": "Zebulom",
    "asher": "Aser",
    "naphtali": "Naftali",
    "simeon": "Simeão",
    "zaraphath": "Sarepta",
    "zarephath": "Sarepta",
    "brook-cherith": "Riacho de Querite",
    "cherith": "Querite",
    "chebar": "Rio Quebar",
    "river-chebar": "Rio Quebar",
}


def fetch_wikidata_pt_labels(qids: list[str]) -> dict[str, str]:
    labels: dict[str, str] = {}
    batch_size = 50
    for i in range(0, len(qids), batch_size):
        batch = qids[i : i + batch_size]
        params = urllib.parse.urlencode(
            {
                "action": "wbgetentities",
                "ids": "|".join(batch),
                "props": "labels",
                "languages": "pt-br|pt",
                "format": "json",
            }
        )
        url = f"https://www.wikidata.org/w/api.php?{params}"
        req = urllib.request.Request(
            url, headers={"User-Agent": "AletheiaAtlasBuilder/0.1 (biblical-atlas)"}
        )
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            entities = data.get("entities", {})
            for qid, ent in entities.items():
                ent_labels = ent.get("labels", {})
                if "pt-br" in ent_labels:
                    labels[qid] = ent_labels["pt-br"]["value"]
                elif "pt" in ent_labels:
                    labels[qid] = ent_labels["pt"]["value"]
        except Exception as exc:
            print(f"[l10n_pt] Wikidata batch {i} warning: {exc}")
        time.sleep(0.15)
    return labels


def main():
    if not PLACES_JSON.exists():
        raise FileNotFoundError(f"Run tool/build_datasets.py first ({PLACES_JSON} missing)")

    places = json.loads(PLACES_JSON.read_text(encoding="utf-8"))["places"]
    qids = sorted({p["wikidataId"] for p in places if p.get("wikidataId")})
    print(f"[l10n_pt] Fetching PT labels from Wikidata for {len(qids)} entities...")
    wd_labels = fetch_wikidata_pt_labels(qids)
    print(f"[l10n_pt] Retrieved {len(wd_labels)} Wikidata PT labels.")

    # Map placeId -> Portuguese name
    pt_by_id: dict[str, str] = {}
    for p in places:
        pid = p["id"]
        slug = p["slug"]
        if slug in CURATED_PT_OVERRIDES:
            pt_by_id[pid] = CURATED_PT_OVERRIDES[slug]
        else:
            qid = p.get("wikidataId")
            if qid and qid in wd_labels:
                pt_by_id[pid] = wd_labels[qid]

    OUT_L10N_PT.write_text(
        json.dumps({"places": pt_by_id}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(
        f"[l10n_pt] Wrote {len(pt_by_id)} PT place names -> {OUT_L10N_PT.name} "
        f"({OUT_L10N_PT.stat().st_size / 1024:.1f} KB)"
    )


if __name__ == "__main__":
    main()
