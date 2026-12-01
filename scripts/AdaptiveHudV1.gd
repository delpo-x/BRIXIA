class_name AdaptiveHudV1
extends CanvasLayer
## Interfaccia adattiva costruita in codice (nessuna scena o asset pesante).
##
## Misure in punti logici (1 punto = 1 px a 96 dpi su PC, 1 dp su mobile): vedi _scala_finestra().
## Desktop (larghezza >= 900 punti): barra in alto, scheda laterale a destra, mappa al centro.
## Compatta (smartphone, tablet in verticale): i comandi passano nel menu "Comandi", la scheda diventa un pannello
## in basso, caratteri e bersagli touch più grandi (>= 44 px).
## L'HUD non modifica lo stato di gioco: emette segnali che GameControllerV1 traduce in ordini.
##
## Accessibilità (WCAG 2.2 AA, per quanto applicabile a un gioco Godot 4.3):
## - contrasto del testo >= 4,5:1 e dei controlli >= 3:1 (colori sotto, verificati);
##   i colori delle fazioni usati come testo vengono scuriti fino a 4,5:1 (_leggibile);
## - focus da tastiera sempre visibile (anello blu esterno), Tab / Maiusc+Tab tra i controlli;
## - Esc chiude finestra o scheda, annulla la marcia e toglie il focus: nessuna trappola;
## - testo ingrandibile fino al 200% (A− / A+), salvato in user://impostazioni.cfg;
## - avvisi con durata proporzionale alla lunghezza, chiudibili con Esc;
## - bersagli di almeno 30 px su desktop e 44 px in modalità compatta.

signal nuova_partita_richiesta(fazione: int, difficolta: int)
signal carica_richiesta(slot: int)
signal salva_richiesta(slot: int)
signal livello_scelto(livello: int)
signal esagoni_commutati(attivi: bool)
signal azione_comune(azione: String, comune: int)
signal azione_esercito(azione: String, id_esercito: int)
signal aliquota_cambiata(valore: float)
signal diplomazia_azione(tipo: String, altra: int)
signal risposta_proposta(indice: int, accetta: bool)
signal pannello_richiesto(nome: String)
signal fine_turno_richiesta
signal annulla_richiesto

const LARGHEZZA_COMPATTA := 900.0
const COLORE_TESTO := Color("#261f1a")            # 13,9:1 sullo sfondo dei pannelli
const COLORE_SFONDO := Color("#f5edd9")
const COLORE_BORDO_PANNELLO := Color("#5a4a3a")   # 7,6:1
const COLORE_ALLARME := Color("#8c1a0d")          # 7,9:1
const COLORE_BOTTONE := Color("#3b3128")          # testo chiaro 11,8:1; sullo sfondo 10,9:1
const COLORE_BOTTONE_SOPRA := Color("#54463a")    # testo chiaro 8,4:1
const COLORE_BOTTONE_ATTIVO := Color("#1f4e79")   # stato premuto/selezionato, testo chiaro 8,0:1
const COLORE_TESTO_BOTTONE := Color("#fbf6ea")
const COLORE_FOCUS := Color("#0b4f8a")            # anello esterno, 7,2:1 sullo sfondo
const COLORE_PRIMARIO := Color("#8a4a12")         # "Fine turno": testo chiaro 6,4:1, sullo sfondo 5,9:1
const COLORE_PRIMARIO_SOPRA := Color("#9a5418")   # testo chiaro 5,3:1
const COLORE_PRIMARIO_ATTIVO := Color("#6b3410")  # testo chiaro 9,2:1
const DIM_BASE := 16          # scala dei caratteri: 16 / 18 (compatta) / 20 titolo scheda / 24 titolo finestra
const DIM_BASE_COMPATTA := 18
const DIM_TITOLO := 20
const DIM_TITOLO_FINESTRA := 24
const ALTEZZA_BOTTONE := 32
const ALTEZZA_BOTTONE_COMPATTA := 48  # Android raccomanda 48 dp, iOS 44 pt
const SPAZIO_BERSAGLI := 8            # distanza minima tra due bersagli tattili
const SCALE_TESTO: Array[float] = [1.0, 1.25, 1.5, 1.75, 2.0]
const FILE_IMPOSTAZIONI := "user://impostazioni.cfg"

var compatto: bool = false
var scala_testo: int = 0  # indice in SCALE_TESTO
## Pixel fisici per punto logico; 0 = dalla densità dello schermo (gli strumenti di prova lo fissano a 1).
var fattore_schermo: float = 0.0

var _tema: Theme
var _radice: Control
var _centro: BoxContainer
var _barra: PanelContainer
var _lbl_anno: Label
var _lbl_fazione: Label
var _stemma_fazione: TextureRect
var _lbl_tesoro: Label
var _lbl_modalita: Label
var _btn_livelli: Array[Button] = []
var _btn_menu: Button
var _btn_esagoni: Button
var _comandi_estesi: Array[Control] = []
var _flusso_barra: HFlowContainer
var _fila_barra: HBoxContainer
var _btn_diplomazia: Button
var _btn_fine: Button
var _pannello: PanelContainer
var _pannello_titolo: Label
var _pannello_testo: RichTextLabel
var _pannello_azioni: HFlowContainer
var _modale: CenterContainer
var _finestra: PanelContainer
var _finestra_titolo: Label
var _finestra_corpo: VBoxContainer
var _finestra_chiudi: Button
var _avviso: PanelContainer
var _avviso_testo: Label
var _tween_avviso: Tween
var _mirino: Control
var _btn_testo_meno: Button
var _btn_testo_piu: Button
var _velo: ColorRect
var _spazio_mappa: Control
var _pannello_note: Label
var _focus_preferito: Control = null
var _esc_finestra: Callable = Callable()
var _proposte_in_attesa: int = 0
var verticale: bool = false
var _finestra_piccola: bool = false  # conferme e attesa: alte quanto serve, non mezza schermata


func _ready() -> void:
	layer = 10
	var cfg := ConfigFile.new()
	if cfg.load(FILE_IMPOSTAZIONI) == OK:
		scala_testo = clampi(int(cfg.get_value("accessibilita", "scala_testo", 0)), 0, SCALE_TESTO.size() - 1)
	_crea_tema()
	_costruisci()
	get_viewport().size_changed.connect(_adatta)
	_adatta()


# =============================================================================
# Costruzione
# =============================================================================

