extends Node2D
## タイトル画面。背景ではシミュレーターがランダムに物理現象を起こし続け、
## 下の水たまりで くらげちゃんたちが暮らしている(爆発や電気にちゃんと反応する)。
## ゲーム(くらげちゃん通せんぼ)は作り直し中のため、いまはラボだけをえらべる。

const Shockwave := preload("res://scripts/shockwave.gd")
const CELL := SimView.CELL_SCALE
## 画面がこの割合まで埋まったら(または一定時間で)入れ替える
const FILL_LIMIT := 0.45
const CYCLE_TIME := 55.0

@onready var display: TextureRect = $Display
@onready var jellies_root: Node2D = $Jellies
var creatures: CreatureWorld

var sim: FallingSandSim
var rng := RandomNumberGenerator.new()
var _event_timer: float = 1.0
var _pours: Array[Dictionary] = []
var _cycle: float = 0.0
var _filled: float = 0.0
var _wind_timer: float = 0.0
var _gravity_timer: float = 0.0
var _fade: ColorRect
var _title: Label
var _halo: TextureRect
var _halo2: TextureRect
var _menu: VBoxContainer
var _resetting: bool = false
var _t: float = 0.0
var _sfx: Sfx


func _ready() -> void:
	UiStyle.apply(self)
	_sfx = Sfx.new()
	add_child(_sfx)
	rng.randomize()
	sim = SimView.create(self, display)
	move_child(sim, 0)
	sim.stats_updated.connect(func(c: PackedInt32Array) -> void:
		var total := 0
		for i in range(1, c.size()):
			total += c[i]
		_filled = total / float(sim.width * sim.height))
	creatures = CreatureWorld.new()
	jellies_root.add_child(creatures)
	creatures.setup(sim, CELL)
	_build_scene()
	_build_ui()


## 背景:床、下に横長の水たまり(くらげちゃんの住みか)、上のほうに足場をいくつか
func _build_scene() -> void:
	var w := float(sim.width)
	var h := float(sim.height)
	var wall := MaterialDB.id_of("wall")
	var R := FallingSandSim.SHAPE_RECT
	var P := FallingSandSim.BRUSH_PAINT
	sim.stamp(P, R, Vector2(0, h - 3), Vector2(w, h), 1, wall)
	var l := w * 0.12
	var r := w * 0.88
	var top := h * 0.80
	sim.stamp(P, R, Vector2(l - 2, top), Vector2(l, h), 1, wall)
	sim.stamp(P, R, Vector2(r, top), Vector2(r + 2, h), 1, wall)
	sim.stamp(P, R, Vector2(l + 1, top + 5), Vector2(r - 1, h - 4), 1, MaterialDB.id_of("water"))
	for i in 4:
		var cx := rng.randf_range(w * 0.1, w * 0.9)
		var cy := rng.randf_range(h * 0.18, h * 0.40)
		var len := rng.randf_range(30, 70)
		var tilt := rng.randf_range(-10, 10)
		sim.stamp(P, FallingSandSim.SHAPE_ROUND, Vector2(cx - len / 2, cy - tilt), Vector2(cx + len / 2, cy + tilt), 2, wall)
	creatures.clear()
	for i in 4:
		creatures.spawn(Vector2(lerpf(l + 25, r - 25, i / 3.0), lerpf(top + 10, h - 12, 0.5)))


