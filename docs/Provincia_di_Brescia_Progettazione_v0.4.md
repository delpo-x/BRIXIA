# Provincia di Brescia

## Documento di progettazione del gioco --- versione 0.4

**Stato:** progettazione concettuale consolidata (pronta per verifica interdipendenze e specifica tecnica)  
**Ultimo aggiornamento:** 30 novembre 2026  
**Scopo:** consolidare tutte le decisioni condivise, fissare l'approccio lean e definire il perimetro della prima versione giocabile prima di scegliere tecnologie e iniziare lo sviluppo.

> Questo documento descrive il gioco desiderato e fissa i requisiti concettuali confermati. Non è ancora una specifica tecnica né un piano di programmazione: prima di scrivere codice sarà necessario verificare le interdipendenze tra sistemi e tradurre il perimetro della v1 in un'architettura software leggera, ottimizzata e modulare.

---

# 1. Visione del progetto e approccio Lean

Un grande gioco strategico e gestionale ambientato nell'intera provincia di Brescia, che attraversa la storia dall'antichità al 2026. Il giocatore guida un'entità politica che nasce da un comune e può trasformarsi nel tempo in lega, confederazione, federazione o Stato centralizzato.

## 1.1 Principio guida fondamentale: Approccio Lean, Ottimizzazione e Leggerezza
**Scelta confermata (requisito assoluto):** l'intero progetto — dal design delle regole all'architettura tecnica, dagli asset grafici ai salvataggi — deve seguire rigorosamente un **approccio lean**, puntando alla **massima ottimizzazione** e alla **leggerezza complessiva**:
* **Simulazione snella ed essenziale:** massima profondità strategica ottenuta con modelli matematici puliti, aggregati ed efficienti, evitando calcoli superflui, ridondanze o complessità fine a se stessa.
* **Sviluppo incrementale (Build-Measure-Learn):** costruire prima il nucleo minimo giocabile (MVP) leggero e veloce, testarlo sul campo e aggiungere moduli solo quando il cuore del gioco è solido e bilanciato.
* **Prestazioni e impronta minima:** tempi di caricamento rapidissimi, consumo ridotto di memoria e batteria (fondamentale su smartphone e tablet), salvataggi compatti e interfaccia reattiva senza pesantezze grafiche inutili.

## 1.2 Pilastri del gameplay
Il gioco combina:
* strategia territoriale e geopolitica;
* simulazione economica e demografica;
* evoluzione politica e istituzionale;
* diplomazia, guerra e successioni;
* sviluppo culturale, religioso, scientifico e infrastrutturale;
* una storia alternativa che nasce dalle decisioni del giocatore e delle fazioni IA.

I riferimenti di design sono **Europa Universalis** per profondità strategica e interfaccia informativa, e **Civilization** per rappresentazione illustrata della mappa e sviluppo territoriale. Non si intende copiare uno dei due giochi: scala, regole e sistemi sono adattati in chiave lean alla provincia di Brescia.

---

# 2. Tono, lingua, piattaforma ed esclusioni

## 2.1 Tono e stile narrativo
**Scelta confermata: storico e realistico.**
Impostazione seria, con attenzione all'accuratezza storica, alla coerenza delle epoche, a personaggi e istituzioni credibili e alla ricostruzione documentata del patrimonio bresciano. Anche gli eventi alternativi devono mantenere plausibilità storica e geografica; niente elementi comici o caricaturali.

## 2.2 Lingua e integrazioni dialettali
**Scelta confermata: italiano standard con integrazioni dialettali mirate.**
* L'interfaccia, i regolamenti, i resoconti e l'enciclopedia storica sono in italiano standard.
* Il gioco integra espressioni, termini, titoli, mestieri, istituzioni locali e toponimi tradizionali in **dialetto bresciano**, sempre contestualizzati con rigore storico e pienamente comprensibili, evitando usi macchiettistici o parodistici.

