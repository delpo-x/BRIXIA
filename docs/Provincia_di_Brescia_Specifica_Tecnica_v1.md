# Provincia di Brescia — Specifica Tecnica v1

**Riferimento di design:** `Provincia_di_Brescia_Progettazione_v0.5.md`. Le regole stanno lì; questo
documento dice come sono implementate.
**Motore:** Godot 4.3+, GDScript tipizzato, renderer GL Compatibility.
**Ultimo aggiornamento:** 1 dicembre 2026

---

## 1. Architettura

```
                ┌──────────────────────── Main (BuildMainSceneV1) ────────────────────────┐
                │                                                                          │
  input ──────► │  MapCameraV1 (Camera2D) ──tocco(pos)──►  GameControllerV1 (Node)         │
  touch/mouse   │  AdaptiveHudV1 (CanvasLayer) ──segnali──►     │      ▲                   │
                │                                               │      │ legge lo stato    │
                │  MapDualLayerV1 (Node2D) ◄── aggiorna_stato ──┤      │                   │
                │                                               ▼      │                   │
                │                          SimEngineV1 (RefCounted) ◄──┴── AiMilitaryDiplomacyV1 (RefCounted)
                └──────────────────────────────────────────────────────────────────────────┘
```

* **Simulazione (`SimEngineV1`, `AiMilitaryDiplomacyV1`)** — classi `RefCounted` senza riferimenti a
  nodi, scene o rendering. Girano headless (vedi `tools/test_sim_headless.gd`).
* **Controller (`GameControllerV1`)** — unico punto che traduce input e segnali dell'HUD in ordini
  alla simulazione, fa girare l'IA, avvia il turno, salva e carica.
* **Viste (`MapDualLayerV1`, `MapCameraV1`, `AdaptiveHudV1`)** — leggono lo stato e non lo modificano.
* **`BuildMainSceneV1`** — costruisce l'albero dei nodi a runtime: `Main.tscn` contiene un solo nodo, così
  la scena non si rompe se cambiano i nodi.

Dipendenze ammesse: viste → controller → simulazione. La simulazione non conosce nessun altro.

## 2. Dati cartografici

Generati da `tools/genera_mappa_brescia.py` (Python 3, nessuna dipendenza in modalità test; `pyshp`
per leggere gli shapefile ISTAT). Output in `data/map/`.

### 2.1 Pipeline
1. Cerca `dati_grezzi/**/Com*.shp` (o `--shp`). Se manca, oppure con `--test`, genera il dataset di prova.
2. Filtra `COD_PROV == 17`, tiene gli anelli esterni dei poligoni.
3. Proietta in km con l'asse y verso il basso: UTM in metri / 1000, oppure equirettangolare se il
   sistema di riferimento è geografico. Origine nell'angolo nord-ovest.
4. Semplifica con Douglas-Peucker (`--tolleranza-m`, default 150).
5. Legge `dati_grezzi/comuni_attributi.csv` (`;` separatore, colonne
   `PRO_COM_T;NOME;ZONA_ALT;ALTITUDINE;POP;MACRO;RISORSE`), stima i valori mancanti e marca il comune con `stima: true`.
   Prima di generare controlla il CSV (domini, risorse note, codici e nomi contro lo shapefile); `--verifica-csv`
   fa solo il controllo.
6. Rasterizza la griglia esagonale (`--lato-km`, default 1,2): esagono → comune del centro; ogni comune
   senza esagoni riceve quello più vicino al suo centroide.

