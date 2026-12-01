# Provincia di Brescia

## Documento di progettazione del gioco — versione 0.5.3

**Stato:** progettazione consolidata. Le contraddizioni della v0.4 sono risolte e il perimetro v1 è implementato in prima stesura.
**Ultimo aggiornamento:** 1 dicembre 2026
**Sostituisce:** `Provincia_di_Brescia_Progettazione_v0.4.md`, conservata in `docs/` come storico.
**Documento collegato:** `Provincia_di_Brescia_Specifica_Tecnica_v1.md`, che descrive architettura, formati dei dati e ordine di simulazione.

> La v0.5 non cambia la visione della v0.4: la rende verificabile. Ogni sistema ha ora un **livello**
> su una scala unica (§0.2) e appartiene esplicitamente alla **v1** o a un'iterazione successiva. Le
> regole della v1 sono descritte con le formule che il motore usa davvero. Se documento e codice non
> coincidono, vale il documento: si corregge il codice, oppure si aggiorna prima il documento con una
> nuova versione.

---

# 0. Cosa cambia rispetto alla v0.4

## 0.1 Contraddizioni risolte

| # | Problema nella v0.4 | Decisione v0.5 |
|---|---|---|
| 1 | La finanza è un "sistema completo" in §7, ma in §13.2 la "finanza avanzata" è rimandata. | **v1:** un tesoro per fazione, bilancio di entrate e spese, e un deficit che ha conseguenze (diserzioni, malcontento). **v1.2+:** debito, interessi, moneta, banche. |
| 2 | Le scale di dettaglio non sono coerenti: "livello 1/2/3", "livello 3 leggero", "sistema completo", "essenziale". | Una scala unica a quattro gradi (§0.2), applicata a ogni sistema nella tabella del §13. |
| 3 | Le dinastie sono un "sistema approfondito" in §9, ma gli alberi genealogici sono rimandati in §13.2. | **v1:** un governante con 4 tratti ed età; successione elettiva, a volte contestata. **v1.2+:** casate, eredi, matrimoni, pretese. |
| 4 | I turni sono di 5 anni senza possibilità di intervenire, ma movimenti e battaglie richiedono tempo. | Gli ordini militari sono **obiettivi**. Il motore li esegue anno per anno (14 punti movimento l'anno) e risolve da solo battaglie, assedi e ritirate. Il giocatore non interviene durante il quinquennio. |
| 5 | La partenza ha 205 comuni indipendenti, ma l'IA ragiona per fazioni: troppi attori per un'IA leggera. | **IA a due livelli.** Le fazioni pianificano (IA completa). I comuni indipendenti si limitano a reagire: guarnigione, accettano o rifiutano le annessioni pacifiche, si ribellano. |
| 6 | Lo scenario v1 è solo indicato: "es. epoca medievale/comunale o campagna ridotta". | Lo scenario v1 è fissato: **"Età dei Comuni" 1167–1292**, 25 turni (§5.2). |
| 7 | "Dati reali" senza una regola per i dati mancanti. | La regola dei **dati stimati** (§3.5): ogni valore stimato è marcato e si sostituisce senza toccare il codice. |
| 8 | Il dialetto bresciano è richiesto, ma non c'è un processo di verifica. | Un glossario dialettale separato, da **validare** con una fonte locale prima di usarlo nei testi (§2.2). |
| 9 | Il punteggio di vittoria ha sette componenti, quasi tutte assenti in v1. | Una formula v1 esplicita, fatta solo di componenti simulate (§5.4). Le altre entrano insieme ai loro sistemi. |
| 10 | "Nessun bonus nascosto", ma non è detto cosa cambi la difficoltà. | La difficoltà cambia **solo** la qualità delle decisioni dell'IA (§12.1). |

## 0.2 Scala unica dei livelli di dettaglio

| Livello | Significato | Esempio |
|---|---|---|
| **L0 — assente** | Il sistema non esiste in quella versione. | Il navale in v1. |
| **L1 — indicatore** | Un numero aggregato che modifica altri sistemi, senza decisioni dedicate. | L'efficienza amministrativa. |
| **L2 — essenziale** | Poche variabili per comune o fazione, e una o due leve per il giocatore. | Il fisco v1: un'aliquota unica. |
| **L3 — approfondito** | Più variabili, sottosistemi e decisioni dedicate, sempre in forma aggregata. | L'agricoltura per colture (v1.2+). |

Nessun sistema scende mai sotto il comune, la classe sociale o il settore: anche il livello L3 resta aggregato.

## 0.3 Revisione 0.5.1 — bilanciamento delle comunità di montagna
Misura su 16 campagne con sola IA (difficoltà "difficile", dataset di prova; `tools/bilancio_headless.gd`).

| Comuni a fine partita (media) | v0.5 | v0.5.1 |
|---|---|---|
| Comunità di Val Trompia | 10,3 (minimo 2) | 16,1 |
| Comunità di Valle Camonica | 1,0 (sempre ridotta alla capitale) | 11,9 (minimo 6) |
| Comuni di montagna persi per ribellione | 15,8 per partita | 0,1 |

Causa: le comunità di montagna incassavano 1–2 lire l'anno ma mantenevano lo stesso esercito iniziale
delle altre (300 uomini, 6 lire l'anno). Andavano in bancarotta e l'IA alzava le tasse: la lealtà
crollava e i comuni si ribellavano. Correzioni, uguali per tutte le fazioni:
1. **Rendita di miniere, cave e boschi** (§6.2): ferro, marmo e legname producono anche con pochi abitanti.
2. **Esercito iniziale proporzionato al territorio** (§3.2).
3. **Costo delle annessioni proporzionato alla taglia del comune** (§4.4): i villaggi costano meno, le borgate di più.
4. **IA fiscale** (§12.1): non alza le tasse a un territorio scontento e, in pace e quasi in bancarotta, congeda le truppe che non può pagare.

## 0.4 Revisione 0.5.2 — mappa reale e ottava comunità
Con i confini ISTAT reali la macro-area del Garda comprendeva anche tutta la Val Sabbia e il lago
d'Idro (Bagolino, Anfo, Vestone), mentre alcuni comuni della Val Sabbia (Odolo, Preseglie, Agnosine)
finivano in Val Trompia. Si aggiunge l'ottava macro-area, **Val Sabbia** (indice 7), con i 25 comuni
della Comunità Montana di Valle Sabbia. Gli indici 0–6 non cambiano. La Riviera del Garda passa da 43
a 26 comuni, la Val Trompia da 23 a 15. La bassa Val Trompia (Bovezzo, Collebeato, Concesio, Nave)
passa dal Comune di Brescia alla Val Trompia: Brescia parte con 10 comuni, la Val Trompia con 19.
Caino resta in Val Trompia pur stando nella valle del Garza, per continuità con Nave.

Il Comune di Brescia si riduce alla sola città: i nove comuni della cintura passano alla zona che
prevale tra i loro vicini. Borgosatollo, Castel Mella, Castenedolo, Flero e San Zeno Naviglio vanno
alla Bassa, Mazzano e Rezzato al Garda, Roncadelle alla Franciacorta, Botticino alla Val Sabbia (a
pari merito con Garda e Val Trompia; la Val Sabbia è la zona più piccola e confina con Serle). Zone:
Bassa 61 comuni, Valle Camonica 40, Garda 28, Val Sabbia 26, Franciacorta 22, Val Trompia 19,
Sebino 8, Brescia 1. Su 32 campagne con sola IA Brescia passa da 24 vittorie a 12; la Bassa ne vince 18.
Poi la Bassa cede Calcinato e Castenedolo al Garda, Travagliato, Chiari e Pontoglio alla Franciacorta.
Zone: Bassa 56, Valle Camonica 40, Garda 30, Val Sabbia 26, Franciacorta 25, Val Trompia 19, Sebino 8,
Brescia 1. Su 32 campagne la Bassa ne vince 20 e Brescia 11: spostare comuni di confine non basta.

## 0.5 Revisione 0.5.3 — laghi, isole e fiumi
Nei confini ISTAT le acque dei laghi sono divise tra i comuni rivieraschi e le isole non sono separate
(Manerba risultava di 36,6 km², quasi tutti d'acqua). Laghi, isole e fiumi arrivano ora da
OpenStreetMap (§3.3) e diventano regole: laghi navigabili, fiumi come ostacolo militare, approdi come
via commerciale (§6.2, §10.3). La superficie di ogni comune è la sola terra emersa.

---

# 1. Visione del progetto e approccio lean

La visione resta quella della v0.4. È un gioco strategico e gestionale sull'intera provincia di
Brescia, dall'antichità al 2026; l'arco completo arriva nelle iterazioni successive. Il giocatore
guida un'entità politica che nasce da un comune o da una comunità di valle e può diventare lega,
federazione o Stato.

## 1.1 Principio guida: lean, ottimizzazione, leggerezza
Resta un requisito assoluto e si traduce in regole verificabili:
* un sistema entra in una versione solo se cambia una decisione del giocatore o dell'IA;
* lo stato di gioco sta in array compatti indicizzati per comune, non in un oggetto per comune;
* un turno (5 anni simulati, 8 fazioni, 205 comuni) costa **meno di 50 ms** su PC e meno di 250 ms su
  uno smartphone di fascia media. Oggi su PC costa circa 10 ms;
* un salvataggio pesa meno di 64 KB; oggi circa 27 KB compressi;
* nessuna texture è obbligatoria: la mappa si disegna dalla geometria.

## 1.2 Pilastri del gameplay
Restano quelli della v0.4: strategia territoriale, economia e demografia aggregate, evoluzione
politica, diplomazia e guerra, sviluppo, storia alternativa. *Europa Universalis* e *Civilization*
sono riferimenti di qualità e leggibilità, non modelli da copiare: nomi, regole e interfaccia sono
propri.

---

# 2. Tono, lingua, piattaforma ed esclusioni

## 2.1 Tono
Storico e realistico. Gli eventi alternativi sono plausibili per epoca e geografia: grandine, piene,
frane, pestilenze, fiere, successioni contestate. Nessun elemento comico o caricaturale.

## 2.2 Lingua e dialetto
* I testi sono in italiano standard.
* Il dialetto bresciano compare solo in **titoli, mestieri, istituzioni e toponimi tradizionali**. Alla
  prima occorrenza è sempre affiancato dalla forma italiana.
* **Regola di validazione:** i termini dialettali vivono in un glossario separato,
  `data/testi/glossario_dialetto_v1.json` (da creare). Ogni termine ha `validato: false` finché una
  fonte locale non lo conferma: un dizionario bresciano pubblicato o un parlante esperto. Il codice usa
  solo i termini con `validato: true`. In v1 il glossario è vuoto e tutti i testi sono in italiano
  standard.

## 2.3 Piattaforma e offline
Il PC è la piattaforma principale; smartphone e tablet sono supportati con la stessa build.
* Motore: **Godot 4.3+** con renderer **GL Compatibility** (OpenGL 3.3, ES 3.0, WebGL 2).
* Input unificato: mouse e tocco seguono lo stesso percorso, perché il mouse emula gli eventi touch.
* L'interfaccia si misura in punti logici (1 punto = 1 px a 96 dpi su PC, 1 dp su telefono e tablet), così
  testo e bersagli hanno la stessa misura fisica su ogni schermo.
* La modalità compatta si attiva da sola sotto i 900 punti di larghezza o con lo schermo in verticale; i
  controlli hanno bersagli di almeno 48 punti, distanziati di 8, e i comandi della barra passano nel
  menu «Comandi». Le azioni che non si annullano chiedono conferma.
* Accessibilità: l'interfaccia segue le WCAG 2.2 livello AA per quanto applicabili a un gioco (contrasti,
  focus visibile, uso completo da tastiera, testo ingrandibile fino al 200%, avvisi senza fretta).
  Dettagli nella specifica tecnica, §8.1.
* `low_processor_mode`: lo schermo si ridisegna solo quando qualcosa cambia, per risparmiare batteria.
* Il gioco è 100% offline. I salvataggi sono locali e compressi, in `user://saves/`, e si copiano a mano
  tra dispositivi.

## 2.4 Esclusioni
Invariate rispetto alla v0.4: niente microtransazioni, acquisti interni, pubblicità, telemetria o
server; niente elementi fantasy; niente microgestione di individui o appezzamenti; niente sistemi
ridondanti.

---

# 3. Scala territoriale e mappa

## 3.1 Territorio
La mappa comprende i **205 comuni** della provincia, con i confini ISTAT correnti, fissi per tutta la
partita. I comuni sono raggruppati in otto macro-aree. Quest'ordine è canonico e vale anche per gli
indici nei dati:

| Indice | Macro-area |
|---|---|
| 0 | Franciacorta |
| 1 | Val Trompia |
| 2 | Garda |
| 3 | Valle Camonica |
| 4 | Bassa Bresciana |
| 5 | Città di Brescia |
| 6 | Sebino con Monte Isola |
| 7 | Val Sabbia |

L'appartenenza di un comune a una macro-area è un **dato**, non codice. Arriva dal CSV degli attributi
(§3.5); se manca, la pipeline la stima dalla geografia e la marca come stimata.

## 3.2 Partenze
* **Campagna antica (v1.2+):** 205 comuni indipendenti; il giocatore sceglie il comune-nucleo.
* **Scenario v1 "Età dei Comuni":** otto comunità già costituite, una per macro-area. La capitale di
  ognuna è il comune più popoloso della sua macro-area. **Tutti gli altri comuni sono indipendenti**: si
  aggregano per annessione pacifica o per conquista.
* L'**esercito iniziale** di ogni comunità vale 0,06 uomini per abitante del territorio iniziale,
  tra 120 e 300 uomini. Il Comune di Brescia parte con 600.

## 3.3 Mappa duale
* **Strato politico:** i poligoni comunali, semplificati con Douglas-Peucker (tolleranza 150 m). Servono
  per confini, colori, selezione e livelli tematici.
* **Strato tattico:** una griglia esagonale *pointy-top* con lato di 1,2 km, circa 1.270 esagoni di cui
  circa 60 di lago. Ogni comune ha almeno un esagono. Gli esagoni servono per il movimento (A*), la
  posizione degli eserciti, le battaglie e il terreno.
* **Acque (dati reali):** laghi, isole e fiumi vengono da OpenStreetMap (© OpenStreetMap contributors,
  licenza ODbL), ritagliati sulla provincia. Entrano i laghi naturali di almeno 0,5 km² (Garda, Iseo,
  Idro) con le loro isole, e i fiumi con almeno 8 km nella provincia (Oglio, Mella, Chiese, Caffaro,
  Strone…). I bacini delle dighe del Novecento (Valvestino, Arno e gli altri serbatoi) restano fuori:
  nel 1167 non esistevano. Le isole veronesi del Garda (Olivo, Sogno, Trimelone) sono fuori provincia.
  * Un esagono il cui centro cade nel lago è **acqua**: non appartiene a nessun comune.
  * La superficie di un comune è la terra emersa: le acque non contano per capacità e popolazione.
  * Un lato d'esagono attraversato da un fiume è un **lato di fiume**.
  * Un comune è un **approdo** se si affaccia su un lago o se è attraversato da un fiume navigabile
    (in v1 l'Oglio a valle del lago d'Iseo; l'alto Oglio camuno è un torrente).
* La geografia fisica è quella moderna anche nelle epoche antiche.

## 3.4 Livelli cartografici
v1: **politico, economico, popolazione, geografico**, più la griglia esagonale, attivabile a parte.
v1.1+: militare, infrastrutture, culturale, ambientale.

## 3.5 Regola dei dati reali e stimati
1. La fonte primaria sono i confini ISTAT: gli shapefile comunali filtrati con `COD_PROV = 17`.
2. Gli attributi (zona altimetrica, altitudine, popolazione, macro-area, risorse) vengono da un CSV
   locale, `dati_grezzi/comuni_attributi.csv`, con chiave `PRO_COM_T`.
3. La pipeline **stima** ogni valore mancante: la macro-area per prossimità, la morfologia per
   latitudine, la popolazione da area e morfologia. Il comune riceve un campo `stima` con l'elenco dei
   campi stimati. L'interfaccia scrive "dato stimato" nella scheda del comune.
4. **Popolazione d'epoca:** il gioco riduce al 15% la popolazione del dataset, che è moderna, e la
   limita alla capacità agricola del territorio (§8). Negli scenari successivi il fattore è un parametro
   dello scenario.
5. Senza dati ISTAT, la pipeline produce un **dataset di prova** sintetico: 205 località con nomi "di
   prova" e i laghi d'Iseo e di Garda in forma schematica, marcato `fallback_test: true`. Il menu
   iniziale lo segnala. Serve solo per sviluppo e test.

---

# 4. Fazioni, comuni e autonomia

## 4.1 Stati del comune (v1, L2)
| Stato | Condizione |
|---|---|
| **leale** | lealtà ≥ 0,55 |
| **insoddisfatto** | 0,30 ≤ lealtà < 0,55 |
| **ribelle** | lealtà < 0,30 |
| **annesso** | annesso da meno di 10 anni (e non ribelle) |
| **autonomo** | comune indipendente, senza proprietario |

## 4.2 Lealtà
Ogni anno la lealtà copre il 30% della distanza verso un **obiettivo**:

```
obiettivo = 0,78
          − 0,9 × max(0, aliquota − 0,10)          pressione fiscale
          − 0,006 × distanza dalla capitale (km)
          − 0,12 se il comune è in un'altra macro-area
          + 0,04 × livello strada
          + 0,02 × (amministrazione del governante − 5)
          − 0,15 se annesso da meno di 10 anni
          + 0,20 se è la capitale
          + 0,08 se presidiato da un esercito proprio
```

Fame, tesoro negativo, pestilenze e successioni contestate abbassano la lealtà direttamente.

## 4.3 Secessione
Un comune che resta **ribelle per 2 anni di fila**, non è la capitale e **non è presidiato** torna
indipendente, con lealtà 0,6 e guarnigione piena. Se una fazione perde la capitale, la capitale passa
al suo comune più popoloso. Una fazione senza comuni è eliminata.

## 4.4 Annessioni
* **Pacifica:** possibile solo per i comuni indipendenti confinanti. Costa `10 + popolazione/50` lire,
  che si pagano anche se il comune rifiuta. La probabilità è
  `0,15 + 0,03 × diplomazia del governante + 0,005 × prestigio − 0,006 × distanza − pop/20.000`,
  con +0,15 se il comune è nella stessa macro-area della capitale, limitata tra 0,02 e 0,85.
* **Militare:** per assedio (§10.3).

---

# 5. Modalità, durata e vittoria

## 5.1 Modalità
v1: **solo lo scenario "Età dei Comuni"**. v1.1+: altri scenari storici, sandbox, sfide.
v1.2+: la grande campagna dall'antichità al 2026.

## 5.2 Tempo
Turni puri di **5 anni**, simulati anno per anno nell'ordine fissato nella Specifica Tecnica (§4).
Lo scenario v1 va dal **1167** (Lega Lombarda) al **1292**: **25 turni**. A fine partita la cronaca si
chiude e vince la fazione con il punteggio più alto.

## 5.3 Eventi del quinquennio (v1, L2)
Gli eventi si estraggono ogni anno dal generatore casuale della simulazione, che è deterministico e ha
il seed salvato:

| Evento | Probabilità per anno | Effetto |
|---|---|---|
| Grandine e piogge su una macro-area | 25% | raccolto −30% l'anno dopo (montagna esclusa) |
| Pestilenza in un comune e nei confinanti | 12% | popolazione da −4% a −10%, lealtà −0,05 |
| Piena di fiume (pianura) o frana (montagna) | 15% | ricchezza −30% o −15%; in pianura anche raccolto −40% |
| Fiera in un comune con mercato | 20% | ricchezza +20 per livello di mercato |
| Morte del governante | cresce con l'età | successione, contestata nel 25% dei casi |

## 5.4 Punteggio e vittoria (v1)

```
punteggio = 0,5 × produzione + abitanti/1000
          + 100 × lealtà media + 5 × livelli di opere + prestigio
```

Il numero di comuni non conta da solo: un comune pesa per quanto produce, per i suoi abitanti e per
la sua lealtà. Così annettere molti comuni piccoli e poveri non vale più che governarne bene pochi.

Il prestigio cresce con le battaglie vinte e le annessioni. Una fazione perde quando perde tutti i
comuni. Cultura, innovazione, infrastrutture e sostenibilità, previste dalla v0.4, entrano nel
punteggio quando entrano nel gioco i rispettivi sistemi.

---

# 6. Economia, risorse e mercati

## 6.1 Struttura (v1, L2)
Per ogni comune: popolazione, produzione annua, saldo del cibo, ricchezza privata accumulata.
Per ogni fazione: un tesoro unico. In v1 i comuni non hanno un bilancio separato; arriva in v1.1.

## 6.2 Produzione e cibo
```
produzione = ((pop/1000) × base_terreno + rendita) × moltiplicatore
base_terreno: pianura 5, collina 8, montagna 6
rendita = (ferro 4 + marmo 3 + legname 2 + vino 2 + olio 2, per le risorse presenti) × min(1, pop/150)
moltiplicatore = (1 + 0,15 × mercato + 0,05 × strada + 0,05 × approdo + 0,04 × n. risorse speciali)
               × (efficienza amministrativa + bonus commercio)   [solo comuni di una fazione]
               × 0,5 se sotto assedio
cibo = (pop/1000) × (pianura 1,4 | collina 1,0 | montagna 0,7, +0,15 con cereali, bestiame o pesce)
       × (1 − malus raccolto);   consumo = pop/1000
```
Il cibo si compensa dentro la fazione. Il deficit che resta si compra al **prezzo provinciale del
cibo**: 8 lire × domanda/offerta, tra 0,5× e 3×. Paga prima il tesoro, poi la ricchezza del comune;
se non bastano, c'è fame, con crescita negativa e lealtà in calo.

**Cibo e denaro sono due cose diverse.** La pianura produce molto cibo e poco denaro; colline e
montagne producono denaro con le loro risorse (vigne, oliveti, miniere, cave, boschi). Il cibo in più
non è ricchezza finché non si vende: il surplus netto della fazione va al mercato provinciale al prezzo
del cibo, ma se ne vende solo una quota, 15% senza patti e +10% per ogni patto commerciale, fino al 60%.
Il ricavo entra nel tesoro senza passare dal fisco. Una pianura chiusa resta sazia ma povera; una
pianura che commercia diventa ricca.

## 6.3 Risorse speciali (v1, L1)
Nove risorse, codificate come bitmask per comune: cereali, bestiame, vino, olio, pesce, legname,
ferro, marmo, idroelettrico. L'idroelettrico resta inattivo fino all'età industriale. In v1 ogni
risorsa aggiunge il 4% alla produzione, e cereali, bestiame e pesce migliorano anche il cibo. Ferro,
marmo, legname, vino e olio danno in più una **rendita** fissa di miniere, cave, boschi, vigne e oliveti (§6.2), che non dipende dal
numero di abitanti: è ciò che regge l'economia delle valli. Filiere e
qualità dei giacimenti arrivano in v1.2+.

## 6.4 Costruzioni (v1, L2)
Tre opere, con livelli da 0 a 3. Il costo è base × (livello + 1):

| Opera | Costo base | Effetto per livello |
|---|---|---|
| Mercato | 60 | +15% produzione, +10% capacità demografica |
| Mura | 80 | +25% difesa in battaglia, +50% resistenza all'assedio |
| Strada | 40 | +5% produzione, +0,04 lealtà, movimento più rapido |

## 6.5 Mercati e commercio (v1, L1)
C'è un solo mercato provinciale, quello del cibo. I patti commerciali tra fazioni danno +4% di
produzione per partner, fino a +15%, e alzano la quota di surplus di cibo che la fazione riesce a
vendere (§6.2). Dazi, embarghi e rotte arrivano in v1.1, i settori produttivi in
v1.2.

---

# 7. Fisco, bilanci e finanza

* **Fisco (v1, L2):** un'aliquota per fazione, tra 2% e 40%, applicata alla produzione. Il gettito è
  moltiplicato per l'efficienza amministrativa. Sopra il 10% l'aliquota pesa sulla lealtà (§4.2). I
  comuni indipendenti si tassano all'8%.
* **Spese (v1):** mantenimento degli eserciti (0,02 lire per uomo l'anno), tributi, acquisti di cibo,
  opere, reclutamento (0,1 lire per uomo).
* **Deficit (v1):** con il tesoro negativo, ogni anno gli eserciti perdono il 10% degli uomini e parte
  del morale, e tutti i comuni perdono 0,03 di lealtà.
* **Amministrazione (v1, L1):** efficienza = 0,6 + 0,04 × capacità amministrativa del governante.
* **Finanza (v1.2+, L3):** debito, interessi, prestiti, moneta, banche e crisi, come nel §7 della v0.4.

---

# 8. Popolazione e società

* **Demografia (v1, L2):** crescita logistica dello 0,6% l'anno verso la capacità del territorio:
  pianura 70, collina 55, montagna 15 abitanti per km², +10% per livello di mercato. Le città sopra i
  15.000 abitanti superano la capacità agricola grazie ai mercati. La guerra toglie lo 0,2% l'anno, la
  fame fino al 5%.
* **Classi sociali, lavoro, migrazioni, abitazioni:** le classi in v1.1 (L2), le abitazioni in v1.2+
  (L3).
* **Governo e istituzioni (v1, L1):** una forma unica, la comunità consolare con consiglio elettivo.
  Forme evolutive e cambi di regime arrivano in v1.1+.

---

# 9. Personaggi, governanti e dinastie

* **Governante (v1, L2):** nome e casata, generati da un elenco di famiglie storiche bresciane; età; i
  quattro tratti confermati, da 0 a 10: **ambizione, diplomazia, aggressività, amministrazione**.
  L'amministrazione agisce su efficienza e lealtà, la diplomazia sulle annessioni, aggressività e
  ambizione sulle decisioni dell'IA.
* **Successione (v1, L2):** elettiva, decisa dal consiglio comunale; contestata nel 25% dei casi, con
  lealtà −0,08.
* **Personaggi storici e dinastie (v1.2+, L3):** alberi genealogici, eredi, matrimoni, pretese.

---

# 10. Diplomazia, intelligence e militare

## 10.1 Diplomazia (v1, L2)
Tra le fazioni ci sono quattro stati: **pace, guerra, alleanza, federazione**. Si aggiungono i patti
commerciali e i tributi annui.

| Proposta | Ammessa quando | Effetto |
|---|---|---|
| Pace | in guerra | pace e tregua di 10 anni |
| Alleanza | in pace | alleanza; dichiarare guerra a un alleato è tradimento |
| Commercio | non in guerra e senza patto | patto commerciale |
| Tributo | non in guerra e senza tributo | il destinatario versa ogni anno il 15% delle sue entrate |
| Federazione | tra alleati | federazione (guerra vietata) e commercio |

**Stesse regole per tutti.** Le proposte rivolte al giocatore arrivano nel resoconto, e lui le accetta
o le rifiuta. Quelle del giocatore all'IA sono valutate con la stessa funzione che l'IA usa tra
fazioni: relazioni, fiducia, rapporto di forza, tratti del governante, stanchezza di guerra.
**Memoria diplomatica:** due matrici. Le *relazioni* vanno da −100 a 100 e ogni anno perdono il 3%
verso lo zero. La *fiducia* crolla con tradimenti e dichiarazioni di guerra e ogni anno perde l'1%.

## 10.2 Nebbia di guerra (v1, L2)
La nebbia è simmetrica. Per ogni fazione, ogni comune è ignoto, noto o visibile. Sono visibili i
comuni propri e degli alleati, i loro confinanti e i comuni attorno ai propri eserciti (e a quelli
alleati). I comuni dei partner commerciali diventano noti. Un comune già visto resta noto, con
l'ultima informazione raccolta. Gli eserciti nemici si vedono solo negli esagoni visibili. Lo
spionaggio arriva in v1.1 (L2, senza assassinii né sabotaggi).

## 10.3 Militare (v1, L2)
* **Eserciti:** uomini (forza) e morale, reclutati in un comune proprio. Un ordine è un obiettivo: un
  esagono da raggiungere.
* **Movimento:** percorso A* sugli esagoni, con 14 punti l'anno. Costi: pianura 1, collina 2, montagna 3;
  le strade riducono il costo. Attraversare un lato di fiume costa 1 punto in più. Il lago si naviga
  in barca a costo 1, ma un esercito che chiude l'anno sull'acqua non è rifornito. Non si transita nei
  territori di fazioni neutrali.
* **Sponde opposte:** due comuni che si affacciano sullo stesso esagono di lago sono confinanti, per
  annessioni e rifornimenti. Così Monte Isola confina con le rive del Sebino.
* **Battaglie automatiche:** contano forza × morale × un fattore casuale tra 0,85 e 1,15. Chi difende
  il proprio comune riceve il bonus del terreno (collina ×1,2, montagna ×1,5), ×1,2 se l'esagono è
  lungo un fiume, e quello delle mura. Lo
  sconfitto perde morale e si ritira verso il proprio comune più vicino.
* **Rifornimenti:** un esercito è rifornito in un comune proprio o in un comune confinante con un
  comune proprio. Altrimenti ogni anno perde l'8% degli uomini e parte del morale.
* **Assedio:** un esercito in un comune nemico senza difensori accumula ogni anno un progresso pari a
  `forza × morale / (guarnigione × (1 + 0,5 × mura) × difesa del terreno × 6)`. Quando il progresso
  arriva a 1, il comune è annesso. Se l'esercito se ne va, l'assedio si azzera.
* **Navale:** in v1 solo il trasporto in barca sui laghi; flotte e battaglie sull'acqua in v1.2+. **Fortezze dedicate:** v1.1.

---

# 11. Infrastrutture, società, cultura e diritto

In v1 le uniche opere sono strade, mura e mercati (§6.4). Istruzione, sanità (oltre alle pestilenze),
ambiente, turismo, religione, cultura, comunicazioni e diritto arrivano in v1.1+, secondo la tabella
del §13.

---

# 12. IA, cronaca, interfaccia e salvataggi

## 12.1 IA (v1)
* **Livello fazione:** a ogni turno l'IA usa le **stesse API d'ordine** del giocatore, in quest'ordine:
  fisco, diplomazia, opere, annessioni pacifiche, militare.
* **Fisco e truppe:** l'IA alza l'aliquota solo se la lealtà media è almeno 0,55. In pace, se il
  tesoro non copre due turni di deficit, congeda gli uomini che le entrate non pagano, lasciandone
  almeno 130 sotto le armi.
* **Livello comune:** i comuni indipendenti non pianificano. Reagiscono con la guarnigione, accettando
  o rifiutando le annessioni, ribellandosi.
* **Difficoltà** (facile, normale, difficile, esperto). Cambia due cose soltanto:
  * la **probabilità di scelta subottimale**: 35%, 20%, 10%, 3%. Vale per le dichiarazioni di guerra e
    la scelta dei bersagli, e aggiunge un rumore proporzionale alla valutazione delle proposte;
  * l'**orizzonte**, cioè quanti bersagli valuta ogni esercito: 3, 6, 12, 24.

  Mai risorse, produzione o visibilità in più.

## 12.2 Cronaca (v1, L2)
Un registro compatto degli eventi: anno, testo, fazioni coinvolte, comune, tipo. Ogni fazione vede
solo le voci che la riguardano, quelle sui comuni che conosce e quelle generali. Oltre le 4.000 voci
si conservano le ultime 3.000. L'enciclopedia completa arriva in v1.2+.

## 12.3 Interfaccia (v1)
* **Desktop:**
  * una barra superiore con anno, tesoro, bilancio, livelli e pannelli;
  * la mappa al centro;
  * una scheda laterale per il comune o l'esercito selezionato;
  * finestre modali per governo, diplomazia, cronaca, salvataggi e resoconto.
* **Compatta** (smartphone, schermo verticale o larghezza sotto i 900 px): la barra va su due righe, la
  scheda passa in basso (a destra con il telefono in orizzontale), i controlli sono di 48 px e il
  testo di 18 px; i margini rispettano l'area sicura dello schermo.
* **Mappa:** si sposta trascinando, si ingrandisce con pinch o rotellina, si seleziona toccando. Le
  etichette si adattano allo zoom. Da tastiera: frecce o WASD per spostarsi, `+`/`-` per lo zoom,
  Invio per scegliere ciò che sta sotto il mirino al centro dello schermo, Esc per annullare.

## 12.4 Salvataggi (v1, L2)
Lo slot 0 è l'autosalvataggio a ogni fine turno; gli slot da 1 a 3 sono manuali. I file sono compressi
con ZSTD e pesano circa 27 KB. Ogni file contiene il seed e lo stato del generatore casuale: chi
ricarica e rigioca gli stessi ordini ottiene lo stesso risultato.

---

# 13. Perimetro della v1 e iterazioni successive

| Sistema | v1 | v1.1 | v1.2+ |
|---|---|---|---|
| Mappa 205 comuni + esagoni | L2 | | |
| Livelli cartografici | 4 | 8 | |
| Scenario | Età dei Comuni | +2 scenari, sandbox | campagna completa |
| Lealtà, stati, secessione | L2 | leghe di ribelli | |
| Annessioni pacifiche e militari | L2 | | |
| Economia (produzione, cibo, ricchezza) | L2 | bilanci comunali | settori, filiere (L3) |
| Risorse speciali | L1 | L2 | L3 |
| Fisco | L2 | tributi locali | L3 |
| Finanza | L1 (tesoro) | | L3 |
| Opere | 3 opere | fortezze, ponti | grandi opere |
| Popolazione | L2 | classi sociali | migrazioni, abitazioni |
| Governanti | L2 | | dinastie L3 |
| Diplomazia | L2 | controproposte | vassallaggi, unioni |
| Nebbia di guerra | L2 | spionaggio L2 | |
| Militare terrestre | L2 | reparti specializzati | tecnologia d'epoca |
| Navale | L0 | | L3 |
| Eventi | L2 | catene di eventi | |
| Religione, cultura | L0 | L1 | L3 |
| Istruzione, sanità | L0 (solo pestilenze) | L1 | L3 |
| Cronaca, enciclopedia | cronaca | | enciclopedia |
| Salvataggi | L2 | export/import guidato | |
| Dialetto | L0 (glossario vuoto) | glossario validato | |

---

# 14. Principi da rispettare

I nove principi della v0.4 restano invariati: approccio lean; prima il progetto, poi il codice; scala
provinciale credibile; niente microgestione; stesse regole per IA e giocatore; storia plausibile;
autonomia dei comuni; conseguenze persistenti; modularità offline-first. Se ne aggiungono due:

10. **Ogni costante di bilanciamento sta in un solo posto**, in testa a `SimEngineV1.gd`, ed è citata
    qui con lo stesso valore.
11. **Ogni modifica alle regole passa prima da questo documento**, con una nuova versione.

## 14.1 Note di bilanciamento aperte (dalla prima campagna di prova con sola IA)
* ~~Le comunità di montagna si riducono alla sola capitale.~~ Risolto nella revisione 0.5.1 (§0.3). Le
  valli restano le comunità con il punteggio più basso, perché hanno meno abitanti: è voluto.
* ~~Il Comune di Brescia vince più della metà delle campagne con sola IA.~~ Con la sola città (§0.4)
  vince 11 campagne su 32. Ora domina la Bassa (56 comuni, 20 vittorie su 32) anche dopo aver ceduto
  cinque comuni di confine: serve una regola, non altri spostamenti.
* Il Comune di Brescia accumula tesoro senza spenderlo abbastanza. Quando il tesoro vale molte annate
  di entrate, l'IA dovrebbe investire di più nelle opere.
* Tutti i valori restano provvisori finché non si gioca con i dati ISTAT reali al posto del dataset di
  prova.

---

*Fine del documento — versione 0.5.3.*
