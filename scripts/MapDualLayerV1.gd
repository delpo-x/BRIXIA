class_name MapDualLayerV1

extends Node2D

## Stemmi delle fazioni, nell'ordine delle zone (indice fazione = indice zona).
const FILE_STEMMI: Array[String] = ["franciacorta", "val_trompia", "garda", "valle_camonica",
	"bassa", "brescia", "sebino", "val_sabbia"]
static var _stemmi := {}


static func stemma(f: int) -> Texture2D:
	if f < 0 or f >= FILE_STEMMI.size():
		return null
	if not _stemmi.has(f):
		_stemmi[f] = load("res://data/stemmi/%s.svg" % FILE_STEMMI[f])
	return _stemmi[f]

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
const COLORE_BORDO := Color(0.22, 0.19, 0.15, 0.5)  # confini comunali: sottili, i confini di stato sono a parte
const COLORE_SELEZIONE := Color("#f2c14e")
const COLORE_BORDO_SELEZIONE := Color("#1a1410")
const ZOOM_ESAGONI := 0.9
## Rilievo: quote relative per terreno (pianura, collina, montagna, lago), luce da nord-ovest.
const QUOTA_TERRENO: PackedFloat32Array = [0.0, 0.45, 1.0, 0.0]
const LUCE := Vector3(-0.55, -0.55, 0.63)
## Con il terreno visibile i colori dei livelli diventano velature: il rilievo resta leggibile.
const VELATURA := 0.6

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
var _hex_terreno: PackedByteArray = PackedByteArray()
var _hex_fiume: PackedByteArray = PackedByteArray()          # lati attraversati da un fiume (6 bit)
var _alt: PackedFloat32Array = PackedFloat32Array()        # quota del capoluogo, m
var _terreno_mostrato: bool = false

# stato visualizzato
var _sim: SimEngineV1 = null
var _fazione: int = -1
var _comune_sel: int = -1
var _esercito_sel: int = -1
var _percorso_sel: PackedInt64Array = PackedInt64Array()

var _strato_esterno: StratoEsterno
var _strato_terreno: StratoTerreno
var _strato_esagoni: StratoEsagoni
var _strato_confini: StratoConfini
var _strato_unita: StratoUnita


func _ready() -> void:
	_strato_esterno = StratoEsterno.new()
	_strato_esterno.mappa = self
	add_child(_strato_esterno)
	_strato_terreno = StratoTerreno.new()
	_strato_terreno.mappa = self
	add_child(_strato_terreno)
	_strato_esagoni = StratoEsagoni.new()
	_strato_esagoni.mappa = self
	add_child(_strato_esagoni)
	_strato_confini = StratoConfini.new()
	_strato_confini.mappa = self
	add_child(_strato_confini)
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
	_alt.resize(n_comuni)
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
		_alt[i] = float(c.get("alt", 0.0))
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
	_hex_terreno.resize(n_hex)
	_hex_indice.clear()
	for h in n_hex:
		_hex_q[h] = int(celle[h * 4])
		_hex_r[h] = int(celle[h * 4 + 1])
		_hex_comune[h] = int(celle[h * 4 + 2])
		_hex_terreno[h] = clampi(int(celle[h * 4 + 3]), 0, 3)
		_hex_indice[Vector2i(_hex_q[h], _hex_r[h])] = h
		if int(celle[h * 4 + 3]) == 3 and laghi.is_empty():  # dati senza sagome dei laghi: acqua a esagoni
			_aggiungi_riempimento(vertici_hex(h), -1)
	_colori.resize(_punti.size())
	_colori.fill(COLORE_INDIPENDENTE)
	var lati: Array = doc_hex.get("lati_fiume", [])
	_hex_fiume.resize(n_hex)
	for h in n_hex:
		_hex_fiume[h] = int(lati[h]) if lati.size() == n_hex else 0
	_strato_esagoni.costruisci()
	_strato_terreno.costruisci()
	_strato_confini.costruisci()
	_strato_esterno.queue_redraw()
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
	_strato_confini.queue_redraw()
	_strato_unita.queue_redraw()


func imposta_livello(nuovo: int) -> void:
	livello = clampi(nuovo, 0, NOMI_LIVELLI.size() - 1)
	_ricolora()
	queue_redraw()


