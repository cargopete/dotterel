extends SceneTree
## The interface on a high-density screen: it scales with the window, HUD text has an edge, a
## message waits behind a dialogue or the journal, and the world is not drawn any smaller.
##   godot --headless --fixed-fps 60 -s res://tests/ui.gd

## A maximized 14" MacBook window, in pixels.
const RETINA := Vector2i(3024, 1964)

var _failures := 0
var _main: Node3D
var _frame := 0


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 3000:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
		await process_frame


## How wide the world is drawn in the first view, in pixels.
func _drawn_width() -> float:
	var viewport := _main.split_screen.view(0).get_child(0) as SubViewport
	return viewport.size.x * viewport.scaling_3d_scale


func _run() -> void:
	root.size = RETINA
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_main.save_path = "user://ui_test.ron"
	await _frames(20)
	var hud: Hud = _main.hud

	_check(ProjectSettings.get_setting("display/window/size/mode.macos", 0) == Window.MODE_MAXIMIZED,
			"the window opens maximized on macOS")
	var scale := root.get_final_transform().get_scale().x
	_check(is_equal_approx(scale, RETINA.x / 1600.0), "the interface scales with the window (%.2f)" % scale)
	_check(absf(_drawn_width() - 1600.0) < 2.0, "the world is drawn 1600 wide (%.0f)" % _drawn_width())

	var labels := hud.find_children("*", "Label", true, false)
	_check(not labels.is_empty() and labels.all(func(l): return l.get_theme_constant("outline_size") >= 5),
			"every HUD label has an outline")

	for menu: Node in [_main.cook_menu, _main.rest_menu]:
		var panel: PanelContainer = menu.find_children("*", "PanelContainer", true, false)[0]
		var back := panel.get_theme_stylebox("panel") as StyleBoxFlat
		_check(back != null and back.bg_color.a > 0.9, "the %s panel is solid" % menu.get_script().get_global_name())

	_main.talk_to(_main.villagers[0])
	await _held(hud, "dialogue", _main.dialogue_panel.close)
	_main.journal_panel.open()
	await _held(hud, "journal", _main.journal_panel.close)

	if _failures > 0:
		printerr("%d failure(s)" % _failures)
	quit(1 if _failures else 0)


## With `panel` open, a message is hidden and keeps its time until `close`.
func _held(hud: Hud, panel: String, close: Callable) -> void:
	hud.flash("A message.")
	var before := hud._message_t
	await _frames(30)
	_check(hud._message.modulate.a == 0.0, "a message is hidden under the %s" % panel)
	_check(hud._message_t == before, "its time does not run under the %s" % panel)
	_check(hud._notice.modulate.a == 1.0, "the controller notice stays up under the %s" % panel)
	close.call()
	await _frames(30)
	_check(hud._message.visible and hud._message.modulate.a == 1.0 and hud._message_t < before,
			"it comes back and runs out after the %s closes" % panel)
