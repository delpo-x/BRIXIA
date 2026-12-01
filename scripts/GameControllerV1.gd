class_name GameControllerV1
extends Node
## Orchestrazione: carica i dati, collega mappa/camera/HUD alla simulazione, traduce l'input in
## ordini, gestisce fine turno e salvataggi. Unico punto che modifica lo stato di gioco.

const PERCORSO_COMUNI := "res://data/map/brescia_comuni_v1.json"
const PERCORSO_HEX := "res://data/map/brescia_hexgrid_v1.json"
const CARTELLA_SALVATAGGI := "user://saves"
const N_SLOT := 4  # 0 = autosalvataggio, 1-3 manuali

var mappa: MapDualLayerV1
var camera: MapCameraV1
var hud: AdaptiveHudV1

var sim: SimEngineV1 = null
var ia: AiMilitaryDiplomacyV1 = AiMilitaryDiplomacyV1.new(1)
var giocatore: int = -1

var _doc_comuni: Dictionary = {}
var _doc_hex: Dictionary = {}
var _comune_sel: int = -1
var _esercito_sel: int = -1
var _modalita_muovi: bool = false
var _ultimo_resoconto: Array[Dictionary] = []
var _titolo_resoconto: String = "Cronaca"
var _in_simulazione: bool = false


func _ready() -> void:
	_doc_comuni = _leggi_json(PERCORSO_COMUNI)
	_doc_hex = _leggi_json(PERCORSO_HEX)
	if _doc_comuni.is_empty() or _doc_hex.is_empty():
		push_error("Dati cartografici mancanti: esegui tools/genera_mappa_brescia.py")
		hud.mostra_messaggio("Dati cartografici mancanti: esegui tools/genera_mappa_brescia.py", 30.0)
		return
	mappa.imposta_dati(_doc_comuni, _doc_hex)
	camera.filtro_interfaccia = hud.punto_su_interfaccia
	camera.adatta_a(mappa.rettangolo())
	mappa.imposta_zoom(camera.zoom.x)
	camera.tocco.connect(_on_tocco)
	camera.zoom_cambiato.connect(mappa.imposta_zoom)
	hud.nuova_partita_richiesta.connect(nuova_partita)
	hud.carica_richiesta.connect(carica)
	hud.salva_richiesta.connect(salva)
	hud.livello_scelto.connect(mappa.imposta_livello)
	hud.esagoni_commutati.connect(mappa.imposta_esagoni)
	hud.azione_comune.connect(_on_azione_comune)
	hud.azione_esercito.connect(_on_azione_esercito)
	hud.aliquota_cambiata.connect(_on_aliquota)
	hud.diplomazia_azione.connect(_on_diplomazia)
	hud.risposta_proposta.connect(_on_risposta_proposta)
	hud.pannello_richiesto.connect(_on_pannello)
	hud.fine_turno_richiesta.connect(_fine_turno_con_attesa)
	hud.annulla_richiesto.connect(_on_annulla)
	camera.tastiera.connect(hud.mostra_mirino)
	_mostra_menu(FileAccess.file_exists(_percorso_slot(0)))


## Menu iniziale con l'anteprima della mappa (stato iniziale, nessun giocatore, nessuna nebbia).
func _mostra_menu(autosalvataggio: bool) -> void:
	var anteprima := _nuova_sim()
	anteprima.avvia_scenario_comunale(1167)
	mappa.aggiorna_stato(anteprima, -1)
	var nomi := PackedStringArray()
	for fz in anteprima.fazioni:
		nomi.append(str(fz["nome"]))
	hud.mostra_menu_iniziale(nomi, anteprima.dati_di_prova, autosalvataggio)


func _leggi_json(percorso: String) -> Dictionary:
	if not FileAccess.file_exists(percorso):
		return {}
	var dati: Variant = JSON.parse_string(FileAccess.get_file_as_string(percorso))
	return dati if dati is Dictionary else {}


func _nuova_sim() -> SimEngineV1:
	var s := SimEngineV1.new()
	s.carica_mappa(_doc_comuni, _doc_hex)
	s.valutatore = ia
	return s


# =============================================================================
# Partita
# =============================================================================

func nuova_partita(fazione: int, difficolta: int) -> void:
	sim = _nuova_sim()
	sim.avvia_scenario_comunale(int(Time.get_unix_time_from_system()) % 100000)
	sim.difficolta = difficolta
	ia.difficolta = difficolta
	giocatore = fazione
	sim.imposta_giocatore(fazione)
	hud.chiudi_finestra()
	_deseleziona()
	_aggiorna()
	var cap := int(sim.fazioni[fazione]["capitale"])
	if cap >= 0:
		camera.centra_su(mappa.to_global(mappa.centro_comune_px(cap)))
		_seleziona_comune(cap)
	_ultimo_resoconto = sim.cronaca_per(giocatore, sim.cronaca)
	_titolo_resoconto = "Anno %d" % sim.anno
	hud.mostra_messaggio("Guidi %s. Buon governo." % sim.nome_fazione(fazione))


