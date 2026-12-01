extends SceneTree
## Prova di resistenza dell'HUD (solo sviluppo, non fa parte del gioco).
## Mette nella simulazione dati realistici ma sfavorevoli (nomi lunghi, cifre grandi, tante voci,
## fazione eliminata, liste vuote o di un solo elemento) e fotografa ogni schermata in più formati.
##
## Uso (serve una finestra, non --headless):
##   godot --path . --script res://tools/stress_hud_v1.gd -- <cartella_png> [stati] [formati]
## stati:   demo,peggiore,vuoto,uno        formati: desktop,desktop200,telefono,telefono200,orizzontale
## fattore: pixel fisici per punto logico (1 = predefinito; 3 = telefono reale ad alta densità)

const FORMATI := {
	"desktop": [Vector2i(1400, 860), 0],
	"desktop200": [Vector2i(1280, 720), 4],
	"telefono": [Vector2i(390, 844), 0],
	"telefono200": [Vector2i(390, 844), 4],
	"orizzontale": [Vector2i(844, 390), 0],
}

var _main: Node
var _ctrl: GameControllerV1
var _hud: AdaptiveHudV1
var _out := ""


func _init() -> void:
	_esegui.call_deferred()


func _attendi(n: int = 4) -> void:
	for i in n:
		await process_frame


func _foto(nome: String) -> void:
	await _attendi(5)
	root.get_viewport().get_texture().get_image().save_png(_out.path_join(nome + ".png"))


func _esegui() -> void:
	var arg := OS.get_cmdline_user_args()
	_out = arg[0] if arg.size() > 0 else "user://stress"
	DirAccess.make_dir_recursive_absolute(_out)
	var stati := (arg[1] if arg.size() > 1 else "demo,peggiore,vuoto,uno").split(",")
	var formati := (arg[2] if arg.size() > 2 else "desktop,desktop200,telefono,telefono200,orizzontale").split(",")
	_main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(_main)
	await _attendi(10)
	_ctrl = _main.get_node("Controller")
	_hud = _main.get_node("HUD")
	var fattore := float(arg[3]) if arg.size() > 3 else 1.0
	_hud.fattore_schermo = fattore  # 390×844 punti = un telefono comune, a qualsiasi densità
	for formato in formati:
		var f: Array = FORMATI[formato]
		root.size = Vector2i(Vector2(f[0]) * fattore)
		_hud.scala_testo = int(f[1])
		await _attendi(6)
		_hud._adatta()
		for stato in stati:
			await _scena(stato, "%s_%s" % [stato, formato])
	_hud.scala_testo = 0
	quit()


# ----------------------------------------------------------------------------- dati