### 2.2 `brescia_comuni_v1.json`
```json
{
  "formato": "brixia-comuni", "versione": 1, "fallback_test": false,
  "fonte": "ISTAT ...", "unita": "km", "estensione": [w, h],
  "macro_aree": [{"id": 0, "nome": "Franciacorta", "colore": "#rrggbb"}, ...],
  "comuni": [{
    "id": 0, "istat": "017001", "nome": "...", "macro": 0,
    "cx": 12.3, "cy": 45.6, "area": 21.4, "pop": 3200, "alt": 210,
    "morf": 0, "risorse": ["vino", "cereali"],
    "poligoni": [[x0, y0, x1, y1, ...], ...],
    "stima": ["pop"],
    "approdo": true
  }],
  "laghi": [{"nome": "Lago d'Iseo", "poligoni": [[x0, y0, ...]], "isole": [[x0, y0, ...]]}],
  "fiumi": [{"nome": "Oglio", "navigabile": true, "linee": [[x0, y0, x1, y1, ...], ...]}]
}
```
`morf`: 0 pianura, 1 collina, 2 montagna. `id` è l'indice nell'array ed è stabile per la versione dei dati.
`approdo`, `laghi` e `fiumi` sono facoltativi (assenti nel dataset di prova). `area` è la sola terra emersa.
Laghi e fiumi vengono da OpenStreetMap (`dati_grezzi/osm/acque_brescia.json`, © OpenStreetMap contributors,
ODbL); la `fonte` lo riporta.

### 2.3 `brescia_hexgrid_v1.json`
```json
{
  "formato": "brixia-hexgrid", "versione": 1, "orientamento": "pointy",
  "lato": 1.2, "origine": [x, y],
  "terreni": ["pianura", "collina", "montagna", "lago"],
  "campi_cella": ["q", "r", "comune", "terreno"],
  "celle": [q0, r0, comune0, terreno0, q1, ...],
  "lati_fiume": [maschera0, maschera1, ...]
}
```
Celle piatte a 4 interi; `comune = -1` per il lago. `lati_fiume` (facoltativo) ha un intero per cella:
il bit `d` vale 1 se il lato verso `DIREZIONI[d]` = `[(1,0),(1,-1),(0,-1),(-1,0),(-1,1),(0,1)]` è tagliato
da un fiume. Coordinate assiali *pointy-top*:
`centro = origine + lato × (√3 × (q + r/2), 1,5 × r)`; il picking usa l'arrotondamento cubico.

## 3. Stato della simulazione

Struttura ad array (struct of arrays): un `Packed*Array` per attributo, indicizzato per comune.

| Gruppo | Campi |
|---|---|
| Statici (mappa) | `nomi`, `istat`, `macro`, `centro`, `area`, `pop_dati`, `terreno`, `risorse_mask`, `approdo`, `vicini`, `hex_*` (con `hex_fiume`), `hex_principale` |
| Dinamici per comune | `pop`, `ricchezza`, `produzione`, `saldo_cibo`, `lealta`, `stato`, `proprietario`, `anni_annesso`, `anni_ribelle`, `mercato`, `mura`, `strada`, `guarnigione`, `assedio`, `malus_raccolto` |
| Matrici fazione×fazione | `diplo`, `commercio`, `tributo`, `tregua_fino`, `relazioni`, `fiducia` (indice `a * n_f + b`) |
| Liste | `fazioni: Array[Dictionary]`, `eserciti: Array[Dictionary]`, `visibilita: Array[PackedByteArray]`, `cronaca`, `proposte_giocatore` |

Le fazioni e gli eserciti sono dizionari perché sono pochi (8 fazioni, decine di eserciti) e così il
salvataggio resta un unico `store_var`.

Movimento: `AStar2D` (sottoclasse `AStarAcqueV1`) con un punto per esagono, peso = costo del terreno;
il lago costa 1 (in barca) e un lato di fiume aggiunge `COSTO_FIUME`. Un esercito sull'acqua non è
rifornito. `vicini` unisce anche i comuni che toccano lo stesso esagono di lago (sponde opposte).

## 4. Ordine di simulazione

`simula_turno()` esegue 5 volte `_simula_anno()` e restituisce le nuove voci di cronaca. Ogni anno:

