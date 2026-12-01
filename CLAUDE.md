# CLAUDE.md — BRIXIA (Provincia di Brescia)

Gioco strategico e gestionale a turni ambientato nei 205 comuni della Provincia di Brescia.
Turni puri di 5 anni, simulazione interna anno per anno. Godot 4.3+, renderer GL Compatibility.

Documenti di riferimento (leggerli prima di cambiare regole o architettura):
- `docs/Provincia_di_Brescia_Progettazione_v0.5.md` — design del gioco (fonte di verità per le regole)
- `docs/Provincia_di_Brescia_Specifica_Tecnica_v1.md` — architettura, formati dati, ordine di simulazione

## Vincoli non negoziabili

1. **Lean e leggero.** Ogni regola, struttura dati, nodo e asset deve essere il minimo che serve.
   Niente sistemi ridondanti, niente asset pesanti, niente calcoli che non cambiano decisioni del giocatore.
   Preferire array compatti (`PackedFloat32Array`, `PackedInt32Array`, `PackedByteArray`) a dizionari per comune.
2. **Zero monetizzazione.** Nessuna microtransazione, acquisto interno, pubblicità, telemetria o analytics.
3. **100% offline.** Nessuna chiamata di rete, nessun server, nessun login. I salvataggi sono file locali
   (`user://saves/`), compressi ed esportabili a mano.
4. **Tono storico-realistico.** Niente fantasy, soprannaturale, ironia o caricature. Eventi alternativi
   sempre plausibili per epoca e geografia.
5. **Lingua.** Interfaccia e testi in italiano standard. Integrazioni in dialetto bresciano solo mirate
   (titoli, mestieri, istituzioni, toponimi), sempre comprensibili e mai macchiettistiche.
6. **Niente microgestione.** Nessun singolo cittadino, abitazione o appezzamento: la simulazione è
   aggregata per comune, classe sociale o settore.
7. **Simulazione disaccoppiata.** Tutta la logica di gioco vive in classi `RefCounted`
   (`SimEngineV1`, `AiMilitaryDiplomacyV1`) senza dipendenze da nodi, scene o rendering.
   I nodi (`MapDualLayerV1`, `AdaptiveHudV1`, `MapCameraV1`) leggono lo stato e inviano ordini tramite
   `GameControllerV1`. La simulazione deve poter girare headless.
8. **Stesse regole per giocatore e IA.** L'IA usa le stesse API d'ordine del giocatore, nessun bonus nascosto.
   La difficoltà cambia la qualità delle decisioni, non le risorse.
9. **Determinismo.** Tutta la casualità passa dal `RandomNumberGenerator` della simulazione, con seed salvato.
10. **Multipiattaforma.** PC principale; smartphone e tablet supportati. Ogni controllo deve funzionare
    con il tocco (bersagli di almeno 44 px in modalità compatta). L'input della mappa passa dagli eventi
    touch (`emulate_touch_from_mouse=true`), così mouse e dita seguono lo stesso percorso.
11. **Accessibilità WCAG 2.2 AA.** Testo >= 4,5:1, controlli >= 3:1, focus sempre visibile, tutto usabile
    da tastiera (Esc esce sempre), testo ingrandibile fino al 200%, mai informazioni affidate al solo
    colore. Nuovi controlli usano il tema di `AdaptiveHudV1`; colori di fazione come testo via `_leggibile()`.

## Struttura

```
project.godot              configurazione Godot (gl_compatibility, low processor mode)
scenes/Main.tscn           scena principale: un solo nodo con BuildMainSceneV1.gd
scripts/
  BuildMainSceneV1.gd      costruisce l'albero dei nodi a runtime
  GameControllerV1.gd      orchestrazione: input, ordini, fine turno, salvataggi
  SimEngineV1.gd           simulazione (RefCounted): economia, lealtà, militare, diplomazia, nebbia
  AiMilitaryDiplomacyV1.gd IA (RefCounted): pianificazione e valutazione proposte
  MapDualLayerV1.gd        mappa duale: poligoni comunali + griglia esagonale + unità
  MapCameraV1.gd           camera 2D: pan, zoom, pinch, tocco
  AdaptiveHudV1.gd         interfaccia adattiva desktop / tablet / smartphone
data/map/                  dati cartografici generati (JSON compatti)
tools/genera_mappa_brescia.py  pipeline ISTAT -> JSON (con fallback di test)
tools/test_sim_headless.gd     test headless della simulazione
tools/test_scena_headless.gd   test headless d'integrazione della scena
tools/bilancio_headless.gd     misura del bilanciamento su più campagne solo IA
tools/stress_hud_v1.gd         screenshot dell'HUD con dati sfavorevoli (non headless)
dati_grezzi/               shapefile ISTAT e CSV sorgente (ignorati da git)
docs/                      progettazione e specifica tecnica
```

## Convenzioni di codice

- GDScript 4 tipizzato (`var x: int`, `func f(a: int) -> void`). Tab per l'indentazione.
- Nomi di dominio in italiano (`comune`, `fazione`, `esercito`, `lealta`), API Godot invariate.
- Suffisso `V1` sui file finché il formato dati è `v1`; un cambio di formato incompatibile crea `V2`.
- Nessun asset grafico pesante: la mappa è disegnata con `_draw()` e ridisegnata solo quando cambia.
- Un nuovo sistema entra solo se è nel perimetro v1 della progettazione v0.5 (§13), oppure dopo aver
  aggiornato prima il documento.

## Verifica

```
python tools/genera_mappa_brescia.py --test
godot --headless --path . --editor --quit          # prima volta: cache delle classi globali
godot --headless --path . --script res://tools/test_sim_headless.gd
godot --headless --path . --script res://tools/test_scena_headless.gd
godot --headless --path . --quit-after 120
```

Un test vale solo se l'output **non contiene `SCRIPT ERROR`**: in GDScript un errore a runtime salta la riga
e la simulazione prosegue, quindi "ESITO TEST: OK" da solo non basta.