## 2.3 Piattaforma, leggerezza e funzionamento offline
**Scelta confermata: multipiattaforma (PC principale, con supporto giocabile per smartphone e tablet), 100% offline e ad alte prestazioni.**
* **PC come piattaforma primaria:** progettato per sfruttare al meglio la densità informativa stile *Europa Universalis*.
* **Smartphone e tablet:** pieno supporto per consultare la mappa, leggere gli eventi del quinquennio e impartire ordini tramite un'interfaccia adattiva (pannelli collassabili e navigazione touch), sfruttando la natura a turni puri del gioco e garantendo fluidità anche su dispositivi mobili non di fascia alta.
* **Architettura offline-first e leggera:** il gioco deve funzionare interamente in locale senza alcuna dipendenza da una connessione Internet, con peso di installazione contenuto, salvataggi locali compatti ed esportabili/importabili manualmente tra PC e dispositivi mobili.

## 2.4 Elementi esplicitamente esclusi
**Scelta confermata:** nel gioco **non** devono essere presenti:
* microtransazioni, acquisti interni o pubblicità di alcun tipo;
* dipendenza da connessione Internet o server remoti per giocare;
* elementi fantasy, soprannaturali o eventi/meccaniche storicamente poco credibili;
* microgestione di singoli cittadini, singole abitazioni o singoli appezzamenti agricoli (simulazione sempre aggregata a livello comunale, di classe sociale o di settore);
* sistemi ridondanti, asset pesanti o calcoli inutili che appesantiscano il gioco senza aggiungere valore strategico.

---

# 3. Scala territoriale e mappa

## 3.1 Territorio amministrativo
La mappa comprende i **205 comuni della provincia di Brescia**, con confini comunali moderni mantenuti fissi per tutta la partita.

Le sette macro-aree di riferimento sono:
1. Franciacorta
2. Val Trompia
3. Garda
4. Valle Camonica
5. Bassa Bresciana
6. Città di Brescia
7. Sebino con Monte Isola

Le macro-aree sono raggruppamenti geografici e potenziali aree di aggregazione politica. Non sono necessariamente fazioni già esistenti all'inizio della partita.

## 3.2 Partenza nell'antichità
Se la campagna inizia nell'antichità:
* tutti i 205 comuni sono entità indipendenti;
* ogni comune possiede autorità, popolazione, economia e identità proprie;
* nessuna delle sette macro-aree è inizialmente una fazione unificata;
* il giocatore sceglie il comune che fungerà da nucleo politico e capitale iniziale della propria futura entità;
* le altre comunità possono aggregarsi tramite alleanze, leghe, accordi o conquiste;
* le sette macro-aree possono diventare fazioni nel corso della storia, ma non è obbligatorio che ciò accada.

Per gli scenari che iniziano in epoche successive, le condizioni politiche iniziali saranno stabilite dallo scenario e coerenti con il periodo.

## 3.3 Sistema cartografico ibrido ottimizzato
La mappa combina:
* poligoni reali dei comuni (con geometrie semplificate e ottimizzate per il rendering veloce), come unità amministrative e politiche;
* esagoni interni, usati per movimento, eserciti, risorse e aspetti tattici.

La geografia simulativa comprende altitudine, pendenze, montagne, laghi, fiumi, boschi, terreni agricoli, aree urbane e risorse naturali. Questi elementi incidono concretamente su costruzioni, agricoltura, trasporti, difesa, clima ed economia.

La mappa moderna viene usata anche nelle epoche antiche: la geografia fisica resta stabile e i confini comunali sono un riferimento cartografico costante, non la rappresentazione di confini politici storicamente esistenti.

## 3.4 Stile visivo e livelli
Visualizzazione desiderata: stile **Civilization**, dall'alto, con città, edifici e geografia illustrata pulita e leggera.

Sono previsti otto livelli cartografici attivabili e disattivabili:
1. politico;
2. economico;
3. popolazione;
4. militare;
5. infrastrutture;
6. geografico;
7. culturale;
8. ambientale.

