extends SceneTree
## Test d'integrazione headless della scena principale: costruzione dei nodi, nuova partita,
## selezione via tocco, ordini, fine turno, movimento eserciti, salvataggio e caricamento.
## Uso:  godot --headless --path . --script res://tools/test_scena_headless.gd

var errori: int = 0


func _init() -> void:
	_esegui.call_deferred()


func _esegui() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ctrl := main.get_node("Controller") as GameControllerV1
	_verifica(ctrl != null, "controller presente")
	_verifica(ctrl.hud.finestra_aperta(), "menu iniziale aperto")
	ctrl.nuova_partita(5, 1)
	await process_frame
	var sim := ctrl.sim
	_verifica(sim != null and sim.giocatore == 5, "nuova partita come Comune di Brescia")
	var cap := int(sim.fazioni[5]["capitale"])
	# tocco sul centro della capitale -> selezione comune o esercito
	ctrl._on_tocco(ctrl.mappa.to_global(ctrl.mappa.centro_comune_px(cap) + Vector2(3, 3)))
	_verifica(ctrl._comune_sel >= 0 or ctrl._esercito_sel >= 0, "il tocco seleziona qualcosa")
	_verifica(ctrl.mappa.comune_a(ctrl.mappa.centro_comune_px(cap)) == cap, "picking del comune capitale")
	# ordini: costruzione, reclutamento, movimento verso un comune confinante
	ctrl._on_azione_comune("mercato", cap)
	ctrl._on_azione_comune("recluta_100", cap)
	var propri := sim.eserciti_di(5)
	_verifica(not propri.is_empty(), "esercito del giocatore presente")
	var bersaglio := -1
	for v in sim.vicini[cap]:
		if sim.proprietario[v] != 5:
			bersaglio = v
			break
	if bersaglio < 0 and not sim.vicini[cap].is_empty():
		bersaglio = sim.vicini[cap][0]
	var id_e := int(propri[0]["id"])
	ctrl._on_azione_esercito("muovi", id_e)
	ctrl._on_tocco(ctrl.mappa.to_global(ctrl.mappa.centro_hex_px(sim.hex_principale[bersaglio])))
	_verifica(int(sim.esercito(id_e).get("obiettivo", -1)) >= 0 or sim.esercito(id_e)["hex"] == sim.hex_principale[bersaglio], "ordine di marcia assegnato")
	# pannelli
	for nome in ["governo", "diplomazia", "cronaca", "salvataggi"]:
		ctrl._on_pannello(nome)
		await process_frame
	ctrl.hud.chiudi_finestra()
	# tre turni
	for k in 3:
		ctrl.fine_turno()
		ctrl.hud.chiudi_finestra()
		await process_frame
	_verifica(sim.anno == 1182, "tre turni = 15 anni (anno %d)" % sim.anno)
	# salvataggio e caricamento
	ctrl.salva(1)
	var anno := sim.anno
	ctrl.carica(1)
	_verifica(ctrl.sim.anno == anno and ctrl.sim != sim, "caricamento slot 1")
	# modalità compatta
	root.get_viewport().size = Vector2i(400, 800)
	ctrl.hud._adatta()
	_verifica(ctrl.hud.compatto, "modalità compatta su schermo verticale")
	await process_frame
	print("ESITO TEST SCENA: ", "OK" if errori == 0 else "%d ERRORI" % errori)
	quit(0 if errori == 0 else 1)


func _verifica(condizione: bool, descrizione: String) -> void:
	if condizione:
		print("  ok  ", descrizione)
	else:
		errori += 1
		printerr("FALLITO: ", descrizione)
