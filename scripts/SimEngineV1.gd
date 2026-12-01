class_name SimEngineV1
extends RefCounted
## Motore di simulazione di BRIXIA (formato dati v1).
##
## Puro RefCounted: nessun nodo, nessun rendering, può girare headless.
## Stato per comune in array compatti (struct-of-arrays); fazioni ed eserciti in Dictionary
## così il salvataggio è un unico store_var compresso.
## Ordine dell'anno (vedi docs/Provincia_di_Brescia_Specifica_Tecnica_v1.md §5):
##   1 economia e demografia  2 fisco e mantenimento  3 lealtà e stati  4 militare
##   5 diplomazia annuale  6 eventi  7 governanti e successioni  8 nebbia di guerra

enum Stato { LEALE, INSODDISFATTO, RIBELLE, AUTONOMO, ANNESSO }
enum Diplo { PACE, GUERRA, ALLEANZA, FEDERAZIONE }
enum Terreno { PIANURA, COLLINA, MONTAGNA, LAGO }

const NOMI_STATO: PackedStringArray = ["leale", "insoddisfatto", "ribelle", "autonomo", "annesso"]
const NOMI_DIPLO: PackedStringArray = ["pace", "guerra", "alleanza", "federazione"]
const NOMI_TERRENO: PackedStringArray = ["pianura", "collina", "montagna", "lago"]
const RISORSE: PackedStringArray = ["cereali", "bestiame", "vino", "olio", "pesce", "legname", "ferro", "marmo", "idroelettrico"]
const DIREZIONI: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]

# Parametri di bilanciamento (unità astratte: denaro in lire, forza in uomini).
const ANNI_PER_TURNO := 5
const PRODUZIONE_PER_MILLE: Array[float] = [5.0, 8.0, 6.0, 0.0]   # per terreno
const CIBO_PER_MILLE: Array[float] = [1.4, 1.0, 0.7, 0.0]        # per terreno, consumo = 1.0
const CAPACITA_KM2: Array[float] = [70.0, 55.0, 15.0, 0.0]         # abitanti/km² sostenibili in epoca comunale
const COSTO_MOVIMENTO: Array[float] = [1.0, 2.0, 3.0, 1.0]  # lago: in barca
const COSTO_FIUME := 1.0          # attraversare un lato di esagono tagliato da un fiume
const DIFESA_FIUME := 1.2         # chi difende il proprio comune lungo un fiume
const BONUS_APPRODO := 0.05       # produzione dei comuni con approdo su lago o fiume navigabile
const DIFESA_TERRENO: Array[float] = [1.0, 1.2, 1.5, 1.0]
const PUNTI_MOVIMENTO_ANNO := 14.0
const COSTO_EDIFICIO := {"mercato": 60.0, "mura": 80.0, "strada": 40.0}
const LIVELLO_MAX_EDIFICIO := 3
const COSTO_RECLUTA_UOMO := 0.1
const MANTENIMENTO_UOMO := 0.02
const PREZZO_CIBO_BASE := 8.0
const FATTORE_POP_EPOCA := 0.15  # popolazione comunale (XII sec.) rispetto al dato del dataset
## Rendita annua (lire di produzione) di miniere, cave e boschi, indipendente dal numero di abitanti:
## piena con almeno ABITANTI_RENDITA abitanti, proporzionale sotto.
const RENDITA_RISORSA := {"ferro": 4.0, "marmo": 3.0, "legname": 2.0, "vino": 2.0, "olio": 2.0}
const QUOTA_VENDITA_BASE := 0.15    # parte del surplus di cibo venduta senza patti
const QUOTA_VENDITA_PARTNER := 0.1  # in più per ogni patto commerciale, fino a 0,6
const ABITANTI_RENDITA := 150.0
const ESERCITO_INIZIALE_PER_ABITANTE := 0.06  # uomini per abitante del territorio iniziale
const ESERCITO_INIZIALE_MIN := 120.0
const ESERCITO_INIZIALE_MAX := 300.0

# --- mappa (statica) --------------------------------------------------------
var n_comuni: int = 0
var nomi: PackedStringArray = PackedStringArray()
var istat: PackedStringArray = PackedStringArray()
var macro: PackedInt32Array = PackedInt32Array()
var centro: PackedVector2Array = PackedVector2Array()     # km
var area: PackedFloat32Array = PackedFloat32Array()
var pop_dati: PackedFloat32Array = PackedFloat32Array()  # popolazione del dataset (moderna o stimata)
var terreno: PackedByteArray = PackedByteArray()
var risorse_mask: PackedInt32Array = PackedInt32Array()
var rendita_base: PackedFloat32Array = PackedFloat32Array()  # rendita piena di miniere, cave e boschi
var nomi_macro: PackedStringArray = PackedStringArray()
var colori_macro: PackedColorArray = PackedColorArray()
var dati_di_prova: bool = false

var hex_q: PackedInt32Array = PackedInt32Array()
var hex_r: PackedInt32Array = PackedInt32Array()
var hex_comune: PackedInt32Array = PackedInt32Array()
var hex_terreno: PackedByteArray = PackedByteArray()
var hex_indice: Dictionary = {}                            # Vector2i -> indice esagono
var hex_di_comune: Array[PackedInt32Array] = []
var hex_principale: PackedInt32Array = PackedInt32Array()  # esagono più vicino al centroide
var vicini: Array[PackedInt32Array] = []                   # adiacenza tra comuni (anche da sponda a sponda)
var hex_fiume: PackedByteArray = PackedByteArray()        # bit d = lato verso DIREZIONI[d] tagliato da un fiume
var approdo: PackedByteArray = PackedByteArray()          # 1 = affaccio su lago o fiume navigabile
var lato_hex_km: float = 1.2
var _astar: AStarAcqueV1 = AStarAcqueV1.new()


## A* con il costo in più dei lati tagliati da un fiume.
class AStarAcqueV1 extends AStar2D:
	var guadi: Dictionary = {}  # Vector2i(min, max) -> penalità in km

	func _compute_cost(da: int, a: int) -> float:
		var d := get_point_position(da).distance_to(get_point_position(a))
		return d + float(guadi.get(Vector2i(mini(da, a), maxi(da, a)), 0.0))

	func _estimate_cost(da: int, a: int) -> float:
		return get_point_position(da).distance_to(get_point_position(a))

# --- stato dinamico (salvato) -----------------------------------------------
var anno: int = 1167
var anno_inizio: int = 1167
var anno_fine: int = 1292
var turno: int = 0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var seme: int = 0
var giocatore: int = -1
var difficolta: int = 1
var partita_finita: bool = false
var esito: String = ""

var pop: PackedFloat32Array = PackedFloat32Array()
var ricchezza: PackedFloat32Array = PackedFloat32Array()
var produzione: PackedFloat32Array = PackedFloat32Array()
var saldo_cibo: PackedFloat32Array = PackedFloat32Array()
var lealta: PackedFloat32Array = PackedFloat32Array()
var stato: PackedByteArray = PackedByteArray()
var proprietario: PackedInt32Array = PackedInt32Array()   # -1 = comunità indipendente
var anni_annesso: PackedByteArray = PackedByteArray()
var anni_ribelle: PackedByteArray = PackedByteArray()
var mercato: PackedByteArray = PackedByteArray()
var mura: PackedByteArray = PackedByteArray()
var strada: PackedByteArray = PackedByteArray()
var guarnigione: PackedFloat32Array = PackedFloat32Array()
var assedio: PackedFloat32Array = PackedFloat32Array()
var malus_raccolto: PackedFloat32Array = PackedFloat32Array()

## Fazione: {id, nome, colore, capitale, tesoro, aliquota, ia, viva, prestigio, governante{...}, anni_guerra}
var fazioni: Array[Dictionary] = []
## Esercito: {id, fazione, hex, forza, morale, obiettivo, nome}
var eserciti: Array[Dictionary] = []
var prossimo_esercito: int = 1
var diplo: PackedByteArray = PackedByteArray()            # n_f * n_f, valori Diplo
var commercio: PackedByteArray = PackedByteArray()        # n_f * n_f, 1 = patto commerciale
var tributo: PackedFloat32Array = PackedFloat32Array()    # [da * n_f + a] = lire/anno
var tregua_fino: PackedInt32Array = PackedInt32Array()    # anno fino al quale la guerra è vietata
var relazioni: PackedFloat32Array = PackedFloat32Array()  # -100..100, [a * n_f + b] = opinione di a su b
var fiducia: PackedFloat32Array = PackedFloat32Array()    # memoria diplomatica, -100..100
var visibilita: Array[PackedByteArray] = []               # per fazione: 0 ignoto, 1 noto, 2 visibile
var proposte_giocatore: Array[Dictionary] = []            # {da, tipo, anno}
var cronaca: Array[Dictionary] = []                       # {anno, testo, fazioni, comune, tipo}
var prezzo_cibo: float = PREZZO_CIBO_BASE

