class_name MapDualLayerV1
extends Node2D
## Mappa duale: poligoni comunali (livello amministrativo/politico) + griglia esagonale uniforme
## (movimento, eserciti, tattica) + strato unità + etichette.
##
## Leggerezza: tutti i riempimenti sono un solo triangle array (una draw call), i confini un solo
## multiline. Si ridisegna solo quando cambia lo stato (low processor mode): pan e zoom della
## camera non rieseguono _draw.

enum Livello { POLITICO, ECONOMICO, POPOLAZIONE, GEOGRAFICO }
const NOMI_LIVELLI: PackedStringArray = ["Politico", "Economico", "Popolazione", "Geografico"]
const PX_PER_KM := 24.0
const COLORI_TERRENO: Array[Color] = [Color("#cfc98a"), Color("#a9b072"), Color("#8f8775"), Color("#6f9cc4")]
const COLORE_ACQUA := Color("#6f9cc4")
const COLORE_FIUME := Color("#4f82b0")
const COLORE_IGNOTO := Color("#5c5a55")
const COLORE_INDIPENDENTE := Color("#e2dccb")
const COLORE_BORDO := Color(0.22, 0.19, 0.15, 0.85)
const COLORE_SELEZIONE := Color("#f2c14e")
const COLORE_BORDO_SELEZIONE := Color("#1a1410")
const ZOOM_ESAGONI := 0.9

var livello: int = Livello.POLITICO
var esagoni_attivi: bool = true
var n_comuni: int = 0
var lato_px: float = 1.2 * PX_PER_KM
var estensione_px: Vector2 = Vector2.ZERO
var dati_di_prova: bool = false

# geometria precalcolata
var _punti: PackedVector2Array = PackedVector2Array()
var _indici: PackedInt32Array = PackedInt32Array()
var _vert_comune: PackedInt32Array = PackedInt32Array()   # comune di ogni vertice (-1 = acqua)
var _colori: PackedColorArray = PackedColorArray()
var _bordi: PackedVector2Array = PackedVector2Array()
var _fiumi: Array[PackedVector2Array] = []                 # linee dei fiumi, in px
var _fiumi_navigabili: Array[PackedVector2Array] = []
var _anelli: Array = []                                     # per comune: Array di PackedVector2Array
var _bbox: Array[Rect2] = []
var _centri: PackedVector2Array = PackedVector2Array()
var _nomi: PackedStringArray = PackedStringArray()
var _hex_q: PackedInt32Array = PackedInt32Array()
var _hex_r: PackedInt32Array = PackedInt32Array()
var _hex_comune: PackedInt32Array = PackedInt32Array()
var _hex_indice: Dictionary = {}

# stato visualizzato
var _sim: SimEngineV1 = null
var _fazione: int = -1
var _comune_sel: int = -1
var _esercito_sel: int = -1
var _percorso_sel: PackedInt64Array = PackedInt64Array()

var _strato_esagoni: StratoEsagoni
var _strato_unita: StratoUnita


func _ready() -> void:
	_strato_esagoni = StratoEsagoni.new()
	_strato_esagoni.mappa = self
	add_child(_strato_esagoni)
	_strato_unita = StratoUnita.new()
	_strato_unita.mappa = self
	add_child(_strato_unita)


# =============================================================================
# Costruzione geometria
# =============================================================================