func _prepara(stato: String) -> Dictionary:
	_ctrl.nuova_partita(2, 1)  # Riviera del Garda: il nome di fazione più lungo
	var sim := _ctrl.sim
	var f := _ctrl.giocatore
	var c := sim.nomi.find("Calvagese della Riviera")  # il nome di comune più lungo
	var info := {"comune": c, "voci": [] as Array[Dictionary], "esercito": -1}
	match stato:
		"demo":
			c = int(sim.fazioni[f]["capitale"])
			info["comune"] = c
			info["voci"] = sim.cronaca_per(f, sim.cronaca)
		"peggiore":
			sim.proprietario[c] = f
			sim.pop[c] = 201342.0             # Brescia oggi: il massimo del dataset
			sim.assedio[c] = 0.73
			sim.mercato[c] = 3
			sim.fazioni[f]["tesoro"] = 1234567.0
			sim.anno = 1292
			sim.turno = 24
			var g: Dictionary = sim.fazioni[f]["governante"]
			g["nome"] = "Guglielmo Confalonieri"
			g["eta"] = 77
			sim.fazioni[1]["viva"] = false     # Val Trompia eliminata
			for k in 6:
				var id := sim._crea_esercito(f, sim.hex_principale[c], 12345.0 - k)
				sim.eserciti[sim.eserciti.size() - 1]["nome"] = "Milizia %d" % (1281 + k)
				info["esercito"] = id
			for b in sim.n_fazioni():
				if b != f:
					sim.proposte_giocatore.append({"da": b, "tipo": "federazione", "anno": 1292})
			var testi := [
				"Una frana interrompe le mulattiere e danneggia le malghe sopra Saviore dell'Adamello.",
				"Il fiume esce dagli argini presso San Gervasio Bresciano: campi e mulini allagati.",
				"La Comunità della Riviera del Garda dichiara guerra alla Comunità di Valle Camonica.",
				"Calvagese della Riviera si ribella alla Comunità della Riviera del Garda e torna a governarsi da sé.",
			]
			var tipi := ["calamita", "battaglia", "guerra", "ribellione", "diplomazia", "annessione"]
			var voci: Array[Dictionary] = []
			for k in 60:
				voci.append({"anno": 1288 + k % 5, "testo": testi[k % testi.size()], "tipo": tipi[k % tipi.size()]})
			info["voci"] = voci
		"vuoto":
			sim.visibilita[f][c] = 0  # comune mai esplorato
			sim.fazioni[f]["tesoro"] = 0.0
			sim.proposte_giocatore.clear()
		"uno":
			sim.proprietario[c] = f
			sim.pop[c] = 1.0
			sim.guarnigione[c] = 1.0
			sim.fazioni[f]["tesoro"] = 1.0
			info["esercito"] = sim._crea_esercito(f, sim.hex_principale[c], 50.0)
			sim.proposte_giocatore.append({"da": 0, "tipo": "pace", "anno": 1167})
			info["voci"] = [{"anno": 1167, "testo": "Un quinquennio tranquillo.", "tipo": "economia"}] as Array[Dictionary]
			for i in sim.n_comuni:  # una sola terra: "1 comuni"?
				if sim.proprietario[i] == f and i != c:
					sim.proprietario[i] = -1
	_ctrl._aggiorna()
	return info


func _scena(stato: String, prefisso: String) -> void:
	var info := _prepara(stato)
	var sim := _ctrl.sim
	var f := _ctrl.giocatore
	_hud.chiudi_finestra()
	_ctrl._seleziona_comune(int(info["comune"]))
	_hud.mostra_mirino(stato == "peggiore")
	if stato == "peggiore":
		_hud.mostra_messaggio("Il fiume esce dagli argini presso San Gervasio Bresciano: campi e mulini allagati.")
	else:
		_hud.mostra_messaggio("Guidi %s." % sim.fazioni[f]["nome"])
	await _foto(prefisso + "_1comune")
	if int(info["esercito"]) >= 0:
		_ctrl._seleziona_esercito(int(info["esercito"]))
		await _foto(prefisso + "_2esercito")
	_hud.mostra_diplomazia(sim, f)
	await _foto(prefisso + "_3diplomazia")
	if stato == "peggiore":
		_hud._chiedi_fine_turno()
		await _foto(prefisso + "_9conferma")
	_hud.mostra_resoconto("Resoconto 1287–1291", info["voci"], sim, f)
	await _foto(prefisso + "_4resoconto")
	_hud.mostra_governo(sim, f)
	await _foto(prefisso + "_5governo")
	var desc := PackedStringArray(["vuoto", "vuoto", "vuoto", "vuoto"])
	if stato == "peggiore":
		desc = PackedStringArray(["Comunità della Riviera del Garda, anno 1292", "Comunità della Riviera del Garda, anno 1287",
			"Comunità di Valle Camonica, anno 1212", "Comunità della Bassa, anno 1167"])
	_hud.mostra_salvataggi(desc, ProjectSettings.globalize_path("user://saves"))
	await _foto(prefisso + "_6salvataggi")
	if _hud.compatto:
		_hud.mostra_menu_comandi()
		await _foto(prefisso + "_8comandi")
	if stato == "peggiore":
		sim.fazioni[f]["viva"] = false  # il giocatore eliminato
		_hud.chiudi_finestra()
		_ctrl._aggiorna()
		await _foto(prefisso + "_7eliminato")
	_hud.chiudi_finestra()