---

# 4. Fazioni, comuni e autonomia

Il sistema è misto: le macro-aree possono diventare potenze regionali, ma i singoli comuni conservano autonomia, interessi e caratteristiche.

Le fazioni possono nascere, espandersi, fondersi, frammentarsi, secedere o dissolversi. Le leghe possono evolvere in confederazioni, federazioni o Stati centralizzati, senza un percorso obbligatorio.

Gli stati possibili di un comune comprendono:
* leale;
* insoddisfatto;
* ribelle;
* autonomo o federato;
* annesso.

Un comune può ribellarsi e dichiarare autonomia, creare una lega con altri comuni o chiedere/ottenere l'annessione a un'altra fazione. Le cause includono tassazione eccessiva, povertà, disoccupazione, servizi insufficienti, differenze culturali, distanza dal centro politico, influenza esterna ed eventi storici. Anche le fazioni IA possono subire ribellioni e perdere territori.

Le annessioni possono essere pacifiche o militari.

---

# 5. Modalità, durata e condizioni di vittoria

## 5.1 Modalità previste
Sono previste quattro modalità:
* grande campagna dall'antichità al 2026;
* scenari storici con partenza in epoche specifiche;
* sandbox libera;
* sfide con obiettivi e condizioni particolari.

La fazione iniziale è scelta liberamente tra le sette macro-aree quando sono pertinenti allo scenario. Nella campagna antica si sceglie invece il comune di partenza. Le condizioni iniziali sono definite dallo scenario e non vengono personalizzate liberamente.

## 5.2 Tempo e turni
**Scelta confermata: turni puri di cinque anni.**

Il ciclo è:
1. il giocatore consulta la situazione;
2. impartisce ordini e decide politiche, investimenti, diplomazia e operazioni militari;
3. conferma la fine del turno;
4. il sistema simula automaticamente cinque anni per tutte le fazioni;
5. vengono elaborati eventi, crisi, guerre, successioni e trasformazioni;
6. il giocatore riceve il resoconto del periodo e inizia il turno successivo.

Non è prevista la gestione continua del tempo né la possibilità di intervenire durante il quinquennio. Questa struttura favorisce prestazioni elevate (elaborazione concentrata al cambio turno) e piena giocabilità su dispositivi mobili.

## 5.3 Eventi nel quinquennio
**Scelta confermata: simulazione dettagliata anno per anno.**

Anche se il giocatore impartisce gli ordini all'inizio del turno, il sistema registra cronologia, eventi, decisioni automatiche e conseguenze per ciascun anno. Gli eventi possono riguardare politica, economia, guerra, società, territorio, salute e calamità naturali. Le conseguenze sono cumulative e influenzano gli anni successivi.

## 5.4 Vittoria e sconfitta
La vittoria principale è determinata da un punteggio complessivo al 2026, aggregando:
* economia;
* popolazione e benessere;
* territorio e influenza;
* cultura e patrimonio;
* innovazione e tecnologia;
* infrastrutture;
* sostenibilità.

Sono previste anche condizioni speciali e vittorie anticipate in circostanze eccezionali.

La sconfitta avviene in caso di collasso/eliminazione definitiva della fazione o perdita definitiva del controllo politico. Un cambio di governo non causa automaticamente game over: la partita può proseguire attraverso successioni dinastiche, elezioni, nomine o cambi di regime.

---

# 6. Economia, risorse e mercati

## 6.1 Struttura economica
La simulazione economica è profonda ma modellata in modo snello su tre livelli:
1. bilancio centrale della fazione;
2. bilanci dei singoli comuni;
3. settore privato: imprese, commercianti e proprietari (simulati in forma aggregata).

I comuni sono interdipendenti. Il giocatore decide investimenti strategici, specializzazioni e infrastrutture; l'economia ordinaria è gestita autonomamente dal sistema. Le imprese possono nascere, crescere, fallire, fondersi e acquisire altre imprese.