## Valutatore delle proposte (AiMilitaryDiplomacyV1): espone valuta_proposta(sim, da, a, tipo) -> bool.
var valutatore: RefCounted = null

const NOMI_PROPRI: PackedStringArray = ["Ardiccio", "Lanfranco", "Alberico", "Oprando", "Ottone", "Guglielmo",
	"Giacomo", "Martino", "Bonifacio", "Lantelmo", "Pietro", "Ugo", "Gerardo", "Corrado", "Tebaldo", "Raimondo"]
## Casate attive nel Bresciano tra il 1167 e il 1292 (docs/ricerca/Storia_1167_1292.md).
const CASATE: PackedStringArray = ["Gambara", "Martinengo", "Lavellongo", "Brusati", "Confalonieri", "Federici",
	"Avogadro", "Ugoni", "Maggi", "Poncarali", "Oldofredi", "Griffi", "Palazzi"]
## Casate radicate in ciascuna macro-area (indice = macro-area); lista vuota = solo l'elenco generale.
const CASATE_PER_MACRO: Array = [
	["Brusati", "Lavellongo"],                                               # Franciacorta
	["Avogadro", "Confalonieri"],                                            # Val Trompia
	[],                                                                      # Garda (da ricercare)
	["Federici", "Griffi"],                                                  # Valle Camonica
	["Gambara", "Martinengo", "Ugoni", "Maggi"],                             # Bassa Bresciana
	["Maggi", "Avogadro", "Brusati", "Confalonieri", "Palazzi", "Poncarali", "Ugoni"],  # Città
	["Oldofredi"],                                                           # Sebino
	[],                                                                      # Val Sabbia
]
const QUOTA_CASATE_LOCALI := 0.75  # probabilità che il governante venga da una casata della propria area


# =============================================================================
# Caricamento mappa
# =============================================================================

func carica_mappa(doc_comuni: Dictionary, doc_hex: Dictionary) -> bool:
	if int(doc_comuni.get("versione", 0)) != 1 or int(doc_hex.get("versione", 0)) != 1:
		push_error("SimEngineV1: formato dati non supportato (atteso v1)")
		return false
	var elenco: Array = doc_comuni.get("comuni", [])
	n_comuni = elenco.size()
	dati_di_prova = bool(doc_comuni.get("fallback_test", false))
	nomi.resize(n_comuni)
	istat.resize(n_comuni)
	macro.resize(n_comuni)
	centro.resize(n_comuni)
	area.resize(n_comuni)
	pop_dati.resize(n_comuni)
	terreno.resize(n_comuni)
	risorse_mask.resize(n_comuni)
	rendita_base.resize(n_comuni)
	approdo.resize(n_comuni)
	for i in n_comuni:
		var c: Dictionary = elenco[i]
		nomi[i] = str(c.get("nome", "Comune %d" % i))
		istat[i] = str(c.get("istat", ""))
		macro[i] = int(c.get("macro", 0))
		centro[i] = Vector2(float(c.get("cx", 0.0)), float(c.get("cy", 0.0)))
		area[i] = float(c.get("area", 1.0))
		pop_dati[i] = float(c.get("pop", 0.0))
		terreno[i] = maxi(0, NOMI_TERRENO.find(str(c.get("morf", "pianura"))))
		approdo[i] = 1 if bool(c.get("approdo", false)) else 0
		var mask := 0
		for nome_ris in c.get("risorse", []):
			var k := RISORSE.find(str(nome_ris))
			if k >= 0:
				mask |= 1 << k
		risorse_mask[i] = mask
		var r := 0.0
		for nome_ris in RENDITA_RISORSA:
			var k := RISORSE.find(nome_ris)
			if (mask & (1 << k)) != 0:
				r += float(RENDITA_RISORSA[nome_ris])
		rendita_base[i] = r
	nomi_macro.clear()
	colori_macro.clear()
	for m in doc_comuni.get("macro_aree", []):
		nomi_macro.append(str(m.get("nome", "")))
		colori_macro.append(Color.html(str(m.get("colore", "#888888"))))
	_carica_esagoni(doc_hex)
	return true


func _carica_esagoni(doc_hex: Dictionary) -> void:
	lato_hex_km = float(doc_hex.get("lato", 1.2))
	var celle: Array = doc_hex.get("celle", [])
	var n_hex := celle.size() / 4
	hex_q.resize(n_hex)
	hex_r.resize(n_hex)
	hex_comune.resize(n_hex)
	hex_terreno.resize(n_hex)
	hex_fiume.resize(n_hex)
	hex_fiume.fill(0)
	var lati_fiume: Array = doc_hex.get("lati_fiume", [])
	if lati_fiume.size() == n_hex:
		for h in n_hex:
			hex_fiume[h] = int(lati_fiume[h])
	hex_indice.clear()
	hex_di_comune.clear()
	for i in n_comuni:
		hex_di_comune.append(PackedInt32Array())
	for h in n_hex:
		hex_q[h] = int(celle[h * 4])
		hex_r[h] = int(celle[h * 4 + 1])
		hex_comune[h] = int(celle[h * 4 + 2])
		hex_terreno[h] = int(celle[h * 4 + 3])
		hex_indice[Vector2i(hex_q[h], hex_r[h])] = h
		if hex_comune[h] >= 0 and hex_comune[h] < n_comuni:
			hex_di_comune[hex_comune[h]].append(h)
	hex_principale.resize(n_comuni)
	for i in n_comuni:
		var migliore := -1
		var dist := INF
		for h in hex_di_comune[i]:
			var d := centro_hex(h).distance_squared_to(centro[i])
			if d < dist:
				dist = d
				migliore = h
		hex_principale[i] = migliore
	# grafo di movimento (AStar2D nativo) e adiacenza tra comuni
	var insiemi: Array[Dictionary] = []
	for i in n_comuni:
		insiemi.append({})
	_astar.clear()
	_astar.guadi.clear()
	_astar.reserve_space(n_hex)
	for h in n_hex:
		var costo: float = COSTO_MOVIMENTO[hex_terreno[h]]
		_astar.add_point(h, centro_hex(h), maxf(costo, 1.0))
		if costo < 0.0:
			_astar.set_point_disabled(h, true)
	var passo := lato_hex_km * sqrt(3.0)
	for h in n_hex:
		for d in DIREZIONI.size():
			var v: int = hex_indice.get(Vector2i(hex_q[h], hex_r[h]) + DIREZIONI[d], -1)
			if v < 0:
				continue
			if v > h:
				_astar.connect_points(h, v, true)
				if attraversa_fiume(h, v):
					_astar.guadi[Vector2i(h, v)] = passo * COSTO_FIUME
			var a := hex_comune[h]
			var b := hex_comune[v]
			if a >= 0 and b >= 0 and a != b:
				insiemi[a][b] = true
	# sponde opposte: i comuni che toccano lo stesso esagono di lago sono vicini (in barca)
	for h in n_hex:
		if hex_comune[h] >= 0:
			continue
		var sponde: Array[int] = []
		for dir in DIREZIONI:
			var v: int = hex_indice.get(Vector2i(hex_q[h], hex_r[h]) + dir, -1)
			if v >= 0 and hex_comune[v] >= 0 and not sponde.has(hex_comune[v]):
				sponde.append(hex_comune[v])
		for a in sponde:
			for b in sponde:
				if a != b:
					insiemi[a][b] = true
	vicini.clear()
	for i in n_comuni:
		var lista := PackedInt32Array()
		for k in insiemi[i].keys():
			lista.append(int(k))
		vicini.append(lista)


## true se il lato tra due esagoni adiacenti è tagliato da un fiume.
func attraversa_fiume(h: int, v: int) -> bool:
	var dir := Vector2i(hex_q[v] - hex_q[h], hex_r[v] - hex_r[h])
	var d := DIREZIONI.find(dir)
	return d >= 0 and (hex_fiume[h] & (1 << d)) != 0


## true se l'esagono ha almeno un lato lungo un fiume.
func lungo_fiume(h: int) -> bool:
	return hex_fiume.size() > h and hex_fiume[h] != 0


func centro_hex(h: int) -> Vector2:
	return Vector2(lato_hex_km * sqrt(3.0) * (hex_q[h] + hex_r[h] / 2.0), lato_hex_km * 1.5 * hex_r[h])


func distanza_hex(a: int, b: int) -> int:
	var dq := hex_q[a] - hex_q[b]
	var dr := hex_r[a] - hex_r[b]
	return (absi(dq) + absi(dr) + absi(dq + dr)) / 2


# =============================================================================
# Scenario v1: Età dei Comuni (1167-1292)
# =============================================================================