## Dal bottone: mostra l'attesa, lascia disegnare un fotogramma, poi simula.
func _fine_turno_con_attesa() -> void:
	if sim == null or sim.partita_finita or _in_simulazione:
		return
	_in_simulazione = true
	hud.mostra_attesa()
	await get_tree().process_frame
	await get_tree().process_frame
	fine_turno()
	_in_simulazione = false


func fine_turno() -> void:
	if sim == null or sim.partita_finita:
		return
	_annulla_movimento()
	var anno_prima := sim.anno
	for f in sim.n_fazioni():
		if f != giocatore and sim.fazione_viva(f):
			ia.pianifica_turno(sim, f)
	var voci := sim.simula_turno()
	_ultimo_resoconto = sim.cronaca_per(giocatore, voci)
	_titolo_resoconto = "Resoconto %d–%d" % [anno_prima, sim.anno - 1]
	hud.mostra_resoconto(_titolo_resoconto, _ultimo_resoconto, sim, giocatore)
	salva(0)
	if _esercito_sel >= 0 and sim.esercito(_esercito_sel).is_empty():
		_esercito_sel = -1
	_aggiorna()
	_riapri_selezione()


func _aggiorna() -> void:
	if sim == null:
		return
	mappa.aggiorna_stato(sim, giocatore)
	hud.aggiorna_barra(sim, giocatore)
	var percorso := sim.percorso(_esercito_sel) if _esercito_sel >= 0 else PackedInt64Array()
	mappa.seleziona_esercito(_esercito_sel, percorso)


func _riapri_selezione() -> void:
	if _esercito_sel >= 0:
		hud.mostra_esercito(sim, giocatore, sim.esercito(_esercito_sel))
	elif _comune_sel >= 0:
		hud.mostra_comune(sim, giocatore, _comune_sel)


# =============================================================================
# Input dalla mappa
# =============================================================================

func _on_tocco(pos_mondo: Vector2) -> void:
	if sim == null or hud.finestra_aperta():
		return
	var locale := mappa.to_local(pos_mondo)
	var h := mappa.hex_a(locale)
	if _modalita_muovi and _esercito_sel >= 0:
		if h >= 0 and sim.muovi_esercito(giocatore, _esercito_sel, h):
			var n := sim.percorso(_esercito_sel).size()
			hud.mostra_messaggio("Ordine di marcia dato: %s di cammino." % AdaptiveHudV1._plurale(maxi(0, n - 1), "esagono", "esagoni") if n > 0 else "Destinazione non raggiungibile.")
		else:
			hud.mostra_messaggio("Destinazione non valida.")
		_annulla_movimento()
		_aggiorna()
		_riapri_selezione()
		return
	if h >= 0:
		for e in sim.eserciti_in_hex(h):
			if int(e["fazione"]) == giocatore and int(e["id"]) != _esercito_sel:
				_seleziona_esercito(int(e["id"]))
				return
	var c := mappa.comune_a(locale)
	if c >= 0:
		_seleziona_comune(c)
	else:
		_deseleziona()


func _seleziona_comune(c: int) -> void:
	_comune_sel = c
	_esercito_sel = -1
	mappa.seleziona_comune(c)
	mappa.seleziona_esercito(-1, PackedInt64Array())
	hud.mostra_comune(sim, giocatore, c)


func _seleziona_esercito(id_esercito: int) -> void:
	var e := sim.esercito(id_esercito)
	if e.is_empty():
		return
	_esercito_sel = id_esercito
	_comune_sel = -1
	mappa.seleziona_comune(-1)
	mappa.seleziona_esercito(id_esercito, sim.percorso(id_esercito))
	hud.mostra_esercito(sim, giocatore, e)


func _deseleziona() -> void:
	_comune_sel = -1
	_esercito_sel = -1
	mappa.seleziona_comune(-1)
	mappa.seleziona_esercito(-1, PackedInt64Array())
	hud.nascondi_pannello()


## Esc senza finestre né focus: prima annulla l'ordine di marcia, poi la selezione.
func _on_annulla() -> void:
	if _modalita_muovi:
		_annulla_movimento()
		hud.mostra_messaggio("Ordine di marcia annullato.")
	else:
		_deseleziona()


func _annulla_movimento() -> void:
	_modalita_muovi = false
	hud.imposta_modalita_movimento(false)


# =============================================================================
# Azioni dall'HUD
# =============================================================================

func _on_azione_comune(azione: String, c: int) -> void:
	if sim == null:
		return
	var esito := ""
	match azione:
		"mercato", "mura", "strada":
			esito = sim.costruisci(giocatore, c, azione)
			if esito == "":
				esito = "Lavori avviati: %s a %s." % [azione, sim.nomi[c]]
		"recluta_100", "recluta_300":
			var quanti := 100.0 if azione == "recluta_100" else 300.0
			var id := sim.recluta(giocatore, c, quanti)
			esito = "Uomini arruolati a %s." % sim.nomi[c] if id >= 0 else "Arruolamento impossibile."
		"annessione":
			if sim.proponi_annessione(giocatore, c):
				esito = "%s accetta di unirsi a noi." % sim.nomi[c]
			else:
				esito = "%s respinge l'offerta." % sim.nomi[c]
		"scheda":
			_seleziona_comune(c)
			return
	hud.mostra_messaggio(esito)
	_aggiorna()
	_seleziona_comune(c)