func _crea_tema() -> void:
	_tema = Theme.new()
	_tema.default_font_size = DIM_BASE
	var sfondo := StyleBoxFlat.new()
	sfondo.bg_color = COLORE_SFONDO  # opaco: il contrasto non dipende dalla mappa sotto
	sfondo.border_color = COLORE_BORDO_PANNELLO
	sfondo.set_border_width_all(1)
	sfondo.set_corner_radius_all(4)
	sfondo.set_content_margin_all(8)
	_tema.set_stylebox("panel", "PanelContainer", sfondo)
	_tema.set_color("font_color", "Label", COLORE_TESTO)
	_tema.set_color("default_color", "RichTextLabel", COLORE_TESTO)
	for tipo in ["Button", "OptionButton"]:
		_tema.set_stylebox("normal", tipo, _stile_bottone(COLORE_BOTTONE, 0))
		_tema.set_stylebox("hover", tipo, _stile_bottone(COLORE_BOTTONE_SOPRA, 0))
		_tema.set_stylebox("pressed", tipo, _stile_bottone(COLORE_BOTTONE_ATTIVO, 2))
		_tema.set_stylebox("hover_pressed", tipo, _stile_bottone(COLORE_BOTTONE_ATTIVO, 2))
		_tema.set_stylebox("disabled", tipo, _stile_bottone(Color("#cfc5b3"), 0))
		var focus := StyleBoxFlat.new()
		focus.draw_center = false
		focus.border_color = COLORE_FOCUS
		focus.set_border_width_all(3)
		focus.set_expand_margin_all(5)  # 2 px di stacco tra anello e bottone
		focus.set_corner_radius_all(6)
		_tema.set_stylebox("focus", tipo, focus)
		for chiave in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			_tema.set_color(chiave, tipo, COLORE_TESTO_BOTTONE)
		_tema.set_color("font_disabled_color", tipo, Color("#4a4038"))  # inattivi: esenti, comunque leggibili
	# cursore: binario scuro, area evidenziata blu con hover o focus
	var binario := StyleBoxFlat.new()
	binario.bg_color = Color("#8a7c6a")
	binario.border_color = COLORE_BOTTONE
	binario.set_border_width_all(1)
	binario.content_margin_top = 4
	binario.content_margin_bottom = 4
	_tema.set_stylebox("slider", "HSlider", binario)
	var area := binario.duplicate() as StyleBoxFlat
	area.bg_color = COLORE_BOTTONE
	_tema.set_stylebox("grabber_area", "HSlider", area)
	var area_focus := binario.duplicate() as StyleBoxFlat
	area_focus.bg_color = COLORE_FOCUS
	area_focus.border_color = COLORE_FOCUS
	_tema.set_stylebox("grabber_area_highlight", "HSlider", area_focus)
	var focus_cursore := StyleBoxFlat.new()
	focus_cursore.draw_center = false
	focus_cursore.border_color = COLORE_FOCUS
	focus_cursore.set_border_width_all(2)
	focus_cursore.set_expand_margin_all(4)
	_tema.set_stylebox("focus", "HSlider", focus_cursore)
	_tema.set_constant("h_separation", "HFlowContainer", SPAZIO_BERSAGLI)
	_tema.set_constant("v_separation", "HFlowContainer", SPAZIO_BERSAGLI)
	# bottone principale ("Fine turno"): tinta propria, così l'azione più importante si riconosce
	_tema.set_type_variation("BottonePrimario", "Button")
	_tema.set_stylebox("normal", "BottonePrimario", _stile_bottone(COLORE_PRIMARIO, 0))
	_tema.set_stylebox("hover", "BottonePrimario", _stile_bottone(COLORE_PRIMARIO_SOPRA, 0))
	_tema.set_stylebox("pressed", "BottonePrimario", _stile_bottone(COLORE_PRIMARIO_ATTIVO, 2))
	_tema.set_stylebox("hover_pressed", "BottonePrimario", _stile_bottone(COLORE_PRIMARIO_ATTIVO, 2))


func _stile_bottone(colore: Color, bordo: int) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = colore
	st.set_corner_radius_all(4)
	st.content_margin_left = 10
	st.content_margin_right = 10
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	if bordo > 0:  # lo stato premuto/selezionato non si distingue solo dal colore
		st.border_color = Color("#f2c14e")
		st.border_width_bottom = bordo + 1
		st.border_width_top = bordo
		st.border_width_left = bordo
		st.border_width_right = bordo
	return st


## Scurisce un colore finché il testo raggiunge 4,5:1 sullo sfondo dei pannelli.
static func _leggibile(colore: Color) -> Color:
	var c := colore
	for i in 20:
		if _contrasto(c, COLORE_SFONDO) >= 4.5:
			break
		c = c.darkened(0.08)
	return c


static func _luminanza(c: Color) -> float:
	var v: Array[float] = [c.r, c.g, c.b]
	for i in 3:
		v[i] = v[i] / 12.92 if v[i] <= 0.03928 else pow((v[i] + 0.055) / 1.055, 2.4)
	return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]


