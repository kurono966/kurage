extends Node2D
## PIXEL PHYSICS LAB のルート。シミュレーション・表示・入力・UI をつなぐだけの薄い層。

## 1セルの大きさ(基準解像度 1920×1080 でのピクセル数)。フルHDでは 480×270 セルがちょうど 4×4 px で並ぶ
const CELL_SCALE := 4
const Shockwave := preload("res://scripts/shockwave.gd")
const BrushCursor := preload("res://scripts/brush_cursor.gd")

## 左ボタンのツール
enum Tool { MATERIAL, EXPLODE, WIND, CREATURE, GRAB }
## 重力の向き(FallingSandSim.gravity)を G キーで回す順番:下 → 左 → 上 → 右
const GRAVITY_CYCLE := [0, 3, 1, 2]

@onready var display: TextureRect = $Display
@onready var brush_cursor: Node2D = $BrushCursor
@onready var ui: LabUI = $UI

var sim: FallingSandSim
var creatures: CreatureWorld
var tool: int = Tool.MATERIAL
var _painting: bool = false
var _erasing: bool = false
var _sucking: bool = false
var _counts: PackedInt32Array = PackedInt32Array()

## 直線・矩形のドラッグ中の始点(セル座標)。null ならドラッグしていない
var _shape_anchor: Variant = null
var _shape_rect: bool = false
var _shape_erase: bool = false

var _shake: float = 0.0
var _explode_cooldown: float = 0.0
var _mouse_prev: Vector2 = Vector2.ZERO
var _mouse_vel: Vector2 = Vector2.ZERO


