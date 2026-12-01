class_name AiMilitaryDiplomacyV1
extends RefCounted
## IA delle fazioni (RefCounted, nessun nodo).
##
## Usa solo le API d'ordine di SimEngineV1, le stesse del giocatore: nessun bonus nascosto.
## La difficoltà cambia la qualità delle scelte (quanti bersagli valuta, quanto spesso sbaglia),
## mai le risorse. La personalità del governante (ambizione, diplomazia, aggressività,
## capacità amministrativa) orienta fisco, opere, diplomazia e guerra.

const NOMI_DIFFICOLTA: PackedStringArray = ["facile", "normale", "difficile", "esperto"]
const ERRORE: Array[float] = [0.35, 0.2, 0.1, 0.03]      # probabilità di scelta subottimale
const FORZA_MINIMA_IN_PACE := 130.0  # uomini che restano sotto le armi anche in bancarotta
const ORIZZONTE: Array[int] = [3, 6, 12, 24]              # bersagli valutati per esercito

var difficolta: int = 1


func _init(livello: int = 1) -> void:
	difficolta = clampi(livello, 0, 3)


## Pianifica gli ordini di inizio turno per la fazione f.
func pianifica_turno(sim: SimEngineV1, f: int) -> void:
	if not sim.fazione_viva(f):
		return
	var g: Dictionary = sim.fazioni[f]["governante"]
	_fisco(sim, f, g)
	_diplomazia(sim, f, g)
	_opere(sim, f, g)
	_annessioni_pacifiche(sim, f, g)
	_militare(sim, f, g)


func _sbaglia(sim: SimEngineV1) -> bool:
	return sim.rng.randf() < ERRORE[difficolta]


# --- fisco --------------------------------------------------------------------

func _fisco(sim: SimEngineV1, f: int, g: Dictionary) -> void:
	var comuni := sim.comuni_di(f)
	if comuni.is_empty():
		return
	var media := 0.0
	for c in comuni:
		media += sim.lealta[c]
	media /= comuni.size()
	var aliquota := float(sim.fazioni[f]["aliquota"])
	var tesoro := float(sim.fazioni[f]["tesoro"])
	var bilancio := sim.entrate_stimate(f) - sim.spese_stimate(f)
	if media < 0.45:
		aliquota -= 0.02
	elif (tesoro < 60.0 or bilancio < 0.0) and media >= 0.55:
		# si tassa di più solo un territorio soddisfatto; altrimenti il deficit si copre congedando truppe
		aliquota += 0.02
	elif media > 0.7 and int(g["ambizione"]) >= 6:
		aliquota += 0.01
	sim.imposta_aliquota(f, clampf(aliquota, 0.06, 0.25))


# --- opere --------------------------------------------------------------------

func _opere(sim: SimEngineV1, f: int, g: Dictionary) -> void:
	var budget := float(sim.fazioni[f]["tesoro"]) * (0.3 + 0.03 * float(g["amministrazione"]))
	var minacciata := false
	for b in sim.n_fazioni():
		if sim.in_guerra(f, b):
			minacciata = true
			break
	var candidati: Array = []
	for c in sim.comuni_di(f):
		var confine := false
		for v in sim.vicini[c]:
			if sim.proprietario[v] != f:
				confine = true
				break
		# punteggio delle opere: mura ai confini se minacciati, mercati nei comuni produttivi, strade dove la lealtà cala
		candidati.append([sim.produzione[c] * (1.0 - sim.mercato[c] * 0.3), c, "mercato"])
		if confine:
			candidati.append([(30.0 if minacciata else 8.0) * (1.0 - sim.mura[c] * 0.3) + sim.pop[c] / 1000.0, c, "mura"])
		if sim.lealta[c] < 0.55:
			candidati.append([(0.6 - sim.lealta[c]) * 60.0, c, "strada"])
	candidati.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	for k in mini(candidati.size(), 4):
		var voce: Array = candidati[k]
		var costo := sim.costo_edificio(voce[1], voce[2])
		if costo <= budget and sim.costruisci(f, voce[1], voce[2]) == "":
			budget -= costo


# --- annessioni pacifiche -----------------------------------------------------

func _annessioni_pacifiche(sim: SimEngineV1, f: int, g: Dictionary) -> void:
	var tentativi := 1 + int(g["diplomazia"]) / 4
	var migliori: Array = []
	for c in sim.n_comuni:
		var p := sim.probabilita_annessione(f, c)
		if p > 0.0:
			migliori.append([p * (1.0 + sim.produzione[c] / 50.0), c])
	migliori.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	for k in mini(tentativi, migliori.size()):
		var c: int = migliori[k][1]
		var riserva := 80.0 + sim.forza_militare(f) * 0.02
		if float(sim.fazioni[f]["tesoro"]) - sim.costo_annessione(c) > riserva:
			sim.proponi_annessione(f, c)