func _build_ui() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 5
	add_child(ui)

	# 文字が読みやすいように、中央をうっすら暗くする
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.03, 0.35)
	shade.position = Vector2(0, 250)
	shade.size = Vector2(1920, 560)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(shade)

	var vb := VBoxContainer.new()
	vb.position = Vector2(0, 280)
	vb.custom_minimum_size = Vector2(1920, 0)
	vb.add_theme_constant_override("separation", 10)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	ui.add_child(vb)
	_menu = vb

	# タイトルの うしろで ぼんやり光る
	_halo = UiStyle.glow(Vector2(1500, 520), Color(0.85, 0.3, 0.8, 0.28))
	_halo.position = Vector2(210, 150)
	ui.add_child(_halo)
	ui.move_child(_halo, 1)
	_halo2 = UiStyle.glow(Vector2(900, 300), Color(0.3, 0.7, 1.0, 0.18))
	_halo2.position = Vector2(510, 260)
	ui.add_child(_halo2)
	ui.move_child(_halo2, 2)

	_title = _label("PIXEL PHYSICS LAB", 112, Color(1, 1, 1))
	_title.add_theme_font_override("font", UiStyle.font(800))
	_title.add_theme_constant_override("outline_size", 18)
	_title.add_theme_color_override("font_outline_color", Color(0.1, 0.02, 0.14, 0.9))
	UiStyle.gradient_text(_title, Color(1.0, 0.45, 0.85), Color(0.5, 0.85, 1.0))
	vb.add_child(_title)
	var line_box := CenterContainer.new()
	var line := UiStyle.shine_line(720, 2)
	line.custom_minimum_size = Vector2(720, 2)
	line_box.add_child(line)
	vb.add_child(line_box)
	var sub := _label("く ら げ ち ゃ ん と ふ し ぎ な 物 理", 26, Color(0.75, 0.88, 1.1))
	vb.add_child(sub)
	var lead := _label("砂・水・火・電気・爆発で、いきものたちに ちょっかいを出して遊ぼう", 22, Color(0.85, 0.85, 0.95, 0.85))
	vb.add_child(lead)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 30)
	vb.add_child(spacer)

	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 14)
	var center := CenterContainer.new()
	center.add_child(buttons)
	vb.add_child(center)
	# 旧ゲーム(scenes/game.tscn「くらげちゃん通せんぼ」)は保留中のため、メニューからは外している
	var FarmSave := preload("res://scripts/farm/farm_save.gd")
	var last: String = FarmSave.latest()
	if last != "":
		var h: Dictionary = FarmSave.read_header(last)
		buttons.add_child(_menu_button("くらげ牧場 つづきから", "%s から(%d日目・くらげ %d匹)" % [FarmSave.slot_name(last), int(h.get("day", 1)), int(h.get("pop", 0))], true,
				func() -> void:
					FarmSave.load_on_start = last
					_go("res://scenes/farm.tscn")))
	buttons.add_child(_menu_button("くらげ牧場" if last == "" else "くらげ牧場 はじめから", "インクで環境をととのえて、くらげを育てて増やそう", last == "",
			func() -> void: _go("res://scenes/farm.tscn")))
	buttons.add_child(_menu_button("ラボモード", "物質といきものを置いて、自由に物理で遊ぶ", false,
			func() -> void: _go("res://scenes/lab.tscn")))
	buttons.add_child(_menu_button("おわる", "", false, func() -> void: get_tree().quit()))
	var vol_panel := PanelContainer.new()
	vol_panel.add_theme_stylebox_override("panel", _box(Color(0.02, 0.02, 0.05, 0.8)))
	vol_panel.add_child(Sfx.volume_slider(_sfx, 22, 300))
	buttons.add_child(vol_panel)

	var foot := _label("F11:フルスクリーン", 16, Color(1, 1, 1, 0.35))
	foot.position = Vector2(24, 1040)
	ui.add_child(foot)
	var best := KurageFarm.load_best()
	if best.x > 0:
		var rec := _label("牧場の記録  %d日 / いちばん多いとき %d匹" % [best.x, best.y], 20, Color(1.3, 1.1, 0.7))
		rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rec.position = Vector2(1920 - 24 - 600, 20)
		rec.custom_minimum_size = Vector2(600, 0)
		ui.add_child(rec)

	_fade = ColorRect.new()
	_fade.color = Color(0.01, 0.01, 0.025, 0.0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_fade)


func _menu_button(text: String, desc: String, primary: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text if desc == "" else "%s\n%s" % [text, desc]
	b.custom_minimum_size = Vector2(560, 92 if desc != "" else 60)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 30 if primary else 26)
	UiStyle.style_button(b, UiStyle.ACCENT, 16, 12)
	if primary:
		var n := UiStyle.box(Color(UiStyle.ACCENT, 0.24), 16, 12, Color(UiStyle.ACCENT, 0.6))
		n.shadow_color = Color(UiStyle.ACCENT, 0.22)
		n.shadow_size = 12
		b.add_theme_stylebox_override("normal", n)
	b.add_theme_color_override("font_color", Color(0.95, 0.95, 1.0))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		_sfx.play("click")
		cb.call())
	return b


func _box(bg: Color) -> StyleBoxFlat:
	return UiStyle.box(bg, 14, 12)


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _go(path: String) -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.35)
	tw.tween_callback(func() -> void: get_tree().change_scene_to_file(path))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_F11:
			var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)


# ---------------- 背景の演出 ----------------