func _ready() -> void:
	UiStyle.apply(self)
	var view := get_viewport_rect().size
	sim = FallingSandSim.new()
	sim.width = ceili(view.x / CELL_SCALE)
	sim.height = ceili(view.y / CELL_SCALE)
	sim.brush_material = MaterialDB.id_of("sand")
	add_child(sim)
	sim.stats_updated.connect(func(c: PackedInt32Array) -> void: _counts = c)

	display.texture = sim.texture
	display.size = Vector2(sim.width, sim.height) * CELL_SCALE
	display.position = Vector2.ZERO

	creatures = CreatureWorld.new()
	add_child(creatures)
	var readout := TempReadout.new()
	add_child(readout)
	readout.setup(sim, ui.is_point_over_ui)
	creatures.setup(sim, CELL_SCALE)
	_build_aquarium()

	ui.build(MaterialDB.palette(), sim.brush_material, sim.brush_radius, sim.speed)
	ui.material_selected.connect(func(id: int) -> void:
		sim.brush_material = id
		_set_tool(Tool.MATERIAL))
	ui.brush_size_changed.connect(func(v: float) -> void: sim.brush_radius = v)
	ui.speed_changed.connect(func(v: float) -> void: sim.speed = v)
	ui.pause_toggled.connect(_toggle_pause)
	ui.reset_requested.connect(_reset)
	ui.tool_selected.connect(_set_tool)
	ui.gravity_selected.connect(func(d: int) -> void: sim.gravity = d)
	ui.wind_changed.connect(func(v: float) -> void: sim.wind = Vector2(v, 0.0))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_on_button(mb, false)
			MOUSE_BUTTON_RIGHT:
				_on_button(mb, true)
			MOUSE_BUTTON_MIDDLE:
				_sucking = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_set_brush(sim.brush_radius + 1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_set_brush(sim.brush_radius - 1.0)
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		match key:
			KEY_ESCAPE:
				get_tree().change_scene_to_file("res://scenes/title.tscn")
			KEY_SPACE:
				_toggle_pause()
			KEY_PERIOD:
				sim.step_once()
			KEY_R:
				_reset()
			KEY_TAB:
				ui.toggle_panel()
			KEY_F3:
				ui.toggle_debug()
				creatures.debug_visible = not creatures.debug_visible
			KEY_F11:
				var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
			KEY_Q:
				_set_tool(Tool.MATERIAL)
			KEY_E:
				_set_tool(Tool.EXPLODE)
			KEY_W:
				_set_tool(Tool.WIND)
			KEY_C:
				_set_tool(Tool.CREATURE)
			KEY_F:
				_set_tool(Tool.GRAB)
			KEY_X:
				explode_at(_mouse_cell())
			KEY_G:
				var i := GRAVITY_CYCLE.find(sim.gravity)
				sim.gravity = GRAVITY_CYCLE[(i + 1) % GRAVITY_CYCLE.size()]
				ui.select_gravity(sim.gravity)
			_:
				if key >= KEY_0 and key <= KEY_9:
					var n := 10 if key == KEY_0 else key - KEY_0
					var pal := MaterialDB.palette()
					if n <= pal.size():
						sim.brush_material = pal[n - 1]["id"]
						ui.select_material(sim.brush_material)
						_set_tool(Tool.MATERIAL)


## 左右ボタン。Shift で直線、Ctrl で矩形(物質ツールと消去のとき)
func _on_button(mb: InputEventMouseButton, erase: bool) -> void:
	# いきもの:左で置く、右で帰す / つかむ:左でつかんで離すと投げる
	if tool == Tool.CREATURE:
		if mb.pressed:
			if erase:
				var c := creatures.creature_at(_mouse_cell(), 4.0)
				if c != null:
					creatures.remove(c)
			else:
				creatures.spawn(_mouse_cell())
		return
	if tool == Tool.GRAB and not erase:
		if mb.pressed:
			creatures.grab(creatures.creature_at(_mouse_cell(), 4.0))
		else:
			creatures.release()
		return
	var shape_ok := erase or tool == Tool.MATERIAL
	if mb.pressed and shape_ok and (mb.shift_pressed or mb.ctrl_pressed):
		_shape_anchor = _mouse_cell()
		_shape_rect = mb.ctrl_pressed
		_shape_erase = erase
		return
	if not mb.pressed and _shape_anchor != null and _shape_erase == erase:
		_commit_shape()
		return
	if erase:
		_erasing = mb.pressed
	else:
		_painting = mb.pressed
		if mb.pressed and tool == Tool.EXPLODE:
			explode_at(_mouse_cell())


func _commit_shape() -> void:
	var from: Vector2 = _shape_anchor
	var mode := FallingSandSim.BRUSH_ERASE if _shape_erase else FallingSandSim.BRUSH_PAINT
	var shape := FallingSandSim.SHAPE_RECT if _shape_rect else FallingSandSim.SHAPE_ROUND
	sim.stamp(mode, shape, from, _mouse_cell(), sim.brush_radius, sim.brush_material)
	_shape_anchor = null


## 爆発:物質を吹き飛ばし、衝撃波を描いて画面を揺らす
func explode_at(cell: Vector2) -> void:
	var r := maxf(sim.brush_radius * 1.5, 6.0)
	sim.explode(cell, r, 140.0 + r * 4.0)
	creatures.blast(cell, r, 150.0 + r * 3.0)
	var wave := Shockwave.new()
	wave.radius = r * 1.6 * CELL_SCALE
	wave.position = display.position + cell * CELL_SCALE
	add_child(wave)
	_shake = minf(_shake + 0.4 + r / 40.0, 1.2)
	_explode_cooldown = 0.22


func _process(delta: float) -> void:
	var mouse := get_global_mouse_position()
	var cell := _mouse_cell()
	# ボタンを UI の上で離した場合などに押しっぱなしにならないようにする
	_painting = _painting and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	_erasing = _erasing and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	_sucking = _sucking and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if _shape_anchor != null:
		var held := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT if _shape_erase else MOUSE_BUTTON_LEFT)
		if not held:
			_commit_shape()

	# マウスの速さ(セル/秒)を滑らかにしたもの。風ブラシの向きに使う
	if delta > 0.0:
		_mouse_vel = _mouse_vel.lerp((cell - _mouse_prev) / delta, minf(delta * 12.0, 1.0))
	_mouse_prev = cell

	var mode := FallingSandSim.BRUSH_NONE
	if _erasing:
		mode = FallingSandSim.BRUSH_ERASE
	elif _painting and tool == Tool.MATERIAL:
		mode = FallingSandSim.BRUSH_PAINT
	sim.brush_pos = cell
	sim.brush_mode = mode

	# 爆発ツールは押しっぱなしで連続して爆発する
	_explode_cooldown -= delta
	if _painting and tool == Tool.EXPLODE and _explode_cooldown <= 0.0:
		explode_at(cell)

	sim.tool_pos = cell
	sim.tool_radius = sim.brush_radius * 2.0 + 8.0
	if _sucking:
		sim.tool_mode = FallingSandSim.FX_SUCTION
		sim.tool_dir = Vector2(1.0, 0.0)
	elif _painting and tool == Tool.WIND:
		sim.tool_mode = FallingSandSim.FX_WIND
		var v := _mouse_vel / 60.0
		sim.tool_dir = v.limit_length(1.0) if v.length() > 0.05 else sim.tool_dir * 0.9
	else:
		sim.tool_mode = FallingSandSim.FX_NONE

	creatures.set_grab_target(cell)
	creatures.hovered = creatures.creature_at(cell, 4.0) if tool == Tool.GRAB or tool == Tool.CREATURE else null

	_update_shake(delta)
	_update_cursor(mouse)
	_update_perf()