func imposta_esagoni(attivi: bool) -> void:
	esagoni_attivi = attivi
	_strato_esagoni.queue_redraw()
	_aggiorna_terreno()


func imposta_zoom(z: float) -> void:
	_strato_esagoni.visible = z >= ZOOM_ESAGONI
	_aggiorna_terreno()
	# etichette e segnalini mantengono una dimensione leggibile sullo schermo
	var scala := clampf(1.0 / maxf(z, 0.01), 0.5, 4.0)
	if not is_equal_approx(scala, _strato_unita.scala):
		_strato_unita.scala = scala
		_strato_unita.queue_redraw()
		_strato_confini.queue_redraw()


## Il rilievo a esagoni segue il pulsante «Esagoni» a ogni zoom; la griglia solo da vicino.
func _aggiorna_terreno() -> void:
	var mostra := esagoni_attivi
	_strato_terreno.visible = mostra
	if mostra != _terreno_mostrato:
		_terreno_mostrato = mostra
		_ricolora()
		queue_redraw()


func seleziona_comune(c: int) -> void:
	_comune_sel = c
	_strato_confini.queue_redraw()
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
	if _terreno_mostrato:
		for i in n_comuni:
			per_comune[i].a = 0.0 if (livello == Livello.GEOGRAFICO or _sim == null) else VELATURA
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