func imposta_dati(doc_comuni: Dictionary, doc_hex: Dictionary) -> void:
	dati_di_prova = bool(doc_comuni.get("fallback_test", false))
	var elenco: Array = doc_comuni.get("comuni", [])
	n_comuni = elenco.size()
	var est: Array = doc_comuni.get("estensione", [100.0, 100.0])
	estensione_px = Vector2(float(est[0]), float(est[1])) * PX_PER_KM
	_punti.clear()
	_indici.clear()
	_vert_comune.clear()
	_bordi.clear()
	_anelli.clear()
	_bbox.clear()
	_centri.resize(n_comuni)
	_nomi.resize(n_comuni)
	# laghi reali prima dei comuni: le isole (parte dei comuni) vengono disegnate sopra
	var laghi: Array = doc_comuni.get("laghi", [])
	for lago in laghi:
		for poligono in lago.get("poligoni", []):
			var anello := _anello_px(poligono)
			if anello.size() >= 3:
				_aggiungi_riempimento(anello, -1)
	_fiumi.clear()
	_fiumi_navigabili.clear()
	for fiume in doc_comuni.get("fiumi", []):
		for linea in fiume.get("linee", []):
			var tratto := _anello_px(linea)
			if tratto.size() >= 2:
				if bool(fiume.get("navigabile", false)):
					_fiumi_navigabili.append(tratto)
				else:
					_fiumi.append(tratto)
	for i in n_comuni:
		var c: Dictionary = elenco[i]
		_centri[i] = Vector2(float(c.get("cx", 0.0)), float(c.get("cy", 0.0))) * PX_PER_KM
		_nomi[i] = str(c.get("nome", ""))
		var anelli_comune: Array = []
		var rett := Rect2(_centri[i], Vector2.ZERO)
		for poligono in c.get("poligoni", []):
			var anello := PackedVector2Array()
			var valori: Array = poligono
			for k in range(0, valori.size() - 1, 2):
				var p := Vector2(float(valori[k]), float(valori[k + 1])) * PX_PER_KM
				anello.append(p)
				rett = rett.expand(p)
			if anello.size() < 3:
				continue
			anelli_comune.append(anello)
			_aggiungi_riempimento(anello, i)
			for k in anello.size():
				_bordi.append(anello[k])
				_bordi.append(anello[(k + 1) % anello.size()])
		_anelli.append(anelli_comune)
		_bbox.append(rett)
	# griglia esagonale
	lato_px = float(doc_hex.get("lato", 1.2)) * PX_PER_KM
	var celle: Array = doc_hex.get("celle", [])
	var n_hex := celle.size() / 4
	_hex_q.resize(n_hex)
	_hex_r.resize(n_hex)
	_hex_comune.resize(n_hex)
	_hex_indice.clear()
	for h in n_hex:
		_hex_q[h] = int(celle[h * 4])
		_hex_r[h] = int(celle[h * 4 + 1])
		_hex_comune[h] = int(celle[h * 4 + 2])
		_hex_indice[Vector2i(_hex_q[h], _hex_r[h])] = h
		if int(celle[h * 4 + 3]) == 3 and laghi.is_empty():  # dati senza sagome dei laghi: acqua a esagoni
			_aggiungi_riempimento(vertici_hex(h), -1)
	_colori.resize(_punti.size())
	_colori.fill(COLORE_INDIPENDENTE)
	_strato_esagoni.costruisci()
	queue_redraw()


func _anello_px(valori: Array) -> PackedVector2Array:
	var anello := PackedVector2Array()
	for k in range(0, valori.size() - 1, 2):
		anello.append(Vector2(float(valori[k]), float(valori[k + 1])) * PX_PER_KM)
	return anello


func _aggiungi_riempimento(anello: PackedVector2Array, comune: int) -> void:
	var tri := Geometry2D.triangulate_polygon(anello)
	var base := _punti.size()
	if tri.is_empty():
		# poligono non semplice dopo la semplificazione: ripiego sull'involucro convesso
		var inv := Geometry2D.convex_hull(anello)
		if inv.size() > 3:
			inv.remove_at(inv.size() - 1)
		tri = Geometry2D.triangulate_polygon(inv)
		anello = inv
	if tri.is_empty():
		return
	_punti.append_array(anello)
	for k in anello.size():
		_vert_comune.append(comune)
	for t in tri:
		_indici.append(base + t)


func centro_hex_px(h: int) -> Vector2:
	return Vector2(lato_px * sqrt(3.0) * (_hex_q[h] + _hex_r[h] / 2.0), lato_px * 1.5 * _hex_r[h])


func vertici_hex(h: int) -> PackedVector2Array:
	var c := centro_hex_px(h)
	var v := PackedVector2Array()
	for i in 6:
		var a := deg_to_rad(60.0 * i - 30.0)
		v.append(c + Vector2(cos(a), sin(a)) * lato_px)
	return v


func rettangolo() -> Rect2:
	return Rect2(Vector2.ZERO, estensione_px)


func centro_comune_px(c: int) -> Vector2:
	return _centri[c] if c >= 0 and c < n_comuni else Vector2.ZERO


# =============================================================================
# Picking
# =============================================================================