# --- diplomazia ---------------------------------------------------------------

func _diplomazia(sim: SimEngineV1, f: int, g: Dictionary) -> void:
	var mia_forza := maxf(sim.forza_militare(f), 1.0)
	for b in sim.n_fazioni():
		if b == f or not sim.fazione_viva(b):
			continue
		var rel := sim.relazione(f, b)
		var forza_b := maxf(sim.forza_militare(b), 1.0)
		var confinante := _confinanti(sim, f, b)
		if sim.in_guerra(f, b):
			var stanchezza := int(sim.fazioni[f]["anni_guerra"])
			if stanchezza >= 10 or mia_forza < forza_b * 0.7 or float(sim.fazioni[f]["tesoro"]) < 0.0:
				sim.proponi(f, b, "pace")
			continue
		if not sim.ha_commercio(f, b) and rel > -10.0:
			sim.proponi(f, b, "commercio")
		if sim.stato_diplo(f, b) == SimEngineV1.Diplo.PACE and rel > 35.0 and int(g["diplomazia"]) >= 5:
			sim.proponi(f, b, "alleanza")
		elif sim.stato_diplo(f, b) == SimEngineV1.Diplo.ALLEANZA and rel > 70.0 and int(g["diplomazia"]) >= 7:
			sim.proponi(f, b, "federazione")
		# guerra: ambizioso e aggressivo, più forte, confinante, relazioni fredde
		var spinta := int(g["aggressivita"]) + int(g["ambizione"])
		if confinante and spinta >= 12 and rel < 0.0 and mia_forza > forza_b * 1.4 \
				and sim.puo_dichiarare_guerra(f, b) and not _sbaglia(sim):
			sim.dichiara_guerra(f, b)
		elif confinante and mia_forza > forza_b * 2.0 and rel < 10.0 and int(g["ambizione"]) >= 6:
			sim.proponi(f, b, "tributo")


func _confinanti(sim: SimEngineV1, a: int, b: int) -> bool:
	for c in sim.n_comuni:
		if sim.proprietario[c] != a:
			continue
		for v in sim.vicini[c]:
			if sim.proprietario[v] == b:
				return true
	return false


## Valuta una proposta ricevuta da 'da' per la fazione 'a'. Chiamata da SimEngineV1.proponi
## sia per proposte dell'IA sia per quelle del giocatore: stesse regole per tutti.
func valuta_proposta(sim: SimEngineV1, da: int, a: int, tipo: String) -> bool:
	if not sim.fazione_viva(a):
		return false
	var g: Dictionary = sim.fazioni[a]["governante"]
	var n := sim.n_fazioni()
	var punteggio := sim.relazione(a, da) * 0.5 + sim.fiducia[a * n + da] * 0.5
	var forza_a := maxf(sim.forza_militare(a), 1.0)
	var forza_da := maxf(sim.forza_militare(da), 1.0)
	var rapporto := forza_da / forza_a
	match tipo:
		"pace":
			punteggio += float(sim.fazioni[a]["anni_guerra"]) * 3.0 + (rapporto - 1.0) * 25.0
			punteggio += (5.0 - float(g["aggressivita"])) * 3.0
			if float(sim.fazioni[a]["tesoro"]) < 0.0:
				punteggio += 20.0
		"alleanza":
			punteggio += (float(g["diplomazia"]) - 5.0) * 4.0 - 15.0
			for c in n:
				if c != a and c != da and sim.in_guerra(a, c):
					punteggio += 15.0  # un alleato in più serve
		"commercio":
			punteggio += 15.0 + (float(g["amministrazione"]) - 5.0) * 2.0
		"tributo":
			punteggio += (rapporto - 2.0) * 20.0 - float(g["ambizione"]) * 3.0
		"federazione":
			punteggio += (float(g["diplomazia"]) - 6.0) * 5.0 - float(g["ambizione"]) * 4.0 + 10.0
		_:
			return false
	# l'errore di valutazione dipende dalla difficoltà dell'IA che decide
	punteggio += sim.rng.randf_range(-1.0, 1.0) * 40.0 * ERRORE[difficolta]
	return punteggio > 0.0


# --- militare -----------------------------------------------------------------

