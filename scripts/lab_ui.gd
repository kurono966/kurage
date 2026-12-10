class_name LabUI
extends CanvasLayer
## 画面左端のミニマルな操作パネルと、右下のパフォーマンス表示。
## シミュレーション本体には触らず、シグナルで操作を伝えるだけにしている。

signal material_selected(id: int)
signal brush_size_changed(value: float)
signal speed_changed(value: float)
signal pause_toggled
signal reset_requested
signal tool_selected(id: int)
signal gravity_selected(dir: int)
signal wind_changed(value: float)

const TOOLS := [["物質", "Q"], ["爆発", "E"], ["風", "W"], ["いきもの", "C"], ["つかむ", "F"]]
## [ラベル, 重力の番号(FallingSandSim.gravity)]
const GRAVITY_BUTTONS := [["↓", 0], ["←", 3], ["↑", 1], ["→", 2]]

## UI は 1280×720 向けの寸法で書き、基準解像度 1920×1080 に合わせてこの倍率で拡大する
const UI_SCALE := 1.5

const PANEL_BG := Color(0.04, 0.05, 0.08, 0.78)
const TEXT_DIM := Color(0.62, 0.66, 0.76)
const TEXT := Color(0.88, 0.9, 0.96)

var panel: PanelContainer
var _material_buttons: Dictionary = {}  # id -> Button
var _brush_slider: HSlider
var _brush_value: Label
var _speed_slider: HSlider
var _speed_value: Label
var _pause_button: Button
var _tool_buttons: Array[Button] = []
var _gravity_buttons: Dictionary = {}  # 重力の番号 -> Button
var _wind_slider: HSlider
var _wind_value: Label
var _perf_label: Label
var _debug_visible: bool = false


func build(palette: Array[Dictionary], initial_material: int, brush: float, speed: float) -> void:
	panel = PanelContainer.new()
	panel.position = Vector2(10, 10) * UI_SCALE
	panel.add_theme_stylebox_override("panel", _box(PANEL_BG, 8, 10))
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", _s(6))
	panel.add_child(vb)

	vb.add_child(_label("PIXEL PHYSICS LAB", 11, TEXT_DIM))
	vb.add_child(_label("物質", 12, TEXT_DIM))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", _s(4))
	grid.add_theme_constant_override("v_separation", _s(4))
	vb.add_child(grid)
	var group := ButtonGroup.new()
	var key := 1
	for d in palette:
		var b := _material_button(d, group, key)
		grid.add_child(b)
		_material_buttons[d["id"]] = b
		key += 1
	select_material(initial_material)

	vb.add_child(_label("ツール", 12, TEXT_DIM))
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", _s(4))
	vb.add_child(tools)
	var tool_group := ButtonGroup.new()
	for i in TOOLS.size():
		var tb := _toggle_button("%s" % TOOLS[i][0], tool_group)
		tb.tooltip_text = "%s  [%s]" % [TOOLS[i][0], TOOLS[i][1]]
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := i
		tb.pressed.connect(func() -> void: tool_selected.emit(id))
		tools.add_child(tb)
		_tool_buttons.append(tb)
	_tool_buttons[0].set_pressed_no_signal(true)

	vb.add_child(HSeparator.new())
	var brush_row := _slider_row("ブラシ", 1.0, 40.0, 1.0, brush)
	_brush_slider = brush_row[0]
	_brush_value = brush_row[1]
	vb.add_child(brush_row[2])
	_brush_slider.value_changed.connect(func(v: float) -> void:
		_brush_value.text = str(int(v))
		brush_size_changed.emit(v))

	var speed_row := _slider_row("速度", 0.1, 3.0, 0.05, speed)
	_speed_slider = speed_row[0]
	_speed_value = speed_row[1]
	vb.add_child(speed_row[2])
	_speed_slider.value_changed.connect(func(v: float) -> void:
		_speed_value.text = "%.2fx" % v
		speed_changed.emit(v))
	_speed_value.text = "%.2fx" % speed

	var wind_row := _slider_row("風", -1.0, 1.0, 0.05, 0.0)
	_wind_slider = wind_row[0]
	_wind_value = wind_row[1]
	_wind_value.text = "0"
	vb.add_child(wind_row[2])
	_wind_slider.value_changed.connect(func(v: float) -> void:
		_wind_value.text = "%+.2f" % v if absf(v) > 0.001 else "0"
		wind_changed.emit(v))

	vb.add_child(_label("重力  [G]", 11, TEXT_DIM))
	var grav := HBoxContainer.new()
	grav.add_theme_constant_override("separation", _s(4))
	vb.add_child(grav)
	var grav_group := ButtonGroup.new()
	for g in GRAVITY_BUTTONS:
		var gb := _toggle_button(g[0], grav_group)
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var dir: int = g[1]
		gb.pressed.connect(func() -> void: gravity_selected.emit(dir))
		grav.add_child(gb)
		_gravity_buttons[dir] = gb
	_gravity_buttons[0].set_pressed_no_signal(true)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", _s(4))
	vb.add_child(buttons)
	_pause_button = _flat_button("一時停止")
	_pause_button.pressed.connect(func() -> void: pause_toggled.emit())
	buttons.add_child(_pause_button)
	var reset_button := _flat_button("リセット")
	reset_button.pressed.connect(func() -> void: reset_requested.emit())
	buttons.add_child(reset_button)

	var hint := _label("左:ツール  右:消去  中:吸引\nホイール:ブラシ  X:その場で爆発\nいきもの:左で置く 右で帰す  つかむ:ドラッグで投げる\nShift+ドラッグ:直線  Ctrl+ドラッグ:矩形\nSpace:停止  .:1コマ  R:リセット\nTab:UI非表示  F3:詳細  Esc:タイトル", 10, Color(TEXT_DIM, 0.7))
	vb.add_child(hint)

	_perf_label = _label("", 11, Color(TEXT_DIM, 0.55))
	_perf_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_perf_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_perf_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, _s(10))
	_perf_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_perf_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_perf_label)