1. **Economia** — produzione, cibo, prezzo provinciale del cibo, acquisti, fame, demografia.
2. **Fisco** — gettito, ricchezza privata, ricostituzione delle guarnigioni, mantenimento eserciti,
   tributi, effetti del deficit.
3. **Lealtà** — obiettivo e convergenza, stati, secessioni.
4. **Militare** — movimento A*, battaglie, rifornimenti, assedi e conquiste, anni di guerra.
5. **Diplomazia** — decadimento di relazioni e fiducia.
6. **Eventi** — grandine, pestilenze, piene/frane, fiere.
7. **Governanti** — invecchiamento, morte, successione.
8. **Nebbia** — visibilità per fazione.

Poi `anno += 1`; all'anno finale si calcola il vincitore. Gli ordini (dell'IA e del giocatore) si danno
solo **prima** di `simula_turno()`: il controller chiama `pianifica_turno` per ogni fazione IA, poi
simula.

### 4.1 API d'ordine (uguali per giocatore e IA)
`imposta_aliquota`, `costruisci` (restituisce `""` o il motivo del rifiuto), `recluta`,
`scioglie_esercito`, `congeda`, `muovi_esercito`, `dichiara_guerra`, `proponi`, `rispondi_proposta`,
`proponi_annessione`. Interrogazioni: `comuni_di`, `forza_militare`, `eserciti_visibili`, `visibile`,
`entrate_stimate`, `spese_stimate`, `punteggio`, `percorso`, `probabilita_annessione`, `costo_annessione`.

### 4.2 Determinismo
Tutta la casualità passa da `sim.rng` (`RandomNumberGenerator`), compresa quella dell'IA. Seed e stato
del generatore sono nel salvataggio. Vietato usare `randf()` globale o l'ordine di iterazione di
dizionari con chiavi non deterministiche nella logica di gioco.

## 5. IA

`AiMilitaryDiplomacyV1.new(livello)`; `pianifica_turno(sim, f)` esegue `_fisco`, `_diplomazia`,
`_opere`, `_annessioni_pacifiche`, `_militare`. `valuta_proposta(sim, da, a, tipo)` è la stessa
funzione per proposte tra IA e del giocatore; la simulazione la chiama tramite `sim.valutatore`.

| Difficoltà | `ERRORE` | `ORIZZONTE` (bersagli per esercito) |
|---|---|---|
| Facile | 0,35 | 3 |
| Normale | 0,20 | 6 |
| Difficile | 0,10 | 12 |
| Esperto | 0,03 | 24 |

## 6. Rendering della mappa

* **Strato comuni** (`MapDualLayerV1._draw`): tutti i riempimenti in un'unica chiamata
  `RenderingServer.canvas_item_add_triangle_array` (poligoni triangolati una volta al caricamento,
  colori per vertice ricalcolati solo quando cambiano livello, stato o nebbia); tutti i confini in un
  unico `draw_multiline`.
* **Terre fuori gioco** (`StratoEsterno`): sotto tutto, un rettangolo attorno alla provincia con una
  carta antica a rilievo sbiadito color seppia, che sfuma nel colore di fondo verso i bordi. Rumore
  procedurale (`NoiseTexture2D` 512×512, seme fisso) e uno shader che ne ricava le ombre; nessun asset.
  Il confine della provincia (lati il cui esterno, a 1,1 lati di esagono, non ha più esagoni) è una linea
  scura con un'ombra verso l'esterno, costruita su catene di lati con normali medie ai vertici.
* **Strato rilievo** (`StratoTerreno`): con «Esagoni» attivo, sotto i poligoni, che diventano velature
  al 60% (trasparenti nel livello Geografico). Quota di ogni esagono = terreno + quota del capoluogo
  / 1500 + versanti che salgono fino a 4 esagoni lontano dai fiumi (`lati_fiume`), più una piccola
  irregolarità fissa (hash di q, r), poi una media con i vicini. Pendenza dai sei vicini, luce da
  nord-ovest; in montagna il colore passa da bosco a roccia a neve con la quota. Ogni esagono è un
  ventaglio di sei triangoli sfumati verso i vicini: una sola draw call, costruita al caricamento.
  Ritaglio sulla sagoma della provincia con `clip_children`. È una resa grafica: non cambia le regole.