## Terre fuori dal gioco: attorno alla provincia una carta antica a rilievo sbiadito, color seppia,
## che sfuma nel fondo verso i bordi. Disegnata sotto tutto: dentro la provincia la coprono poligoni e
## rilievo, i laghi interi restano sopra. Nessun asset: rumore procedurale (generato una volta, in un
## thread del motore) e uno shader che ne ricava le ombre. Seme fisso: è solo grafica.
class StratoEsterno:
	extends Node2D
	const SHADER := """
shader_type canvas_item;
uniform float ripetizioni = 3.0;
uniform vec4 fondo : source_color;
void fragment() {
	vec2 uv = UV * ripetizioni;
	vec2 d = TEXTURE_PIXEL_SIZE * 2.0;
	float h = texture(TEXTURE, uv).r;
	float hx = texture(TEXTURE, uv + vec2(d.x, 0.0)).r;
	float hy = texture(TEXTURE, uv + vec2(0.0, d.y)).r;
	vec3 n = normalize(vec3((h - hx) * 4.0, (h - hy) * 4.0, 1.0));
	float luce = dot(n, normalize(vec3(-1.0, -1.0, 1.2))) / 0.64;
	vec3 carta = mix(vec3(0.66, 0.63, 0.56), vec3(0.56, 0.53, 0.46), smoothstep(0.3, 0.8, h));
	vec3 col = carta * clamp(0.86 + 0.16 * luce, 0.72, 1.06);
	vec2 bordo = min(UV, 1.0 - UV);
	float sfuma = smoothstep(0.0, 0.18, min(bordo.x, bordo.y));
	COLOR = vec4(mix(fondo.rgb, col, sfuma), 1.0);
}
"""
	var mappa: MapDualLayerV1
	var _rumore: NoiseTexture2D

	func _init() -> void:
		show_behind_parent = true
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		var n := FastNoiseLite.new()
		n.seed = 1167
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.009
		n.fractal_octaves = 5
		_rumore = NoiseTexture2D.new()
		_rumore.width = 512
		_rumore.height = 512
		_rumore.seamless = true
		_rumore.noise = n
		_rumore.changed.connect(queue_redraw)
		var sh := Shader.new()
		sh.code = SHADER
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("fondo", ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color"))
		material = m

	func _draw() -> void:
		var r := mappa.rettangolo()
		if r.size == Vector2.ZERO:
			return
		var margine := maxf(r.size.x, r.size.y)
		var tutto := r.grow(margine)
		(material as ShaderMaterial).set_shader_parameter("ripetizioni", tutto.size.x / (r.size.x * 1.5))
		draw_texture_rect(_rumore, tutto, false)


## Rilievo a esagoni, disegnato sotto i poligoni (che diventano velature) e ritagliato sul loro
## contorno. Quota di ogni esagono: terreno + quota del capoluogo + versanti che salgono
## allontanandosi dai fiumi (le valli seguono i corsi d'acqua). La pendenza viene dai sei vicini,
## la luce da nord-ovest; ogni esagono è un ventaglio di sei triangoli sfumati verso i vicini.
## Una draw call, ricostruita solo al caricamento della mappa.
class StratoTerreno:
	extends Node2D
	const VICINI: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]
	var mappa: MapDualLayerV1
	var _rilievo: Node2D

	func _init() -> void:
		show_behind_parent = true
		clip_children = CanvasItem.CLIP_CHILDREN_ONLY  # maschera: la sagoma della provincia
		_rilievo = Node2D.new()
		add_child(_rilievo)
		_rilievo.draw.connect(_disegna_rilievo)

	var _punti := PackedVector2Array()
	var _colori := PackedColorArray()
	var _indici := PackedInt32Array()
	var _fondo := PackedColorArray()  # sotto gli esagoni: colore medio di ogni comune, acqua

	func _draw() -> void:
		if not mappa._indici.is_empty():
			var bianco := PackedColorArray()
			bianco.resize(mappa._punti.size())
			bianco.fill(Color.WHITE)
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), mappa._indici, mappa._punti, bianco)
			draw_multiline(mappa._bordi, Color.WHITE, mappa.lato_px * 0.15)  # chiude le fessure tra i poligoni

	func _disegna_rilievo() -> void:
		if not _indici.is_empty():
			var ci := _rilievo.get_canvas_item()
			RenderingServer.canvas_item_add_triangle_array(ci, mappa._indici, mappa._punti, _fondo)
			RenderingServer.canvas_item_add_triangle_array(ci, _indici, _punti, _colori)

	func costruisci() -> void:
		_punti.clear()
		_colori.clear()
		_indici.clear()
		var n := mappa._hex_q.size()
		var lato := mappa.lato_px
		# distanza (in esagoni, fino a 4) dal più vicino esagono attraversato da un fiume: il fondovalle
		var da_fiume := PackedInt32Array()
		da_fiume.resize(n)
		da_fiume.fill(4)
		var coda: Array[int] = []
		for h in n:
			if h < mappa._hex_fiume.size() and mappa._hex_fiume[h] != 0:
				da_fiume[h] = 0
				coda.append(h)
		while not coda.is_empty():
			var h: int = coda.pop_front()
			for d in VICINI:
				var v: int = mappa._hex_indice.get(Vector2i(mappa._hex_q[h] + d.x, mappa._hex_r[h] + d.y), -1)
				if v >= 0 and da_fiume[v] > da_fiume[h] + 1:
					da_fiume[v] = da_fiume[h] + 1
					coda.append(v)
		# quota di ogni esagono, in unità di lato: terreno, quota del capoluogo, versanti che salgono
		# lontano dai fiumi, una piccola irregolarità fissa; poi una passata di media con i vicini
		var grezza := PackedFloat32Array()
		grezza.resize(n)
		for h in n:
			var t := mappa._hex_terreno[h]
			var c := mappa._hex_comune[h]
			var z := MapDualLayerV1.QUOTA_TERRENO[t]
			if c >= 0 and t != 3:
				z += mappa._alt[c] / 1500.0
				z += da_fiume[h] * (0.4 if t == 2 else (0.12 if t == 1 else 0.0))
				var caso := float(hash(Vector2i(mappa._hex_q[h], mappa._hex_r[h])) % 1000) / 1000.0 - 0.5
				z += caso * (0.3 if t == 2 else 0.06)
			grezza[h] = z
		var quota := PackedFloat32Array()
		quota.resize(n)
		for h in n:
			var somma_v := grezza[h]
			var conta := 1.0
			for d in VICINI:
				var v: int = mappa._hex_indice.get(Vector2i(mappa._hex_q[h] + d.x, mappa._hex_r[h] + d.y), -1)
				if v >= 0:
					somma_v += grezza[v] * 0.5
					conta += 0.5
			quota[h] = somma_v / conta
		# ombreggiatura: pendenza dai sei vicini (minimi quadrati), luce da nord-ovest
		var luce := MapDualLayerV1.LUCE.normalized()
		var dist := sqrt(3.0) * lato
		var scala_z := lato * 0.9
		var colore := PackedColorArray()
		colore.resize(n)
		for h in n:
			var t := mappa._hex_terreno[h]
			var base := MapDualLayerV1.COLORI_TERRENO[t]
			if t == 2:  # bosco nel fondovalle, roccia sui versanti, neve sulle cime
				base = Color("#7f8a5e").lerp(base, smoothstep(1.6, 2.4, quota[h]))
				base = base.lerp(Color("#e4e1d8"), 0.8 * smoothstep(2.8, 3.4, quota[h]))
			var centro := mappa.centro_hex_px(h)
			var g := Vector2.ZERO
			for d in VICINI:
				var v: int = mappa._hex_indice.get(Vector2i(mappa._hex_q[h] + d.x, mappa._hex_r[h] + d.y), -1)
				if v >= 0:
					g += (quota[v] - quota[h]) * scala_z * (mappa.centro_hex_px(v) - centro)
			g /= 3.0 * dist * dist
			var normale := Vector3(-g.x, -g.y, 1.0).normalized()
			var k := clampf((normale.dot(luce) - luce.z) * 2.0, -0.4, 0.3)
			colore[h] = base.lightened(k) if k > 0.0 else base.darkened(-k)
		# fondo per i lembi di comune senza esagono proprio
		var medio: Array[Color] = []
		medio.resize(mappa.n_comuni)
		medio.fill(Color(0, 0, 0, 0))
		for h in n:
			var c := mappa._hex_comune[h]
			if c >= 0 and mappa._hex_terreno[h] != 3:
				medio[c] += Color(colore[h].r, colore[h].g, colore[h].b, 1.0)
		_fondo.resize(mappa._punti.size())
		for v in mappa._punti.size():
			var c := mappa._vert_comune[v]
			if c < 0:
				_fondo[v] = MapDualLayerV1.COLORE_ACQUA
			elif medio[c].a > 0.0:
				_fondo[v] = Color(medio[c].r / medio[c].a, medio[c].g / medio[c].a, medio[c].b / medio[c].a)
			else:
				_fondo[v] = MapDualLayerV1.COLORI_TERRENO[0]
		# ventaglio per esagono: centro col suo colore, spigoli con la media dei tre esagoni vicini
		var somma := {}
		for h in n:
			if mappa._hex_comune[h] < 0 or mappa._hex_terreno[h] == 3:
				continue  # il colore dell'acqua non sfuma sulla riva
			for p in mappa.vertici_hex(h):
				var k := Vector2i(roundi(p.x * 4.0), roundi(p.y * 4.0))
				var acc: Array = somma.get(k, [Color(0, 0, 0, 0), 0])
				acc[0] += colore[h]
				acc[1] += 1
				somma[k] = acc
		for h in n:
			if mappa._hex_comune[h] < 0 or mappa._hex_terreno[h] == 3:
				continue
			var i0 := _punti.size()
			_punti.append(mappa.centro_hex_px(h))
			_colori.append(colore[h])
			for p in mappa.vertici_hex(h):
				var acc: Array = somma[Vector2i(roundi(p.x * 4.0), roundi(p.y * 4.0))]
				_punti.append(p)
				_colori.append(acc[0] / float(acc[1]))
			for i in 6:
				_indici.append(i0)
				_indici.append(i0 + 1 + i)
				_indici.append(i0 + 1 + (i + 1) % 6)
		queue_redraw()
		_rilievo.queue_redraw()