func _militare(sim: SimEngineV1, f: int, g: Dictionary) -> void:
	var comuni := sim.comuni_di(f)
	if comuni.is_empty():
		return
	var abitanti := 0.0
	for c in comuni:
		abitanti += sim.pop[c]
	var obiettivo_forza := abitanti * 0.01 * (0.5 + float(g["aggressivita"]) / 10.0)
	var cap := int(sim.fazioni[f]["capitale"])
	_congeda_se_insostenibile(sim, f)
	# reclutamento nei comuni più popolosi, mantenendo una riserva di tesoro
	if sim.forza_militare(f) < obiettivo_forza and cap >= 0:
		var mancante := obiettivo_forza - sim.forza_militare(f)
		var disponibile := float(sim.fazioni[f]["tesoro"]) - 60.0
		var uomini := minf(mancante, disponibile / SimEngineV1.COSTO_RECLUTA_UOMO)
		if uomini >= 50.0:
			sim.recluta(f, cap, uomini)
	var nemici: Array[int] = []
	for b in sim.n_fazioni():
		if sim.in_guerra(f, b):
			nemici.append(b)
	var bersagli := _bersagli(sim, f, nemici, int(g["ambizione"]))
	var assegnati := {}
	for e in sim.eserciti_di(f):
		if float(e["forza"]) < 120.0 or int(e["obiettivo"]) >= 0:
			continue
		var migliore := -1
		var valore := -INF
		var valutati := 0
		for b in bersagli:
			if valutati >= ORIZZONTE[difficolta]:
				break
			var c: int = b[1]
			if assegnati.has(c):
				continue
			var h := sim.hex_principale[c]
			if h < 0:
				continue
			valutati += 1
			var distanza := float(sim.distanza_hex(int(e["hex"]), h))
			var difesa := sim.guarnigione[c] * (1.0 + 0.5 * sim.mura[c])
			if difesa * 1.5 > float(e["forza"]) and sim.proprietario[c] < 0:
				continue
			var v: float = float(b[0]) - distanza * 0.8
			if _sbaglia(sim):
				v += sim.rng.randf_range(-20.0, 20.0)
			if v > valore:
				valore = v
				migliore = c
		if migliore >= 0:
			assegnati[migliore] = true
			sim.muovi_esercito(f, int(e["id"]), sim.hex_principale[migliore])
		elif cap >= 0 and sim.hex_comune[int(e["hex"])] != cap and not nemici.is_empty():
			sim.muovi_esercito(f, int(e["id"]), sim.hex_principale[cap])


## In pace, con il bilancio in rosso e poche riserve, congeda gli uomini che le entrate non pagano.
func _congeda_se_insostenibile(sim: SimEngineV1, f: int) -> void:
	for b in sim.n_fazioni():
		if sim.in_guerra(f, b):
			return
	var entrate := sim.entrate_stimate(f)
	var spese := sim.spese_stimate(f)
	var tesoro := float(sim.fazioni[f]["tesoro"])
	# rimedio d'emergenza: solo quando il tesoro non copre due turni di deficit
	if spese <= entrate or tesoro > (spese - entrate) * 10.0:
		return
	var eccesso := (spese - entrate) / SimEngineV1.MANTENIMENTO_UOMO
	var propri := sim.eserciti_di(f)
	propri.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["forza"]) > float(y["forza"]))
	for e in propri:
		if eccesso <= 0.0:
			break
		var tolti := minf(eccesso, float(e["forza"]) - FORZA_MINIMA_IN_PACE)
		if tolti >= 10.0:
			sim.congeda(f, int(e["id"]), tolti)
			eccesso -= tolti


## Bersagli ordinati per valore: comuni nemici (in guerra) e comunità indipendenti confinanti.
func _bersagli(sim: SimEngineV1, f: int, nemici: Array[int], ambizione: int) -> Array:
	var lista: Array = []
	for c in sim.n_comuni:
		var p := sim.proprietario[c]
		if p == f:
			continue
		var confina := false
		for v in sim.vicini[c]:
			if sim.proprietario[v] == f:
				confina = true
				break
		if not confina:
			continue
		var valore := sim.produzione[c] + sim.pop[c] / 500.0
		if p >= 0 and nemici.has(p):
			valore += 30.0
			if int(sim.fazioni[p]["capitale"]) == c:
				valore += 20.0
		elif p < 0 and ambizione >= 4:
			valore += float(ambizione) * 2.0
		else:
			continue
		lista.append([valore, c])
	lista.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	return lista