## Indice dell'esagono sotto il punto (coordinate locali), -1 se fuori griglia.
func hex_a(pos: Vector2) -> int:
	var q := (sqrt(3.0) / 3.0 * pos.x - pos.y / 3.0) / lato_px
	var r := (2.0 / 3.0 * pos.y) / lato_px
	var s := -q - r
	var rq := roundf(q)
	var rr := roundf(r)
	var rs := roundf(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return _hex_indice.get(Vector2i(int(rq), int(rr)), -1)


## Comune sotto il punto: prima i poligoni reali, poi l'esagono come ripiego.
func comune_a(pos: Vector2) -> int:
	for i in n_comuni:
		if not _bbox[i].has_point(pos):
			continue
		for anello in _anelli[i]:
			if Geometry2D.is_point_in_polygon(pos, anello):
				return i
	var h := hex_a(pos)
	return _hex_comune[h] if h >= 0 else -1


# =============================================================================
# Stato e colori
# =============================================================================

func aggiorna_stato(sim: SimEngineV1, fazione: int) -> void:
	_sim = sim
	_fazione = fazione
	_ricolora()
	queue_redraw()
	_strato_unita.queue_redraw()


func imposta_livello(nuovo: int) -> void:
	livello = clampi(nuovo, 0, NOMI_LIVELLI.size() - 1)
	_ricolora()
	queue_redraw()


func imposta_esagoni(attivi: bool) -> void:
	esagoni_attivi = attivi
	_strato_esagoni.queue_redraw()


func imposta_zoom(z: float) -> void:
	_strato_esagoni.visible = z >= ZOOM_ESAGONI
	# etichette e segnalini mantengono una dimensione leggibile sullo schermo
	var scala := clampf(1.0 / maxf(z, 0.01), 0.5, 4.0)
	if not is_equal_approx(scala, _strato_unita.scala):
		_strato_unita.scala = scala
		_strato_unita.queue_redraw()


func seleziona_comune(c: int) -> void:
	_comune_sel = c
	queue_redraw()
	_strato_unita.queue_redraw()


func seleziona_esercito(id_esercito: int, percorso: PackedInt64Array) -> void:
	_esercito_sel = id_esercito
	_percorso_sel = percorso
	_strato_unita.queue_redraw()


func _ricolora() -> void:
	var per_comune := PackedColorArray()
	per_comune.resize(n_comuni)
	var max_prod := 1.0
	var max_dens := 1.0
	if _sim != null:
		for i in n_comuni:
			max_prod = maxf(max_prod, _sim.produzione[i])
			max_dens = maxf(max_dens, _sim.pop[i] / maxf(_sim.area[i], 0.1))
	for i in n_comuni:
		per_comune[i] = _colore_comune(i, max_prod, max_dens)
	for v in _punti.size():
		var c := _vert_comune[v]
		_colori[v] = per_comune[c] if c >= 0 else COLORE_ACQUA


func _colore_comune(i: int, max_prod: float, max_dens: float) -> Color:
	var terreno_col := COLORI_TERRENO[0]
	if _sim != null:
		terreno_col = COLORI_TERRENO[_sim.terreno[i]]
	if livello == Livello.GEOGRAFICO or _sim == null:
		return terreno_col
	var vis := _sim.visibile(_fazione, i)
	if vis == 0:
		# la geografia è nota a tutti; politica, economia e popolazione no
		return terreno_col.lerp(COLORE_IGNOTO, 0.7)
	var col := COLORE_INDIPENDENTE
	match livello:
		Livello.POLITICO:
			var p := _sim.proprietario[i]
			if p >= 0:
				col = _sim.fazioni[p]["colore"]
				if _sim.stato[i] == SimEngineV1.Stato.RIBELLE:
					col = col.lerp(Color.BLACK, 0.35)
				elif _sim.stato[i] == SimEngineV1.Stato.INSODDISFATTO:
					col = col.lerp(Color.WHITE, 0.25)
			else:
				col = COLORE_INDIPENDENTE.lerp(_sim.colori_macro[_sim.macro[i]], 0.15)
		Livello.ECONOMICO:
			var t := sqrt(_sim.produzione[i] / max_prod)
			col = Color("#f1ead2").lerp(Color("#2f7d4a"), t)
		Livello.POPOLAZIONE:
			var t := sqrt((_sim.pop[i] / maxf(_sim.area[i], 0.1)) / max_dens)
			col = Color("#f3e6d8").lerp(Color("#8c2d2d"), t)
	if vis == 1:
		col = col.lerp(COLORE_IGNOTO, 0.45)  # informazione vecchia
	return col


# =============================================================================
# Disegno
# =============================================================================

func _draw() -> void:
	if _punti.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _indici, _punti, _colori)
	draw_multiline(_bordi, COLORE_BORDO, -1.0)
	for linea in _fiumi:
		draw_polyline(linea, COLORE_FIUME, 2.0)
	for linea in _fiumi_navigabili:
		draw_polyline(linea, COLORE_FIUME, 3.5)
	if _comune_sel >= 0 and _comune_sel < n_comuni:
		for anello in _anelli[_comune_sel]:
			var chiuso: PackedVector2Array = anello.duplicate()
			chiuso.append(anello[0])
			draw_polyline(chiuso, COLORE_BORDO_SELEZIONE, 6.0)  # contorno scuro: 3:1 su ogni colore
			draw_polyline(chiuso, COLORE_SELEZIONE, 3.0)


