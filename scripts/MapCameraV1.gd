class_name MapCameraV1
extends Camera2D
## Camera della mappa: pan, zoom (rotellina, pinch, gesti trackpad, tastiera) e tocco.
##
## Un solo percorso d'ingresso: con emulate_touch_from_mouse=true il mouse genera eventi touch,
## quindi trascinamento e tocco funzionano uguali su PC, tablet e smartphone.
## Un tocco senza trascinamento emette `tocco` con la posizione nel mondo.

signal tocco(pos_mondo: Vector2)
signal zoom_cambiato(livello_zoom: float)
signal tastiera(attiva: bool)  # true quando si usa la tastiera sulla mappa (mostra il mirino)

const ZOOM_MIN := 0.12
const ZOOM_MAX := 4.0
const SOGLIA_TRASCINAMENTO := 12.0
const PASSO_TASTIERA := 80.0

## Ritorna true se il punto (coordinate viewport) è sopra l'interfaccia: lì la mappa ignora l'input.
var filtro_interfaccia: Callable = Callable()
var limiti_mondo: Rect2 = Rect2(-1e6, -1e6, 2e6, 2e6)

var _tocchi: Dictionary = {}          # indice -> posizione
var _spostamento: float = 0.0
var _distanza_pinch: float = 0.0


func _ready() -> void:
	make_current()


func adatta_a(rett: Rect2) -> void:
	limiti_mondo = rett.grow(rett.size.length() * 0.1)
	var vista := get_viewport_rect().size
	var z := minf(vista.x / maxf(rett.size.x, 1.0), vista.y / maxf(rett.size.y, 1.0)) * 0.95
	_imposta_zoom(z)
	position = rett.get_center()


func centra_su(pos_mondo: Vector2) -> void:
	position = pos_mondo
	_limita()


func schermo_a_mondo(p: Vector2) -> Vector2:
	return position + (p - get_viewport_rect().size * 0.5) / zoom.x


func _sopra_interfaccia(p: Vector2) -> bool:
	return filtro_interfaccia.is_valid() and bool(filtro_interfaccia.call(p))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			if _sopra_interfaccia(t.position):
				return
			tastiera.emit(false)
			_tocchi[t.index] = t.position
			if _tocchi.size() == 1:
				_spostamento = 0.0
			elif _tocchi.size() == 2:
				_distanza_pinch = _distanza_tocchi()
		elif _tocchi.has(t.index):
			_tocchi.erase(t.index)
			if _tocchi.is_empty() and _spostamento < SOGLIA_TRASCINAMENTO:
				tocco.emit(schermo_a_mondo(t.position))
			_spostamento = SOGLIA_TRASCINAMENTO  # dopo un pinch il dito rimasto non vale come tocco
			if _tocchi.is_empty():
				_spostamento = 0.0
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if not _tocchi.has(d.index):
			return
		_tocchi[d.index] = d.position
		if _tocchi.size() == 1:
			_spostamento += d.relative.length()
			if _spostamento >= SOGLIA_TRASCINAMENTO:
				position -= d.relative / zoom.x
				_limita()
		elif _tocchi.size() == 2:
			_spostamento = SOGLIA_TRASCINAMENTO
			var dist := _distanza_tocchi()
			if _distanza_pinch > 0.0:
				_zoom_verso(_centro_tocchi(), zoom.x * dist / _distanza_pinch)
			_distanza_pinch = dist
	elif event is InputEventMouseButton:
		var m := event as InputEventMouseButton
		if not m.pressed or _sopra_interfaccia(m.position):
			return
		if m.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_verso(m.position, zoom.x * 1.15)
		elif m.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_verso(m.position, zoom.x / 1.15)
	elif event is InputEventMagnifyGesture:
		var g := event as InputEventMagnifyGesture
		_zoom_verso(g.position, zoom.x * g.factor)
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		position += pg.delta * 20.0 / zoom.x
		_limita()
	elif event is InputEventKey and event.is_pressed():
		var k := event as InputEventKey
		var passo := PASSO_TASTIERA / zoom.x
		match k.keycode:
			KEY_LEFT, KEY_A:
				position.x -= passo
			KEY_RIGHT, KEY_D:
				position.x += passo
			KEY_UP, KEY_W:
				position.y -= passo
			KEY_DOWN, KEY_S:
				position.y += passo
			KEY_EQUAL, KEY_KP_ADD:
				_zoom_verso(get_viewport_rect().size * 0.5, zoom.x * 1.2)
			KEY_MINUS, KEY_KP_SUBTRACT:
				_zoom_verso(get_viewport_rect().size * 0.5, zoom.x / 1.2)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				# selezione senza puntatore: vale il punto sotto il mirino (centro dello schermo)
				tastiera.emit(true)
				get_viewport().set_input_as_handled()
				tocco.emit(position)
				return
			_:
				return
		tastiera.emit(true)
		get_viewport().set_input_as_handled()
		_limita()


func _distanza_tocchi() -> float:
	var p: Array = _tocchi.values()
	return (p[0] as Vector2).distance_to(p[1] as Vector2) if p.size() >= 2 else 0.0


func _centro_tocchi() -> Vector2:
	var p: Array = _tocchi.values()
	return ((p[0] as Vector2) + (p[1] as Vector2)) * 0.5 if p.size() >= 2 else get_viewport_rect().size * 0.5


## Zoom mantenendo fermo il punto dello schermo sotto il cursore o tra le dita.
func _zoom_verso(punto_schermo: Vector2, nuovo: float) -> void:
	var prima := schermo_a_mondo(punto_schermo)
	_imposta_zoom(nuovo)
	position += prima - schermo_a_mondo(punto_schermo)
	_limita()


func _imposta_zoom(z: float) -> void:
	z = clampf(z, ZOOM_MIN, ZOOM_MAX)
	zoom = Vector2(z, z)
	zoom_cambiato.emit(z)


func _limita() -> void:
	position = position.clamp(limiti_mondo.position, limiti_mondo.end)
