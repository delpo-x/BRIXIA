#!/usr/bin/env python3
"""
genera_mappa_brescia.py - pipeline cartografica di BRIXIA (formato dati v1).

Produce due file JSON compatti letti da scripts/MapDualLayerV1.gd e scripts/SimEngineV1.gd:
  data/map/brescia_comuni_v1.json   poligoni semplificati e attributi dei comuni
  data/map/brescia_hexgrid_v1.json  griglia esagonale uniforme (pointy-top, coordinate assiali)

Due modalità:
  1. ISTAT (dati reali): legge lo shapefile dei confini comunali ISTAT presente in dati_grezzi/
     (es. Com01012025_g_WGS84.shp), filtra COD_PROV = 17 (Brescia, 205 comuni), semplifica i
     poligoni (Douglas-Peucker), assegna le macro-aree e costruisce la griglia esagonale.
     Richiede pyshp:  pip install pyshp
  2. Fallback di test: se lo shapefile non c'è (o con --test) genera un dataset sintetico di
     205 località di prova su una sagoma approssimativa della provincia. Serve solo a rendere il
     progetto avviabile subito; i nomi sono marcati come "di prova" e il JSON ha fallback_test=true.

File opzionali in dati_grezzi/ (separatore ';', intestazione obbligatoria):
  comuni_attributi.csv  PRO_COM_T;NOME;ZONA_ALT;ALTITUDINE;POP;MACRO;RISORSE
      NOME      facoltativo, confrontato con il nome ISTAT dello shapefile
      ZONA_ALT  zona altimetrica ISTAT 1-5 (1-2 montagna, 3-4 collina, 5 pianura)
      MACRO     indice macro-area 0-7 (vedi MACRO_AREE), vuoto = assegnazione automatica
      RISORSE   elenco separato da virgole (es. "vino,olio")
  Ogni colonna può essere vuota: i valori mancanti vengono stimati e il comune è marcato "stima".

Uso:
  python tools/genera_mappa_brescia.py                 # ISTAT se presente, altrimenti fallback
  python tools/genera_mappa_brescia.py --test          # forza il dataset di prova
  python tools/genera_mappa_brescia.py --verifica-csv  # controlla solo il CSV degli attributi
  python tools/genera_mappa_brescia.py --shp dati_grezzi/Com01012025_g/Com01012025_g_WGS84.shp
Opzioni: --lato-km 1.2 (raggio esagono), --tolleranza-m 150 (semplificazione), --out data/map
"""

from __future__ import annotations

import argparse
import csv
import glob
import json
import math
import os
import random
import sys
import unicodedata

VERSIONE_FORMATO = 1
COD_PROV_BRESCIA = 17
COMUNI_ATTESI = 205

# Ordine fisso: l'indice è l'id usato in tutto il gioco.
MACRO_AREE = [
    ("Franciacorta", "#b5523b"),
    ("Val Trompia", "#5a6e8c"),
    ("Garda", "#3f8f8a"),
    ("Valle Camonica", "#6b7f3a"),
    ("Bassa Bresciana", "#c9a23f"),
    ("Città di Brescia", "#8c3b5a"),
    ("Sebino con Monte Isola", "#3b6fa8"),
    ("Val Sabbia", "#8b6b4a"),
]
TERRENI = ["pianura", "collina", "montagna", "lago"]
# stesse direzioni assiali di SimEngineV1.DIREZIONI: il bit d di "lati_fiume" vale per DIREZIONI[d]
DIREZIONI = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)]

# Acque da OpenStreetMap (dati_grezzi/osm/acque_brescia.json, © OpenStreetMap contributors, ODbL)
LAGO_MIN_KM2 = 0.5        # laghi più piccoli non cambiano il gioco a questa scala
FIUME_MIN_KM = 8.0        # lunghezza minima di un fiume dentro la provincia
# bacini creati dalle dighe del Novecento: nel 1167 non esistevano (oltre a quelli taggati water=reservoir)
LAGHI_ARTIFICIALI = {"lago di valvestino"}
# fiumi navigabili in barca e lago a valle del quale lo diventano (l'alto Oglio camuno è un torrente)
FIUMI_NAVIGABILI = {"oglio": "lago d iseo"}

# Comuni di riferimento per l'assegnazione automatica delle macro-aree (seme -> macro-area).
# È un'euristica di partenza: le correzioni vanno nella colonna MACRO di comuni_attributi.csv.
SEMI_MACRO = {
    "erbusco": 0, "rovato": 0, "gussago": 0, "cazzago san martino": 0, "adro": 0,
    "gardone val trompia": 1, "lumezzane": 1, "tavernole sul mella": 1, "bovegno": 1,
    "salo": 2, "desenzano del garda": 2, "limone sul garda": 2, "gargnano": 2,
    "breno": 3, "edolo": 3, "darfo boario terme": 3, "ponte di legno": 3, "capo di ponte": 3,
    "manerbio": 4, "orzinuovi": 4, "leno": 4, "montichiari": 4, "ghedi": 4, "verolanuova": 4,
    "brescia": 5,
    "iseo": 6, "monte isola": 6, "sulzano": 6, "marone": 6,
    "vestone": 7, "vobarno": 7, "bagolino": 7, "gavardo": 7,
}
RAGGIO_CITTA_KM = 7.0  # comuni con centroide entro questa distanza da Brescia -> Città di Brescia

DENSITA_STIMA = {"pianura": 300.0, "collina": 220.0, "montagna": 40.0, "lago": 0.0}

RADICE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


# ---------------------------------------------------------------- geometria

def area_anello(pts: list[tuple[float, float]]) -> float:
    s = 0.0
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        s += x1 * y2 - x2 * y1
    return s * 0.5