func select_material(id: int) -> void:
	if _material_buttons.has(id):
		_material_buttons[id].set_pressed_no_signal(true)


func select_tool(id: int) -> void:
	if id >= 0 and id < _tool_buttons.size():
		_tool_buttons[id].button_pressed = true


func select_gravity(dir: int) -> void:
	if _gravity_buttons.has(dir):
		_gravity_buttons[dir].button_pressed = true


func set_wind(v: float) -> void:
	_wind_slider.value = v


func set_brush_size(v: float) -> void:
	_brush_slider.set_value_no_signal(v)
	_brush_value.text = str(int(v))


func set_paused(p: bool) -> void:
	_pause_button.text = "再開" if p else "一時停止"


func toggle_debug() -> void:
	_debug_visible = not _debug_visible


func toggle_panel() -> void:
	panel.visible = not panel.visible


func is_point_over_ui(pos: Vector2) -> bool:
	return panel.visible and panel.get_global_rect().has_point(pos)


func set_perf(fps: float, steps: int, cells: int, grid: Vector2i, counts: Dictionary) -> void:
	var text := "%d FPS · %d step/s · %s セル" % [fps, steps, _fmt(cells)]
	if _debug_visible:
		text += "\n格子 %d×%d (%s)" % [grid.x, grid.y, _fmt(grid.x * grid.y)]
		for label in counts:
			text += "\n%s %s" % [label, _fmt(counts[label])]
	_perf_label.text = text


# ---------------- helpers ----------------

func _material_button(d: Dictionary, group: ButtonGroup, key: int) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.text = d["label"]
	b.tooltip_text = "%s  [%s]" % [d["label"], str(key % 10)] if key <= 10 else d["label"]
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(66, 24) * UI_SCALE
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", _s(12))
	var c: Color = (d["color_a"] as Color).lerp(d["color_b"], 0.5)
	b.add_theme_stylebox_override("normal", _swatch_box(c, Color(1, 1, 1, 0.03)))
	b.add_theme_stylebox_override("hover", _swatch_box(c, Color(1, 1, 1, 0.08)))
	b.add_theme_stylebox_override("pressed", _swatch_box(c, Color(c, 0.28)))
	b.add_theme_stylebox_override("hover_pressed", _swatch_box(c, Color(c, 0.34)))
	b.add_theme_color_override("font_color", TEXT_DIM)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	var id: int = d["id"]
	b.pressed.connect(func() -> void: material_selected.emit(id))
	return b


func _swatch_box(swatch: Color, bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = swatch
	s.border_width_left = _s(4)
	s.corner_radius_top_left = 3
	s.corner_radius_bottom_left = 3
	s.corner_radius_top_right = 3
	s.corner_radius_bottom_right = 3
	s.content_margin_left = 9 * UI_SCALE
	s.content_margin_right = 4 * UI_SCALE
	s.content_margin_top = 2 * UI_SCALE
	s.content_margin_bottom = 2 * UI_SCALE
	return s


func _box(bg: Color, radius: int, margin: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(_s(radius))
	s.set_content_margin_all(margin * UI_SCALE)
	s.border_color = Color(1, 1, 1, 0.06)
	s.set_border_width_all(1)
	return s


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", _s(size))
	l.add_theme_color_override("font_color", color)
	return l


func _toggle_button(text: String, group: ButtonGroup) -> Button:
	var b := _flat_button(text)
	b.toggle_mode = true
	b.button_group = group
	b.add_theme_stylebox_override("pressed", _box(Color(0.45, 0.7, 1.0, 0.28), 4, 4))
	b.add_theme_stylebox_override("hover_pressed", _box(Color(0.45, 0.7, 1.0, 0.34), 4, 4))
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	return b


func _flat_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", _s(12))
	b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.05), 4, 4))
	b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.1), 4, 4))
	b.add_theme_stylebox_override("pressed", _box(Color(1, 1, 1, 0.16), 4, 4))
	b.add_theme_color_override("font_color", TEXT_DIM)
	b.add_theme_color_override("font_hover_color", TEXT)
	return b


## [スライダー, 値ラベル, 行コンテナ]
func _slider_row(title: String, min_v: float, max_v: float, step: float, value: float) -> Array:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", _s(0))
	var head := HBoxContainer.new()
	var t := _label(title, 11, TEXT_DIM)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var v := _label(str(int(value)), 11, TEXT)
	head.add_child(v)
	row.add_child(head)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(136, 16) * UI_SCALE
	row.add_child(s)
	return [s, v, row]


static func _s(v: float) -> int:
	return roundi(v * UI_SCALE)


static func _fmt(n: int) -> String:
	if n >= 1000:
		return "%.1fk" % (n / 1000.0)
	return str(n)