func avvia_scenario_comunale(seme_partita: int = 1167) -> void:
	seme = seme_partita
	rng.seed = seme
	anno = 1167
	anno_inizio = 1167
	anno_fine = 1292
	turno = 0
	partita_finita = false
	esito = ""
	cronaca.clear()
	proposte_giocatore.clear()
	eserciti.clear()
	prossimo_esercito = 1
	prezzo_cibo = PREZZO_CIBO_BASE
	pop.resize(n_comuni)
	ricchezza.resize(n_comuni)
	produzione.resize(n_comuni)
	saldo_cibo.resize(n_comuni)
	lealta.resize(n_comuni)
	guarnigione.resize(n_comuni)
	assedio.resize(n_comuni)
	malus_raccolto.resize(n_comuni)
	stato.resize(n_comuni)
	proprietario.resize(n_comuni)
	anni_annesso.resize(n_comuni)
	anni_ribelle.resize(n_comuni)
	mercato.resize(n_comuni)
	mura.resize(n_comuni)
	strada.resize(n_comuni)
	# popolazione d'epoca: quota della popolazione del dataset, limitata dalla capacità agricola
	# del territorio (le città dense fanno eccezione, vedi la capitale del Comune di Brescia)
	for i in n_comuni:
		var cap := area[i] * CAPACITA_KM2[terreno[i]]
		var da_dati := pop_dati[i] * FATTORE_POP_EPOCA * rng.randf_range(0.85, 1.15)
		if pop_dati[i] <= 0.0:
			da_dati = cap * rng.randf_range(0.55, 0.85)
		pop[i] = clampf(da_dati, 80.0, maxf(cap, 80.0))
		ricchezza[i] = pop[i] / 1000.0 * 5.0
		produzione[i] = 0.0
		saldo_cibo[i] = 0.0
		lealta[i] = 0.6
		stato[i] = Stato.AUTONOMO
		proprietario[i] = -1
		anni_annesso[i] = 0
		anni_ribelle[i] = 0
		mercato[i] = 0
		mura[i] = 0
		strada[i] = 0
		assedio[i] = 0.0
		malus_raccolto[i] = 0.0
	# Fazioni: una per macro-area, capitale = comune più popoloso dell'area
	var nomi_fazioni: PackedStringArray = ["Comunità di Franciacorta", "Comunità di Val Trompia",
		"Comunità della Riviera del Garda", "Comunità di Valle Camonica", "Comunità della Bassa",
		"Comune di Brescia", "Comunità del Sebino", "Comunità di Val Sabbia"]
	fazioni.clear()
	var n_f := nomi_macro.size()
	for f in n_f:
		var capitale := -1
		for i in n_comuni:
			if macro[i] == f and (capitale < 0 or pop_dati[i] > pop_dati[capitale]):
				capitale = i
		var fz := {
			"id": f, "nome": nomi_fazioni[f] if f < nomi_fazioni.size() else nomi_macro[f],
			"colore": colori_macro[f], "capitale": capitale, "tesoro": 150.0, "aliquota": 0.12,
			"ia": true, "viva": capitale >= 0, "prestigio": 10.0, "anni_guerra": 0,
			"governante": _genera_governante(macro[capitale] if capitale >= 0 else -1, 30, 55),
		}
		fazioni.append(fz)
		if capitale < 0:
			continue
		if f == 5:
			pop[capitale] = maxf(pop[capitale], 25000.0)
			mura[capitale] = 2
			mercato[capitale] = 1
		else:
			mura[capitale] = 1
		var raggio := 1000.0 if f == 5 else 9.0
		for i in n_comuni:
			if macro[i] == f and (i == capitale or centro[i].distance_to(centro[capitale]) <= raggio):
				proprietario[i] = f
				stato[i] = Stato.LEALE
				anni_annesso[i] = 50
				lealta[i] = 0.75
		# esercito iniziale proporzionato al territorio, così ogni comunità può mantenerlo
		var abitanti := 0.0
		for i in n_comuni:
			if proprietario[i] == f:
				abitanti += pop[i]
		var forza := clampf(abitanti * ESERCITO_INIZIALE_PER_ABITANTE, ESERCITO_INIZIALE_MIN, ESERCITO_INIZIALE_MAX)
		if f == 5:
			forza = 600.0
		var hp := hex_principale[capitale]
		if hp >= 0:
			_crea_esercito(f, hp, forza)
	for i in n_comuni:
		guarnigione[i] = _guarnigione_base(i)
	var nn := n_f * n_f
	diplo = PackedByteArray()
	diplo.resize(nn)
	diplo.fill(Diplo.PACE)
	commercio = PackedByteArray()
	commercio.resize(nn)
	commercio.fill(0)
	tributo = PackedFloat32Array()
	tributo.resize(nn)
	tributo.fill(0.0)
	tregua_fino = PackedInt32Array()
	tregua_fino.resize(nn)
	tregua_fino.fill(0)
	relazioni = PackedFloat32Array()
	relazioni.resize(nn)
	fiducia = PackedFloat32Array()
	fiducia.resize(nn)
	for a in n_f:
		for b in n_f:
			relazioni[a * n_f + b] = 0.0 if a == b else rng.randf_range(-20.0, 30.0)
			fiducia[a * n_f + b] = 0.0
	visibilita.clear()
	for f in n_f:
		var v := PackedByteArray()
		v.resize(n_comuni)
		v.fill(0)
		visibilita.append(v)
	_aggiorna_nebbia()
	_registra("Anno %d. Le comunità bresciane si governano da sé; a Brèsa siedono i consoli del Comune." % anno, [], "storia")


func imposta_giocatore(f: int) -> void:
	giocatore = f
	for fz in fazioni:
		fz["ia"] = int(fz["id"]) != f


func _genera_governante(area: int, eta_min: int, eta_max: int) -> Dictionary:
	var casata := CASATE[rng.randi() % CASATE.size()]
	if area >= 0 and area < CASATE_PER_MACRO.size():
		var locali: Array = CASATE_PER_MACRO[area]
		if not locali.is_empty() and rng.randf() < QUOTA_CASATE_LOCALI:
			casata = str(locali[rng.randi() % locali.size()])
	return {
		"nome": "%s %s" % [NOMI_PROPRI[rng.randi() % NOMI_PROPRI.size()], casata],
		"titolo": "console",
		"eta": rng.randi_range(eta_min, eta_max),
		"ambizione": rng.randi_range(2, 9),
		"diplomazia": rng.randi_range(2, 9),
		"aggressivita": rng.randi_range(1, 9),
		"amministrazione": rng.randi_range(2, 9),
	}


func _guarnigione_base(i: int) -> float:
	return pop[i] * 0.03 * (1.0 + 0.5 * mura[i])


func _crea_esercito(f: int, h: int, forza: float) -> int:
	var e := {
		"id": prossimo_esercito, "fazione": f, "hex": h, "forza": forza, "morale": 1.0,
		"obiettivo": -1, "nome": "Milizia %d" % prossimo_esercito,
	}
	prossimo_esercito += 1
	eserciti.append(e)
	return int(e["id"])


# =============================================================================
# Interrogazioni (usate da mappa, HUD, IA)
# =============================================================================

## Nome con articolo o preposizione articolata: "la Comunità di Franciacorta", "al Comune di Brescia".
## prep: "", "a", "di", "da", "su"; le altre restano staccate ("contro il Comune di Brescia").
## Un nome che non comincia con "Comunità" o "Comune" resta senza articolo ("a Brescia").
static func con_articolo(nome: String, prep: String = "", maiuscola: bool = false) -> String:
	var forme := {}
	if nome.begins_with("Comunità"):
		forme = {"": "la", "a": "alla", "di": "della", "da": "dalla", "su": "sulla"}
	elif nome.begins_with("Comune"):
		forme = {"": "il", "a": "al", "di": "del", "da": "dal", "su": "sul"}
	var s := ""
	if forme.is_empty():
		s = nome if prep == "" else "%s %s" % [prep, nome]
	elif forme.has(prep):
		s = "%s %s" % [forme[prep], nome]
	else:
		s = "%s %s %s" % [prep, forme[""], nome]
	return s.substr(0, 1).to_upper() + s.substr(1) if maiuscola else s


## Complemento di luogo per una macro-area: "in Val Trompia", "sul Garda", "nella Bassa Bresciana".
static func in_zona(nome: String) -> String:
	var speciali := {
		"Garda": "sul Garda",
		"Bassa Bresciana": "nella Bassa Bresciana",
		"Città di Brescia": "nella Città di Brescia",
		"Sebino con Monte Isola": "sul Sebino e a Monte Isola",
	}
	return str(speciali.get(nome, "in %s" % nome))


func nome_fazione(f: int, prep: String = "", maiuscola: bool = false) -> String:
	return con_articolo(str(fazioni[f]["nome"]), prep, maiuscola)


func n_fazioni() -> int:
	return fazioni.size()


func fazione_viva(f: int) -> bool:
	return f >= 0 and f < fazioni.size() and bool(fazioni[f]["viva"])


func stato_diplo(a: int, b: int) -> int:
	if a < 0 or b < 0 or a == b:
		return Diplo.PACE
	return diplo[a * fazioni.size() + b]