def centroide_anello(pts: list[tuple[float, float]]) -> tuple[float, float]:
    a = area_anello(pts)
    if abs(a) < 1e-12:
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        return sum(xs) / len(xs), sum(ys) / len(ys)
    cx = cy = 0.0
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        f = x1 * y2 - x2 * y1
        cx += (x1 + x2) * f
        cy += (y1 + y2) * f
    return cx / (6.0 * a), cy / (6.0 * a)


def punto_in_anello(x: float, y: float, pts: list[tuple[float, float]]) -> bool:
    dentro = False
    n = len(pts)
    j = n - 1
    for i in range(n):
        xi, yi = pts[i]
        xj, yj = pts[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            dentro = not dentro
        j = i
    return dentro


def douglas_peucker(pts: list[tuple[float, float]], tol: float) -> list[tuple[float, float]]:
    """Semplificazione iterativa di un anello chiuso (il primo punto non è ripetuto in coda)."""
    if len(pts) < 5:
        return pts
    # Spezza l'anello nel punto più lontano dal primo, così i due tratti sono aperti.
    x0, y0 = pts[0]
    lontano = max(range(len(pts)), key=lambda i: (pts[i][0] - x0) ** 2 + (pts[i][1] - y0) ** 2)
    tenuti = [False] * len(pts)
    tenuti[0] = tenuti[lontano] = True
    pila = [(0, lontano), (lontano, len(pts))]
    tol2 = tol * tol
    while pila:
        a, b = pila.pop()
        ax, ay = pts[a]
        bx, by = pts[b % len(pts)]
        dx, dy = bx - ax, by - ay
        lung2 = dx * dx + dy * dy
        mig, idx = -1.0, -1
        for i in range(a + 1, b):
            px, py = pts[i]
            if lung2 == 0.0:
                d2 = (px - ax) ** 2 + (py - ay) ** 2
            else:
                t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / lung2))
                d2 = (px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2
            if d2 > mig:
                mig, idx = d2, i
        if idx >= 0 and mig > tol2:
            tenuti[idx] = True
            pila.append((a, idx))
            pila.append((idx, b))
    risultato = [p for p, k in zip(pts, tenuti) if k]
    return risultato if len(risultato) >= 3 else pts


def centro_esagono(q: int, r: int, lato: float, ox: float = 0.0, oy: float = 0.0) -> tuple[float, float]:
    return ox + lato * math.sqrt(3.0) * (q + r / 2.0), oy + lato * 1.5 * r


def vertici_esagono(cx: float, cy: float, lato: float) -> list[tuple[float, float]]:
    return [(cx + lato * math.cos(math.radians(60 * i - 30)),
             cy + lato * math.sin(math.radians(60 * i - 30))) for i in range(6)]


def normalizza(nome: str) -> str:
    s = unicodedata.normalize("NFKD", nome).encode("ascii", "ignore").decode("ascii")
    return " ".join(s.lower().replace("-", " ").replace("'", " ").split())


# ---------------------------------------------------------------- griglia esagonale (modalità ISTAT)

def costruisci_griglia(comuni: list[dict], larghezza: float, altezza: float, lato: float,
                       acque: dict | None = None) -> tuple[list[int], list[int]]:
    """Assegna ogni centro di esagono al comune che lo contiene, oppure a un lago (comune -1,
    terreno lago); gli esagoni fuori provincia vengono scartati. Ritorna l'array piatto
    [q, r, comune, terreno, ...] e, per ogni cella, la maschera a 6 bit dei lati attraversati da
    un fiume (bit d = direzione DIREZIONI[d])."""
    laghi = [a for lago in (acque or {}).get("laghi", []) for a in lago["_anelli"]]
    isole = [a for lago in (acque or {}).get("laghi", []) for a in lago["_isole"]]
    righe = int(altezza / (lato * 1.5)) + 2

    def box(anelli):
        xs = [p[0] for a in anelli for p in a]
        ys = [p[1] for a in anelli for p in a]
        return (min(xs), min(ys), max(xs), max(ys))

    bbox = [box(c["_anelli"]) for c in comuni]
    bbox_laghi = [box([a]) for a in laghi]
    lago = TERRENI.index("lago")
    celle: dict[tuple[int, int], list[int]] = {}
    for r in range(-1, righe):
        q_min = int(math.floor(-r / 2.0)) - 1
        q_max = int(math.ceil(larghezza / (lato * math.sqrt(3.0)) - r / 2.0)) + 1
        for q in range(q_min, q_max + 1):
            x, y = centro_esagono(q, r, lato)
            for i, c in enumerate(comuni):
                b = bbox[i]
                if x < b[0] or x > b[2] or y < b[1] or y > b[3]:
                    continue
                if any(punto_in_anello(x, y, anello) for anello in c["_anelli"]):
                    celle[(q, r)] = [i, TERRENI.index(c["morf"])]
                    break
            else:
                for j, a in enumerate(laghi):
                    b = bbox_laghi[j]
                    if b[0] <= x <= b[2] and b[1] <= y <= b[3] and punto_in_anello(x, y, a) \
                            and not any(punto_in_anello(x, y, s) for s in isole):
                        celle[(q, r)] = [-1, lago]
                        break
    # Ogni comune deve avere almeno un esagono (assedi, eserciti, adiacenze): chi non ne ha prende
    # il più vicino fra quelli di lago o di comuni che ne hanno più di uno (così le isole restano a terra).
    conteggio = [0] * len(comuni)
    for v in celle.values():
        if v[0] >= 0:
            conteggio[v[0]] += 1
    for i, c in enumerate(comuni):
        if conteggio[i] > 0:
            continue
        migliore, dist = None, 1e18
        for (q, r), v in celle.items():
            if v[0] >= 0 and conteggio[v[0]] <= 1:
                continue
            x, y = centro_esagono(q, r, lato)
            d = (x - c["cx"]) ** 2 + (y - c["cy"]) ** 2
            if d < dist:
                migliore, dist = (q, r), d
        if migliore is None:
            r = round(c["cy"] / (lato * 1.5))
            q = round(c["cx"] / (lato * math.sqrt(3.0)) - r / 2.0)
            celle[(q, r)] = [i, TERRENI.index(c["morf"])]
        else:
            if celle[migliore][0] >= 0:
                conteggio[celle[migliore][0]] -= 1
            celle[migliore] = [i, TERRENI.index(c["morf"])]
        conteggio[i] = 1
    ordine = sorted(celle.keys(), key=lambda k: (k[1], k[0]))
    piatto: list[int] = []
    for (q, r) in ordine:
        v = celle[(q, r)]
        piatto.extend([q, r, v[0], v[1]])
    maschere = [0] * len(ordine)
    fiumi = [l for f in (acque or {}).get("fiumi", []) for l in f["_linee"] if len(l) > 1]
    if fiumi:
        from shapely.geometry import LineString, MultiLineString
        from shapely.prepared import prep
        rete = prep(MultiLineString([LineString(l) for l in fiumi]))
        for k, (q, r) in enumerate(ordine):
            x, y = centro_esagono(q, r, lato)
            for d, (dq, dr) in enumerate(DIREZIONI):
                if (q + dq, r + dr) not in celle:
                    continue
                if rete.intersects(LineString([(x, y), centro_esagono(q + dq, r + dr, lato)])):
                    maschere[k] |= 1 << d
    return piatto, maschere


# ---------------------------------------------------------------- attributi

def leggi_attributi(percorso: str) -> dict[str, dict]:
    if not os.path.exists(percorso):
        return {}
    risultato = {}
    with open(percorso, encoding="utf-8-sig", newline="") as f:
        for riga in csv.DictReader(f, delimiter=";"):
            codice = (riga.get("PRO_COM_T") or "").strip().zfill(6)
            if codice:
                if codice in risultato:
                    print(f"  ATTENZIONE: codice {codice} ripetuto nel CSV, vale l'ultima riga")
                risultato[codice] = {k: (v or "").strip() for k, v in riga.items() if k}
    print(f"  attributi letti da {percorso}: {len(risultato)} righe")
    return risultato


RISORSE_VALIDE = {"cereali", "bestiame", "vino", "olio", "pesce", "legname", "ferro", "marmo", "idroelettrico"}


def verifica_attributi(attributi: dict[str, dict], comuni: list[dict] | None = None) -> int:
    """Controlla il CSV degli attributi (e, se ci sono, i comuni dello shapefile). Ritorna il numero di errori.
    I valori vuoti non sono errori: vengono stimati. Sono errori i valori fuori dominio, le risorse
    sconosciute, i codici senza corrispondenza e i nomi che non coincidono con quelli ISTAT."""
    errori = 0
    vuoti = {"ZONA_ALT": [], "ALTITUDINE": [], "POP": [], "MACRO": [], "RISORSE": []}
    for codice, a in sorted(attributi.items()):
        etichetta = f"{codice} {a.get('NOME', '')}".strip()
        for campo in vuoti:
            if not a.get(campo, ""):
                vuoti[campo].append(etichetta)
        z, m = a.get("ZONA_ALT", ""), a.get("MACRO", "")
        if z and z not in ("1", "2", "3", "4", "5"):
            print(f"  ERRORE {etichetta}: ZONA_ALT '{z}' fuori da 1-5"); errori += 1
        if m and not (m.isdigit() and int(m) < len(MACRO_AREE)):
            print(f"  ERRORE {etichetta}: MACRO '{m}' fuori da 0-{len(MACRO_AREE) - 1}"); errori += 1
        for campo in ("ALTITUDINE", "POP"):
            v = a.get(campo, "")
            if v and not v.isdigit():
                print(f"  ERRORE {etichetta}: {campo} '{v}' non è un intero"); errori += 1
        ignote = {x.strip() for x in a.get("RISORSE", "").split(",") if x.strip()} - RISORSE_VALIDE
        if ignote:
            print(f"  ERRORE {etichetta}: risorse sconosciute {sorted(ignote)}"); errori += 1
    if comuni is not None:
        nomi_shp = {c["istat"]: c["nome"] for c in comuni}
        for codice in sorted(set(nomi_shp) - set(attributi)):
            print(f"  ERRORE {codice} {nomi_shp[codice]}: comune dello shapefile assente dal CSV"); errori += 1
        for codice in sorted(set(attributi) - set(nomi_shp)):
            print(f"  ERRORE {codice} {attributi[codice].get('NOME', '')}: codice del CSV assente dallo shapefile"); errori += 1
        for codice in sorted(set(attributi) & set(nomi_shp)):
            nome_csv = attributi[codice].get("NOME", "")
            if nome_csv and normalizza(nome_csv) != normalizza(nomi_shp[codice]):
                print(f"  ERRORE {codice}: nome nel CSV '{nome_csv}', nello shapefile '{nomi_shp[codice]}'"); errori += 1
    elif len(attributi) != COMUNI_ATTESI:
        print(f"  ATTENZIONE: {len(attributi)} righe nel CSV, attese {COMUNI_ATTESI}")
    for campo, lista in vuoti.items():
        if lista:
            print(f"  {campo} vuoto in {len(lista)} comuni (verrà stimato): {', '.join(lista)}")
    print(f"  verifica attributi: {errori} errori")
    return errori


def morfologia_da_zona(zona: str) -> str | None:
    return {"1": "montagna", "2": "montagna", "3": "collina", "4": "collina", "5": "pianura"}.get(zona)


def stima_risorse(morf: str, macro: int, nome_norm: str) -> list[str]:
    r = []
    if morf == "montagna":
        r.append("legname")
        if macro in (1, 3):
            r.append("ferro")
        if macro == 3:
            r.append("idroelettrico")
    if morf == "pianura":
        r += ["cereali", "bestiame"]
    if morf == "collina" and macro in (0, 2):
        r.append("vino")
    if macro == 2 and morf != "pianura":
        r.append("olio")
    if macro in (2, 6):
        r.append("pesce")
    if nome_norm in ("botticino", "nuvolera", "rezzato", "mazzano"):
        r.append("marmo")
    return sorted(set(r))


def completa_attributi(comuni: list[dict], attributi: dict[str, dict], altezza: float) -> None:
    """Riempie morfologia, macro-area, popolazione e risorse; marca 'stima' i valori stimati."""
    for c in comuni:
        a = attributi.get(c["istat"], {})
        morf = morfologia_da_zona(a.get("ZONA_ALT", ""))
        if morf is None:
            yrel = c["cy"] / max(altezza, 1e-6)
            morf = "montagna" if yrel < 0.45 else ("collina" if yrel < 0.62 else "pianura")
            c["stima"] = True
        c["morf"] = morf
        alt = a.get("ALTITUDINE", "")
        if alt.isdigit():
            c["alt"] = int(alt)
        else:
            c["alt"] = {"montagna": 800, "collina": 250, "pianura": 90}[morf]
            c["stima"] = True
    semi = []
    brescia = None
    for c in comuni:
        n = normalizza(c["nome"])
        if n in SEMI_MACRO:
            semi.append((c["cx"], c["cy"], SEMI_MACRO[n]))
        if n == "brescia":
            brescia = c
    semi_no_citta = [s for s in semi if s[2] != 5] or semi
    for c in comuni:
        m = attributi.get(c["istat"], {}).get("MACRO", "")
        if m.isdigit() and 0 <= int(m) < len(MACRO_AREE):
            c["macro"] = int(m)
            continue
        c["stima"] = True
        if brescia is not None and math.hypot(c["cx"] - brescia["cx"], c["cy"] - brescia["cy"]) <= RAGGIO_CITTA_KM:
            c["macro"] = 5
        elif semi_no_citta:
            c["macro"] = min(semi_no_citta, key=lambda s: (s[0] - c["cx"]) ** 2 + (s[1] - c["cy"]) ** 2)[2]
        else:
            c["macro"] = 4
    for c in comuni:
        a = attributi.get(c["istat"], {})
        pop = a.get("POP", "")
        if pop.isdigit():
            c["pop"] = int(pop)
        else:
            c["pop"] = max(150, int(c["area"] * DENSITA_STIMA[c["morf"]]))
            if normalizza(c["nome"]) == "brescia":
                c["pop"] = 196000
            c["stima"] = True
        ris = a.get("RISORSE", "")
        c["risorse"] = sorted({x.strip() for x in ris.split(",") if x.strip()}) if ris else \
            stima_risorse(c["morf"], c["macro"], normalizza(c["nome"]))


# ---------------------------------------------------------------- modalità ISTAT

def utm32(lon: float, lat: float) -> tuple[float, float]:
    """WGS84 -> UTM fuso 32 nord, in metri (la proiezione degli shapefile ISTAT)."""
    a, f, k0 = 6378137.0, 1 / 298.257223563, 0.9996
    e2 = f * (2 - f)
    ep2 = e2 / (1 - e2)
    phi, lam = math.radians(lat), math.radians(lon - 9.0)
    n = a / math.sqrt(1 - e2 * math.sin(phi) ** 2)
    t = math.tan(phi) ** 2
    c = ep2 * math.cos(phi) ** 2
    aa = lam * math.cos(phi)
    m = a * ((1 - e2 / 4 - 3 * e2 ** 2 / 64 - 5 * e2 ** 3 / 256) * phi
             - (3 * e2 / 8 + 3 * e2 ** 2 / 32 + 45 * e2 ** 3 / 1024) * math.sin(2 * phi)
             + (15 * e2 ** 2 / 256 + 45 * e2 ** 3 / 1024) * math.sin(4 * phi)
             - (35 * e2 ** 3 / 3072) * math.sin(6 * phi))
    x = k0 * n * (aa + (1 - t + c) * aa ** 3 / 6
                  + (5 - 18 * t + t * t + 72 * c - 58 * ep2) * aa ** 5 / 120) + 500000.0
    y = k0 * (m + n * math.tan(phi) * (aa * aa / 2 + (5 - t + 9 * c + 4 * c * c) * aa ** 4 / 24
                                        + (61 - 58 * t + t * t + 600 * c - 330 * ep2) * aa ** 6 / 720))
    return x, y


def leggi_acque(percorso: str, proietta, provincia):
    """Laghi (con le isole come buchi) e fiumi da un estratto OpenStreetMap (JSON Overpass, 'out geom'),
    proiettati e ritagliati sulla provincia. Ritorna (laghi, fiumi): liste di (nome, geometria shapely)."""
    from shapely.geometry import LineString, Polygon
    from shapely.ops import polygonize, unary_union
    with open(percorso, encoding="utf-8") as f:
        elementi = json.load(f).get("elements", [])

    def linea(geom):
        return [proietta(p["lon"], p["lat"]) for p in geom if p]

    def anelli_relazione(e, ruolo):
        linee = [LineString(linea(m["geometry"])) for m in e.get("members", [])
                 if m.get("role") == ruolo and len(m.get("geometry", [])) > 1]
        return unary_union(list(polygonize(unary_union(linee)))) if linee else Polygon()

    acque, isole, fiumi = [], [], {}
    for e in elementi:
        tag = e.get("tags", {})
        if tag.get("waterway") == "river":
            if e["type"] == "way" and len(e.get("geometry", [])) > 1 and tag.get("name"):
                fiumi.setdefault(nome_fiume(tag["name"]), []).append(LineString(linea(e["geometry"])))
            continue
        if e["type"] == "way" and len(e.get("geometry", [])) >= 4:
            forma = Polygon(linea(e["geometry"])).buffer(0)
        elif e["type"] == "relation":
            forma = anelli_relazione(e, "outer")
            if not forma.is_empty:
                forma = forma.difference(anelli_relazione(e, "inner"))
        else:
            continue
        if forma.is_empty:
            continue
        if "place" in tag:
            isole.append((tag.get("name", ""), forma))
        elif tag.get("water") != "reservoir" and normalizza(tag.get("name", "")) not in LAGHI_ARTIFICIALI:
            acque.append((tag.get("name", ""), forma))
    terra_isole = unary_union([g for _, g in isole]) if isole else Polygon()
    laghi = []
    for nome, g in acque:
        g = g.difference(terra_isole).intersection(provincia)
        if g.area >= LAGO_MIN_KM2 * 1e6:
            laghi.append((nome, g))
    laghi.sort(key=lambda v: -v[1].area)
    acqua = unary_union([g for _, g in laghi]) if laghi else Polygon()
    risultato = []
    for nome, linee in fiumi.items():
        g = unary_union(linee).intersection(provincia).difference(acqua)
        if g.length >= FIUME_MIN_KM * 1000.0:
            risultato.append((nome, g))
    risultato.sort(key=lambda v: -v[1].length)
    return laghi, risultato


def _anelli_km(geom, a_km, tol_km: float, area_min: float) -> list[list[tuple[float, float]]]:
    """Anelli esterni di una geometria shapely, in km con y verso il basso, semplificati.
    Il pezzo più grande resta sempre; gli altri solo se superano area_min (km²)."""
    parti = list(geom.geoms) if hasattr(geom, "geoms") else [geom]
    anelli = []
    for g in sorted(parti, key=lambda g: -g.area):
        if g.geom_type != "Polygon" or g.is_empty:
            continue
        pts = douglas_peucker([a_km(x, y) for x, y in list(g.exterior.coords)[:-1]], tol_km)
        if len(pts) >= 3 and (abs(area_anello(pts)) > area_min or not anelli):
            anelli.append(pts)
    return anelli


def _buchi_km(geom, a_km, tol_km: float, area_min: float) -> list[list[tuple[float, float]]]:
    """Anelli interni (isole dei laghi) in km, semplificati."""
    parti = list(geom.geoms) if hasattr(geom, "geoms") else [geom]
    buchi = []
    for g in parti:
        if g.geom_type != "Polygon":
            continue
        for anello in g.interiors:
            pts = douglas_peucker([a_km(x, y) for x, y in list(anello.coords)[:-1]], tol_km / 3)
            if len(pts) >= 3 and abs(area_anello(pts)) > area_min:
                buchi.append(pts)
    return buchi


def _linee_km(geom, a_km, tol_km: float) -> list[list[tuple[float, float]]]:
    parti = list(geom.geoms) if hasattr(geom, "geoms") else [geom]
    return [douglas_peucker([a_km(x, y) for x, y in g.coords], tol_km)
            for g in parti if g.geom_type == "LineString" and len(g.coords) > 1]


def nome_fiume(nome: str) -> str:
    """'Fiume Oglio' e 'Oglio' sono lo stesso fiume in OSM."""
    for prefisso in ("Fiume ", "fiume "):
        if nome.startswith(prefisso):
            return nome[len(prefisso):]
    return nome


def navigabile(nome: str) -> bool:
    return normalizza(nome) in FIUMI_NAVIGABILI


def tratto_navigabile(nome: str, geom, laghi):
    """Parte navigabile di un fiume: a valle (a sud) del lago indicato in FIUMI_NAVIGABILI."""
    from shapely.geometry import box
    lago = FIUMI_NAVIGABILI.get(normalizza(nome))
    for n, g in laghi:
        if lago and normalizza(n) == lago:
            x0, y0, x1, y1 = geom.bounds
            return geom.intersection(box(x0 - 1, y0 - 1, x1 + 1, g.bounds[1]))
    return geom


def leggi_istat(percorso_shp: str, tolleranza_m: float, percorso_acque: str | None = None):
    """Comuni dallo shapefile ISTAT; se c'è l'estratto OSM toglie i laghi dai comuni e prepara laghi
    e fiumi. Ritorna (comuni, larghezza, altezza, acque); acque = {"laghi": [...], "fiumi": [...]}."""
    try:
        import shapefile  # pyshp
        from shapely.geometry import shape
        from shapely.ops import unary_union
    except ImportError:
        sys.exit("Servono pyshp e shapely per i dati ISTAT:  pip install pyshp shapely")
    # le edizioni ISTAT recenti scrivono il DBF in UTF-8, quelle vecchie in latin-1
    codifica = "utf-8"
    try:
        for rec in shapefile.Reader(percorso_shp, encoding="utf-8").iterRecords(fields=["COMUNE"]):
            pass
    except UnicodeDecodeError:
        codifica = "latin-1"
    lettore = shapefile.Reader(percorso_shp, encoding=codifica)
    campi = [f[0] for f in lettore.fields[1:]]
    for richiesto in ("COD_PROV", "COMUNE"):
        if richiesto not in campi:
            sys.exit(f"Campo {richiesto} assente nello shapefile (campi: {campi})")
    prj = percorso_shp[:-4] + ".prj"
    geografico = False
    if os.path.exists(prj):
        with open(prj, encoding="latin-1") as f:
            geografico = "PROJCS" not in f.read().upper()
    grezzi = []
    for forma, rec in zip(lettore.iterShapes(), lettore.iterRecords()):
        d = dict(zip(campi, rec))
        if int(d["COD_PROV"]) != COD_PROV_BRESCIA:
            continue
        codice = str(d.get("PRO_COM_T") or d.get("PRO_COM") or "").zfill(6)
        g = shape(forma.__geo_interface__).buffer(0)
        if not g.is_empty:
            grezzi.append({"istat": codice, "nome": str(d["COMUNE"]).strip(), "_geom": g})
    if not grezzi:
        sys.exit("Nessun comune con COD_PROV = 17 nello shapefile.")
    # proiezione in km, asse y verso il basso (nord in alto sullo schermo)
    provincia = unary_union([g["_geom"] for g in grezzi])
    x0, y0, x1, y1 = provincia.bounds
    if geografico:
        kx, ky = 111.320 * math.cos(math.radians((y0 + y1) / 2)), 110.574
    else:
        kx = ky = 0.001  # metri -> km (UTM 32N)
    min_x, max_y = x0 * kx, y1 * ky

    def a_km(x: float, y: float) -> tuple[float, float]:
        return (x * kx - min_x, max_y - y * ky)

    tol_km = tolleranza_m / 1000.0
    laghi, fiumi = [], []
    if percorso_acque and os.path.exists(percorso_acque):
        proietta = (lambda lon, lat: (lon, lat)) if geografico else utm32
        laghi, fiumi = leggi_acque(percorso_acque, proietta, provincia)
        print(f"  acque da {os.path.basename(percorso_acque)}: {len(laghi)} laghi, {len(fiumi)} fiumi")
    acqua = unary_union([g for _, g in laghi]) if laghi else None
    vie = [tratto_navigabile(n, g, laghi) for n, g in fiumi if navigabile(n)]
    vie = unary_union(vie) if vie else None
    comuni = []
    for g in grezzi:
        terra = g["_geom"]
        approdo = False
        if acqua is not None and terra.intersects(acqua):
            approdo = terra.intersection(acqua).area > 0.01e6
            terra = terra.difference(acqua)
        if vie is not None and terra.intersects(vie):
            approdo = True
        anelli = _anelli_km(terra, a_km, tol_km, 0.003)
        principale = max(anelli, key=lambda a: abs(area_anello(a)))
        cx, cy = centroide_anello(principale)
        voce = {"istat": g["istat"], "nome": g["nome"], "cx": cx, "cy": cy,
                "area": terra.area * kx * ky, "_anelli": anelli}
        if approdo:
            voce["approdo"] = True
        comuni.append(voce)
    comuni.sort(key=lambda c: c["istat"])
    larghezza = (x1 - x0) * kx
    altezza = (y1 - y0) * ky
    if len(comuni) != COMUNI_ATTESI:
        print(f"  ATTENZIONE: trovati {len(comuni)} comuni, attesi {COMUNI_ATTESI}")
    acque = {
        "laghi": [{"nome": n, "_anelli": _anelli_km(g, a_km, tol_km, 0.05),
                   "_isole": _buchi_km(g, a_km, tol_km, 0.003)} for n, g in laghi],
        "fiumi": [],
    }
    for n, g in fiumi:
        # il tratto navigabile e quello a monte escono come due voci con lo stesso nome
        nav = tratto_navigabile(n, g, laghi) if navigabile(n) else None
        for parte, flag in ((nav, True), (g.difference(nav) if nav is not None else g, False)):
            if parte is not None and not parte.is_empty:
                linee = _linee_km(parte, a_km, tol_km)
                if linee:
                    acque["fiumi"].append({"nome": n, "navigabile": flag, "_linee": linee})
    return comuni, larghezza, altezza, acque


# ---------------------------------------------------------------- modalità fallback di test

# Sagoma approssimativa della provincia (km, y verso il basso). Solo per il dataset di prova.
SAGOMA_TEST = [(30, 0), (48, 4), (55, 20), (52, 40), (62, 48), (78, 62), (80, 80), (72, 95),
               (76, 110), (62, 128), (40, 133), (18, 126), (4, 112), (0, 95), (8, 80), (16, 66),
               (24, 55), (28, 35), (26, 15)]
LAGO_ISEO_TEST = [(19, 58), (24, 57), (27, 63), (26, 72), (22, 77), (18, 72), (17, 64)]
LAGO_GARDA_TEST = [(68, 60), (78, 62), (80, 80), (76, 96), (70, 100), (66, 90), (67, 74)]
ISOLA_TEST = [(20.5, 64), (23.5, 64), (23.5, 69), (20.5, 69)]
CENTRO_CITTA_TEST = (42.0, 90.0)


def macro_test(x: float, y: float) -> int:
    if math.hypot(x - CENTRO_CITTA_TEST[0], y - CENTRO_CITTA_TEST[1]) < 6.5:
        return 5
    if y < 50:
        return 3
    if x < 28 and y < 82:
        return 6
    if x >= 62 and y < 106:
        return 2
    if x >= 50 and y < 100:
        return 7
    if 30 <= x < 50 and y < 84:
        return 1
    if x < 40 and y < 98:
        return 0
    return 4


def morf_test(y: float, macro: int) -> str:
    if y < 52 or macro in (1, 7):
        return "montagna"
    if y < 84 or macro == 2:
        return "collina"
    return "pianura"


def bordo_unione(esagoni: list[tuple[float, float]], lato: float) -> list[list[tuple[float, float]]]:
    """Contorno dell'unione di esagoni: si eliminano i lati condivisi e si concatenano gli altri."""
    def chiave(p):
        return (round(p[0], 4), round(p[1], 4))
    lati = set()
    for cx, cy in esagoni:
        v = [chiave(p) for p in vertici_esagono(cx, cy, lato)]
        for i in range(6):
            a, b = v[i], v[(i + 1) % 6]
            if (b, a) in lati:
                lati.remove((b, a))
            else:
                lati.add((a, b))
    successivo: dict = {}
    for a, b in lati:
        successivo.setdefault(a, []).append(b)
    anelli = []
    while successivo:
        inizio = next(iter(successivo))
        anello = [inizio]
        corrente = inizio
        while True:
            lista = successivo.get(corrente)
            if not lista:
                break
            prossimo = lista.pop()
            if not lista:
                del successivo[corrente]
            if prossimo == inizio:
                break
            anello.append(prossimo)
            corrente = prossimo
        if len(anello) >= 3:
            anelli.append(anello)
    return anelli


def genera_test(lato: float, seme: int = 1167) -> tuple[list[dict], list[int], float, float]:
    rng = random.Random(seme)
    larghezza = max(p[0] for p in SAGOMA_TEST)
    altezza = max(p[1] for p in SAGOMA_TEST)
    righe = int(altezza / (lato * 1.5)) + 1
    terra: list[tuple[int, int]] = []
    acqua: list[tuple[int, int]] = []
    for r in range(righe + 1):
        for q in range(-r // 2 - 1, int(larghezza / (lato * math.sqrt(3.0))) - r // 2 + 2):
            x, y = centro_esagono(q, r, lato)
            if not punto_in_anello(x, y, SAGOMA_TEST):
                continue
            nel_lago = punto_in_anello(x, y, LAGO_ISEO_TEST) or punto_in_anello(x, y, LAGO_GARDA_TEST)
            if nel_lago and not punto_in_anello(x, y, ISOLA_TEST):
                acqua.append((q, r))
            else:
                terra.append((q, r))
    isola = {h for h in terra if punto_in_anello(*centro_esagono(h[0], h[1], lato), ISOLA_TEST)}
    citta = min(terra, key=lambda h: math.dist(centro_esagono(h[0], h[1], lato), CENTRO_CITTA_TEST))
    sedi = [citta]
    if isola:
        sedi.append(sorted(isola)[len(isola) // 2])
    candidati = [h for h in terra if h not in sedi and h not in isola]
    rng.shuffle(candidati)
    distanza_min = lato * 2.2
    for h in candidati:
        if len(sedi) >= COMUNI_ATTESI:
            break
        p = centro_esagono(h[0], h[1], lato)
        if all(math.dist(p, centro_esagono(s[0], s[1], lato)) >= distanza_min for s in sedi):
            sedi.append(h)
    for h in candidati:
        if len(sedi) >= COMUNI_ATTESI:
            break
        if h not in sedi:
            sedi.append(h)
    centri = [centro_esagono(s[0], s[1], lato) for s in sedi]
    # Voronoi discreto: ogni esagono di terra alla sede più vicina; l'isola resta a Monte Isola.
    proprietario: dict[tuple[int, int], int] = {}
    for h in terra:
        if h in isola:
            proprietario[h] = 1
            continue
        p = centro_esagono(h[0], h[1], lato)
        proprietario[h] = min((i for i in range(len(sedi)) if not (isola and i == 1)),
                              key=lambda i: (centri[i][0] - p[0]) ** 2 + (centri[i][1] - p[1]) ** 2)
    for i, s in enumerate(sedi):
        proprietario[s] = i
    comuni = []
    contatore_macro = [0] * len(MACRO_AREE)
    for i in range(len(sedi)):
        esagoni = [centro_esagono(h[0], h[1], lato) for h, o in proprietario.items() if o == i]
        anelli = bordo_unione(esagoni, lato)
        anelli.sort(key=lambda a: -abs(area_anello(a)))
        anelli = [a for a in anelli if area_anello(a) > 0] or anelli[:1]
        cx, cy = centri[i]
        if i == 0:
            macro, nome, morf = 5, "Brescia (prova)", "pianura"
        elif isola and i == 1:
            macro, nome, morf = 6, "Monte Isola (prova)", "collina"
        else:
            macro = macro_test(cx, cy)
            contatore_macro[macro] += 1
            nome = f"{MACRO_AREE[macro][0]} - località di prova {contatore_macro[macro]:02d}"
            morf = morf_test(cy, macro)
        area = len(esagoni) * 1.5 * math.sqrt(3.0) * lato * lato
        comuni.append({"istat": f"T{i:05d}", "nome": nome, "cx": cx, "cy": cy, "area": area,
                       "macro": macro, "morf": morf, "_anelli": anelli, "stima": True})
    for c in comuni:
        c["alt"] = {"montagna": 700 + int(rng.random() * 600), "collina": 180 + int(rng.random() * 200),
                    "pianura": 60 + int(rng.random() * 60)}[c["morf"]]
        c["pop"] = max(150, int(c["area"] * DENSITA_STIMA[c["morf"]] * (0.6 + rng.random() * 0.8)))
        c["risorse"] = stima_risorse(c["morf"], c["macro"], "")
    comuni[0]["pop"] = 196000
    # marmo di prova nei due comuni più vicini a est della città (richiamo a Botticino)
    for c in sorted(comuni[1:], key=lambda c: math.dist((c["cx"], c["cy"]), (49.0, 91.0)))[:2]:
        c["risorse"] = sorted(set(c["risorse"]) | {"marmo"})
    tutte = [(h, proprietario[h], TERRENI.index(comuni[proprietario[h]]["morf"])) for h in terra] + \
            [(h, -1, 3) for h in acqua]
    piatto: list[int] = []
    for (q, r), comune, terreno in sorted(tutte, key=lambda t: (t[0][1], t[0][0])):
        piatto.extend([q, r, comune, terreno])
    return comuni, piatto, larghezza, altezza


# ---------------------------------------------------------------- scrittura

def scrivi(out_dir: str, comuni: list[dict], celle: list[int], lato: float, larghezza: float,
           altezza: float, fonte: str, fallback: bool, acque: dict | None = None,
           lati_fiume: list[int] | None = None) -> None:
    os.makedirs(out_dir, exist_ok=True)
    elenco = []
    for i, c in enumerate(comuni):
        poligoni = [[round(v, 3) for p in a for v in p] for a in c["_anelli"]]
        voce = {"id": i, "istat": c["istat"], "nome": c["nome"], "macro": c["macro"],
                "cx": round(c["cx"], 3), "cy": round(c["cy"], 3), "area": round(c["area"], 2),
                "pop": c["pop"], "alt": c["alt"], "morf": c["morf"], "risorse": c["risorse"],
                "poligoni": poligoni}
        if c.get("stima"):
            voce["stima"] = True
        if c.get("approdo"):
            voce["approdo"] = True
        elenco.append(voce)
    doc_comuni = {
        "formato": "brixia-comuni", "versione": VERSIONE_FORMATO, "fallback_test": fallback,
        "fonte": fonte, "unita": "km", "asse_y": "verso il basso (nord in alto)",
        "estensione": [round(larghezza, 3), round(altezza, 3)],
        "macro_aree": [{"id": i, "nome": n, "colore": col} for i, (n, col) in enumerate(MACRO_AREE)],
        "comuni": elenco,
    }
    if acque and (acque["laghi"] or acque["fiumi"]):
        doc_comuni["laghi"] = [{"nome": l["nome"],
                                "poligoni": [[round(v, 3) for p in a for v in p] for a in l["_anelli"]],
                                "isole": [[round(v, 3) for p in a for v in p] for a in l["_isole"]]}
                               for l in acque["laghi"]]
        doc_comuni["fiumi"] = [{"nome": f["nome"], "navigabile": f["navigabile"],
                                "linee": [[round(v, 3) for p in l for v in p] for l in f["_linee"]]}
                               for f in acque["fiumi"]]
    doc_hex = {
        "formato": "brixia-hexgrid", "versione": VERSIONE_FORMATO, "fallback_test": fallback,
        "orientamento": "pointy", "lato": lato, "origine": [0.0, 0.0], "terreni": TERRENI,
        "campi_cella": ["q", "r", "comune", "terreno"], "celle": celle,
    }
    if lati_fiume and any(lati_fiume):
        doc_hex["lati_fiume"] = lati_fiume  # per cella: bit d = lato verso DIREZIONI[d] attraversato da un fiume
    p1 = os.path.join(out_dir, "brescia_comuni_v1.json")
    p2 = os.path.join(out_dir, "brescia_hexgrid_v1.json")
    with open(p1, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc_comuni, f, ensure_ascii=False, separators=(",", ":"))
    with open(p2, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc_hex, f, separators=(",", ":"))
    print(f"  {p1}: {len(elenco)} comuni, {os.path.getsize(p1) // 1024} KiB")
    print(f"  {p2}: {len(celle) // 4} esagoni (lato {lato} km), {os.path.getsize(p2) // 1024} KiB")


def trova_shapefile() -> str | None:
    candidati = glob.glob(os.path.join(RADICE, "dati_grezzi", "**", "Com*.shp"), recursive=True)
    return sorted(candidati)[-1] if candidati else None


def main() -> None:
    ap = argparse.ArgumentParser(description="Genera i dati cartografici v1 di BRIXIA.")
    ap.add_argument("--shp", help="shapefile ISTAT dei comuni (default: ricerca in dati_grezzi/)")
    ap.add_argument("--test", action="store_true", help="forza il dataset sintetico di prova")
    ap.add_argument("--lato-km", type=float, default=1.2, help="raggio dell'esagono in km")
    ap.add_argument("--tolleranza-m", type=float, default=150.0, help="tolleranza Douglas-Peucker in metri")
    ap.add_argument("--out", default=os.path.join(RADICE, "data", "map"))
    ap.add_argument("--verifica-csv", action="store_true",
                    help="controlla solo dati_grezzi/comuni_attributi.csv (e lo shapefile, se c'è) ed esce")
    args = ap.parse_args()
    percorso_csv = os.path.join(RADICE, "dati_grezzi", "comuni_attributi.csv")
    percorso_acque = os.path.join(RADICE, "dati_grezzi", "osm", "acque_brescia.json")

    shp = None if args.test else (args.shp or trova_shapefile())
    if args.verifica_csv:
        if not os.path.exists(percorso_csv):
            sys.exit(f"File assente: {percorso_csv}")
        comuni = leggi_istat(shp, args.tolleranza_m)[0] if shp and os.path.exists(shp) else None
        sys.exit(1 if verifica_attributi(leggi_attributi(percorso_csv), comuni) else 0)
    if shp and os.path.exists(shp):
        print(f"Modalità ISTAT: {shp}")
        comuni, larghezza, altezza, acque = leggi_istat(shp, args.tolleranza_m, percorso_acque)
        attributi = leggi_attributi(percorso_csv)
        if attributi:
            verifica_attributi(attributi, comuni)
        completa_attributi(comuni, attributi, altezza)
        celle, lati_fiume = costruisci_griglia(comuni, larghezza, altezza, args.lato_km, acque)
        fonte = "ISTAT - Confini delle unità amministrative a fini statistici (CC BY 3.0 IT)"
        if acque["laghi"] or acque["fiumi"]:
            fonte += "; laghi e fiumi: © OpenStreetMap contributors (ODbL)"
        scrivi(args.out, comuni, celle, args.lato_km, larghezza, altezza, fonte, False, acque, lati_fiume)
    else:
        if args.test:
            print("Modalità test: dataset sintetico di prova.")
        else:
            print("Shapefile ISTAT non trovato in dati_grezzi/: genero il dataset di PROVA.")
        comuni, celle, larghezza, altezza = genera_test(args.lato_km)
        scrivi(args.out, comuni, celle, args.lato_km, larghezza, altezza,
               "Dataset sintetico di prova (non rappresenta confini reali)", True)


if __name__ == "__main__":
    main()