func _update_shake(delta: float) -> void:
	_shake = maxf(_shake - delta * 2.5, 0.0)
	var mat := display.material as ShaderMaterial
	if mat == null:
		return
	var off := Vector2.ZERO
	if _shake > 0.0:
		var a := _shake * _shake * 0.012
		off = Vector2(randf_range(-a, a), randf_range(-a, a) * 1.6)
	mat.set_shader_parameter("shake", off)


func _update_cursor(mouse: Vector2) -> void:
	var cur := brush_cursor as BrushCursor
	cur.visible = not ui.is_point_over_ui(mouse)
	cur.position = mouse
	cur.erase = _erasing or (_shape_anchor != null and _shape_erase)
	if _sucking:
		cur.kind = BrushCursor.Kind.SUCTION
		cur.radius = sim.tool_radius * CELL_SCALE
	else:
		cur.kind = [BrushCursor.Kind.BRUSH, BrushCursor.Kind.EXPLODE, BrushCursor.Kind.WIND, BrushCursor.Kind.BRUSH, BrushCursor.Kind.BRUSH][tool]
		cur.radius = sim.brush_radius * CELL_SCALE
		if tool == Tool.CREATURE or tool == Tool.GRAB:
			cur.radius = 1.5 * CELL_SCALE
		if tool == Tool.EXPLODE:
			cur.radius = maxf(sim.brush_radius * 1.5, 6.0) * CELL_SCALE
		elif tool == Tool.WIND:
			cur.radius = sim.tool_radius * CELL_SCALE
	cur.wind_dir = sim.tool_dir * 40.0 if _painting and tool == Tool.WIND else Vector2.ZERO
	cur.anchor = null
	if _shape_anchor != null:
		var a: Vector2 = _shape_anchor
		cur.anchor = display.position + (a + Vector2(0.5, 0.5)) * CELL_SCALE - mouse
		cur.rect_mode = _shape_rect
		cur.radius = sim.brush_radius * CELL_SCALE
	cur.queue_redraw()


func _reset() -> void:
	sim.reset()
	creatures.clear()
	_build_aquarium()


## はじめの水そう:石の器に水を張り、くらげちゃんを3匹
func _build_aquarium() -> void:
	var w := float(sim.width)
	var h := float(sim.height)
	var wall := MaterialDB.id_of("wall")
	var water := MaterialDB.id_of("water")
	var l := w * 0.30
	var r := w * 0.70
	var top := h * 0.45
	var bottom := h - 6.0
	var R := FallingSandSim.SHAPE_RECT
	sim.stamp(FallingSandSim.BRUSH_PAINT, R, Vector2(l - 3, top), Vector2(l, bottom), 1.0, wall)
	sim.stamp(FallingSandSim.BRUSH_PAINT, R, Vector2(r, top), Vector2(r + 3, bottom), 1.0, wall)
	sim.stamp(FallingSandSim.BRUSH_PAINT, R, Vector2(l - 3, bottom - 3), Vector2(r + 3, bottom), 1.0, wall)
	sim.stamp(FallingSandSim.BRUSH_PAINT, R, Vector2(l + 1, top + 12), Vector2(r - 1, bottom - 4), 1.0, water)
	for i in 3:
		creatures.spawn(Vector2(lerpf(l + 20, r - 20, i / 2.0), lerpf(top + 30, bottom - 20, 0.5)))


func _mouse_cell() -> Vector2:
	return (get_global_mouse_position() - display.position) / CELL_SCALE


func _set_tool(t: int) -> void:
	tool = t
	ui.select_tool(t)


func _set_brush(r: float) -> void:
	sim.brush_radius = clampf(r, 1.0, 40.0)
	ui.set_brush_size(sim.brush_radius)


func _toggle_pause() -> void:
	sim.paused = not sim.paused
	ui.set_paused(sim.paused)


func _update_perf() -> void:
	var total := 0
	var by_name := {}
	var defs := MaterialDB.all()
	for i in mini(_counts.size(), defs.size()):
		if i == 0 or _counts[i] == 0:
			continue
		total += _counts[i]
		by_name[defs[i]["label"]] = _counts[i]
	ui.set_perf(Engine.get_frames_per_second(), sim.steps_last_second, total, Vector2i(sim.width, sim.height), by_name)