* **Strato esagoni** (`StratoEsagoni`): la griglia, disegnata solo se attiva e da vicino (zoom ≥ 0,9).
* **Strato confini** (`StratoConfini`): i confini comunali restano sottili e tenui; dove cambia il
  proprietario (come lo conosce il giocatore: i comuni ignoti contano come «ignoto») ogni fazione traccia
  sul proprio lato una striscia nel suo colore e una sfumatura verso l'interno, con una linea scura al
  centro. I lati in comune tra due poligoni non coincidono (semplificazione per comune), quindi il
  vicino di ogni lato si trova al caricamento guardando un punto appena fuori, a distanze crescenti, con
  l'esagono come ripiego (circa 0,1 s). Una draw call per le sfumature, una per fazione per le strisce;
  spessori costanti sullo schermo. In cima, il contorno del comune selezionato.
* **Strato unità** (`StratoUnita`): stendardi dei comuni, eserciti visibili, percorso dell'esercito
  selezionato; dimensioni scalate con lo zoom (`1/zoom`, tra 0,5 e 4). Stendardo = gonfalone a tre
  punte su un'asta piantata nel centro del comune, nel colore del proprietario noto (grigio se ignoto,
  tinta chiara della zona se indipendente), capo dorato per le capitali, cartiglio col nome. Capitali e
  comune selezionato sempre; gli altri comuni da zoom 0,6. I nomi si posano in ordine (selezionato,
  capitali, poi per abitanti) e saltano se coprirebbero un nome già posato.
* **Stemmi** (`data/stemmi/<zona>.svg`, 64×72, importati a scala 4 con mipmap): uno per fazione,
  nell'ordine delle zone (`MapDualLayerV1.FILE_STEMMI`, caricati una volta da `stemma(f)`). Compaiono
  sul gonfalone delle capitali, accanto al nome della fazione nella barra dell'HUD, nella diplomazia e
  nel resoconto (`[img]` nel testo ricco).
* Scala: 24 px per km. Nebbia: i comuni ignoti mostrano solo il terreno, velato al 70% di grigio; i comuni noti ma non
  visibili hanno il colore del livello velato al 45%.
* `low_processor_mode`: si ridisegna solo su `queue_redraw()`.

## 7. Input

* `emulate_touch_from_mouse=true`: un solo percorso per mouse e dita (`InputEventScreenTouch` /
  `InputEventScreenDrag`).
* `MapCameraV1`: un dito = pan, due dita = pinch; rotellina, gesti del trackpad, WASD/frecce e `+`/`-`.
  Un tocco senza trascinamento emette `tocco(pos_mondo)`. `filtro_interfaccia` (Callable) scarta i punti
  sopra l'HUD.
* `GameControllerV1._on_tocco`: in modalità movimento assegna l'obiettivo all'esercito selezionato;
  altrimenti seleziona un esercito nell'esagono o il comune sotto il punto.
* Tastiera senza puntatore: `Invio`/`Spazio` sulla mappa (nessun controllo col focus) emette `tocco` al
  centro dello schermo, dove l'HUD mostra un mirino (segnale `MapCameraV1.tastiera`). `Esc` è gestito
  dall'HUD: chiude la finestra, poi l'avviso, poi toglie il focus, poi emette `annulla_richiesto`
  (il controller annulla la marcia o la selezione).

## 8. Interfaccia adattiva

