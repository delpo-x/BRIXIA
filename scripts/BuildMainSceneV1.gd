class_name BuildMainSceneV1
extends Node
## Radice di scenes/Main.tscn: costruisce l'albero dei nodi a runtime.
## Tenere la scena in codice evita file .tscn da mantenere a mano e conflitti di merge.
##
##   Main (BuildMainSceneV1)
##   ├── Mappa       MapDualLayerV1   (Node2D: poligoni, esagoni, unità)
##   ├── Camera      MapCameraV1      (Camera2D: pan, zoom, tocco)
##   ├── HUD         AdaptiveHudV1    (CanvasLayer: interfaccia adattiva)
##   └── Controller  GameControllerV1 (Node: collega tutto a SimEngineV1 + AiMilitaryDiplomacyV1)


func _ready() -> void:
	var mappa := MapDualLayerV1.new()
	mappa.name = "Mappa"
	add_child(mappa)
	var camera := MapCameraV1.new()
	camera.name = "Camera"
	add_child(camera)
	var hud := AdaptiveHudV1.new()
	hud.name = "HUD"
	add_child(hud)
	var controller := GameControllerV1.new()
	controller.name = "Controller"
	controller.mappa = mappa
	controller.camera = camera
	controller.hud = hud
	add_child(controller)