static func _contrasto(a: Color, b: Color) -> float:
	var la := _luminanza(a)
	var lb := _luminanza(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _costruisci() -> void:
	_radice = Control.new()
	_radice.name = "Radice"
	_radice.theme = _tema
	_radice.set_anchors_preset(Control.PRESET_FULL_RECT)
	_radice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_radice)

	var colonna := VBoxContainer.new()
	colonna.set_anchors_preset(Control.PRESET_FULL_RECT)
	colonna.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radice.add_child(colonna)

	# barra superiore
	_barra = PanelContainer.new()
	colonna.add_child(_barra)
	var fila := HBoxContainer.new()  # i comandi vanno a capo, "Fine turno" resta fisso a destra
	fila.add_theme_constant_override("separation", SPAZIO_BERSAGLI)
	_barra.add_child(fila)
	var flusso := HFlowContainer.new()
	flusso.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(flusso)
	_flusso_barra = flusso
	_fila_barra = fila
	_lbl_anno = _etichetta("")
	_lbl_fazione = _etichetta("")
	_lbl_tesoro = _etichetta("")
	flusso.add_child(_lbl_anno)
	_stemma_fazione = TextureRect.new()
	_stemma_fazione.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_stemma_fazione.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_stemma_fazione.custom_minimum_size = Vector2(28, 32)
	_stemma_fazione.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flusso.add_child(_stemma_fazione)
	flusso.add_child(_lbl_fazione)
	flusso.add_child(_lbl_tesoro)
	# in modalità compatta i comandi stanno nel menu "Comandi": la barra resta di due o tre righe
	_btn_menu = _bottone("Comandi", mostra_menu_comandi, "Livelli della mappa, governo, diplomazia, cronaca, salvataggi, testo")
	flusso.add_child(_btn_menu)
	var gruppo := ButtonGroup.new()
	for i in MapDualLayerV1.NOMI_LIVELLI.size():
		var b := _bottone(MapDualLayerV1.NOMI_LIVELLI[i], livello_scelto.emit.bind(i))
		b.toggle_mode = true
		b.button_group = gruppo
		b.button_pressed = i == 0
		_btn_livelli.append(b)
		flusso.add_child(b)
	_btn_esagoni = _bottone("Esagoni", Callable())
	_btn_esagoni.toggle_mode = true
	_btn_esagoni.button_pressed = true
	_btn_esagoni.toggled.connect(func(attivo: bool) -> void: esagoni_commutati.emit(attivo))
	flusso.add_child(_btn_esagoni)
	flusso.add_child(_bottone("Governo", pannello_richiesto.emit.bind("governo")))
	_btn_diplomazia = _bottone("Diplomazia", pannello_richiesto.emit.bind("diplomazia"))
	flusso.add_child(_btn_diplomazia)
	flusso.add_child(_bottone("Cronaca", pannello_richiesto.emit.bind("cronaca")))
	flusso.add_child(_bottone("Salvataggi", pannello_richiesto.emit.bind("salvataggi")))
	_btn_testo_meno = _bottone("A−", cambia_scala_testo.bind(-1), "Testo più piccolo")
	_btn_testo_piu = _bottone("A+", cambia_scala_testo.bind(1), "Testo più grande (fino al 200%)")
	flusso.add_child(_btn_testo_meno)
	flusso.add_child(_btn_testo_piu)
	for figlio in flusso.get_children():
		if figlio is Button and figlio != _btn_menu:
			_comandi_estesi.append(figlio as Control)
	_btn_fine = _bottone("Fine turno ▶", _chiedi_fine_turno, "Simula i prossimi cinque anni")
	_btn_fine.theme_type_variation = "BottonePrimario"
	_btn_fine.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	fila.add_child(_btn_fine)
	_lbl_modalita = _etichetta("Tocca la destinazione sulla mappa (Invio sul mirino, Esc annulla)")
	_lbl_modalita.add_theme_color_override("font_color", COLORE_ALLARME)
	_lbl_modalita.visible = false
	flusso.add_child(_lbl_modalita)

	# zona centrale: spazio per la mappa + scheda
	_centro = BoxContainer.new()
	_centro.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_centro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	colonna.add_child(_centro)
	var spazio := Control.new()
	spazio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spazio.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spazio.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_centro.add_child(spazio)
	_spazio_mappa = spazio  # gli avvisi stanno qui: non coprono mai scheda e comandi
	_pannello = PanelContainer.new()
	_pannello.visible = false
	_centro.add_child(_pannello)
	var scorri := ScrollContainer.new()
	scorri.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pannello.add_child(scorri)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scorri.add_child(_margine_focus(vbox))
	var testa := HBoxContainer.new()
	vbox.add_child(testa)
	_pannello_titolo = _etichetta("")
	_pannello_titolo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pannello_titolo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pannello_titolo.add_theme_font_size_override("font_size", DIM_TITOLO)
	testa.add_child(_pannello_titolo)
	var chiudi := _bottone("✕", nascondi_pannello, "Chiudi la scheda (Esc)")
	chiudi.custom_minimum_size.x = ALTEZZA_BOTTONE_COMPATTA
	testa.add_child(chiudi)
	_pannello_testo = RichTextLabel.new()
	_pannello_testo.bbcode_enabled = true
	_pannello_testo.fit_content = true
	_pannello_testo.scroll_active = false
	_pannello_testo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(_pannello_testo)
	_pannello_azioni = HFlowContainer.new()
	vbox.add_child(_pannello_azioni)
	_pannello_note = _etichetta("")  # perché un comando è spento (il suggerimento non si vede col tocco)
	_pannello_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pannello_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pannello_note.visible = false
	vbox.add_child(_pannello_note)

	# mirino per la selezione da tastiera (Invio sceglie ciò che sta sotto il centro dello schermo)
	_mirino = Mirino.new()
	_mirino.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mirino.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mirino.visible = false
	_radice.add_child(_mirino)

	# avviso temporaneo
	_avviso = PanelContainer.new()
	_avviso.visible = false
	_avviso.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_avviso.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_avviso.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_avviso.offset_bottom = -16
	_radice.add_child(_avviso)
	_avviso_testo = _etichetta("")
	_avviso_testo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_avviso_testo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_avviso.add_child(_avviso_testo)

	# finestra modale (menu, resoconto, diplomazia, governo, salvataggi)
	_velo = ColorRect.new()
	_velo.color = Color(0.1, 0.08, 0.06, 0.45)
	_velo.set_anchors_preset(Control.PRESET_FULL_RECT)
	_velo.mouse_filter = Control.MOUSE_FILTER_STOP
	_velo.visible = false
	_radice.add_child(_velo)
	_modale = CenterContainer.new()
	_modale.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modale.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modale.visible = false
	_radice.add_child(_modale)
	_finestra = PanelContainer.new()
	_modale.add_child(_finestra)
	var fv := VBoxContainer.new()
	_finestra.add_child(fv)
	_finestra_titolo = _etichetta("")
	_finestra_titolo.add_theme_font_size_override("font_size", DIM_TITOLO_FINESTRA)
	fv.add_child(_finestra_titolo)
	var fscorri := ScrollContainer.new()
	fscorri.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fscorri.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	fv.add_child(fscorri)
	_finestra_corpo = VBoxContainer.new()
	_finestra_corpo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fscorri.add_child(_margine_focus(_finestra_corpo))
	_finestra_chiudi = _bottone("Chiudi", chiudi_finestra)
	fv.add_child(_finestra_chiudi)


## Margine attorno al contenuto scorrevole: l'anello di focus non viene tagliato dal bordo.
func _margine_focus(contenuto: Control) -> MarginContainer:
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for lato in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(lato, 6)
	m.add_child(contenuto)
	return m


func _etichetta(testo: String) -> Label:
	var l := Label.new()
	l.text = testo
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _bottone(testo: String, azione: Callable, suggerimento: String = "") -> Button:
	var b := Button.new()
	b.text = testo
	b.tooltip_text = suggerimento
	b.custom_minimum_size = Vector2(0, ALTEZZA_BOTTONE_COMPATTA if compatto else ALTEZZA_BOTTONE)
	if azione.is_valid():
		b.pressed.connect(azione)
	return b