## Confini di stato: dove il proprietario cambia, ogni fazione traccia sul proprio lato una striscia
## nel suo colore e una sfumatura verso l'interno; al centro una linea scura. I poligoni dei comuni
## sono semplificati uno per uno e i lati in comune non coincidono: il vicino di ogni lato si trova
## una volta sola, guardando un punto appena fuori dal lato. Spessori costanti sullo schermo.
## In cima disegna il contorno del comune selezionato.
class StratoConfini:
	extends Node2D
	var mappa: MapDualLayerV1
	var _lati := PackedVector2Array()      # p0, p1 per lato
	var _interno := PackedVector2Array()   # normale verso l'interno del comune
	var _di := PackedInt32Array()          # comune del lato
	var _oltre := PackedInt32Array()       # comune dall'altra parte, -1 lago, FUORI fuori provincia
	const FUORI := -3
	var _bordo_provincia: Array[PackedVector2Array] = []  # catene di lati esterni
	var _bordo_normali: Array[PackedVector2Array] = []    # normale verso l'esterno per vertice

	func costruisci() -> void:
		_lati.clear()
		_interno.clear()
		_di.clear()
		_oltre.clear()
		for c in mappa.n_comuni:
			for anello in mappa._anelli[c]:
				var m: int = anello.size()
				for k in m:
					var p0: Vector2 = anello[k]
					var p1: Vector2 = anello[(k + 1) % m]
					if p0.distance_squared_to(p1) < 0.01:
						continue
					var d := (p1 - p0).normalized()
					var n := Vector2(-d.y, d.x)
					var meta := (p0 + p1) * 0.5
					if not Geometry2D.is_point_in_polygon(meta + n * 0.5, anello):
						n = -n
					_lati.append(p0)
					_lati.append(p1)
					_interno.append(n)
					_di.append(c)
					_oltre.append(_comune_oltre(meta, -n, c))
		_concatena_bordo()
		queue_redraw()

	## Lati esterni consecutivi in catene, con normali medie ai vertici: l'ombra resta continua.
	func _concatena_bordo() -> void:
		_bordo_provincia.clear()
		_bordo_normali.clear()
		var catena := PackedVector2Array()
		var normali := PackedVector2Array()
		for e in _di.size():
			var esterno := _oltre[e] == FUORI
			var p0 := _lati[e * 2]
			if esterno and not catena.is_empty() and catena[catena.size() - 1].is_equal_approx(p0):
				normali[normali.size() - 1] = (normali[normali.size() - 1] - _interno[e]).normalized()
			elif esterno:
				_chiudi_catena(catena, normali)
				catena = PackedVector2Array([p0])
				normali = PackedVector2Array([-_interno[e]])
			else:
				_chiudi_catena(catena, normali)
				catena = PackedVector2Array()
				normali = PackedVector2Array()
				continue
			catena.append(_lati[e * 2 + 1])
			normali.append(-_interno[e])
		_chiudi_catena(catena, normali)

	func _chiudi_catena(catena: PackedVector2Array, normali: PackedVector2Array) -> void:
		if catena.size() >= 2:
			_bordo_provincia.append(catena)
			_bordo_normali.append(normali)

	## Il comune oltre il lato: si allontana a passi finché esce dalle fessure tra i poligoni;
	## se trova solo fessure, decide l'esagono (lago o fuori provincia = -1).
	func _comune_oltre(meta: Vector2, fuori: Vector2, escluso: int) -> int:
		for passo: float in [0.25, 0.5, 0.8]:
			var p: Vector2 = meta + fuori * mappa.lato_px * passo
			var h := mappa.hex_a(p)
			if h >= 0:
				var c := mappa._hex_comune[h]
				if c >= 0 and c != escluso and _dentro(p, c):
					return c
			for c in mappa.n_comuni:
				if c != escluso and mappa._bbox[c].has_point(p) and _dentro(p, c):
					return c
		if mappa.hex_a(meta + fuori * mappa.lato_px * 1.1) < 0:
			return FUORI  # oltre la frangia degli esagoni di confine non c'è più provincia
		var h := mappa.hex_a(meta + fuori * mappa.lato_px * 0.5)
		if h >= 0 and mappa._hex_terreno[h] != 3:
			return mappa._hex_comune[h]  # fessura tra poligoni: decide l'esagono
		return -1  # lago

	func _dentro(p: Vector2, c: int) -> bool:
		for anello in mappa._anelli[c]:
			if Geometry2D.is_point_in_polygon(p, anello):
				return true
		return false

	## Proprietario come lo conosce il giocatore: -1 indipendente, -2 ignoto o fuori provincia.
	func _padrone(c: int) -> int:
		var sim := mappa._sim
		if c < 0 or sim.visibile(mappa._fazione, c) == 0:
			return -2
		return sim.proprietario[c]

	func _draw() -> void:
		var sim := mappa._sim
		var s := mappa._strato_unita.scala
		if sim != null and not _di.is_empty():
			var padrone := PackedInt32Array()
			padrone.resize(mappa.n_comuni)
			for c in mappa.n_comuni:
				padrone[c] = _padrone(c)
			var scuro := PackedVector2Array()
			var strisce := {}                  # fazione -> PackedVector2Array
			var alone_p := PackedVector2Array()
			var alone_c := PackedColorArray()
			var alone_i := PackedInt32Array()
			var largo := 10.0 * s
			var spostamento := 2.0 * s
			# confine della provincia: ombra verso le terre fuori gioco
			var ombra := Color(0.1, 0.08, 0.05, 0.35)
			var nulla := Color(0.1, 0.08, 0.05, 0.0)
			for b in _bordo_provincia.size():
				var catena := _bordo_provincia[b]
				var normali := _bordo_normali[b]
				for i in catena.size() - 1:
					var j0 := alone_p.size()
					alone_p.append_array([catena[i], catena[i + 1], catena[i + 1] + normali[i + 1] * 14.0 * s, catena[i] + normali[i] * 14.0 * s])
					alone_c.append_array([ombra, ombra, nulla, nulla])
					alone_i.append_array([j0, j0 + 1, j0 + 2, j0, j0 + 2, j0 + 3])
			for e in _di.size():
				var f := padrone[_di[e]]
				var g := padrone[_oltre[e]] if _oltre[e] >= 0 else -2
				if f == g or f < 0:
					continue
				var p0 := _lati[e * 2]
				var p1 := _lati[e * 2 + 1]
				var n := _interno[e]
				scuro.append(p0)
				scuro.append(p1)
				if not strisce.has(f):
					strisce[f] = PackedVector2Array()
				strisce[f].append(p0 + n * spostamento)
				strisce[f].append(p1 + n * spostamento)
				var col: Color = sim.fazioni[f]["colore"]
				var trasparente := Color(col, 0.0)
				var i0 := alone_p.size()
				alone_p.append_array([p0, p1, p1 + n * largo, p0 + n * largo])
				alone_c.append_array([Color(col, 0.5), Color(col, 0.5), trasparente, trasparente])
				alone_i.append_array([i0, i0 + 1, i0 + 2, i0, i0 + 2, i0 + 3])
			if not alone_i.is_empty():
				RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), alone_i, alone_p, alone_c)
			for f in strisce:
				draw_multiline(strisce[f], sim.fazioni[f]["colore"], 2.6 * s)
			if not scuro.is_empty():
				draw_multiline(scuro, Color(0.1, 0.08, 0.06, 0.9), 1.6 * s)
			for catena in _bordo_provincia:
				draw_polyline(catena, Color(0.1, 0.08, 0.06), 2.2 * s)
		var sel := mappa._comune_sel
		if sel >= 0 and sel < mappa.n_comuni:
			for anello in mappa._anelli[sel]:
				var chiuso: PackedVector2Array = anello.duplicate()
				chiuso.append(anello[0])
				draw_polyline(chiuso, MapDualLayerV1.COLORE_BORDO_SELEZIONE, 6.0 * s)  # 3:1 su ogni colore
				draw_polyline(chiuso, MapDualLayerV1.COLORE_SELEZIONE, 3.0 * s)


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
		_stendardi(sim, font, s)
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

	## Stendardi dei comuni: un gonfalone su un'asta piantata nel centro del comune, col colore del
	## proprietario noto (grigio se ignoto, tinta della zona se indipendente), il capo dorato per le
	## capitali, e un cartiglio col nome. Le capitali si vedono sempre; gli altri comuni da zoom 0,6.
	## I nomi si posano in ordine (selezionato, capitali, poi per abitanti) e saltano se coprirebbero
	## un nome già posato. Dimensioni costanti sullo schermo.
	func _stendardi(sim: SimEngineV1, font: Font, s: float) -> void:
		var capitale := {}
		for f in sim.n_fazioni():
			var cap := int(sim.fazioni[f]["capitale"])
			if sim.fazione_viva(f) and cap >= 0:
				capitale[cap] = f
		var sel := mappa._comune_sel
		var tutti := s <= 1.0 / 0.6
		var ordine: Array[int] = []
		for c in sim.n_comuni:
			if c == sel or capitale.has(c) or tutti:
				ordine.append(c)
		ordine.sort_custom(func(a: int, b: int) -> bool:
			var pa := 2 if a == sel else (1 if capitale.has(a) else 0)
			var pb := 2 if b == sel else (1 if capitale.has(b) else 0)
			return pa > pb if pa != pb else sim.pop[a] > sim.pop[b])
		var posati: Array[Rect2] = []
		var cartigli: Array = []
		for c in ordine:
			var k := (1.3 if capitale.has(c) else 1.0) * s
			var pos := mappa.centro_comune_px(c)
			var cima := pos.y - 34.0 * k
			_gonfalone(sim, c, pos, cima, k, capitale.has(c))
			var dim := maxi(6, int((13 if capitale.has(c) or c == sel else 11) * s))
			var larghezza := font.get_string_size(sim.nomi[c], HORIZONTAL_ALIGNMENT_LEFT, -1, dim).x
			var r := Rect2(pos.x - larghezza / 2.0 - 4.0 * s, cima - 5.0 * s - dim * 1.35, larghezza + 8.0 * s, dim * 1.35)
			var libero := c == sel or capitale.has(c)
			if not libero:
				libero = true
				for altro in posati:
					if altro.grow(2.0 * s).intersects(r):
						libero = false
						break
			if libero:
				posati.append(r)
				cartigli.append([r, sim.nomi[c], dim])
		for cartiglio in cartigli:  # i nomi sopra tutti gli stendardi
			var r: Rect2 = cartiglio[0]
			draw_rect(r, Color(0.96, 0.93, 0.85, 0.94))
			draw_rect(r, Color(0.15, 0.12, 0.1), false, 1.0 * s)
			draw_string(font, Vector2(r.position.x + 4.0 * s, r.end.y - r.size.y * 0.27), cartiglio[1],
				HORIZONTAL_ALIGNMENT_LEFT, -1, int(cartiglio[2]), Color(0.15, 0.12, 0.1))

	func _gonfalone(sim: SimEngineV1, c: int, pos: Vector2, cima: float, k: float, capitale: bool) -> void:
		var scuro := Color(0.12, 0.1, 0.08)
		var oro := Color("#d4a72c")
		var stoffa := Color("#8a857a")  # ignoto
		if sim.visibile(mappa._fazione, c) > 0:
			var p := sim.proprietario[c]
			stoffa = sim.fazioni[p]["colore"] if p >= 0 else MapDualLayerV1.COLORE_INDIPENDENTE.lerp(sim.colori_macro[sim.macro[c]], 0.15)
		var w := 12.0 * k
		var h := 14.0 * k
		var punta := 3.5 * k
		draw_line(pos, Vector2(pos.x, cima - 2.0 * k), scuro, 1.6 * k)  # asta
		var telo := PackedVector2Array([
			Vector2(pos.x - w / 2, cima), Vector2(pos.x + w / 2, cima),
			Vector2(pos.x + w / 2, cima + h + punta), Vector2(pos.x + w / 4, cima + h),
			Vector2(pos.x, cima + h + punta), Vector2(pos.x - w / 4, cima + h),
			Vector2(pos.x - w / 2, cima + h + punta)])
		draw_colored_polygon(telo, stoffa)
		if capitale:  # capo dorato e stemma della fazione
			draw_rect(Rect2(pos.x - w / 2, cima, w, 3.0 * k), oro)
			var tex := MapDualLayerV1.stemma(sim.proprietario[c])
			if tex != null:
				var ws := w * 0.78
				draw_texture_rect(tex, Rect2(pos.x - ws / 2, cima + 3.6 * k, ws, ws * 72.0 / 64.0), false)
		var bordo := telo.duplicate()
		bordo.append(telo[0])
		draw_polyline(bordo, scuro, 1.0 * k)
		draw_line(Vector2(pos.x - w / 2 - 2.0 * k, cima), Vector2(pos.x + w / 2 + 2.0 * k, cima), scuro, 1.6 * k)  # traversa
		draw_circle(Vector2(pos.x - w / 2 - 2.0 * k, cima), 1.3 * k, oro)
		draw_circle(Vector2(pos.x + w / 2 + 2.0 * k, cima), 1.3 * k, oro)
		draw_circle(Vector2(pos.x, cima - 2.0 * k), 1.5 * k, oro)  # puntale

	func _etichetta(font: Font, pos: Vector2, testo: String, dim_base: int) -> void:
		var dim := maxi(6, int(dim_base * scala))
		var larghezza := font.get_string_size(testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim).x
		var p := pos - Vector2(larghezza / 2.0, 0)
		draw_string_outline(font, p, testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, maxi(2, int(4 * scala)), Color(1, 1, 1, 0.85))
		draw_string(font, p, testo, HORIZONTAL_ALIGNMENT_LEFT, -1, dim, Color(0.12, 0.1, 0.08))