`AdaptiveHudV1` costruisce i controlli in codice (nessuna scena da mantenere). `_adatta()` si attiva al
ridimensionamento. Prima fissa la scala: nessuno stiramento da una risoluzione di base, ma
`Window.content_scale_factor` = dpi / 96 su PC (dpi / 160 su mobile, minimo 1), così il testo resta
nitido e le misure sono in punti logici. Poi sceglie il layout: compatto se larghezza < 900 punti o
altezza > larghezza, con pulsanti da 48 punti distanziati di 8, font da 18 e i comandi della barra nel
menu «Comandi» (`mostra_menu_comandi`). La scheda va sotto la mappa solo in verticale
(`BoxContainer.vertical`); con un telefono in orizzontale resta a destra. Su mobile i margini seguono
l'area sicura (`DisplayServer.get_display_safe_area`). Su desktop «Fine turno» resta fisso a destra.
Scala dei caratteri: 16 testo, 18 testo compatto, 20 titoli, 24 titoli di finestra. «Fine turno» è
l'unico pulsante primario (variante di tema `BottonePrimario`, bruno `#8a4a12`, 6,3:1 con il testo).
Le finestre modali hanno un velo scuro che blocca la mappa. `chiedi_conferma()` apre una finestra
piccola con il focus su «Annulla» per le azioni che non si annullano: sciogliere un esercito,
dichiarare guerra, sovrascrivere uno slot, caricare, chiudere il turno con proposte senza risposta.
Durante la simulazione del quinquennio compare un'attesa (`mostra_attesa`). I pulsanti spenti hanno
il motivo scritto sotto (tesoro insufficiente, uomini disponibili). Gli avvisi si posano nello spazio
libero della mappa: in alto in verticale, in basso altrimenti.
Le etichette lunghe vanno a capo con una larghezza massima (`_limita_larghezza`); cifre in formato
italiano (`_num`: 1.234.567; `_dec`: 8,0) e plurali espliciti (`_plurale`: 1 lira, 1 comune). Segnali verso il controller: `nuova_partita_richiesta`,
`carica_richiesta`, `salva_richiesta`, `livello_scelto`, `esagoni_commutati`, `azione_comune`,
`azione_esercito`, `aliquota_cambiata`, `diplomazia_azione`, `risposta_proposta`, `pannello_richiesto`,
`fine_turno_richiesta`, `annulla_richiesto`.

### 8.1 Accessibilità (WCAG 2.2 livello AA)
Criteri applicabili a un gioco Godot e come sono soddisfatti:

| Criterio | Soluzione |
|---|---|
| 1.4.3 Contrasto (minimo) | Pannelli opachi `#f5edd9`, testo `#261f1a` (13,9:1); testo dei pulsanti `#fbf6ea` su `#3b3128` (11,8:1). I colori delle fazioni usati come testo passano da `_leggibile()`, che li scurisce fino a 4,5:1. |
| 1.4.11 Contrasto non testuale | Pulsanti scuri su sfondo chiaro (10,9:1); contorno del comune selezionato doppio (nero 6 px + oro 3 px), mirino bianco con bordo nero: visibili su ogni colore della mappa. |
| 1.4.1 Uso del colore | Pulsante premuto/selezionato: colore diverso **e** bordo dorato. Proprietario, stato e valori di ogni comune sono anche scritti nella scheda. |
| 1.4.4 Ridimensionamento del testo | `A−` / `A+`: 100–200% in passi del 25%, salvato in `user://impostazioni.cfg` (non nei salvataggi). I contenitori vanno a capo (`HFlowContainer`) e scorrono; nessuna etichetta supera la larghezza dello schermo. Verificato con `tools/stress_hud_v1.gd` (telefono 390×844 punti al 200%). |
| 2.1.1 / 2.1.2 Tastiera, nessuna trappola | Tab / Maiusc+Tab, Invio/Spazio; mappa con frecce/WASD, `+`/`-`, Invio sul mirino; `Esc` esce sempre. La finestra modale prende il focus sul primo comando e toglie dal giro del Tab barra e scheda; alla chiusura li restituisce. |
| 2.4.7 Focus visibile | Anello blu `#0b4f8a` da 3 px staccato 2 px dal controllo (7,2:1 sullo sfondo); margine interno nei contenitori scorrevoli perché non venga tagliato. |
| 2.2.1 Tempo regolabile | Gli avvisi restano almeno 4 s più 1 s ogni 12 caratteri e si chiudono con `Esc`; nessuna azione ha un limite di tempo (turni puri). |
| 2.5.8 Dimensione dei bersagli | Almeno 32 px su desktop (minimo AA: 24 px) e 48 px in modalità compatta, con 8 px tra un bersaglio e l'altro; il pulsante di chiusura è largo 48 px. |
| 3.3.4 Prevenzione degli errori | Le azioni che non si annullano chiedono conferma; il focus parte da «Annulla» ed `Esc` annulla. |
| 2.4.11 Focus non oscurato | Gli avvisi non coprono barra, scheda né finestre; il velo modale toglie dal giro del Tab tutto ciò che sta dietro. |
| 2.3.1 Lampeggiamenti | Nessun lampeggiamento; l'unica animazione è la dissolvenza dell'avviso. |

