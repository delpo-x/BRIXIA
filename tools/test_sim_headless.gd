extends SceneTree
## Test headless della simulazione: carica i dati v1, gioca una campagna completa solo IA,
## verifica invarianti e salvataggio/caricamento.
## Uso:  godot --headless --path . --script res://tools/test_sim_headless.gd

const PERCORSO_COMUNI := "res://data/map/brescia_comuni_v1.json"
const PERCORSO_HEX := "res://data/map/brescia_hexgrid_v1.json"

var errori: int = 0


func _init() -> void:
	var doc_comuni: Dictionary = _leggi(PERCORSO_COMUNI)
	var doc_hex: Dictionary = _leggi(PERCORSO_HEX)
	_verifica(not doc_comuni.is_empty() and not doc_hex.is_empty(), "dati cartografici leggibili")
	var sim := SimEngineV1.new()
	_verifica(sim.carica_mappa(doc_comuni, doc_hex), "carica_mappa")
	_verifica(sim.n_comuni == 205, "205 comuni (trovati %d)" % sim.n_comuni)
	for i in sim.n_comuni:
		if sim.hex_di_comune[i].is_empty():
			_verifica(false, "il comune %d ha almeno un esagono" % i)
			break
	var ia := AiMilitaryDiplomacyV1.new(2)
	sim.valutatore = ia
	sim.avvia_scenario_comunale(1167)
	sim.imposta_giocatore(-1)
	var t0 := Time.get_ticks_msec()
	var turni := 0
	while not sim.partita_finita and turni < 40:
		for f in sim.n_fazioni():
			ia.pianifica_turno(sim, f)
		sim.simula_turno()
		turni += 1
		_invarianti(sim)
	var ms := Time.get_ticks_msec() - t0
	print("Campagna IA: %d turni, anno %d, %d ms totali (%.1f ms/turno)" % [turni, sim.anno, ms, float(ms) / maxi(turni, 1)])
	for f in sim.n_fazioni():
		print("  %-34s viva=%s comuni=%3d tesoro=%7.1f forza=%6.0f punteggio=%7.1f" % [
			sim.fazioni[f]["nome"], sim.fazione_viva(f), sim.comuni_di(f).size(),
			float(sim.fazioni[f]["tesoro"]), sim.forza_militare(f), sim.punteggio(f)])
	var tipi := {}
	for v in sim.cronaca:
		tipi[v["tipo"]] = int(tipi.get(v["tipo"], 0)) + 1
	print("  cronaca: ", tipi)
	print("  esito: ", sim.esito)
	# salvataggio e ricaricamento
	var percorso := "user://test_salvataggio.sav"
	var file := FileAccess.open_compressed(percorso, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	file.store_var(sim.a_dizionario())
	file.close()
	var dim := FileAccess.open(percorso, FileAccess.READ).get_length()
	var lettura := FileAccess.open_compressed(percorso, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var dati: Variant = lettura.get_var()
	lettura.close()
	var sim2 := SimEngineV1.new()
	sim2.carica_mappa(doc_comuni, doc_hex)
	_verifica(sim2.da_dizionario(dati), "ricaricamento del salvataggio")
	_verifica(sim2.anno == sim.anno and sim2.proprietario == sim.proprietario, "stato identico dopo il ricaricamento")
	print("  salvataggio: %d byte" % dim)
	print("ESITO TEST: ", "OK" if errori == 0 else "%d ERRORI" % errori)
	quit(0 if errori == 0 else 1)


func _invarianti(sim: SimEngineV1) -> void:
	for i in sim.n_comuni:
		if sim.pop[i] < 0.0 or is_nan(sim.pop[i]) or sim.lealta[i] < 0.0 or sim.lealta[i] > 1.0:
			_verifica(false, "valori del comune %d validi (anno %d)" % [i, sim.anno])
			return
		if sim.proprietario[i] >= 0 and not sim.fazione_viva(sim.proprietario[i]):
			_verifica(false, "comune %d appartiene a una fazione viva" % i)
			return
	for e in sim.eserciti:
		if int(e["hex"]) < 0 or int(e["hex"]) >= sim.hex_q.size() or is_nan(float(e["forza"])):
			_verifica(false, "esercito %d valido" % int(e["id"]))
			return
	# un governante incompleto genera errori di script che non fermano la simulazione
	for f in sim.n_fazioni():
		var g: Dictionary = sim.fazioni[f]["governante"]
		for campo in ["nome", "eta", "ambizione", "diplomazia", "aggressivita", "amministrazione"]:
			if not g.has(campo):
				_verifica(false, "governante della fazione %d completo (manca %s)" % [f, campo])
				return
		if str(g["nome"]).split(" ").size() < 2:
			_verifica(false, "governante della fazione %d con nome e casata" % f)
			return


func _leggi(percorso: String) -> Dictionary:
	var testo := FileAccess.get_file_as_string(percorso)
	var dati: Variant = JSON.parse_string(testo)
	return dati if dati is Dictionary else {}


func _verifica(condizione: bool, descrizione: String) -> void:
	if not condizione:
		errori += 1
		printerr("FALLITO: ", descrizione)