func _testo_ricco(bbcode: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.text = bbcode
	return r


## Testo sopra la sua fila di bottoni: il testo va a capo, così nessuna riga esce dallo schermo.
func _voce(testo: String, bottoni: Array[Button]) -> VBoxContainer:
	var v := VBoxContainer.new()
	var l := _etichetta(testo)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(l)
	var fila := HFlowContainer.new()
	for b in bottoni:
		fila.add_child(b)
	v.add_child(fila)
	return v


# ----------------------------------------------------------------------------- numeri in italiano

## 1234567 -> "1.234.567"
static func _num(v: float) -> String:
	var n := int(roundf(v))
	var s := str(absi(n))
	var gruppi := ""
	while s.length() > 3:
		gruppi = "." + s.right(3) + gruppi
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + gruppi


static func _num_segno(v: float) -> String:
	return ("+" if int(roundf(v)) >= 0 else "") + _num(v)


## Un decimale con la virgola: 8.0 -> "8,0".
static func _dec(v: float, segno: bool = false) -> String:
	return (("%+.1f" if segno else "%.1f") % v).replace(".", ",")


## "1 comune", "6 comuni", "1.234 uomini".
static func _plurale(n: float, uno: String, molti: String) -> String:
	var i := int(roundf(n))
	return "%s %s" % [_num(i), uno if i == 1 else molti]


static func _lire(v: float) -> String:
	return _plurale(v, "lira", "lire")


## Un punto logico vale circa un pixel a 96 dpi su PC e un dp (160 dpi) su telefono e tablet: caratteri
## e bersagli da 44 px hanno la stessa misura fisica su ogni schermo. (Con la base fissa 1600×900 un
## telefono in verticale riduceva tutto a un quarto.)
func _scala_finestra() -> void:
	var finestra := get_window()
	if finestra == null or finestra != get_tree().root:
		return
	var fattore := fattore_schermo
	if fattore <= 0.0:
		var dpi := float(DisplayServer.screen_get_dpi(finestra.current_screen))
		fattore = maxf(1.0, dpi / (160.0 if OS.has_feature("mobile") else 96.0))
	# niente stiramento da una risoluzione fissa: si scala per il fattore e il testo resta nitido
	if not is_equal_approx(finestra.content_scale_factor, fattore):
		finestra.content_scale_factor = fattore


## Un'etichetta che va a capo è larga quanto il suo testo, mai più di `massimo`.
## (Dentro un HFlowContainer un'etichetta con a capo automatico senza larghezza minima si riduce a nulla.)
func _limita_larghezza(l: Label, massimo: float) -> void:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var largo := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
	l.custom_minimum_size.x = minf(largo + 2.0, maxf(massimo, 40.0))


func _limita_etichette() -> void:
	var massimo := get_viewport().get_visible_rect().size.x - 24.0
	for l in [_lbl_anno, _lbl_fazione, _lbl_tesoro, _lbl_modalita]:
		_limita_larghezza(l as Label, massimo)


## Margini dalle zone di sistema (notch, barra dei gesti) sui dispositivi mobili.
func _margini_sicuri() -> void:
	var m: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var finestra := get_window()
	if OS.has_feature("mobile") and finestra != null:
		var sicura := Rect2(DisplayServer.get_display_safe_area())
		var win := Rect2(Vector2(finestra.position), Vector2(finestra.size))
		var f := maxf(finestra.content_scale_factor, 0.01)
		m = [maxf(0.0, sicura.position.x - win.position.x) / f, maxf(0.0, sicura.position.y - win.position.y) / f,
			maxf(0.0, win.end.x - sicura.end.x) / f, maxf(0.0, win.end.y - sicura.end.y) / f]
	_radice.offset_left = m[0]
	_radice.offset_top = m[1]
	_radice.offset_right = -m[2]
	_radice.offset_bottom = -m[3]


func _adatta() -> void:
	_scala_finestra()
	var vista := get_viewport().get_visible_rect().size
	compatto = vista.x < LARGHEZZA_COMPATTA or vista.y > vista.x
	var scala := SCALE_TESTO[scala_testo]
	_tema.default_font_size = int(roundf((DIM_BASE_COMPATTA if compatto else DIM_BASE) * scala))
	_pannello_titolo.add_theme_font_size_override("font_size", int(roundf(DIM_TITOLO * scala)))
	_finestra_titolo.add_theme_font_size_override("font_size", int(roundf(DIM_TITOLO_FINESTRA * scala)))
	_btn_testo_meno.disabled = scala_testo == 0
	_btn_testo_piu.disabled = scala_testo == SCALE_TESTO.size() - 1
	# in verticale la scheda va sotto la mappa; in orizzontale (anche telefono) resta di lato
	verticale = vista.y > vista.x
	_centro.vertical = verticale
	_margini_sicuri()
	for c in _comandi_estesi:
		c.visible = not compatto
	_btn_menu.visible = compatto
	# "Fine turno": su desktop fisso a destra; in compatto entra nel flusso, sennò uscirebbe dallo schermo
	var genitore: Control = _flusso_barra if compatto else _fila_barra
	if _btn_fine.get_parent() != genitore:
		_btn_fine.reparent(genitore, false)
		if compatto:  # dopo "Comandi", all'estremità della fila: lontano dai tocchi di passaggio
			_flusso_barra.move_child(_btn_fine, _btn_menu.get_index() + 1)
	_limita_etichette()
	if verticale:
		_pannello.custom_minimum_size = Vector2(0, vista.y * 0.42)
		_pannello.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		_pannello.custom_minimum_size = Vector2(minf(380.0 * scala, vista.x * 0.45), 0)
		_pannello.size_flags_horizontal = Control.SIZE_FILL
	if _finestra_piccola:
		_finestra.custom_minimum_size = Vector2(minf(520.0 * maxf(1.0, scala * 0.8), vista.x * 0.94), minf(200.0 * scala, vista.y * 0.85))
	elif compatto:  # sul telefono la finestra usa tutto lo schermo: più voci visibili, meno scorrimento
		_finestra.custom_minimum_size = Vector2(vista.x * 0.94, vista.y * 0.85)
	else:
		_finestra.custom_minimum_size = Vector2(minf(720.0 * maxf(1.0, scala * 0.8), vista.x * 0.94), minf(560.0 * maxf(1.0, scala * 0.8), vista.y * 0.85))
	for nodo in _radice.find_children("*", "Button", true, false):
		var b := nodo as Button
		b.custom_minimum_size = Vector2(b.custom_minimum_size.x, ALTEZZA_BOTTONE_COMPATTA if compatto else ALTEZZA_BOTTONE)


## La mappa ignora l'input che cade sopra un pannello visibile.
func punto_su_interfaccia(p: Vector2) -> bool:
	if _modale.visible:
		return true
	for c in [_barra, _pannello, _avviso]:
		var ctrl := c as Control
		if ctrl.is_visible_in_tree() and ctrl.get_global_rect().has_point(p):
			return true
	return false


func finestra_aperta() -> bool:
	return _modale.visible


# =============================================================================
# Barra e avvisi
# =============================================================================

## Stemma della fazione dentro un testo ricco, alto come la riga.
func _img_stemma(f: int) -> String:
	if MapDualLayerV1.stemma(f) == null:
		return ""
	return "[img=20x22]res://data/stemmi/%s.svg[/img] " % MapDualLayerV1.FILE_STEMMI[f]


func aggiorna_barra(sim: SimEngineV1, f: int) -> void:
	_lbl_anno.text = "Anno %d · turno %d" % [sim.anno, sim.turno + 1]
	if sim.fazione_viva(f):
		var fz: Dictionary = sim.fazioni[f]
		_lbl_fazione.text = str(fz["nome"])
		_stemma_fazione.texture = MapDualLayerV1.stemma(f)
		_lbl_fazione.add_theme_color_override("font_color", _leggibile((fz["colore"] as Color).darkened(0.25)))
		var saldo := sim.entrate_stimate(f) - sim.spese_stimate(f)
		_lbl_tesoro.text = "Tesoro %s (%s/anno)" % [_lire(float(fz["tesoro"])), _num_segno(saldo)]
	else:
		_lbl_fazione.text = "Nessuna fazione"
		_stemma_fazione.texture = null
		_lbl_tesoro.text = ""
	var n := sim.proposte_giocatore.size()
	_proposte_in_attesa = n if sim.fazione_viva(f) else 0
	_btn_diplomazia.text = "Diplomazia (%d)" % n if n > 0 else "Diplomazia"
	_btn_fine.disabled = sim.partita_finita
	_limita_etichette()


func imposta_modalita_movimento(attiva: bool) -> void:
	_lbl_modalita.visible = attiva


## Mirino al centro dello schermo per scegliere sulla mappa senza puntatore.
func mostra_mirino(attivo: bool) -> void:
	_mirino.visible = attivo


func cambia_scala_testo(delta: int) -> void:
	scala_testo = clampi(scala_testo + delta, 0, SCALE_TESTO.size() - 1)
	var cfg := ConfigFile.new()
	cfg.load(FILE_IMPOSTAZIONI)
	cfg.set_value("accessibilita", "scala_testo", scala_testo)
	cfg.save(FILE_IMPOSTAZIONI)
	_adatta()
	mostra_messaggio("Testo al %d%%" % int(SCALE_TESTO[scala_testo] * 100.0))


## Esc: chiude la finestra (se chiudibile), poi l'avviso, poi toglie il focus, poi annulla la selezione.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _modale.visible:
		if _esc_finestra.is_valid():
			_esc_finestra.call()
		elif _finestra_chiudi.visible:
			chiudi_finestra()
		return
	if _avviso.visible:
		_avviso.visible = false
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
		return
	annulla_richiesto.emit()


## L'avviso sta nella zona della mappa (in basso; in verticale in alto, sotto la barra):
## non copre mai scheda, comandi o il controllo che ha il focus (WCAG 2.4.11).
func _posiziona_avviso() -> void:
	await get_tree().process_frame  # layout aggiornato: zona della mappa e altezza del testo a capo
	var zona := _spazio_mappa.get_global_rect()
	zona.position -= _radice.global_position
	_limita_larghezza(_avviso_testo, zona.size.x * 0.9 - 16.0)
	await get_tree().process_frame
	_avviso.reset_size()
	var dim := _avviso.get_combined_minimum_size()
	_avviso.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var y := zona.position.y + 8.0 if verticale else zona.end.y - dim.y - 16.0
	_avviso.position = Vector2(zona.position.x + (zona.size.x - dim.x) * 0.5, maxf(zona.position.y, y))


func mostra_messaggio(testo: String, durata: float = 3.0) -> void:
	_avviso_testo.text = testo
	# largo quanto il testo, al massimo il 90% della zona della mappa: oltre va a capo
	_posiziona_avviso.call_deferred()  # l'altezza del testo a capo si conosce dopo il layout
	_avviso.visible = true
	_avviso.modulate.a = 1.0
	if _tween_avviso != null and _tween_avviso.is_valid():
		_tween_avviso.kill()
	# tempo di lettura: almeno 4 s più uno ogni 12 caratteri (WCAG 2.2.1); Esc lo chiude prima
	durata = maxf(durata, 4.0 + testo.length() / 12.0)
	_tween_avviso = create_tween()
	_tween_avviso.tween_interval(durata)
	_tween_avviso.tween_property(_avviso, "modulate:a", 0.0, 0.4)
	_tween_avviso.tween_callback(func() -> void: _avviso.visible = false)


# =============================================================================
# Scheda laterale: comune ed esercito
# =============================================================================

func nascondi_pannello() -> void:
	_pannello.visible = false
	_libera_focus_in(_pannello)


func _libera_focus_in(nodo: Control) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and nodo.is_ancestor_of(focus):
		focus.release_focus()


func _apri_pannello(titolo: String, bbcode: String) -> void:
	_pannello_titolo.text = titolo
	_pannello_testo.text = bbcode
	for figlio in _pannello_azioni.get_children():
		figlio.queue_free()
	_pannello_note.visible = false
	_pannello.visible = true


func _nota_pannello(righe: PackedStringArray) -> void:
	_pannello_note.text = "\n".join(righe)
	_pannello_note.visible = not righe.is_empty()


func mostra_comune(sim: SimEngineV1, f: int, c: int) -> void:
	var vis := sim.visibile(f, c)
	var t := "[b]%s[/b] · %s\n" % [sim.nomi_macro[sim.macro[c]], SimEngineV1.NOMI_TERRENO[sim.terreno[c]]]
	var ris := sim.elenco_risorse(c)
	t += "Risorse: %s\n" % (", ".join(ris) if not ris.is_empty() else "nessuna di rilievo")
	if vis == 0:
		t += "\n[i]Nessuna informazione: territorio non ancora esplorato.[/i]"
	else:
		var p := sim.proprietario[c]
		t += "\nGoverno: [b]%s[/b]\n" % (str(sim.fazioni[p]["nome"]) if p >= 0 else "comunità indipendente")
		t += "Stato: %s · lealtà %d%%\n" % [SimEngineV1.NOMI_STATO[sim.stato[c]], int(sim.lealta[c] * 100.0)]
		t += "Abitanti: %s\n" % _num(sim.pop[c])
		t += "Produzione: %s/anno · cibo %s\n" % [_lire(sim.produzione[c]), _dec(sim.saldo_cibo[c], true)]
		t += "Opere: mercato %d · mura %d · strada %d\n" % [sim.mercato[c], sim.mura[c], sim.strada[c]]
		t += "Guarnigione: %s\n" % _plurale(sim.guarnigione[c], "uomo", "uomini")
		if sim.assedio[c] > 0.0:
			t += "[color=#8c1c13]Sotto assedio: %d%%[/color]\n" % int(sim.assedio[c] * 100.0)
		if vis == 1:
			t += "[i](notizie non aggiornate)[/i]\n"
	if sim.dati_di_prova:
		t += "\n[color=#7a5a2a][i]Dati cartografici di prova: confini e nomi non reali.[/i][/color]"
	_apri_pannello(sim.nomi[c], t)
	if not sim.fazione_viva(f):
		return
	var tesoro := float(sim.fazioni[f]["tesoro"])
	var cari: PackedStringArray = []  # comandi spenti per mancanza di lire
	var note: PackedStringArray = []
	if sim.proprietario[c] == f:
		for tipo in ["mercato", "mura", "strada"]:
			var livello := sim.livello_edificio(c, tipo)
			var costo := sim.costo_edificio(c, tipo)
			var etichetta := "%s %d→%d (%s)" % [tipo.capitalize(), livello, livello + 1, _lire(costo)]
			if livello >= SimEngineV1.LIVELLO_MAX_EDIFICIO:
				etichetta = "%s al massimo" % tipo.capitalize()
			var b := _bottone(etichetta, azione_comune.emit.bind(tipo, c))
			b.disabled = livello >= SimEngineV1.LIVELLO_MAX_EDIFICIO or costo > tesoro
			if livello < SimEngineV1.LIVELLO_MAX_EDIFICIO and costo > tesoro:
				cari.append("%s (%s)" % [tipo, _lire(costo)])
			_pannello_azioni.add_child(b)
		for quanti in [100, 300]:
			var uomini := mini(quanti, sim.max_reclutabili(c))
			var b := _bottone("Recluta %d (%s)" % [uomini, _lire(sim.costo_recluta(uomini))], azione_comune.emit.bind("recluta_%d" % quanti, c))
			b.disabled = uomini < 50 or sim.costo_recluta(uomini) > tesoro
			if uomini >= 50 and sim.costo_recluta(uomini) > tesoro:
				cari.append("recluta %d (%s)" % [uomini, _lire(sim.costo_recluta(uomini))])
			_pannello_azioni.add_child(b)
		if sim.max_reclutabili(c) < 50:
			note.append("Reclutamento: servono almeno 50 uomini disponibili, qui ce ne sono %d." % sim.max_reclutabili(c))
	elif sim.proprietario[c] < 0:
		var prob := sim.probabilita_annessione(f, c)
		if prob > 0.0:
			var costo := sim.costo_annessione(c)
			var b := _bottone("Offri annessione (%d%%, %s)" % [int(prob * 100.0), _lire(costo)], azione_comune.emit.bind("annessione", c))
			b.disabled = costo > tesoro
			if costo > tesoro:
				cari.append("annessione (%s)" % _lire(costo))
			_pannello_azioni.add_child(b)
	for h in sim.hex_di_comune[c]:
		for e in sim.eserciti_in_hex(h):
			if int(e["fazione"]) == f:
				_pannello_azioni.add_child(_bottone("Seleziona %s" % e["nome"], azione_esercito.emit.bind("seleziona", int(e["id"]))))
	if not cari.is_empty():
		note.insert(0, "Tesoro insufficiente (%s) per: %s." % [_lire(tesoro), ", ".join(cari)])
	_nota_pannello(note)


func mostra_esercito(sim: SimEngineV1, f: int, e: Dictionary) -> void:
	var fe := int(e["fazione"])
	var c := sim.hex_comune[int(e["hex"])]
	var t := "Fazione: [b]%s[/b]\n" % sim.fazioni[fe]["nome"]
	t += "Forza: %s · morale %d%%\n" % [_plurale(float(e["forza"]), "uomo", "uomini"),int(float(e["morale"]) * 100.0)]
	var sul_lago := sim.hex_terreno[int(e["hex"])] == 3
	t += "Posizione: %s\n" % (sim.nomi[c] if c >= 0 else ("in barca sul lago" if sul_lago else "fuori dai confini"))
	var ob := int(e["obiettivo"])
	if ob >= 0:
		var co := sim.hex_comune[ob]
		t += "In marcia verso: %s\n" % (sim.nomi[co] if co >= 0 else "esagono %d" % ob)
	if fe == f:
		t += "Mantenimento: %s/anno\n" % _lire(float(e["forza"]) * SimEngineV1.MANTENIMENTO_UOMO)
	_apri_pannello(str(e["nome"]), t)
	if fe != f:
		return
	var id := int(e["id"])
	_pannello_azioni.add_child(_bottone("Muovi", azione_esercito.emit.bind("muovi", id)))
	if ob >= 0:
		_pannello_azioni.add_child(_bottone("Annulla marcia", azione_esercito.emit.bind("ferma", id)))
	var uomini := _plurale(float(e["forza"]), "uomo", "uomini")
	_pannello_azioni.add_child(_bottone("Sciogli", chiedi_conferma.bind("Sciogliere %s?" % e["nome"],
		"I %s tornano a casa: la milizia non si potrà richiamare." % uomini,
		"Sciogli", azione_esercito.emit.bind("sciogli", id))))
	if c >= 0:
		_pannello_azioni.add_child(_bottone("Scheda comune", azione_comune.emit.bind("scheda", c)))


# =============================================================================
# Finestre modali
# =============================================================================

func _apri_finestra(titolo: String, chiudibile: bool = true) -> VBoxContainer:
	_finestra_titolo.text = titolo
	for figlio in _finestra_corpo.get_children():
		figlio.queue_free()
	_finestra_chiudi.visible = chiudibile
	_focus_preferito = null
	_esc_finestra = Callable()
	_finestra_piccola = false
	_modale.visible = true
	_velo.visible = true
	_focus_fuori_finestra(false)  # Tab resta dentro la finestra
	_focus_iniziale()  # coroutine: attende che il corpo sia stato riempito
	return _finestra_corpo


func chiudi_finestra() -> void:
	_modale.visible = false
	_velo.visible = false
	_focus_fuori_finestra(true)
	_libera_focus_in(_finestra)


func _focus_iniziale() -> void:
	await get_tree().process_frame
	if not _modale.visible:
		return
	if _focus_preferito != null and is_instance_valid(_focus_preferito) and _focus_preferito.is_visible_in_tree():
		_focus_preferito.grab_focus()
		return
	for nodo in _finestra_corpo.find_children("*", "BaseButton", true, false):
		var b := nodo as BaseButton
		if b.is_visible_in_tree() and not b.disabled and not b.is_queued_for_deletion():
			b.grab_focus()
			return
	if _finestra_chiudi.visible:
		_finestra_chiudi.grab_focus()


func _focus_fuori_finestra(attivo: bool) -> void:
	for contenitore in [_barra, _pannello]:
		for nodo in (contenitore as Control).find_children("*", "BaseButton", true, false):
			(nodo as Control).focus_mode = Control.FOCUS_ALL if attivo else Control.FOCUS_NONE


## Conferma per le azioni che non si annullano. Il focus parte da "Annulla", Esc annulla.
func chiedi_conferma(titolo: String, testo: String, conferma: String, azione: Callable,
		al_ritorno: Callable = Callable()) -> void:
	var corpo := _apri_finestra(titolo, false)
	corpo.add_child(_testo_ricco(testo))
	var annulla := func() -> void:
		chiudi_finestra()
		if al_ritorno.is_valid():
			al_ritorno.call()
	var fila := HFlowContainer.new()
	var b_annulla := _bottone("Annulla", annulla)
	fila.add_child(b_annulla)
	fila.add_child(_bottone(conferma, func() -> void:
		chiudi_finestra()
		azione.call()))
	corpo.add_child(fila)
	_focus_preferito = b_annulla
	_esc_finestra = annulla
	_finestra_piccola = true
	_adatta()


func _chiedi_fine_turno() -> void:
	if _proposte_in_attesa > 0:
		chiedi_conferma("Finire il turno?",
			"Hai %s senza risposta." % _plurale(_proposte_in_attesa, "proposta diplomatica", "proposte diplomatiche"),
			"Fine turno", fine_turno_richiesta.emit, pannello_richiesto.emit.bind("diplomazia"))
	else:
		fine_turno_richiesta.emit()


## Finestra d'attesa mentre la simulazione del quinquennio gira (la sostituisce il resoconto).
func mostra_attesa() -> void:
	var corpo := _apri_finestra("Fine turno", false)
	corpo.add_child(_testo_ricco("Simulazione del quinquennio in corso…"))
	_esc_finestra = func() -> void: pass
	_finestra_piccola = true
	_adatta()


## Menu dei comandi della barra per la modalità compatta (telefono, testo grande).
func mostra_menu_comandi() -> void:
	var corpo := _apri_finestra("Comandi")
	corpo.add_child(_etichetta("Mappa"))
	var livelli := HFlowContainer.new()
	var gruppo := ButtonGroup.new()
	for i in _btn_livelli.size():
		var b := _bottone(_btn_livelli[i].text, func() -> void:
			_btn_livelli[i].button_pressed = true
			livello_scelto.emit(i))
		b.toggle_mode = true
		b.button_group = gruppo
		b.button_pressed = _btn_livelli[i].button_pressed
		livelli.add_child(b)
	var hex := _bottone("Esagoni", Callable())
	hex.toggle_mode = true
	hex.button_pressed = _btn_esagoni.button_pressed
	hex.toggled.connect(func(attivo: bool) -> void: _btn_esagoni.button_pressed = attivo)
	livelli.add_child(hex)
	corpo.add_child(livelli)
	corpo.add_child(HSeparator.new())
	var pannelli := HFlowContainer.new()
	for voce in [["Governo", "governo"], [_btn_diplomazia.text, "diplomazia"], ["Cronaca", "cronaca"], ["Salvataggi", "salvataggi"]]:
		var nome: String = voce[1]
		pannelli.add_child(_bottone(voce[0], func() -> void:
			chiudi_finestra()
			pannello_richiesto.emit(nome)))
	corpo.add_child(pannelli)
	corpo.add_child(HSeparator.new())
	corpo.add_child(_etichetta("Dimensione del testo"))
	var testo := HFlowContainer.new()
	var meno := _bottone("A−", cambia_scala_testo.bind(-1), "Testo più piccolo")
	var piu := _bottone("A+", cambia_scala_testo.bind(1), "Testo più grande (fino al 200%)")
	var aggiorna := func() -> void:
		meno.disabled = scala_testo == 0
		piu.disabled = scala_testo == SCALE_TESTO.size() - 1
	meno.pressed.connect(aggiorna)
	piu.pressed.connect(aggiorna)
	aggiorna.call()
	testo.add_child(meno)
	testo.add_child(piu)
	corpo.add_child(testo)
	_adatta()


func mostra_menu_iniziale(nomi_fazioni: PackedStringArray, dati_prova: bool, autosalvataggio: bool) -> void:
	var corpo := _apri_finestra("BRIXIA · Provincia di Brescia", false)
	corpo.add_child(_testo_ricco("[b]Scenario: Età dei Comuni (1167–1292)[/b]\nVenticinque quinquenni. Le comunità bresciane si governano da sé; guida la tua verso il primato con economia, diplomazia e armi."))
	corpo.add_child(_testo_ricco("[b]Tastiera:[/b] Tab / Maiusc+Tab tra i comandi, Invio o Spazio per attivarli, Esc per chiudere o annullare. Sulla mappa: frecce o WASD per spostarsi, + e − per lo zoom, Invio per scegliere ciò che sta sotto il mirino. A− / A+ ingrandiscono il testo."))
	if dati_prova:
		corpo.add_child(_testo_ricco("[color=#8c1a0d]Dati cartografici di PROVA (confini e nomi non reali). Per i 205 comuni ISTAT esegui tools/genera_mappa_brescia.py con lo shapefile in dati_grezzi/.[/color]"))
	corpo.add_child(_etichetta("Fazione"))
	var scelta_fazione := OptionButton.new()
	for nome in nomi_fazioni:
		scelta_fazione.add_item(nome)
	scelta_fazione.select(mini(5, nomi_fazioni.size() - 1))
	corpo.add_child(scelta_fazione)
	corpo.add_child(_etichetta("Difficoltà dell'IA (cambia la qualità delle scelte, mai le risorse)"))
	var scelta_diff := OptionButton.new()
	for nome in AiMilitaryDiplomacyV1.NOMI_DIFFICOLTA:
		scelta_diff.add_item(nome.capitalize())
	scelta_diff.select(1)
	corpo.add_child(scelta_diff)
	var riga := HFlowContainer.new()
	corpo.add_child(riga)
	riga.add_child(_bottone("Nuova partita", func() -> void:
		chiudi_finestra()
		nuova_partita_richiesta.emit(scelta_fazione.selected, scelta_diff.selected)))
	if autosalvataggio:
		riga.add_child(_bottone("Continua", func() -> void:
			chiudi_finestra()
			carica_richiesta.emit(0)))
	_adatta()


func mostra_resoconto(titolo: String, voci: Array[Dictionary], sim: SimEngineV1, f: int) -> void:
	var corpo := _apri_finestra(titolo)
	var t := ""
	if sim.fazione_viva(f):
		var fz: Dictionary = sim.fazioni[f]
		t += "%s[b]%s[/b] · %s · tesoro %s\n\n" % [_img_stemma(f), fz["nome"], _plurale(sim.comuni_di(f).size(), "comune", "comuni"), _lire(float(fz["tesoro"]))]
	if voci.is_empty():
		t += "[i]Un quinquennio senza notizie di rilievo.[/i]"
	for v in voci:
		var colore := "#2b2520"
		match str(v["tipo"]):
			"guerra", "battaglia":
				colore = "#8c1c13"
			"diplomazia":
				colore = "#1f4e79"
			"ribellione":
				colore = "#7a3e00"
			"annessione":
				colore = "#2f6b2f"
		t += "[b]%d[/b] [color=%s]%s[/color]\n" % [int(v["anno"]), colore, v["testo"]]
	if sim.partita_finita:
		t += "\n[b]%s[/b]" % sim.esito
	corpo.add_child(_testo_ricco(t))
	_adatta()


func mostra_governo(sim: SimEngineV1, f: int) -> void:
	var corpo := _apri_finestra("Governo")
	if not sim.fazione_viva(f):
		return
	var fz: Dictionary = sim.fazioni[f]
	var g: Dictionary = fz["governante"]
	var t := "[b]%s[/b], %s, %d anni\n" % [g["nome"], g["titolo"], int(g["eta"])]
	t += "Ambizione %d · Diplomazia %d · Aggressività %d · Amministrazione %d\n\n" % [
		int(g["ambizione"]), int(g["diplomazia"]), int(g["aggressivita"]), int(g["amministrazione"])]
	t += "Entrate stimate: %s/anno · soldo delle milizie: %s/anno\n" % [_lire(sim.entrate_stimate(f)), _lire(sim.spese_stimate(f))]
	t += "Prezzo del grano: %s · prestigio %d\n" % [_dec(sim.prezzo_cibo), int(float(fz["prestigio"]))]
	corpo.add_child(_testo_ricco(t))
	var etichetta := _etichetta("")
	corpo.add_child(etichetta)
	var cursore := HSlider.new()
	cursore.min_value = 2
	cursore.max_value = 40
	cursore.step = 1
	cursore.value = roundf(float(fz["aliquota"]) * 100.0)
	cursore.custom_minimum_size = Vector2(240, ALTEZZA_BOTTONE_COMPATTA if compatto else ALTEZZA_BOTTONE)
	cursore.tooltip_text = "Aliquota fiscale: frecce sinistra e destra per cambiarla"
	etichetta.text = "Aliquota: %d%% (oltre il 10%% la lealtà cala)" % int(cursore.value)
	cursore.value_changed.connect(func(v: float) -> void:
		etichetta.text = "Aliquota: %d%% (oltre il 10%% la lealtà cala)" % int(v)
		aliquota_cambiata.emit(v / 100.0))
	corpo.add_child(cursore)
	var classifica := "\n[b]Punteggio[/b]\n"
	for b in sim.n_fazioni():
		if sim.fazione_viva(b):
			classifica += "%s: %s\n" % [sim.fazioni[b]["nome"], _num(sim.punteggio(b))]
	corpo.add_child(_testo_ricco(classifica))
	_adatta()


func mostra_diplomazia(sim: SimEngineV1, f: int) -> void:
	var corpo := _apri_finestra("Diplomazia")
	if not sim.proposte_giocatore.is_empty():
		corpo.add_child(_testo_ricco("[b]Proposte ricevute[/b]"))
		for i in sim.proposte_giocatore.size():
			var p: Dictionary = sim.proposte_giocatore[i]
			corpo.add_child(_voce("%s propone: %s (%d)" % [sim.fazioni[int(p["da"])]["nome"], p["tipo"], int(p["anno"])], [
				_bottone("Accetta", risposta_proposta.emit.bind(i, true)),
				_bottone("Rifiuta", risposta_proposta.emit.bind(i, false))] as Array[Button]))
		corpo.add_child(HSeparator.new())
	for b in sim.n_fazioni():
		if b == f or not sim.fazione_viva(b):
			continue
		var fz: Dictionary = sim.fazioni[b]
		var stato := SimEngineV1.NOMI_DIPLO[sim.stato_diplo(f, b)]
		var extra := ""
		if sim.ha_commercio(f, b):
			extra += " · commercio"
		var t := "%s[b][color=#%s]%s[/color][/b] · %s%s · opinione di noi %+d · forza ~%s" % [
			_img_stemma(b), _leggibile((fz["colore"] as Color).darkened(0.3)).to_html(false), fz["nome"], stato, extra,
			int(sim.relazione(b, f)), _num(roundf(sim.forza_militare(b) / 100.0) * 100.0)]
		corpo.add_child(_testo_ricco(t))
		var riga := HFlowContainer.new()
		for tipo in ["commercio", "alleanza", "federazione", "tributo", "pace"]:
			if sim.proposta_ammessa(f, b, tipo):
				riga.add_child(_bottone("Proponi %s" % tipo, diplomazia_azione.emit.bind(tipo, b)))
		if sim.puo_dichiarare_guerra(f, b):
			riga.add_child(_bottone("Dichiara guerra", chiedi_conferma.bind("Dichiarare guerra?",
				"Guerra a [b]%s[/b]. La pace andrà poi negoziata." % fz["nome"], "Dichiara guerra",
				diplomazia_azione.emit.bind("guerra", b), pannello_richiesto.emit.bind("diplomazia"))))
		corpo.add_child(riga)
	_focus_preferito = _finestra_chiudi  # mai su "Accetta": un Invio non deve impegnare la fazione
	_adatta()


func mostra_salvataggi(descrizioni: PackedStringArray, cartella: String) -> void:
	var corpo := _apri_finestra("Salvataggi")
	corpo.add_child(_testo_ricco("I salvataggi sono file locali compressi. Per spostarli tra PC e dispositivi copia i file da:\n[code]%s[/code]" % cartella))
	for slot in descrizioni.size():
		var nome := "Autosalvataggio" if slot == 0 else "Slot %d" % slot
		var bottoni: Array[Button] = []
		var pieno := descrizioni[slot] != "vuoto"
		var ritorno := pannello_richiesto.emit.bind("salvataggi")
		if slot > 0:
			var salva := salva_richiesta.emit.bind(slot)
			if pieno:
				salva = chiedi_conferma.bind("Sovrascrivere lo slot %d?" % slot,
					"Lo slot contiene: %s." % descrizioni[slot], "Sovrascrivi", salva, ritorno)
			bottoni.append(_bottone("Salva", salva))
		var carica := _bottone("Carica", chiedi_conferma.bind("Caricare la partita?",
			"%s: %s. Ciò che non è salvato della partita in corso andrà perso." % [nome, descrizioni[slot]],
			"Carica", carica_richiesta.emit.bind(slot), ritorno))
		carica.disabled = descrizioni[slot] == "vuoto"
		bottoni.append(carica)
		corpo.add_child(_voce("%s: %s" % [nome, descrizioni[slot]], bottoni))
	_focus_preferito = _finestra_chiudi  # caricare o sovrascrivere chiede sempre conferma, ma si parte da Chiudi
	_adatta()


## Croce al centro dello schermo, chiara con contorno scuro: leggibile su ogni colore della mappa.
class Mirino:
	extends Control

	func _draw() -> void:
		var c := size * 0.5
		for passata in 2:
			var col := Color("#1a1410") if passata == 0 else Color("#fbf6ea")
			var w := 6.0 if passata == 0 else 2.5
			draw_line(c - Vector2(18, 0), c - Vector2(6, 0), col, w)
			draw_line(c + Vector2(6, 0), c + Vector2(18, 0), col, w)
			draw_line(c - Vector2(0, 18), c - Vector2(0, 6), col, w)
			draw_line(c + Vector2(0, 6), c + Vector2(0, 18), col, w)
			draw_arc(c, 11.0, 0.0, TAU, 24, col, w)