## Griglia esagonale: un solo multiline precalcolato.
class StratoEsagoni:
	extends Node2D
	var mappa: MapDualLayerV1
	var _linee: PackedVector2Array = PackedVector2Array()

	func costruisci() -> void:
		_linee.clear()
		for h in mappa._hex_q.size():
			if mappa._hex_comune[h] < 0:
				continue
			var v := mappa.vertici_hex(h)
			for i in 6:
				_linee.append(v[i])
				_linee.append(v[(i + 1) % 6])
		queue_redraw()

	func _draw() -> void:
		if mappa.esagoni_attivi and not _linee.is_empty():
			draw_multiline(_linee, Color(0.15, 0.12, 0.1, 0.18), -1.0)


## Eserciti, percorsi ed etichette delle capitali.
class StratoUnita:
	extends Node2D
	var mappa: MapDualLayerV1
	var scala: float = 1.0  # compensa lo zoom della camera

	func _draw() -> void:
		var sim := mappa._sim
		if sim == null:
			return
		var font := ThemeDB.fallback_font
		var s := scala
		# etichette: capitali e comune selezionato
		for f in sim.n_fazioni():
			var cap := int(sim.fazioni[f]["capitale"])
			if sim.fazione_viva(f) and cap >= 0 and sim.visibile(mappa._fazione, cap) > 0:
				_etichetta(font, mappa.centro_comune_px(cap) + Vector2(0, -16.0 * s), sim.nomi[cap], 13)
		var capitali := PackedInt32Array()
		for f in sim.n_fazioni():
			capitali.append(int(sim.fazioni[f]["capitale"]))
		if mappa._comune_sel >= 0 and not capitali.has(mappa._comune_sel):
			_etichetta(font, mappa.centro_comune_px(mappa._comune_sel) + Vector2(0, 26.0 * s), sim.nomi[mappa._comune_sel], 14)
		# percorso dell'esercito selezionato
		if mappa._percorso_sel.size() > 1:
			var linea := PackedVector2Array()
			for h in mappa._percorso_sel:
				linea.append(mappa.centro_hex_px(int(h)))
			draw_polyline(linea, Color(0.1, 0.1, 0.1, 0.8), 2.5 * s)
			draw_circle(linea[linea.size() - 1], 4.0 * s, Color(0.1, 0.1, 0.1, 0.8))
		# eserciti visibili alla fazione
		for e in sim.eserciti_visibili(mappa._fazione):
			var pos := mappa.centro_hex_px(int(e["hex"]))
			var colore: Color = sim.fazioni[int(e["fazione"])]["colore"]
			var r := (7.0 + minf(7.0, float(e["forza"]) / 250.0)) * s
			if int(e["id"]) == mappa._esercito_sel:
				draw_circle(pos, r + 4.0 * s, MapDualLayerV1.COLORE_SELEZIONE)
			draw_circle(pos, r + 2.5 * s, Color(0.1, 0.08, 0.06))
			draw_circle(pos, r + 1.0 * s, Color(0.97, 0.95, 0.9))
			draw_circle(pos, r, colore)
			draw_rect(Rect2(pos - Vector2(r, r) * 0.35, Vector2(r, r) * 0.7), Color(0.97, 0.95, 0.9))
			_etichetta(font, pos + Vector2(0, r + 12.0 * s), str(int(float(e["forza"]))), 11)

	func _etichetta(font: Font, pos: Vector2, testo: String, dim_base: int) -> void:
		var dim := maxi(6, int(dim_base * scala))
		var larghezza := font.get_string_size(testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim).x
		var p := pos - Vector2(larghezza / 2.0, 0)
		draw_string_outline(font, p, testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, maxi(2, int(4 * scala)), Color(1, 1, 1, 0.85))
		draw_string(font, p, testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, Color(0.12, 0.1, 0.08))
