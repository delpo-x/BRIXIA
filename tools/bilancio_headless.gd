extends SceneTree
## Misura il bilanciamento su più campagne solo IA con seed diversi.
## Per ogni fazione stampa comuni medi a fine partita, minimo, eliminazioni, punteggio medio
## e come ha guadagnato o perso comuni (da indipendenti, conquiste, ribellioni).
## Uso:  godot --headless --path . --script res://tools/bilancio_headless.gd -- [n_partite] [difficolta]

const PERCORSO_COMUNI := "res://data/map/brescia_comuni_v1.json"
const PERCORSO_HEX := "res://data/map/brescia_hexgrid_v1.json"


func _init() -> void:
	var argomenti := OS.get_cmdline_user_args()
	var n_partite := int(argomenti[0]) if argomenti.size() > 0 else 12
	var livello := int(argomenti[1]) if argomenti.size() > 1 else 2
	var doc_comuni: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PERCORSO_COMUNI))
	var doc_hex: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PERCORSO_HEX))
	var somme := {}
	var nomi_f: PackedStringArray = []
	var vincitori := {}
	for p in n_partite:
		var sim := SimEngineV1.new()
		sim.carica_mappa(doc_comuni, doc_hex)
		var ia := AiMilitaryDiplomacyV1.new(livello)
		sim.valutatore = ia
		sim.avvia_scenario_comunale(1000 + p * 7919)
		sim.imposta_giocatore(-1)
		if nomi_f.is_empty():
			for f in sim.n_fazioni():
				nomi_f.append(str(sim.fazioni[f]["nome"]))
				var n_macro := 0
				for c in sim.n_comuni:
					if sim.macro[c] == f:
						n_macro += 1
				somme[f] = {"comuni": 0.0, "min": 999, "morte": 0, "punti": 0.0, "indip": 0, "conq": 0,
					"persi_conq": 0, "ribelli": 0, "comuni_macro": n_macro}
		var prec := sim.proprietario.duplicate()
		while not sim.partita_finita:
			for f in sim.n_fazioni():
				ia.pianifica_turno(sim, f)
			sim.simula_turno()
			for c in sim.n_comuni:
				var da := prec[c]
				var a := sim.proprietario[c]
				if da == a:
					continue
				if a >= 0 and da < 0:
					somme[a]["indip"] += 1
				elif a >= 0 and da >= 0:
					somme[a]["conq"] += 1
					somme[da]["persi_conq"] += 1
				elif a < 0 and da >= 0:
					somme[da]["ribelli"] += 1
			prec = sim.proprietario.duplicate()
		var migliore := -1
		for f in sim.n_fazioni():
			var n := sim.comuni_di(f).size()
			somme[f]["comuni"] += n
			somme[f]["min"] = mini(somme[f]["min"], n)
			somme[f]["punti"] += sim.punteggio(f)
			if not sim.fazione_viva(f):
				somme[f]["morte"] += 1
			if migliore < 0 or sim.punteggio(f) > sim.punteggio(migliore):
				migliore = f
		vincitori[migliore] = int(vincitori.get(migliore, 0)) + 1
	var k := float(n_partite)
	print("Bilanciamento: %d partite, difficoltà %d (valori medi per partita)" % [n_partite, livello])
	print("  %-34s %5s %6s %4s %4s %8s %6s %6s %6s %6s %5s" % ["fazione", "macro", "fine", "min", "elim", "punti", "+indip", "+conq", "-conq", "-ribel", "vince"])
	for f in nomi_f.size():
		var s: Dictionary = somme[f]
		print("  %-34s %5d %6.1f %4d %4d %8.1f %6.1f %6.1f %6.1f %6.1f %5d" % [nomi_f[f], s["comuni_macro"],
			s["comuni"] / k, s["min"], s["morte"], s["punti"] / k, s["indip"] / k, s["conq"] / k,
			s["persi_conq"] / k, s["ribelli"] / k, int(vincitori.get(f, 0))])
	quit(0)