## 6.2 Risorse e filiere
* **Risorse generali:** cibo, denaro, materie prime e produzione.
* **Risorse speciali:** distribuite secondo la geografia e le caratteristiche territoriali (ad esempio ferro, marmo di Botticino, legname, vino, olio, pesce, energia idroelettrica, cereali e bestiame), guidate dai dati storici e geografici reali.
* **Filiere:** collegano produzione, trasformazione e mercati (esempio: cereali → industria alimentare → distribuzione → domanda turistica).
* **Risorse strategiche:** dettagliate per quantità, qualità, profondità dei giacimenti, costi di estrazione, manodopera, infrastrutture, tecnologie, esaurimento delle risorse non rinnovabili e dinamica di quelle rinnovabili.

## 6.3 Specializzazione e costruzioni
I comuni partono da vocazioni coerenti con geografia e storia, ma possono cambiarle nel tempo. Un comune agricolo può diventare polo tecnologico se dispone di formazione, infrastrutture, risorse, manodopera e investimenti adeguati. Le costruzioni sono vincolate a terreno, popolazione, epoca, risorse e infrastrutture.

## 6.4 Mercati e commercio
Mercato libero con possibilità di dazi, embarghi, accordi commerciali e interventi pubblici. I mercati comprendono materie prime, prodotti agricoli, manufatti e servizi, con domanda, offerta e prezzi dinamici. Scambi e prezzi sono simulati automaticamente; il giocatore interviene con politiche e accordi.

Il commercio estero considera mercati esterni, rotte terrestri, lacustri e fluviali, importazioni, esportazioni, concorrenza, dipendenze economiche e shock esterni. Il sistema individua automaticamente le rotte convenienti con algoritmi leggeri e considera costi di trasporto, capacità logistica, accessibilità, colli di bottiglia e interruzioni dovute a guerre, assedi o calamità.

## 6.5 Settori produttivi
* **Agricoltura (livello 3, aggregato):** aziende agricole, colture specifiche (cereali, vite, ulivo, ortaggi, frutteti), allevamenti, tecniche, rotazione, fertilizzazione, meccanizzazione, irrigazione, produttività e filiere agroalimentari. Simulazione per comune e settore.
* **Industria e manifattura (livello 3 leggero):** metallurgia, siderurgia, meccanica, tessile, alimentare, chimica, edilizia, elettronica e tecnologie. Imprese e stabilimenti, occupazione, tecnologie, ricerca, filiere, concorrenza e grandi gruppi.
* **Terziario, commercio e servizi (livello 3 leggero):** commercio, trasporti, logistica, finanza, professioni, ristorazione, ospitalità, servizi alle imprese e servizi avanzati.
* **Energia (livello 1 essenziale):** produzione e consumo complessivi per comune, disponibilità, fabbisogno, eccedenze e carenze. Non si gestiscono singole centrali, reti o tariffe.

---

# 7. Fisco, bilanci e finanza

* **Tassazione (livello 3 leggero):** sistema misto con imposte generali centrali e tributi locali comunali su reddito, proprietà, terreni, attività commerciali e produzione; aliquote centrali e comunali; pressione fiscale su classi sociali e imprese; evasione, riscossione, incentivi e conseguenze politiche.
* **Bilancio pubblico (livello 2):** bilancio centrale e comunale, categorie di spesa (amministrazione, difesa, istruzione, sanità, infrastrutture, economia, cultura e sicurezza), avanzo/deficit, indicatore del debito e costi finanziari. Non è prevista la gestione dettagliata di obbligazioni e strumenti finanziari complessi.
* **Finanza e moneta (sistema completo con evoluzione storica):** finanza pubblica e privata; debito, deficit, interessi, prestiti e sostenibilità; titoli e obbligazioni quando storicamente disponibili; banche, credito e depositi; mercati finanziari, rendimenti e rischi; politica monetaria; moneta, coniazione e circolazione; svalutazione, inflazione, crisi e bancarotte; grandi investitori. Ogni fazione ha una propria valuta di riferimento, senza simulazione complessa dei mercati FX.
* **Amministrazione e corruzione (livello 1):** indicatori generali di efficienza amministrativa e corruzione, con effetti su bilanci, opere, consenso e stabilità.

