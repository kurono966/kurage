class_name FarmHUD
extends CanvasLayer
## くらげ牧場の画面表示。上の帯:[日・くらげの数・天気] [物質と道具] [インク]、
## その下に出来事の予報バナー、ポーズ・おしまいの画面。
## 寸法は基準解像度 1920×1080 のピクセル。操作はシグナルで KurageFarm に伝えるだけ。

signal material_selected(name: String)
signal tool_selected(id: int)
signal resume_requested
signal retry_requested
signal title_requested

const PANEL_BG := Color(0.04, 0.05, 0.08, 0.82)
const TEXT_DIM := Color(0.66, 0.7, 0.8)
const TEXT := Color(0.92, 0.94, 1.0)
const ACCENT := Color(1.0, 0.62, 0.85)
const WARN := Color(1.0, 0.75, 0.35)
const TOOLS := [["消す", "E"], ["つかむ", "F"]]

var panel: PanelContainer
var _day_label: Label
var _pop_label: Label
var _event_label: Label
var _event_bar: ProgressBar
var _ink_bar: ProgressBar
var _ink_label: Label
var _ink_rate: Label
var _mat_buttons: Dictionary = {}
var _tool_buttons: Array[Button] = []
var _banner: Label
var _banner_sub: Label
var _hint: Label
var _overlay: ColorRect
var _dialog: PanelContainer
var _group := ButtonGroup.new()


func _ready() -> void:
	layer = 5
	_overlay = ColorRect.new()
	_overlay.color = Color(0.0, 0.0, 0.03, 0.55)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)


## materials: [{name, label, cost, color}]
func build(materials: Array) -> void:
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(PANEL_BG, 0, 12))
	panel.position = Vector2.ZERO
	panel.custom_minimum_size = Vector2(1920, 0)
	add_child(panel)
	move_child(panel, 0)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 16)
	panel.add_child(bar)

	# 左:日・数・天気
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(380, 0)
	left.add_theme_constant_override("separation", 2)
	bar.add_child(left)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	left.add_child(row)
	_day_label = _label("1日目", 30, TEXT)
	row.add_child(_day_label)
	_pop_label = _label("", 20, ACCENT)
	_pop_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_pop_label)
	_event_label = _label("", 18, TEXT_DIM)
	left.add_child(_event_label)
	_event_bar = _bar(Color(0.55, 0.85, 1.0), Vector2(360, 8))
	left.add_child(_event_bar)

	bar.add_child(VSeparator.new())

	# 中:物質と道具
	var mats := HBoxContainer.new()
	mats.add_theme_constant_override("separation", 6)
	mats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mats.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(mats)
	for i in materials.size():
		var m: Dictionary = materials[i]
		var b := _swatch_button("%s\n%s/1" % [m["label"], _cost_text(m["cost"])], m["color"])
		b.tooltip_text = "%s  [%d]" % [m["label"], i + 1]
		var n: String = m["name"]
		b.pressed.connect(func() -> void: material_selected.emit(n))
		mats.add_child(b)
		_mat_buttons[n] = b
	mats.add_child(VSeparator.new())
	for i in TOOLS.size():
		var b := _swatch_button("%s\n[%s]" % [TOOLS[i][0], TOOLS[i][1]], Color(0.8, 0.8, 0.9))
		var id := i + 1
		b.pressed.connect(func() -> void: tool_selected.emit(id))
		mats.add_child(b)
		_tool_buttons.append(b)

	bar.add_child(VSeparator.new())

	# 右:インク
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(280, 0)
	right.add_theme_constant_override("separation", 4)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(right)
	var head := HBoxContainer.new()
	right.add_child(head)
	var t := _label("インク", 20, TEXT_DIM)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	_ink_label = _label("", 20, TEXT)
	head.add_child(_ink_label)
	_ink_bar = _bar(Color(0.95, 0.55, 0.85), Vector2(280, 16))
	right.add_child(_ink_bar)
	_ink_rate = _label("", 15, TEXT_DIM)
	right.add_child(_ink_rate)

	# 予報バナー
	_banner = _label("", 54, TEXT)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.position = Vector2(0, 150)
	_banner.custom_minimum_size = Vector2(1920, 0)
	_banner.add_theme_constant_override("outline_size", 12)
	_banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_banner.modulate.a = 0.0
	add_child(_banner)
	_banner_sub = _label("", 24, TEXT)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.position = Vector2(0, 225)
	_banner_sub.custom_minimum_size = Vector2(1920, 0)
	_banner_sub.add_theme_constant_override("outline_size", 8)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_banner_sub.modulate.a = 0.0
	add_child(_banner_sub)

	_hint = _label("左:置く  右:消す  ホイール:拡大縮小  中ドラッグ/WASD:移動  Z:視点を戻す  Ctrl+ホイール:太さ  Shift/Ctrl+ドラッグ:直線/矩形  1〜9:物質  M:音  Esc:ポーズ", 15, Color(TEXT_DIM, 0.6))
	_hint.position = Vector2(24, 1050)
	add_child(_hint)
	move_child(_overlay, get_child_count() - 1)


func _cost_text(c: float) -> String:
	return ("%.1f" % c).trim_suffix(".0")


# ---------------- 表示の更新 ----------------

