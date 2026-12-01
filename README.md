# BRIXIA — Provincia di Brescia

BRIXIA è un gioco strategico e gestionale a turni ambientato nei 205 comuni della Provincia di Brescia.
Ogni turno dura cinque anni, simulati anno per anno. Il gioco è fatto con Godot 4 (renderer GL
Compatibility), funziona al 100% offline, non contiene microtransazioni né pubblicità e gira su PC,
tablet e smartphone.

Lo scenario della v1 è l'**Età dei Comuni (1167–1292)**: 25 turni e sette comunità, una per
macro-area. Le comunità competono per aggregare i comuni indipendenti con la diplomazia, le
annessioni e la guerra.

## Avvio

1. Installa [Godot 4.3+](https://godotengine.org/download) (versione standard, non .NET).
2. Apri `project.godot` e premi F5, oppure da terminale:
   ```
   godot --path .
   ```

Il repository contiene già un **dataset cartografico di prova** (`data/map/`), così il progetto parte
subito. È sintetico: località "di prova" e laghi schematici. Il menu iniziale lo segnala.

## Dati reali ISTAT

1. Scarica i confini comunali ISTAT (shapefile generalizzati) e mettili in `dati_grezzi/`.
2. Facoltativo: aggiungi `dati_grezzi/comuni_attributi.csv` con le colonne
   `PRO_COM_T;NOME;ZONA_ALT;ALTITUDINE;POP;MACRO;RISORSE`. I valori mancanti vengono stimati e marcati come tali.
   Controllalo con `python tools/genera_mappa_brescia.py --verifica-csv`: con lo shapefile presente confronta
   anche codici e nomi ISTAT.
3. Rigenera i dati:
   ```
   pip install pyshp
   python tools/genera_mappa_brescia.py
   ```
La cartella `dati_grezzi/` è esclusa da git.

## Comandi

| Azione | PC | Touch |
|---|---|---|
| Spostare la mappa | trascina, WASD o frecce | trascina con un dito |
| Zoom | rotellina, `+` / `-` | pinch |
| Selezionare | clic | tocco |

## Test

```
python tools/genera_mappa_brescia.py --test
godot --headless --path . --editor --quit
godot --headless --path . --script res://tools/test_sim_headless.gd
godot --headless --path . --script res://tools/test_scena_headless.gd
```

## Documentazione

- [Progettazione v0.5](docs/Provincia_di_Brescia_Progettazione_v0.5.md): regole e perimetro della v1.
- [Specifica tecnica v1](docs/Provincia_di_Brescia_Specifica_Tecnica_v1.md): architettura, formati e ordine di simulazione.
- [Ricerca storica 1167–1292](docs/ricerca/Storia_1167_1292.md): casate, eventi e forme di governo (bozza da verificare).
- [CLAUDE.md](CLAUDE.md): vincoli di progetto e convenzioni di codice.