---

# 8. Popolazione, società, abitazioni e politica

* **Popolazione e lavoro:** suddivisa per classi sociali che cambiano in base all'epoca. Comprende occupazione, disoccupazione, salari, domanda di competenze, carenza di manodopera, gruppi sociali organizzati, proteste, consenso, conflitti e migrazioni (interne ed esterne, urbanizzazione, flussi per classe e competenze).
* **Abitazioni (livello 3 aggregato):** stock abitativo, tipologia, capienza, qualità, conservazione, mercato immobiliare (prezzi, affitti, domanda/offerta), proprietà (pubblica, privata, ecclesiastica o aziendale secondo l'epoca), espansione urbana e riqualificazione.
* **Governo e istituzioni:** forme di governo storicamente plausibili ed evolutive. Il sistema politico comprende consenso per classi sociali e territori, fazioni politiche e gruppi di interesse, intrighi, successioni e legittimità contestate, colpi di Stato, rivoluzioni, guerre civili, riforme e cambi di regime. Le fazioni IA seguono le stesse regole del giocatore.

---

# 9. Personaggi, governanti e dinastie

* **Personaggi storici (livello 3):** utilizzo documentato di personalità storiche legate al territorio bresciano (governanti, nobili, militari, figure artistiche e culturali, scienziati, innovatori, religiosi ed esponenti dell'economia), affiancati da personaggi generati nelle storie alternative. Dotati di caratteristiche, competenze, ambizioni, reputazione, relazioni e influenza.
* **Personalità dei governanti (scelta confermata — caratteristiche essenziali):** quattro attributi principali — **ambizione, diplomazia, aggressività, capacità amministrativa** — che influenzano le decisioni dei governanti IA, la politica interna e le relazioni diplomatiche.
* **Successioni e dinastie (scelta confermata — sistema approfondito):** alberi genealogici, discendenze, matrimoni strategici, eredi, pretendenti, pretese ereditarie, legittimità, successioni contestate, usurpazioni, guerre civili e crisi dinastiche. Modalità di successione (ereditaria, elettiva, per nomina o altre) dipendenti da epoca e istituzioni.

---

# 10. Diplomazia, intelligence e sistema militare

## 10.1 Diplomazia e informazioni
* **Diplomazia negoziale (scelta confermata):** proposte, condizioni modificabili e controproposte su alleanze militari e difensive, patti commerciali e dazi, tributi, cessioni territoriali e annessioni pacifiche, vassallaggi, indipendenze, garanzie, confederazioni, federazioni e unioni. L'IA valuta in base a interessi, potenza militare, economia, relazioni, ambizioni e memoria degli accordi.
* **Nebbia di guerra completa (scelta confermata):** simmetrica tra giocatore e IA. Territori, eserciti, attività economiche, alleanze e intenzioni sono parzialmente o totalmente sconosciuti finché non vengono acquisiti tramite esplorazione, commercio, controllo territoriale o intelligence.
* **Spionaggio essenziale (scelta confermata):** reti informative, raccolta di informazioni riservate, infiltrazione e controspionaggio con costi, probabilità di successo, rischi di scoperta e conseguenze diplomatiche. Esclusi assassinii, sabotaggi o gestione individuale degli agenti.

## 10.2 Sistema militare e navale
* **Eserciti e battaglie:** eserciti professionali mantenuti dallo Stato con stipendi, equipaggiamento e comandanti di carriera. Dimensione intermedia (più eserciti indipendenti, divisioni e reparti specializzati, addestramento, morale, esperienza e logistica). Battaglie automatiche risolte in base a composizione, qualità, comandanti, terreno, clima, rifornimenti, fortificazioni e tecnologia.
* **Controllo operativo (scelta confermata — controllo strategico avanzato):** il giocatore definisce guerre, reclutamento, obiettivi, movimenti, linee di rifornimento, piani di campagna e strategie difensive; i generali gestiscono le operazioni tattiche.
* **Sistema navale:** completo su laghi e fiumi (Garda, Sebino e rete fluviale navigabile) con flotte, trasporto, pattugliamento, battaglie, blocchi, porti, cantieri, chiuse e canali, vincolati a navigabilità storica e geografica.
* **Difesa territoriale:** castelli, mura, torri, fortezze e forti con guarnigioni, assedi, rifornimenti, logoramento e ammodernamento tecnologico.

---

# 11. Infrastrutture, società, cultura e diritto

* **Infrastrutture e sviluppo urbano:** rete fisica ibrida (sentieri, strade, ponti, superstrade, autostrade, ferrovie, navigazione lacustre) più servizi locali a livelli (energia, acquedotti, fognature, scuole, ospedali, comunicazioni). Grandi opere pluriennali che avvantaggiano più comuni. Manutenzione automatica con costi periodici e deterioramento.
* **Istruzione e sanità (sistemi completi):** alfabetizzazione, scuole, università, centri di ricerca e legame formazione-lavoro; strutture sanitarie, personale, epidemie, mortalità, aspettativa di vita e ricerca medica coerenti con l'epoca.
* **Ambiente e turismo (livelli essenziali):** indicatori di inquinamento, consumo del territorio, risorse naturali, attrattività e presenze per comune.
* **Religione e cultura (scelta confermata — sistemi completi):** credenze, confessioni, istituzioni, patrimonio ecclesiastico, ordini, riforme, eresie e secolarizzazione; architettura, pittura, scultura, musica, letteratura, artigianato, artisti, scuole artistiche, mecenatismo e patrimonio come leve strategiche ed economiche.
* **Comunicazioni, sicurezza e giustizia:** indicatori essenziali di sviluppo comunicativo e ordine pubblico per comune; sistema articolato di leggi civili, penali, commerciali e amministrative e riforme storiche (senza simulazione dettagliata di tribunali o reti criminali).

---

# 12. IA, enciclopedia, interfaccia e salvataggi

* **Fazioni IA:** numero variabile di fazioni con personalità iniziali riconoscibili, evoluzione strategica, memoria diplomatica e stesse regole del giocatore (nessun bonus nascosto ai livelli facile, normale, difficile ed esperto), progettate con algoritmi decisionali veloci ed efficienti.
* **Cronologia ed enciclopedia automatica:** la partita segue una cronologia storica di riferimento divergente in base alle scelte e genera un'enciclopedia automatica con cronologia, fazioni, dinastie, biografie, guerre, trattati, evoluzione dei comuni, opere e alberi genealogici, archiviata in strutture dati compatte.
* **Interfaccia multilivello:** layout ispirato a *Europa Universalis* su PC (mappa centrale + pannelli laterali, schede dei 205 comuni, dashboard provinciale, grafici storici e previsioni), adattabile a tablet e smartphone con vista essenziale immediata e approfondimenti su richiesta, con rendering UI leggero e reattivo.
* **Salvataggi (livello 2):** multi-slot, salvataggi manuali, autosalvataggi periodici e su eventi rilevanti, distinti per scenario, compressi/leggeri e portabili offline tra dispositivi.

---

# 13. Priorità e perimetro della prima versione giocabile (v1 — Lean MVP)

## 13.1 Approccio alle priorità
I cinque pilastri del progetto — **mappa reale di Brescia**, **regole e divertimento**, **grafica illustrata**, **avversari IA** e **dati reali** — sono considerati **tutti ugualmente importanti**. Nessuno viene sacrificato; l'ordine di lavorazione seguirà le **dipendenze tecniche** e i principi **lean** (dati geografici e storici compatti → mappa ottimizzata → motore simulativo snello e IA → interfaccia e grafica illustrata leggera).

## 13.2 Perimetro della v1 (primo nucleo giocabile lean)
Per applicare l'approccio lean senza rinunciare alla visione complessiva, la prima versione giocabile (MVP) si concentra sul nucleo minimo che genera vero divertimento strategico, ottimizzato per girare fluido fin da subito:

1. **Mappa e dati reali (ottimizzati):**
   * Tutti i **205 comuni** con poligoni semplificati ad alte prestazioni, morfologia base (pianura, collina, montagna, laghi, fiumi principali), le **7 macro-aree** e i dati storici/demografici/produttivi iniziali.
   * Griglia esagonale interna attiva per il movimento e le risorse.
   * Primi **4 livelli cartografici** (politico, economico, popolazione, geografico).
2. **Motore temporale e core loop:**
   * Ciclo completo di **turni da 5 anni** con simulazione interna **anno per anno**, resoconto del quinquennio e log degli eventi essenziale.
   * Scenario giocabile di riferimento (es. epoca medievale/comunale o campagna ridotta su 20–30 turni) per misurare ritmo, bilanciamento e prestazioni.
3. **Politica, comuni e diplomazia:**
   * Stati di lealtà dei comuni (*leale, insoddisfatto, ribelle, autonomo/federato, annesso*), formazione di leghe e annessioni.
   * Diplomazia negoziale base (alleanze, patti commerciali, tributi, pace, federazione) e nebbia di guerra simmetrica.
   * Governanti con i 4 tratti confermati (*ambizione, diplomazia, aggressività, capacità amministrativa*) e successione base.
4. **Economia e militare essenziali:**
   * Risorse generali e risorse speciali bresciane principali, bilancio centrale/comunale, tassazione, costruzioni base e mercati locali.
   * Reclutamento, movimento eserciti, rifornimenti e battaglie automatiche con controllo strategico.
5. **IA, interfaccia e salvataggi:**
   * Fazioni IA attive senza bonus nascosti con memoria diplomatica.
   * Interfaccia desktop-first con schede comunali, pannelli principali e layout adattivo per tablet/smartphone, più sistema di salvataggio locale multi-slot compatto.
6. **Sistemi rimandati alle iterazioni successive (v1.1 / v1.2+):**
   * Espansione completa dell'arco storico dall'antichità al 2026;
   * Finanza avanzata, mercato immobiliare dettagliato, sistema navale completo su laghi e fiumi, spionaggio avanzato, alberi genealogici dinastici complessi, religione e cultura approfondite, enciclopedia automatica completa e tutti gli 8 livelli cartografici.

---

# 14. Principi da rispettare

1. **Approccio lean, ottimizzazione e massima leggerezza.** Ogni regola, struttura dati, interfaccia e risorsa grafica deve essere il più leggera, veloce ed essenziale possibile: zero sprechi computazionali o di memoria.
2. **Prima il progetto, poi il codice.** Non iniziare lo sviluppo finché regole, perimetro e interdipendenze non sono verificati.
3. **Scala provinciale credibile.** Ogni sistema deve essere adattato ai 205 comuni e alla geografia bresciana.
4. **Profondità senza microgestione inutile.** Simulare sistemi complessi in forma aggregata quando il dettaglio individuale non aggiunge valore.
5. **Stesse regole per giocatore e IA.** Nessun vantaggio artificiale per gli avversari.
6. **Storia plausibile, non predeterminata.** La cronologia ispira il mondo, ma le decisioni possono cambiare il corso degli eventi.
7. **Autonomia dei comuni.** Le comunità non devono essere semplici caselle passive.
8. **Conseguenze persistenti.** Le scelte devono produrre effetti economici, politici, sociali e territoriali che si accumulano nel tempo.
9. **Progettazione modulare e offline-first.** La prima versione si costruisce per iterazioni verificabili, funziona interamente senza Internet ed è priva di qualsiasi monetizzazione interna.

---

*Fine del documento --- versione 0.4 (fase concettuale completata con approccio lean).*