func _process(delta: float) -> void:
	_t += delta
	if _menu != null:
		_menu.position.y = 280.0 + sin(_t * 1.3) * 5.0
	if _halo != null:
		_halo.modulate.a = 0.8 + 0.2 * sin(_t * 0.9)
		_halo2.modulate.a = 0.75 + 0.25 * sin(_t * 1.3 + 1.0)
	if _resetting:
		return
	_cycle += delta
	if _cycle > CYCLE_TIME or _filled > FILL_LIMIT:
		_refresh_scene()
		return

	_event_timer -= delta
	if _event_timer <= 0.0:
		_event_timer = rng.randf_range(0.8, 2.2)
		_random_event()

	# 注いでいるもの
	for i in range(_pours.size() - 1, -1, -1):
		var p := _pours[i]
		p["time"] -= delta
		p["x"] += p["drift"] * delta
		var pos := Vector2(p["x"], p["y"])
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, pos, pos, p["r"], p["mat"], 0)
		if p["time"] <= 0.0:
			_pours.remove_at(i)

	if _wind_timer > 0.0:
		_wind_timer -= delta
		if _wind_timer <= 0.0:
			sim.wind = Vector2.ZERO
	if _gravity_timer > 0.0:
		_gravity_timer -= delta
		if _gravity_timer <= 0.0:
			sim.gravity = 0


func _random_event() -> void:
	var w := float(sim.width)
	var h := float(sim.height)
	var r := rng.randf()
	if r < 0.42:
		var mats := ["sand", "sand", "water", "water", "oil", "stone", "lava"]
		var m: String = mats[rng.randi_range(0, mats.size() - 1)]
		_pours.append({ "mat": MaterialDB.id_of(m), "x": rng.randf_range(w * 0.08, w * 0.92), "y": 8.0,
				"r": rng.randf_range(2.5, 4.5), "drift": rng.randf_range(-25, 25),
				"time": rng.randf_range(1.2, 2.6) if m != "lava" else 1.0 })
	elif r < 0.55:
		# 爆発
		var c := Vector2(rng.randf_range(w * 0.1, w * 0.9), rng.randf_range(h * 0.5, h * 0.9))
		var rad := rng.randf_range(8, 14)
		sim.explode(c, rad, 160 + rad * 4)
		var wave := Shockwave.new()
		wave.radius = rad * 1.6 * CELL
		wave.position = c * CELL
		add_child(wave)
		creatures.blast(c, rad, 150 + rad * 3)
	elif r < 0.65:
		# 火をつける
		var c := Vector2(rng.randf_range(w * 0.1, w * 0.9), rng.randf_range(h * 0.55, h * 0.95))
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, c, c, 4, MaterialDB.id_of("fire"), 0)
	elif r < 0.73:
		# 電気
		var c := Vector2(rng.randf_range(w * 0.1, w * 0.9), rng.randf_range(h * 0.6, h * 0.95))
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, c, c, 6, MaterialDB.id_of("spark"), 0)
	elif r < 0.8:
		# 結晶と木の板
		var c := Vector2(rng.randf_range(w * 0.15, w * 0.85), rng.randf_range(h * 0.3, h * 0.7))
		if rng.randf() < 0.5:
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, c, c, rng.randf_range(3, 6), MaterialDB.id_of("crystal"))
		else:
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, c, c + Vector2(rng.randf_range(20, 50), 3), 1, MaterialDB.id_of("wood"))
	elif r < 0.9:
		sim.wind = Vector2(rng.randf_range(0.3, 0.6) * (1.0 if rng.randf() < 0.5 else -1.0), 0)
		_wind_timer = rng.randf_range(2.0, 4.0)
	elif r < 0.95:
		sim.gravity = 1
		_gravity_timer = rng.randf_range(2.5, 4.0)
	else:
		# 氷と金属のかたまり
		var c := Vector2(rng.randf_range(w * 0.15, w * 0.85), rng.randf_range(h * 0.3, h * 0.6))
		var m := "ice" if rng.randf() < 0.5 else "metal"
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, c, c + Vector2(rng.randf_range(10, 25), rng.randf_range(6, 12)), 1, MaterialDB.id_of(m))


## 画面が埋まったら、暗転して作り直す
func _refresh_scene() -> void:
	_resetting = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.8)
	tw.tween_callback(func() -> void:
		_pours.clear()
		sim.reset()
		sim.wind = Vector2.ZERO
		sim.gravity = 0
		_build_scene()
		_cycle = 0.0
		_filled = 0.0)
	tw.tween_interval(0.3)
	tw.tween_property(_fade, "color:a", 0.0, 0.8)
	tw.tween_callback(func() -> void: _resetting = false)