func in_guerra(a: int, b: int) -> bool:
	return stato_diplo(a, b) == Diplo.GUERRA


func alleati(a: int, b: int) -> bool:
	var s := stato_diplo(a, b)
	return s == Diplo.ALLEANZA or s == Diplo.FEDERAZIONE


func relazione(a: int, b: int) -> float:
	return relazioni[a * fazioni.size() + b]


func ha_commercio(a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and commercio[a * fazioni.size() + b] == 1


func comuni_di(f: int) -> PackedInt32Array:
	var lista := PackedInt32Array()
	for i in n_comuni:
		if proprietario[i] == f:
			lista.append(i)
	return lista


func forza_militare(f: int) -> float:
	var t := 0.0
	for e in eserciti:
		if int(e["fazione"]) == f:
			t += float(e["forza"]) * float(e["morale"])
	return t


func esercito(id_esercito: int) -> Dictionary:
	for e in eserciti:
		if int(e["id"]) == id_esercito:
			return e
	return {}


func eserciti_di(f: int) -> Array[Dictionary]:
	var lista: Array[Dictionary] = []
	for e in eserciti:
		if int(e["fazione"]) == f:
			lista.append(e)
	return lista


func eserciti_in_hex(h: int) -> Array[Dictionary]:
	var lista: Array[Dictionary] = []
	for e in eserciti:
		if int(e["hex"]) == h:
			lista.append(e)
	return lista


func eserciti_visibili(f: int) -> Array[Dictionary]:
	var lista: Array[Dictionary] = []
	for e in eserciti:
		var c := hex_comune[int(e["hex"])]
		if f < 0 or int(e["fazione"]) == f or (c >= 0 and visibilita[f][c] == 2):
			lista.append(e)
	return lista


func visibile(f: int, comune: int) -> int:
	if f < 0 or f >= visibilita.size():
		return 2
	return visibilita[f][comune]


func ha_risorsa(comune: int, nome_risorsa: String) -> bool:
	var k := RISORSE.find(nome_risorsa)
	return k >= 0 and (risorse_mask[comune] & (1 << k)) != 0


func elenco_risorse(comune: int) -> PackedStringArray:
	var lista := PackedStringArray()
	for k in RISORSE.size():
		if risorse_mask[comune] & (1 << k):
			lista.append(RISORSE[k])
	return lista


func entrate_stimate(f: int) -> float:
	var t := 0.0
	var amm := _efficienza_amministrativa(f)
	for i in n_comuni:
		if proprietario[i] == f:
			t += produzione[i] * float(fazioni[f]["aliquota"]) * amm
	return t


func spese_stimate(f: int) -> float:
	var t := 0.0
	for e in eserciti:
		if int(e["fazione"]) == f:
			t += float(e["forza"]) * MANTENIMENTO_UOMO
	return t


func punteggio(f: int) -> float:
	var prod := 0.0
	var abitanti := 0.0
	var leal := 0.0
	var n := 0
	var opere := 0
	for i in n_comuni:
		if proprietario[i] == f:
			prod += produzione[i]
			abitanti += pop[i]
			leal += lealta[i]
			opere += mercato[i] + mura[i] + strada[i]
			n += 1
	if n == 0:
		return 0.0
	return prod * 0.5 + abitanti / 1000.0 + (leal / n) * 100.0 + opere * 5.0 + float(fazioni[f]["prestigio"])


func _efficienza_amministrativa(f: int) -> float:
	return 0.6 + 0.04 * float(fazioni[f]["governante"]["amministrazione"])


# =============================================================================
# Ordini (stessa API per giocatore e IA)
# =============================================================================

func imposta_aliquota(f: int, valore: float) -> void:
	if fazione_viva(f):
		fazioni[f]["aliquota"] = clampf(valore, 0.02, 0.40)


func livello_edificio(comune: int, tipo: String) -> int:
	match tipo:
		"mercato":
			return mercato[comune]
		"mura":
			return mura[comune]
		"strada":
			return strada[comune]
	return LIVELLO_MAX_EDIFICIO


func costo_edificio(comune: int, tipo: String) -> float:
	return float(COSTO_EDIFICIO.get(tipo, 9999.0)) * (livello_edificio(comune, tipo) + 1)


## Ritorna "" se riuscito, altrimenti il motivo.
func costruisci(f: int, comune: int, tipo: String) -> String:
	if not fazione_viva(f) or comune < 0 or comune >= n_comuni or proprietario[comune] != f:
		return "Il comune non è sotto il tuo controllo."
	if not COSTO_EDIFICIO.has(tipo):
		return "Opera sconosciuta."
	var livello := livello_edificio(comune, tipo)
	if livello >= LIVELLO_MAX_EDIFICIO:
		return "Livello massimo già raggiunto."
	var costo := costo_edificio(comune, tipo)
	if float(fazioni[f]["tesoro"]) < costo:
		return "Tesoro insufficiente (servono %d lire)." % int(costo)
	fazioni[f]["tesoro"] = float(fazioni[f]["tesoro"]) - costo
	match tipo:
		"mercato":
			mercato[comune] = livello + 1
		"mura":
			mura[comune] = livello + 1
			guarnigione[comune] = _guarnigione_base(comune)
		"strada":
			strada[comune] = livello + 1
	return ""


func costo_recluta(forza: float) -> float:
	return forza * COSTO_RECLUTA_UOMO


func max_reclutabili(comune: int) -> int:
	return int(pop[comune] * 0.05)


## Ritorna l'id dell'esercito che riceve le reclute, oppure -1.
func recluta(f: int, comune: int, forza: float) -> int:
	if not fazione_viva(f) or comune < 0 or comune >= n_comuni or proprietario[comune] != f:
		return -1
	forza = minf(forza, float(max_reclutabili(comune)))
	if forza < 50.0:
		return -1
	var costo := costo_recluta(forza)
	if float(fazioni[f]["tesoro"]) < costo:
		return -1
	var h := hex_principale[comune]
	if h < 0:
		return -1
	fazioni[f]["tesoro"] = float(fazioni[f]["tesoro"]) - costo
	pop[comune] -= forza * 0.5  # una parte degli uomini lascia il lavoro dei campi
	for e in eserciti:
		if int(e["fazione"]) == f and int(e["hex"]) == h:
			var totale := float(e["forza"]) + forza
			e["morale"] = (float(e["morale"]) * float(e["forza"]) + 0.8 * forza) / totale
			e["forza"] = totale
			return int(e["id"])
	var nuovo := _crea_esercito(f, h, forza)
	esercito(nuovo)["morale"] = 0.8
	return nuovo


func scioglie_esercito(f: int, id_esercito: int) -> bool:
	for k in eserciti.size():
		var e: Dictionary = eserciti[k]
		if int(e["id"]) == id_esercito and int(e["fazione"]) == f:
			var c := hex_comune[int(e["hex"])]
			if c >= 0 and proprietario[c] == f:
				pop[c] += float(e["forza"]) * 0.5
			eserciti.remove_at(k)
			return true
	return false


## Congeda parte degli uomini di un esercito (almeno 50 restano in servizio, altrimenti si scioglie).
func congeda(f: int, id_esercito: int, uomini: float) -> bool:
	var e := esercito(id_esercito)
	if e.is_empty() or int(e["fazione"]) != f or uomini <= 0.0:
		return false
	if float(e["forza"]) - uomini < 50.0:
		return scioglie_esercito(f, id_esercito)
	e["forza"] = float(e["forza"]) - uomini
	var c := hex_comune[int(e["hex"])]
	if c >= 0 and proprietario[c] == f:
		pop[c] += uomini * 0.5
	return true


func muovi_esercito(f: int, id_esercito: int, hex_obiettivo: int) -> bool:
	var e := esercito(id_esercito)
	if e.is_empty() or int(e["fazione"]) != f or hex_obiettivo < 0 or hex_obiettivo >= hex_q.size():
		return false
	if _astar.is_point_disabled(hex_obiettivo):
		return false
	e["obiettivo"] = hex_obiettivo
	return true


func percorso(id_esercito: int) -> PackedInt64Array:
	var e := esercito(id_esercito)
	if e.is_empty() or int(e["obiettivo"]) < 0:
		return PackedInt64Array()
	return _astar.get_id_path(int(e["hex"]), int(e["obiettivo"]))


func puo_dichiarare_guerra(a: int, b: int) -> bool:
	return fazione_viva(a) and fazione_viva(b) and a != b and stato_diplo(a, b) != Diplo.GUERRA \
		and stato_diplo(a, b) != Diplo.FEDERAZIONE and anno >= tregua_fino[a * fazioni.size() + b]


func dichiara_guerra(a: int, b: int) -> bool:
	if not puo_dichiarare_guerra(a, b):
		return false
	var n := fazioni.size()
	var tradimento := stato_diplo(a, b) == Diplo.ALLEANZA
	_imposta_diplo(a, b, Diplo.GUERRA)
	commercio[a * n + b] = 0
	commercio[b * n + a] = 0
	tributo[a * n + b] = 0.0
	tributo[b * n + a] = 0.0
	_cambia_relazione(b, a, -40.0)
	_cambia_fiducia(b, a, -30.0)
	for c in n:
		if c != a and c != b and fazione_viva(c):
			_cambia_relazione(c, a, -5.0)
			if tradimento:
				_cambia_fiducia(c, a, -25.0)
	_registra("%s dichiara guerra %s." % [nome_fazione(a, "", true), nome_fazione(b, "a")], [a, b], "guerra")
	# gli alleati del difensore entrano in guerra
	for c in n:
		if c != a and c != b and alleati(b, c) and puo_dichiarare_guerra(c, a):
			_imposta_diplo(c, a, Diplo.GUERRA)
			_registra("%s onora l'alleanza ed entra in guerra %s." % [nome_fazione(c, "", true), nome_fazione(a, "contro")], [c, a], "guerra")
	return true


## Proposte tra fazioni: pace, alleanza, commercio, tributo, federazione.
## Se il destinatario è il giocatore la proposta resta in attesa e la funzione ritorna false.
func proponi(da: int, a: int, tipo: String) -> bool:
	if not fazione_viva(da) or not fazione_viva(a) or da == a:
		return false
	if not proposta_ammessa(da, a, tipo):
		return false
	if a == giocatore:
		for p in proposte_giocatore:
			if int(p["da"]) == da and str(p["tipo"]) == tipo:
				return false
		proposte_giocatore.append({"da": da, "tipo": tipo, "anno": anno})
		return false
	var accetta := false
	if valutatore != null and valutatore.has_method("valuta_proposta"):
		accetta = bool(valutatore.call("valuta_proposta", self, da, a, tipo))
	if accetta:
		applica_accordo(da, a, tipo)
	else:
		_cambia_relazione(da, a, -2.0)
	return accetta


func proposta_ammessa(da: int, a: int, tipo: String) -> bool:
	var s := stato_diplo(da, a)
	match tipo:
		"pace":
			return s == Diplo.GUERRA
		"alleanza":
			return s == Diplo.PACE
		"commercio":
			return s != Diplo.GUERRA and commercio[da * fazioni.size() + a] == 0
		"tributo":
			return s != Diplo.GUERRA and tributo[a * fazioni.size() + da] == 0.0
		"federazione":
			return s == Diplo.ALLEANZA
	return false


func applica_accordo(da: int, a: int, tipo: String) -> void:
	var n := fazioni.size()
	match tipo:
		"pace":
			_imposta_diplo(da, a, Diplo.PACE)
			tregua_fino[da * n + a] = anno + 10
			tregua_fino[a * n + da] = anno + 10
			fazioni[da]["anni_guerra"] = 0
			fazioni[a]["anni_guerra"] = 0
			_registra("Pace %s e %s." % [nome_fazione(da, "tra"), nome_fazione(a)], [da, a], "diplomazia")
		"alleanza":
			_imposta_diplo(da, a, Diplo.ALLEANZA)
			_registra("Alleanza %s e %s." % [nome_fazione(da, "tra"), nome_fazione(a)], [da, a], "diplomazia")
		"commercio":
			commercio[da * n + a] = 1
			commercio[a * n + da] = 1
			_registra("Patto commerciale %s e %s." % [nome_fazione(da, "tra"), nome_fazione(a)], [da, a], "diplomazia")
		"tributo":
			# chi riceve la proposta (a) versa un tributo annuo a chi propone (da)
			tributo[a * n + da] = maxf(5.0, entrate_stimate(a) * 0.15)
			_registra("%s accetta di versare un tributo %s." % [nome_fazione(a, "", true), nome_fazione(da, "a")], [da, a], "diplomazia")
		"federazione":
			_imposta_diplo(da, a, Diplo.FEDERAZIONE)
			commercio[da * n + a] = 1
			commercio[a * n + da] = 1
			_registra("%s e %s si uniscono in federazione." % [nome_fazione(da, "", true), nome_fazione(a)], [da, a], "diplomazia")
	_cambia_relazione(da, a, 10.0)
	_cambia_relazione(a, da, 10.0)
	_cambia_fiducia(a, da, 5.0)


func rispondi_proposta(indice: int, accetta: bool) -> void:
	if indice < 0 or indice >= proposte_giocatore.size():
		return
	var p: Dictionary = proposte_giocatore[indice]
	proposte_giocatore.remove_at(indice)
	var da := int(p["da"])
	if not fazione_viva(da) or not proposta_ammessa(da, giocatore, str(p["tipo"])):
		return
	if accetta:
		applica_accordo(da, giocatore, str(p["tipo"]))
	else:
		_cambia_relazione(da, giocatore, -5.0)


## Annessione pacifica di una comunità indipendente confinante.
func probabilita_annessione(f: int, comune: int) -> float:
	if not fazione_viva(f) or comune < 0 or comune >= n_comuni or proprietario[comune] != -1:
		return 0.0
	var confina := false
	for v in vicini[comune]:
		if proprietario[v] == f:
			confina = true
			break
	if not confina:
		return 0.0
	var cap := int(fazioni[f]["capitale"])
	var dist := centro[comune].distance_to(centro[cap]) if cap >= 0 else 50.0
	var p := 0.15 + 0.03 * float(fazioni[f]["governante"]["diplomazia"]) + float(fazioni[f]["prestigio"]) * 0.005
	p -= dist * 0.006
	if cap >= 0 and macro[comune] == macro[cap]:
		p += 0.15
	p -= pop[comune] / 20000.0
	return clampf(p, 0.02, 0.85)


func costo_annessione(comune: int) -> float:
	return 10.0 + pop[comune] / 50.0


func proponi_annessione(f: int, comune: int) -> bool:
	var p := probabilita_annessione(f, comune)
	if p <= 0.0:
		return false
	var costo := costo_annessione(comune)
	if float(fazioni[f]["tesoro"]) < costo:
		return false
	fazioni[f]["tesoro"] = float(fazioni[f]["tesoro"]) - costo
	if rng.randf() < p:
		_annetti(comune, f, true)
		return true
	_registra("%s respinge le offerte %s." % [nomi[comune], nome_fazione(f, "di")], [f], "diplomazia", comune)
	return false


# =============================================================================
# Simulazione
# =============================================================================

## Simula un turno (5 anni). Ritorna le voci di cronaca prodotte nel turno.
func simula_turno() -> Array[Dictionary]:
	var inizio := cronaca.size()
	for k in ANNI_PER_TURNO:
		if partita_finita:
			break
		_simula_anno()
	turno += 1
	var nuove: Array[Dictionary] = []
	for i in range(inizio, cronaca.size()):
		nuove.append(cronaca[i])
	return nuove


func _simula_anno() -> void:
	_fase_economia()
	_fase_fisco()
	_fase_lealta()
	_fase_militare()
	_fase_diplomazia()
	_fase_eventi()
	_fase_governanti()
	_aggiorna_nebbia()
	anno += 1
	if anno >= anno_fine and not partita_finita:
		partita_finita = true
		var migliore := -1
		for f in fazioni.size():
			if fazione_viva(f) and (migliore < 0 or punteggio(f) > punteggio(migliore)):
				migliore = f
		if migliore >= 0:
			esito = "Anno %d: la cronaca si chiude. Il primato spetta %s." % [anno, nome_fazione(migliore, "a")]
		else:
			esito = "Anno %d: la cronaca si chiude." % anno
		_registra(esito, [], "storia")


func _fase_economia() -> void:
	var n_f := fazioni.size()
	var bonus_commercio := PackedFloat32Array()
	bonus_commercio.resize(n_f)
	var quota_vendita := PackedFloat32Array()
	quota_vendita.resize(n_f)
	var in_guerra_f := PackedByteArray()
	in_guerra_f.resize(n_f)
	for a in n_f:
		var partner := 0
		for b in n_f:
			if commercio[a * n_f + b] == 1:
				partner += 1
			if diplo[a * n_f + b] == Diplo.GUERRA:
				in_guerra_f[a] = 1
		bonus_commercio[a] = minf(0.15, partner * 0.04)
		quota_vendita[a] = minf(0.6, QUOTA_VENDITA_BASE + QUOTA_VENDITA_PARTNER * partner)
	var offerta := 0.0
	var domanda := 0.0
	for i in n_comuni:
		var t := terreno[i]
		var mille := pop[i] / 1000.0
		var f := proprietario[i]
		var n_ris := 0
		var mask := risorse_mask[i]
		while mask != 0:
			n_ris += mask & 1
			mask >>= 1
		var molt := 1.0 + 0.15 * mercato[i] + 0.05 * strada[i] + 0.04 * n_ris + BONUS_APPRODO * approdo[i]
		if f >= 0:
			molt *= _efficienza_amministrativa(f) + bonus_commercio[f]
		if assedio[i] > 0.0:
			molt *= 0.5
		var rendita := rendita_base[i] * minf(1.0, pop[i] / ABITANTI_RENDITA)
		produzione[i] = (mille * PRODUZIONE_PER_MILLE[t] + rendita) * molt
		var cibo_extra := 0.15 if (ha_risorsa(i, "cereali") or ha_risorsa(i, "bestiame") or ha_risorsa(i, "pesce")) else 0.0
		var cibo := mille * (CIBO_PER_MILLE[t] + cibo_extra) * (1.0 - malus_raccolto[i])
		saldo_cibo[i] = cibo - mille
		offerta += cibo
		domanda += mille
		malus_raccolto[i] = 0.0
	prezzo_cibo = PREZZO_CIBO_BASE * clampf(domanda / maxf(offerta, 0.001), 0.5, 3.0)
	# compensazione del cibo dentro la fazione; il deficit residuo si compra al mercato
	var saldo_f := PackedFloat32Array()
	saldo_f.resize(n_f)
	for i in n_comuni:
		if proprietario[i] >= 0:
			saldo_f[proprietario[i]] += saldo_cibo[i]
	# il surplus di cibo diventa denaro solo vendendolo: la quota cresce con i patti commerciali
	for f in n_f:
		if saldo_f[f] > 0.0 and fazione_viva(f):
			fazioni[f]["tesoro"] = float(fazioni[f]["tesoro"]) + saldo_f[f] * prezzo_cibo * quota_vendita[f]
	for i in n_comuni:
		var f := proprietario[i]
		var deficit := 0.0
		if saldo_cibo[i] < 0.0 and (f < 0 or saldo_f[f] < 0.0):
			deficit = -saldo_cibo[i]
		var fame := 0.0
		if deficit > 0.0:
			var costo := deficit * prezzo_cibo
			if f >= 0 and float(fazioni[f]["tesoro"]) >= costo:
				fazioni[f]["tesoro"] = float(fazioni[f]["tesoro"]) - costo
			elif ricchezza[i] >= costo:
				ricchezza[i] -= costo
			else:
				fame = deficit / maxf(pop[i] / 1000.0, 0.001)
		# demografia logistica: le città dense superano la capacità agricola grazie ai mercati
		var capacita := area[i] * CAPACITA_KM2[terreno[i]] * (1.0 + 0.1 * mercato[i])
		if pop[i] > 15000.0:
			capacita = maxf(capacita, pop[i] * 1.05)
		var crescita := 0.006 * (1.0 - pop[i] / maxf(capacita, 1.0)) - fame * 0.05
		if f >= 0 and in_guerra_f[f] == 1:
			crescita -= 0.002
		pop[i] = maxf(50.0, pop[i] * (1.0 + crescita))
		if fame > 0.0:
			lealta[i] = maxf(0.0, lealta[i] - minf(0.2, fame))


func _fase_fisco() -> void:
	var n_f := fazioni.size()
	for i in n_comuni:
		var f := proprietario[i]
		var al := float(fazioni[f]["aliquota"]) if f >= 0 else 0.08
		var gettito := produzione[i] * al
		if f >= 0:
			fazioni[f]["tesoro"] = float(fazioni[f]["tesoro"]) + gettito * _efficienza_amministrativa(f)
		ricchezza[i] = minf(ricchezza[i] + produzione[i] * (1.0 - al) * 0.05, pop[i] / 1000.0 * 50.0)
		guarnigione[i] = minf(guarnigione[i] + _guarnigione_base(i) * 0.2, _guarnigione_base(i))
	for e in eserciti:
		var f := int(e["fazione"])
		fazioni[f]["tesoro"] = float(fazioni[f]["tesoro"]) - float(e["forza"]) * MANTENIMENTO_UOMO
	for a in n_f:
		for b in n_f:
			var t := tributo[a * n_f + b]
			if t > 0.0 and fazione_viva(a) and fazione_viva(b):
				var pagato := minf(t, maxf(0.0, float(fazioni[a]["tesoro"])))
				fazioni[a]["tesoro"] = float(fazioni[a]["tesoro"]) - pagato
				fazioni[b]["tesoro"] = float(fazioni[b]["tesoro"]) + pagato
	for f in n_f:
		if fazione_viva(f) and float(fazioni[f]["tesoro"]) < 0.0:
			# soldo non pagato: diserzioni e malcontento
			for e in eserciti:
				if int(e["fazione"]) == f:
					e["forza"] = float(e["forza"]) * 0.9
					e["morale"] = maxf(0.2, float(e["morale"]) - 0.15)
			for i in n_comuni:
				if proprietario[i] == f:
					lealta[i] = maxf(0.0, lealta[i] - 0.03)


func _fase_lealta() -> void:
	for i in n_comuni:
		var f := proprietario[i]
		if f < 0:
			stato[i] = Stato.AUTONOMO
			continue
		var cap := int(fazioni[f]["capitale"])
		if cap < 0:
			continue
		var obiettivo := 0.78
		obiettivo -= 0.9 * maxf(0.0, float(fazioni[f]["aliquota"]) - 0.10)
		obiettivo -= 0.006 * centro[i].distance_to(centro[cap])
		if macro[i] != macro[cap]:
			obiettivo -= 0.12
		obiettivo += 0.04 * strada[i] + 0.02 * (float(fazioni[f]["governante"]["amministrazione"]) - 5.0)
		if anni_annesso[i] < 10:
			obiettivo -= 0.15
		if i == cap:
			obiettivo += 0.2
		var presidiato := _difensori_presenti(f, i)
		if presidiato:
			obiettivo += 0.08
		lealta[i] = clampf(lealta[i] + (obiettivo - lealta[i]) * 0.3, 0.0, 1.0)
		if anni_annesso[i] < 250:
			anni_annesso[i] += 1
		if lealta[i] < 0.3:
			stato[i] = Stato.RIBELLE
			anni_ribelle[i] = mini(anni_ribelle[i] + 1, 250)
		else:
			anni_ribelle[i] = 0
			if anni_annesso[i] < 10:
				stato[i] = Stato.ANNESSO
			elif lealta[i] >= 0.55:
				stato[i] = Stato.LEALE
			else:
				stato[i] = Stato.INSODDISFATTO
		# secessione: due anni di ribellione senza truppe sul posto
		if stato[i] == Stato.RIBELLE and anni_ribelle[i] >= 2 and i != cap and not presidiato:
			proprietario[i] = -1
			stato[i] = Stato.AUTONOMO
			lealta[i] = 0.6
			anni_ribelle[i] = 0
			guarnigione[i] = _guarnigione_base(i)
			_registra("%s si ribella %s e torna a governarsi da sé." % [nomi[i], nome_fazione(f, "a")], [f], "ribellione", i)
			_verifica_sopravvivenza(f)


func _fase_militare() -> void:
	# 1. movimento lungo il percorso A*, fino ai punti movimento dell'anno
	for e in eserciti:
		var obiettivo := int(e["obiettivo"])
		if obiettivo < 0 or obiettivo == int(e["hex"]):
			e["obiettivo"] = -1
			continue
		var cammino := _astar.get_id_path(int(e["hex"]), obiettivo)
		var punti := PUNTI_MOVIMENTO_ANNO
		var f := int(e["fazione"])
		for k in range(1, cammino.size()):
			var h := int(cammino[k])
			var costo: float = COSTO_MOVIMENTO[hex_terreno[h]]
			var c := hex_comune[h]
			if c >= 0 and strada[c] > 0:
				costo = maxf(1.0, costo - 0.5 * strada[c])
			if attraversa_fiume(int(cammino[k - 1]), h):
				costo += COSTO_FIUME
			if costo > punti:
				break
			var padrone := proprietario[c] if c >= 0 else -1
			if padrone >= 0 and padrone != f and not in_guerra(f, padrone) and not alleati(f, padrone):
				e["obiettivo"] = -1
				break  # niente transito in territori neutrali
			punti -= costo
			e["hex"] = h
			if _nemico_presente(f, h):
				break
		if int(e["hex"]) == obiettivo:
			e["obiettivo"] = -1
	# 2. battaglie tra fazioni in guerra nello stesso esagono
	var risolti := {}
	for e in eserciti:
		var h := int(e["hex"])
		if risolti.has(h):
			continue
		risolti[h] = true
		var presenti := eserciti_in_hex(h)
		if presenti.size() < 2:
			continue
		for x in presenti:
			for y in presenti:
				if float(x["forza"]) >= 50.0 and float(y["forza"]) >= 50.0 and int(x["fazione"]) < int(y["fazione"]) \
						and in_guerra(int(x["fazione"]), int(y["fazione"])) and int(x["hex"]) == h and int(y["hex"]) == h:
					_battaglia(x, y, h)
	_rimuovi_eserciti_distrutti()
	# 3. rifornimenti e assedi
	var assediati := {}
	for e in eserciti:
		var f := int(e["fazione"])
		var h := int(e["hex"])
		var c := hex_comune[h]
		var rifornito := c >= 0 and proprietario[c] == f
		if not rifornito and c >= 0:
			for v in vicini[c]:
				if proprietario[v] == f:
					rifornito = true
					break
		if rifornito:
			e["morale"] = minf(1.0, float(e["morale"]) + 0.15)
		else:
			e["forza"] = float(e["forza"]) * 0.92
			e["morale"] = maxf(0.2, float(e["morale"]) - 0.1)
		if c < 0:
			continue
		var padrone := proprietario[c]
		if padrone == f or (padrone >= 0 and not in_guerra(f, padrone)):
			continue
		assediati[c] = true
		if padrone >= 0 and _difensori_presenti(padrone, c):
			continue
		var difesa := maxf(guarnigione[c], 20.0) * (1.0 + 0.5 * mura[c]) * DIFESA_TERRENO[terreno[c]] * 6.0
		assedio[c] += clampf(float(e["forza"]) * float(e["morale"]) / difesa, 0.05, 1.0)
		e["forza"] = float(e["forza"]) * 0.97
		if assedio[c] >= 1.0:
			_annetti(c, f, false)
			if padrone >= 0:
				_verifica_sopravvivenza(padrone)
	_rimuovi_eserciti_distrutti()
	for i in n_comuni:
		if not assediati.has(i):
			assedio[i] = 0.0
	for f in fazioni.size():
		var guerra := false
		for b in fazioni.size():
			if in_guerra(f, b):
				guerra = true
				break
		if guerra:
			fazioni[f]["anni_guerra"] = int(fazioni[f]["anni_guerra"]) + 1


func _nemico_presente(f: int, h: int) -> bool:
	for e in eserciti:
		if int(e["hex"]) == h and in_guerra(f, int(e["fazione"])):
			return true
	return false


func _difensori_presenti(f: int, comune: int) -> bool:
	for e in eserciti:
		if int(e["fazione"]) == f and hex_comune[int(e["hex"])] == comune:
			return true
	return false


func _battaglia(a: Dictionary, b: Dictionary, h: int) -> void:
	var c := hex_comune[h]
	var fa := int(a["fazione"])
	var fb := int(b["fazione"])
	var pa := float(a["forza"]) * float(a["morale"]) * rng.randf_range(0.85, 1.15)
	var pb := float(b["forza"]) * float(b["morale"]) * rng.randf_range(0.85, 1.15)
	# terreno e mura favoriscono chi difende il proprio comune
	var mult: float = DIFESA_TERRENO[hex_terreno[h]] * (DIFESA_FIUME if lungo_fiume(h) else 1.0)
	if c >= 0 and proprietario[c] == fa:
		pa *= mult * (1.0 + 0.25 * mura[c])
	elif c >= 0 and proprietario[c] == fb:
		pb *= mult * (1.0 + 0.25 * mura[c])
	var rapporto := pa / maxf(pb, 1.0)
	var perdite_a := clampf(0.25 / sqrt(maxf(rapporto, 0.01)), 0.05, 0.9)
	var perdite_b := clampf(0.25 * sqrt(rapporto), 0.05, 0.9)
	a["forza"] = float(a["forza"]) * (1.0 - perdite_a)
	b["forza"] = float(b["forza"]) * (1.0 - perdite_b)
	var vincitore: Dictionary = a if pa >= pb else b
	var vinto: Dictionary = b if pa >= pb else a
	vinto["morale"] = maxf(0.1, float(vinto["morale"]) - 0.35)
	vincitore["morale"] = minf(1.0, float(vincitore["morale"]) + 0.05)
	var fv := int(vincitore["fazione"])
	var fp := int(vinto["fazione"])
	fazioni[fv]["prestigio"] = float(fazioni[fv]["prestigio"]) + 3.0
	fazioni[fp]["prestigio"] = maxf(0.0, float(fazioni[fp]["prestigio"]) - 2.0)
	var luogo := nomi[c] if c >= 0 else "campo aperto"
	_registra("Battaglia presso %s: %s prevale %s." % [luogo, nome_fazione(fv), nome_fazione(fp, "su")], [fv, fp], "battaglia", c)
	# ritirata dello sconfitto verso il proprio comune più vicino
	if float(vinto["forza"]) >= 50.0:
		var rifugio := _hex_rifugio(fp, h)
		if rifugio >= 0:
			vinto["hex"] = rifugio
			vinto["obiettivo"] = -1


func _hex_rifugio(f: int, da_hex: int) -> int:
	var migliore := -1
	var dist := 1 << 30
	for i in n_comuni:
		if proprietario[i] == f and hex_principale[i] >= 0:
			var d := distanza_hex(da_hex, hex_principale[i])
			if d < dist:
				dist = d
				migliore = hex_principale[i]
	return migliore


func _rimuovi_eserciti_distrutti() -> void:
	for k in range(eserciti.size() - 1, -1, -1):
		var e: Dictionary = eserciti[k]
		if float(e["forza"]) < 50.0 or not fazione_viva(int(e["fazione"])):
			eserciti.remove_at(k)


func _annetti(comune: int, f: int, pacifica: bool) -> void:
	var precedente := proprietario[comune]
	proprietario[comune] = f
	stato[comune] = Stato.ANNESSO
	anni_annesso[comune] = 0
	anni_ribelle[comune] = 0
	assedio[comune] = 0.0
	lealta[comune] = 0.55 if pacifica else 0.3
	guarnigione[comune] = _guarnigione_base(comune) * 0.3
	fazioni[f]["prestigio"] = float(fazioni[f]["prestigio"]) + (2.0 if pacifica else 1.0)
	var testo := ""
	if pacifica:
		testo = "%s accetta di passare sotto il governo %s." % [nomi[comune], nome_fazione(f, "di")]
	elif precedente >= 0:
		testo = "%s strappa %s %s." % [nome_fazione(f, "", true), nomi[comune], nome_fazione(precedente, "a")]
	else:
		testo = "%s cede all'assedio %s." % [nomi[comune], nome_fazione(f, "di")]
	var coinvolte: Array = [f]
	if precedente >= 0:
		coinvolte.append(precedente)
	_registra(testo, coinvolte, "annessione", comune)
	if precedente >= 0 and int(fazioni[precedente]["capitale"]) == comune:
		_sposta_capitale(precedente)


func _sposta_capitale(f: int) -> void:
	var migliore := -1
	for i in n_comuni:
		if proprietario[i] == f and (migliore < 0 or pop[i] > pop[migliore]):
			migliore = i
	fazioni[f]["capitale"] = migliore
	if migliore >= 0:
		_registra("%s trasferisce il governo a %s." % [nome_fazione(f, "", true), nomi[migliore]], [f], "politica", migliore)


func _verifica_sopravvivenza(f: int) -> void:
	if not fazione_viva(f):
		return
	for i in n_comuni:
		if proprietario[i] == f:
			var cap := int(fazioni[f]["capitale"])
			if cap < 0 or proprietario[cap] != f:
				_sposta_capitale(f)
			return
	fazioni[f]["viva"] = false
	fazioni[f]["capitale"] = -1
	var n := fazioni.size()
	for b in n:
		if b != f:
			_imposta_diplo(f, b, Diplo.PACE)
			tributo[f * n + b] = 0.0
			tributo[b * n + f] = 0.0
			commercio[f * n + b] = 0
			commercio[b * n + f] = 0
	_registra("%s cessa di esistere come entità politica." % nome_fazione(f, "", true), [f], "storia")
	if f == giocatore:
		partita_finita = true
		esito = "La tua fazione è scomparsa nel %d." % anno


func _fase_diplomazia() -> void:
	var n := fazioni.size()
	for a in n:
		for b in n:
			if a == b:
				continue
			var k := a * n + b
			# le relazioni tornano lentamente verso la neutralità; commercio e alleanze le sostengono
			relazioni[k] *= 0.97
			if commercio[k] == 1:
				relazioni[k] += 1.5
			if diplo[k] == Diplo.ALLEANZA or diplo[k] == Diplo.FEDERAZIONE:
				relazioni[k] += 2.0
			if diplo[k] == Diplo.GUERRA:
				relazioni[k] -= 3.0
			relazioni[k] = clampf(relazioni[k], -100.0, 100.0)
			fiducia[k] = clampf(fiducia[k] * 0.99, -100.0, 100.0)


func _fase_eventi() -> void:
	# pochi eventi plausibili, aggregati per comune o macro-area
	if rng.randf() < 0.25 and nomi_macro.size() > 0:
		var m := rng.randi() % nomi_macro.size()
		var colpiti := 0
		for i in n_comuni:
			if macro[i] == m and terreno[i] != Terreno.MONTAGNA:
				malus_raccolto[i] = 0.3
				colpiti += 1
		if colpiti > 0:
			_registra("Annata di grandine e piogge %s: il prossimo raccolto sarà scarso." % in_zona(nomi_macro[m]), _fazioni_in_macro(m), "economia")
	if rng.randf() < 0.12:
		var c := rng.randi() % n_comuni
		var focolaio := PackedInt32Array([c])
		focolaio.append_array(vicini[c])
		for i in focolaio:
			pop[i] *= rng.randf_range(0.90, 0.96)
			lealta[i] = maxf(0.0, lealta[i] - 0.05)
		_registra("Febbri e pestilenza colpiscono %s e i dintorni." % nomi[c], _fazioni_di(focolaio), "salute", c)
	if rng.randf() < 0.15:
		var c := rng.randi() % n_comuni
		if terreno[c] == Terreno.PIANURA:
			ricchezza[c] *= 0.7
			malus_raccolto[c] = maxf(malus_raccolto[c], 0.4)
			_registra("Il fiume esce dagli argini presso %s: campi e mulini allagati." % nomi[c], _fazioni_di(PackedInt32Array([c])), "calamita", c)
		elif terreno[c] == Terreno.MONTAGNA:
			ricchezza[c] *= 0.85
			_registra("Una frana interrompe le mulattiere e danneggia le malghe sopra %s." % nomi[c], _fazioni_di(PackedInt32Array([c])), "calamita", c)
	if rng.randf() < 0.2:
		var c := rng.randi() % n_comuni
		if mercato[c] > 0:
			ricchezza[c] += 20.0 * mercato[c]
			_registra("La fiera di %s richiama mercanti da tutta la provincia." % nomi[c], _fazioni_di(PackedInt32Array([c])), "economia", c)


func _fazioni_in_macro(m: int) -> Array:
	var risultato: Array = []
	for i in n_comuni:
		if macro[i] == m and proprietario[i] >= 0 and not risultato.has(proprietario[i]):
			risultato.append(proprietario[i])
	return risultato


func _fazioni_di(lista: PackedInt32Array) -> Array:
	var risultato: Array = []
	for i in lista:
		if proprietario[i] >= 0 and not risultato.has(proprietario[i]):
			risultato.append(proprietario[i])
	return risultato


func _fase_governanti() -> void:
	for f in fazioni.size():
		if not fazione_viva(f):
			continue
		var g: Dictionary = fazioni[f]["governante"]
		g["eta"] = int(g["eta"]) + 1
		var p := 0.006 + maxf(0.0, float(g["eta"]) - 45.0) * 0.004
		if rng.randf() < p:
			var vecchio := str(g["nome"])
			var cap := int(fazioni[f]["capitale"])
			var nuovo := _genera_governante(macro[cap] if cap >= 0 else -1, 28, 50)
			fazioni[f]["governante"] = nuovo
			# successione elettiva comunale: il consiglio sceglie il nuovo console
			var contestata := rng.randf() < 0.25
			var delta := -0.08 if contestata else -0.02
			for i in n_comuni:
				if proprietario[i] == f:
					lealta[i] = clampf(lealta[i] + delta, 0.0, 1.0)
			var testo := "Muore il console %s. Il consiglio %s elegge %s." % [vecchio, nome_fazione(f, "di"), nuovo["nome"]]
			if contestata:
				testo += " L'elezione è contestata dalle famiglie escluse."
			_registra(testo, [f], "successione")


func _aggiorna_nebbia() -> void:
	var n := fazioni.size()
	for f in n:
		var v: PackedByteArray = visibilita[f]
		for i in n_comuni:
			if v[i] == 2:
				v[i] = 1
		if fazione_viva(f):
			for i in n_comuni:
				var p := proprietario[i]
				if p == f or (p >= 0 and alleati(f, p)):
					v[i] = 2
					for w in vicini[i]:
						v[w] = 2
				elif p >= 0 and commercio[f * n + p] == 1 and v[i] == 0:
					v[i] = 1
			for e in eserciti:
				var fe := int(e["fazione"])
				if fe == f or alleati(f, fe):
					var c := hex_comune[int(e["hex"])]
					if c >= 0:
						v[c] = 2
						for w in vicini[c]:
							v[w] = 2
		visibilita[f] = v  # i PackedArray sono copiati per valore: va riassegnato


func _imposta_diplo(a: int, b: int, valore: int) -> void:
	var n := fazioni.size()
	diplo[a * n + b] = valore
	diplo[b * n + a] = valore


func _cambia_relazione(a: int, b: int, delta: float) -> void:
	var k := a * fazioni.size() + b
	relazioni[k] = clampf(relazioni[k] + delta, -100.0, 100.0)


func _cambia_fiducia(a: int, b: int, delta: float) -> void:
	var k := a * fazioni.size() + b
	fiducia[k] = clampf(fiducia[k] + delta, -100.0, 100.0)


func _registra(testo: String, coinvolte: Array, tipo: String, comune: int = -1) -> void:
	cronaca.append({"anno": anno, "testo": testo, "fazioni": PackedInt32Array(coinvolte), "comune": comune, "tipo": tipo})
	if cronaca.size() > 4000:
		var recenti := cronaca.slice(cronaca.size() - 3000)
		cronaca.assign(recenti)


## Voci di cronaca note alla fazione f: la coinvolgono, riguardano un comune noto, o sono generali.
func cronaca_per(f: int, voci: Array[Dictionary]) -> Array[Dictionary]:
	var risultato: Array[Dictionary] = []
	for v in voci:
		var coinvolte: PackedInt32Array = v["fazioni"]
		var c := int(v["comune"])
		if f < 0 or coinvolte.has(f) or (c >= 0 and visibilita[f][c] > 0) or (coinvolte.is_empty() and c < 0):
			risultato.append(v)
	return risultato


# =============================================================================
# Salvataggio (store_var compresso, vedi GameControllerV1)
# =============================================================================

func a_dizionario() -> Dictionary:
	return {
		"formato": "brixia-salvataggio", "versione": 1, "istat_0": istat[0] if n_comuni > 0 else "",
		"n_comuni": n_comuni, "anno": anno, "anno_inizio": anno_inizio, "anno_fine": anno_fine,
		"turno": turno, "seme": seme, "rng_stato": rng.state, "giocatore": giocatore, "difficolta": difficolta,
		"partita_finita": partita_finita, "esito": esito,
		"pop": pop, "ricchezza": ricchezza, "produzione": produzione, "saldo_cibo": saldo_cibo,
		"lealta": lealta, "stato": stato, "proprietario": proprietario, "anni_annesso": anni_annesso,
		"anni_ribelle": anni_ribelle, "mercato": mercato, "mura": mura, "strada": strada,
		"guarnigione": guarnigione, "assedio": assedio, "malus_raccolto": malus_raccolto,
		"fazioni": fazioni, "eserciti": eserciti, "prossimo_esercito": prossimo_esercito,
		"diplo": diplo, "commercio": commercio, "tributo": tributo, "tregua_fino": tregua_fino,
		"relazioni": relazioni, "fiducia": fiducia, "visibilita": visibilita,
		"proposte_giocatore": proposte_giocatore, "cronaca": cronaca, "prezzo_cibo": prezzo_cibo,
	}


func da_dizionario(d: Dictionary) -> bool:
	if str(d.get("formato", "")) != "brixia-salvataggio" or int(d.get("versione", 0)) != 1:
		return false
	if int(d.get("n_comuni", -1)) != n_comuni or str(d.get("istat_0", "")) != (istat[0] if n_comuni > 0 else ""):
		push_warning("SimEngineV1: salvataggio creato con una mappa diversa")
		return false
	anno = d["anno"]
	anno_inizio = d["anno_inizio"]
	anno_fine = d["anno_fine"]
	turno = d["turno"]
	seme = d["seme"]
	rng.seed = seme
	rng.state = d["rng_stato"]
	giocatore = d["giocatore"]
	difficolta = d["difficolta"]
	partita_finita = d["partita_finita"]
	esito = d["esito"]
	pop = d["pop"]
	ricchezza = d["ricchezza"]
	produzione = d["produzione"]
	saldo_cibo = d["saldo_cibo"]
	lealta = d["lealta"]
	stato = d["stato"]
	proprietario = d["proprietario"]
	anni_annesso = d["anni_annesso"]
	anni_ribelle = d["anni_ribelle"]
	mercato = d["mercato"]
	mura = d["mura"]
	strada = d["strada"]
	guarnigione = d["guarnigione"]
	assedio = d["assedio"]
	malus_raccolto = d["malus_raccolto"]
	fazioni.assign(d["fazioni"])
	eserciti.assign(d["eserciti"])
	prossimo_esercito = d["prossimo_esercito"]
	diplo = d["diplo"]
	commercio = d["commercio"]
	tributo = d["tributo"]
	tregua_fino = d["tregua_fino"]
	relazioni = d["relazioni"]
	fiducia = d["fiducia"]
	visibilita.assign(d["visibilita"])
	proposte_giocatore.assign(d["proposte_giocatore"])
	cronaca.assign(d["cronaca"])
	prezzo_cibo = d["prezzo_cibo"]
	return true