Limite noto: Godot 4.3 non espone l'albero di accessibilità ai lettori di schermo (criteri 1.3.1 e
4.1.2). Il supporto (AccessKit) arriva con Godot 4.5; finché il progetto resta su 4.3 tutte le
informazioni sono comunque disponibili come testo visibile.

## 9. Salvataggi

* Percorso: `user://saves/slot_N.sav`, `N` = 0 (autosalvataggio a ogni fine turno) … 3.
* Formato: `FileAccess.open_compressed(..., COMPRESSION_ZSTD)` + `store_var(sim.a_dizionario())`,
  senza oggetti (`store_var` con `full_objects = false`).
* Intestazione nel dizionario: `formato = "brixia-salvataggio"`, `versione = 1`, `n_comuni`, `istat_0`.
  `da_dizionario` rifiuta un salvataggio creato su una mappa diversa (ad esempio dataset di prova contro
  dati ISTAT).
* Dimensione tipica: circa 27 KB a fine campagna.

## 10. Prestazioni (budget e misure)

| Voce | Budget | Misura attuale (PC) |
|---|---|---|
| Turno (5 anni) | < 50 ms PC, < 250 ms mobile | ~10 ms |
| Campagna IA completa (25 turni) | < 2 s | ~0,26 s |
| Salvataggio | < 64 KB | ~27 KB |
| Dati mappa (prova) | < 512 KB | ~113 KB |
| Draw call della mappa | < 10 | 2 (riempimenti + confini) + unità |

## 11. Test

```
python tools/genera_mappa_brescia.py --test
godot --headless --path . --editor --quit          # prima volta: crea la cache delle classi
godot --headless --path . --script res://tools/test_sim_headless.gd
godot --headless --path . --script res://tools/test_scena_headless.gd
godot --headless --path . --quit-after 120
```

* `test_sim_headless.gd` — campagna completa con sola IA; verifica invarianti (proprietari validi,
  eserciti su esagoni validi, popolazione positiva, lealtà in [0, 1]), andata e ritorno del salvataggio.
* `bilancio_headless.gd -- [n_partite] [difficolta]` — non è un test che passa o fallisce: gioca più
  campagne con sola IA e stampa, per fazione, comuni finali, eliminazioni, vittorie e come sono stati
  guadagnati o persi i comuni (indipendenti, conquiste, ribellioni). Da usare a ogni ritocco delle costanti.
* `test_scena_headless.gd` — scena completa: menu, nuova partita, picking, ordini, marcia, pannelli,
  tre turni, salvataggio/caricamento, modalità compatta.

## 12. Versionamento dei formati

`brixia-comuni`, `brixia-hexgrid` e `brixia-salvataggio` hanno un campo `versione`. Un cambiamento
incompatibile alza la versione, crea i file `*V2.gd` corrispondenti e, per i salvataggi, una funzione
di migrazione dalla versione precedente.