func set_status(s: Dictionary) -> void:
	_day_label.text = "%d日目" % s["day"]
	var pop := "くらげ %d匹" % s["pop"]
	if s["babies"] > 0:
		pop += "(赤ちゃん %d)" % s["babies"]
	pop += "   しあわせ %d" % s["happy"]
	_pop_label.text = pop
	_event_label.text = s["event_text"]
	_event_label.add_theme_color_override("font_color", WARN if s["event_warn"] else TEXT_DIM)
	_event_bar.value = s["event_progress"] * 100.0
	_ink_bar.value = s["ink"] / s["ink_max"] * 100.0
	var lock: float = s["ink_lock"]
	if lock > 0.0:
		# インク切れ:少しのあいだ置けない
		_ink_label.text = "インク切れ  %.1f" % lock
		_ink_label.add_theme_color_override("font_color", Color(1.6, 0.6, 0.6))
		_ink_bar.self_modulate = Color(0.5, 0.5, 0.55)
	else:
		_ink_label.text = "%d / %d" % [int(s["ink"]), int(s["ink_max"])]
		_ink_label.add_theme_color_override("font_color", TEXT)
		_ink_bar.self_modulate = Color.WHITE
	_ink_rate.text = "+%.0f / 秒(しあわせなくらげが増やす)" % s["ink_rate"]


func select_material(n: String) -> void:
	if _mat_buttons.has(n):
		(_mat_buttons[n] as Button).button_pressed = true


func select_tool(id: int) -> void:
	if id >= 1 and id <= _tool_buttons.size():
		_tool_buttons[id - 1].button_pressed = true


func flash_ink() -> void:
	var tw := create_tween()
	_ink_bar.modulate = Color(2.0, 0.6, 0.6)
	tw.tween_property(_ink_bar, "modulate", Color.WHITE, 0.4)


func banner(text: String, sub: String, col: Color, hold: float = 2.5) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", col)
	_banner_sub.text = sub
	for l in [_banner, _banner_sub]:
		var tw := create_tween()
		tw.tween_property(l, "modulate:a", 1.0, 0.25)
		tw.tween_interval(hold)
		tw.tween_property(l, "modulate:a", 0.0, 0.6)


## いまマウスが帯やダイアログの上にあるか(カメラで動く世界の座標ではなく、画面の座標で調べる)
func mouse_over_ui() -> bool:
	if panel == null:
		return false
	return is_point_over_ui(panel.get_global_mouse_position())


## p は画面の座標(基準解像度 1920×1080)
func is_point_over_ui(p: Vector2) -> bool:
	if _overlay.visible:
		return true
	return panel != null and panel.get_global_rect().has_point(p)


# ---------------- ポーズ・おしまい ----------------

func dialog_open() -> bool:
	return _dialog != null


func close_dialog() -> void:
	if _dialog != null:
		_dialog.queue_free()
		_dialog = null
	_overlay.visible = false


func show_pause() -> void:
	var vb := _open_dialog("ポーズ")
	vb.add_child(_label("Esc で つづける", 18, TEXT_DIM))
	_dialog_button(vb, "つづける", func() -> void: resume_requested.emit())
	_dialog_button(vb, "はじめから", func() -> void: retry_requested.emit())
	_dialog_button(vb, "タイトルへ", func() -> void: title_requested.emit())


func show_over(days: int, max_pop: int, born: int, best_days: int, best_pop: int, record: bool) -> void:
	var vb := _open_dialog("くらげ牧場 おしまい")
	vb.add_child(_label("みんな おほしさまに なってしまった…", 20, TEXT_DIM))
	vb.add_child(_label("%d日 つづいた   いちばん多いとき %d匹   うまれた赤ちゃん %d匹" % [days, max_pop, born], 22, TEXT))
	if record:
		vb.add_child(_label("記録こうしん!", 26, Color(1.4, 1.15, 0.6)))
	vb.add_child(_label("これまでの記録:%d日 / %d匹" % [best_days, best_pop], 18, TEXT_DIM))
	_dialog_button(vb, "もういちど", func() -> void: retry_requested.emit())
	_dialog_button(vb, "タイトルへ", func() -> void: title_requested.emit())


func _open_dialog(title: String) -> VBoxContainer:
	close_dialog()
	_overlay.visible = true
	_dialog = PanelContainer.new()
	_dialog.add_theme_stylebox_override("panel", _box(Color(0.06, 0.07, 0.11, 0.96), 14, 28))
	add_child(_dialog)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.custom_minimum_size = Vector2(620, 0)
	_dialog.add_child(vb)
	var t := _label(title, 36, ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	_dialog.resized.connect(func() -> void:
		if _dialog != null:
			_dialog.position = (Vector2(1920, 1080) - _dialog.size) / 2.0)
	return vb


func _dialog_button(vb: VBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.07), 8, 10))
	b.add_theme_stylebox_override("hover", _box(Color(1, 0.62, 0.85, 0.25), 8, 10))
	b.add_theme_stylebox_override("pressed", _box(Color(1, 0.62, 0.85, 0.4), 8, 10))
	b.pressed.connect(cb)
	vb.add_child(b)


# ---------------- 部品 ----------------

func _swatch_button(text: String, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(86, 64)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_stylebox_override("normal", _swatch(col, Color(1, 1, 1, 0.05)))
	b.add_theme_stylebox_override("hover", _swatch(col, Color(1, 1, 1, 0.12)))
	b.add_theme_stylebox_override("pressed", _swatch(col, Color(col, 0.35)))
	b.add_theme_color_override("font_color", TEXT_DIM)
	b.add_theme_color_override("font_pressed_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	return b


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _bar(col: Color, size: Vector2) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = size
	b.show_percentage = false
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = col
	fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	return b


func _box(bg: Color, radius: int, margin: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	s.border_color = Color(1, 1, 1, 0.07)
	s.set_border_width_all(1)
	return s


func _swatch(swatch: Color, bg: Color) -> StyleBoxFlat:
	var s := _box(bg, 5, 6)
	s.border_color = swatch
	s.set_border_width_all(0)
	s.border_width_left = 6
	s.content_margin_left = 12
	return s