func _on_azione_esercito(azione: String, id_esercito: int) -> void:
	if sim == null:
		return
	match azione:
		"seleziona":
			_seleziona_esercito(id_esercito)
		"muovi":
			_esercito_sel = id_esercito
			_modalita_muovi = true
			hud.imposta_modalita_movimento(true)
			hud.mostra_messaggio("Tocca l'esagono di destinazione.")
		"ferma":
			var e := sim.esercito(id_esercito)
			if not e.is_empty() and int(e["fazione"]) == giocatore:
				e["obiettivo"] = -1
			_aggiorna()
			_seleziona_esercito(id_esercito)
		"sciogli":
			if sim.scioglie_esercito(giocatore, id_esercito):
				hud.mostra_messaggio("Milizia congedata.")
			_deseleziona()
			_aggiorna()


func _on_aliquota(valore: float) -> void:
	if sim != null:
		sim.imposta_aliquota(giocatore, valore)
		hud.aggiorna_barra(sim, giocatore)


func _on_diplomazia(tipo: String, altra: int) -> void:
	if sim == null:
		return
	if tipo == "guerra":
		if sim.dichiara_guerra(giocatore, altra):
			hud.mostra_messaggio("Guerra dichiarata %s." % sim.nome_fazione(altra, "a"))
	else:
		var accettata := sim.proponi(giocatore, altra, tipo)
		hud.mostra_messaggio("%s %s la proposta di %s." % [sim.nome_fazione(altra, "", true), "accetta" if accettata else "respinge", tipo])
	_aggiorna()
	hud.mostra_diplomazia(sim, giocatore)


func _on_risposta_proposta(indice: int, accetta: bool) -> void:
	if sim == null:
		return
	sim.rispondi_proposta(indice, accetta)
	_aggiorna()
	hud.mostra_diplomazia(sim, giocatore)


func _on_pannello(nome: String) -> void:
	if nome == "salvataggi":
		hud.mostra_salvataggi(_descrizioni_slot(), ProjectSettings.globalize_path(CARTELLA_SALVATAGGI))
		return
	if sim == null:
		return
	match nome:
		"governo":
			hud.mostra_governo(sim, giocatore)
		"diplomazia":
			hud.mostra_diplomazia(sim, giocatore)
		"cronaca":
			hud.mostra_resoconto(_titolo_resoconto, _ultimo_resoconto, sim, giocatore)


# =============================================================================
# Salvataggi: store_var compresso ZSTD in user://saves/slot_N.sav
# =============================================================================

func _percorso_slot(slot: int) -> String:
	return "%s/slot_%d.sav" % [CARTELLA_SALVATAGGI, slot]


func salva(slot: int) -> void:
	if sim == null:
		return
	DirAccess.make_dir_recursive_absolute(CARTELLA_SALVATAGGI)
	var file := FileAccess.open_compressed(_percorso_slot(slot), FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		hud.mostra_messaggio("Salvataggio non riuscito.")
		return
	file.store_var(sim.a_dizionario())
	file.close()
	if slot > 0:
		hud.mostra_messaggio("Partita salvata nello slot %d." % slot)
		hud.mostra_salvataggi(_descrizioni_slot(), ProjectSettings.globalize_path(CARTELLA_SALVATAGGI))


func _leggi_slot(slot: int) -> Dictionary:
	if not FileAccess.file_exists(_percorso_slot(slot)):
		return {}
	var file := FileAccess.open_compressed(_percorso_slot(slot), FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		return {}
	var dati: Variant = file.get_var()
	file.close()
	return dati if dati is Dictionary else {}


func _descrizioni_slot() -> PackedStringArray:
	var risultato := PackedStringArray()
	for slot in N_SLOT:
		var d := _leggi_slot(slot)
		if d.is_empty():
			risultato.append("vuoto")
		else:
			var g := int(d.get("giocatore", -1))
			var fazioni: Array = d.get("fazioni", [])
			var nome: String = str(fazioni[g]["nome"]) if g >= 0 and g < fazioni.size() else "?"
			risultato.append("%s, anno %d" % [nome, int(d.get("anno", 0))])
	return risultato


func carica(slot: int) -> void:
	var dati := _leggi_slot(slot)
	var nuova := _nuova_sim()
	if dati.is_empty() or not nuova.da_dizionario(dati):
		hud.mostra_messaggio("Impossibile caricare lo slot %d." % slot)
		if sim == null:
			_mostra_menu(false)
		return
	sim = nuova
	giocatore = sim.giocatore
	ia.difficolta = sim.difficolta
	hud.chiudi_finestra()
	_deseleziona()
	_aggiorna()
	_ultimo_resoconto = []
	_titolo_resoconto = "Cronaca"
	var cap := int(sim.fazioni[giocatore]["capitale"]) if sim.fazione_viva(giocatore) else -1
	if cap >= 0:
		camera.centra_su(mappa.to_global(mappa.centro_comune_px(cap)))
	hud.mostra_messaggio("Partita caricata: anno %d." % sim.anno)
