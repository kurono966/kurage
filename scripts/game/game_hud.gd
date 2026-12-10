class_name GameHUD
extends CanvasLayer
## ゲーム画面の表示(ステージ・時間・ハート・インク・道具)と、報酬えらび・ゲームオーバー・ポーズの画面。
## 寸法は基準解像度 1920×1080 のピクセル。操作はシグナルで KurageGame に伝えるだけ。

signal material_selected(name: String)
signal tool_selected(id: int)
signal reward_chosen(index: int)
signal resume_requested
signal retry_requested
signal title_requested

const PANEL_BG := Color(0.04, 0.05, 0.08, 0.8)
const TEXT_DIM := Color(0.66, 0.7, 0.8)
const TEXT := Color(0.92, 0.94, 1.0)
const ACCENT := Color(1.0, 0.62, 0.85)

var panel: PanelContainer
var _stage_label: Label
var _mod_label: Label
var _hearts: Control
var _score_label: Label
var _timer_label: Label
var _timer_bar: ProgressBar
var _ink_bar: ProgressBar
var _ink_label: Label
var _mat_grid: GridContainer
var _mat_buttons: Dictionary = {}
var _tool_buttons: Array[Button] = []
var _extra_label: Label
var _banner: Label
var _banner_sub: Label
var _overlay: ColorRect
var _dialog: PanelContainer
var _hearts_n: int = 3
var _hearts_max: int = 3


func _ready() -> void:
	layer = 5
	_build_top()
	_build_panel()
	_build_banner()
	_overlay = ColorRect.new()
	_overlay.color = Color(0.0, 0.0, 0.03, 0.55)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)


# ---------------- 上の表示 ----------------

func _build_top() -> void:
	var tl := VBoxContainer.new()
	tl.position = Vector2(24, 16)
	tl.add_theme_constant_override("separation", 2)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tl)
	_stage_label = _label("STAGE 1", 34, TEXT)
	tl.add_child(_stage_label)
	_mod_label = _label("", 18, ACCENT)
	tl.add_child(_mod_label)
	_hearts = Control.new()
	_hearts.custom_minimum_size = Vector2(200, 34)
	_hearts.draw.connect(_draw_hearts)
	tl.add_child(_hearts)
	_score_label = _label("SCORE 0", 18, TEXT_DIM)
	tl.add_child(_score_label)

	var tc := VBoxContainer.new()
	tc.position = Vector2(960 - 300, 14)
	tc.custom_minimum_size = Vector2(600, 0)
	tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tc)
	_timer_label = _label("", 30, TEXT)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc.add_child(_timer_label)
	_timer_bar = _bar(Color(0.55, 0.85, 1.0), Vector2(600, 12))
	tc.add_child(_timer_bar)


func _draw_hearts() -> void:
	for i in _hearts_max:
		var c := Vector2(16 + i * 36, 17)
		var full := i < _hearts_n
		_draw_heart(c, 13.0, Color(1.5, 0.45, 0.65) if full else Color(1, 1, 1, 0.15))


func _draw_heart(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 40:
		var t := k / 40.0 * TAU
		var x := 16.0 * pow(sin(t), 3)
		var y := -(13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t))
		pts.append(c + Vector2(x, y) * r / 16.0)
	_hearts.draw_colored_polygon(pts, col)


# ---------------- 左のパネル ----------------

## 画面下の道具バー:[インク] [物質] [どうぐ]
func _build_panel() -> void:
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(PANEL_BG, 12, 12))
	add_child(panel)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 20)
	panel.add_child(bar)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(vb)
	var ink_head := HBoxContainer.new()
	vb.add_child(ink_head)
	var t := _label("インク", 18, TEXT_DIM)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ink_head.add_child(t)
	_ink_label = _label("", 18, TEXT)
	ink_head.add_child(_ink_label)
	_ink_bar = _bar(Color(0.95, 0.55, 0.85), Vector2(240, 14))
	vb.add_child(_ink_bar)
	_extra_label = _label("", 15, TEXT_DIM)
	vb.add_child(_extra_label)

	bar.add_child(VSeparator.new())
	_mat_grid = GridContainer.new()
	_mat_grid.columns = 6
	_mat_grid.add_theme_constant_override("h_separation", 6)
	_mat_grid.add_theme_constant_override("v_separation", 6)
	_mat_grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(_mat_grid)

	bar.add_child(VSeparator.new())
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 6)
	tools.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(tools)
	var group := ButtonGroup.new()
	for i in 3:
		var b := _flat_button(["物質 Q", "ばくだん E", "かぜ W"][i])
		b.toggle_mode = true
		b.button_group = group
		b.add_theme_stylebox_override("pressed", _box(Color(1.0, 0.62, 0.85, 0.3), 6, 6))
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		var id := i
		b.pressed.connect(func() -> void: tool_selected.emit(id))
		tools.add_child(b)
		_tool_buttons.append(b)
	_tool_buttons[0].button_pressed = true

	var hint := _label("左:置く  右:消す  ホイール:太さ\nShift+ドラッグ:直線  Ctrl+ドラッグ:四角\nSpace:一時停止  Esc:メニュー", 15, Color(TEXT_DIM, 0.75))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.position = Vector2(1920 - 24 - 440, 14)
	hint.custom_minimum_size = Vector2(440, 0)
	add_child(hint)


func _process(_delta: float) -> void:
	# 道具バーは画面下の中央に置く(中身で幅が変わるので毎フレーム合わせる)
	if panel != null:
		panel.position = Vector2((1920.0 - panel.size.x) / 2.0, 1080.0 - panel.size.y - 10.0)

func set_materials(names: Array[String], selected: String) -> void:
	for c in _mat_grid.get_children():
		c.queue_free()
	_mat_buttons.clear()
	var group := ButtonGroup.new()
	var key := 1
	for n in names:
		var d := MaterialDB.all()[MaterialDB.id_of(n)]
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.text = "%d %s" % [key, d["label"]]
		b.tooltip_text = "インク ×%.1f%s" % [RunState.material_cost(n), "(置いている間ずっと減る)" if RunState.TIME_COST_MATERIALS.has(n) else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(120, 38)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 18)
		var c: Color = (d["color_a"] as Color).lerp(d["color_b"], 0.5)
		b.add_theme_stylebox_override("normal", _swatch(c, Color(1, 1, 1, 0.04)))
		b.add_theme_stylebox_override("hover", _swatch(c, Color(1, 1, 1, 0.09)))
		b.add_theme_stylebox_override("pressed", _swatch(c, Color(c, 0.3)))
		b.add_theme_stylebox_override("hover_pressed", _swatch(c, Color(c, 0.36)))
		b.add_theme_color_override("font_color", TEXT_DIM)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		var name := n
		b.pressed.connect(func() -> void: material_selected.emit(name))
		_mat_grid.add_child(b)
		_mat_buttons[n] = b
		key += 1
	select_material(selected)


func select_material(n: String) -> void:
	if _mat_buttons.has(n):
		_mat_buttons[n].button_pressed = true


func select_tool(id: int) -> void:
	if id < _tool_buttons.size():
		_tool_buttons[id].button_pressed = true


## 毎フレームの表示更新
func refresh(s: Dictionary) -> void:
	_stage_label.text = "STAGE %d" % s["stage"]
	_mod_label.text = s["modifier"]
	_score_label.text = "SCORE %d" % s["score"]
	if s["hearts"] != _hearts_n or s["max_hearts"] != _hearts_max:
		_hearts_n = s["hearts"]
		_hearts_max = s["max_hearts"]
		_hearts.queue_redraw()
	if s["prep"] > 0.0:
		_timer_label.text = "じゅんび  %d" % ceili(s["prep"])
		_timer_bar.value = s["prep"] / s["prep_total"] * 100.0
	elif s["time"] > 0.0:
		_timer_label.text = "のこり  %d びょう" % ceili(s["time"])
		_timer_bar.value = s["time"] / s["time_total"] * 100.0
	else:
		_timer_label.text = ""
		_timer_bar.value = 0.0
	_ink_bar.value = clampf(s["ink"] / s["ink_max"], 0.0, 1.0) * 100.0
	_ink_label.text = "%d" % maxf(s["ink"], 0.0)
	_tool_buttons[1].text = "ばくだん %d" % s["bombs"]
	_tool_buttons[1].disabled = s["bombs"] <= 0
	_tool_buttons[2].visible = s["wind"]
	var extra := []
	if s["suction"] > 0:
		extra.append("すいこみ Lv%d : 中ボタン" % s["suction"])
	if s["gravity_max"] > 0:
		extra.append("重力スイッチ G : のこり %d" % s["gravity"])
	_extra_label.text = "\n".join(extra)
	_extra_label.visible = not extra.is_empty()


func flash_ink() -> void:
	var tw := create_tween()
	_ink_bar.modulate = Color(2.0, 0.6, 0.6)
	tw.tween_property(_ink_bar, "modulate", Color.WHITE, 0.4)


func is_point_over_ui(p: Vector2) -> bool:
	if _overlay.visible:
		return true
	return panel.visible and panel.get_global_rect().has_point(p)


# ---------------- バナー ----------------

func _build_banner() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(960 - 500, 380)
	box.custom_minimum_size = Vector2(1000, 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_banner = _label("", 72, Color(1.5, 1.3, 1.45))
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_constant_override("outline_size", 10)
	_banner.add_theme_color_override("font_outline_color", Color(0.1, 0.03, 0.12, 0.85))
	box.add_child(_banner)
	_banner_sub = _label("", 28, TEXT)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_constant_override("outline_size", 6)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.08, 0.85))
	box.add_child(_banner_sub)
	box.modulate.a = 0.0
	_banner.set_meta("box", box)


func show_banner(title: String, sub: String, hold: float = 1.6) -> void:
	var box: Control = _banner.get_meta("box")
	_banner.text = title
	_banner_sub.text = sub
	var tw := create_tween()
	box.modulate.a = 0.0
	box.scale = Vector2(1, 1)
	tw.tween_property(box, "modulate:a", 1.0, 0.25)
	tw.tween_interval(hold)
	tw.tween_property(box, "modulate:a", 0.0, 0.5)


# ---------------- ダイアログ ----------------

func _open_dialog(title: String, sub: String) -> VBoxContainer:
	_close_dialog()
	_overlay.visible = true
	_dialog = PanelContainer.new()
	_dialog.add_theme_stylebox_override("panel", _box(Color(0.05, 0.05, 0.1, 0.94), 16, 32))
	add_child(_dialog)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	_dialog.add_child(vb)
	var t := _label(title, 48, Color(1.4, 1.2, 1.35))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	if sub != "":
		var s := _label(sub, 22, TEXT_DIM)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(s)
	return vb


func _center_dialog() -> void:
	if _dialog == null:
		return
	await get_tree().process_frame
	if is_instance_valid(_dialog):
		_dialog.position = (Vector2(1920, 1080) - _dialog.size) / 2.0


func _close_dialog() -> void:
	if _dialog != null and is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = null
	_overlay.visible = false


func close_dialog() -> void:
	_close_dialog()


func show_rewards(title: String, sub: String, rewards: Array[Dictionary]) -> void:
	var vb := _open_dialog(title, sub)
	vb.add_child(_label("ごほうびを ひとつ えらんでね", 20, TEXT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	vb.add_child(row)
	for i in rewards.size():
		var r := rewards[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(320, 190)
		b.focus_mode = Control.FOCUS_NONE
		b.text = "%s\n\n%s" % [r["title"], r["desc"]]
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override("font_size", 22)
		b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.06), 12, 16))
		b.add_theme_stylebox_override("hover", _box(Color(1.0, 0.62, 0.85, 0.22), 12, 16))
		b.add_theme_stylebox_override("pressed", _box(Color(1.0, 0.62, 0.85, 0.35), 12, 16))
		b.add_theme_color_override("font_color", TEXT)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		var idx := i
		b.pressed.connect(func() -> void:
			_close_dialog()
			reward_chosen.emit(idx))
		row.add_child(b)
	_center_dialog()


func show_game_over(lines: String, best: bool) -> void:
	var vb := _open_dialog("とおられちゃった…", "くらげちゃんの かち")
	var l := _label(lines + ("\n\nハイスコア更新!" if best else ""), 26, TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(l)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	vb.add_child(row)
	row.add_child(_dialog_button("もういちど", func() -> void:
		_close_dialog()
		retry_requested.emit()))
	row.add_child(_dialog_button("タイトルへ", func() -> void: title_requested.emit()))
	_center_dialog()


func show_pause() -> void:
	var vb := _open_dialog("いちじ停止", "")
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	vb.add_child(row)
	row.add_child(_dialog_button("つづける", func() -> void:
		_close_dialog()
		resume_requested.emit()))
	row.add_child(_dialog_button("さいしょから", func() -> void:
		_close_dialog()
		retry_requested.emit()))
	row.add_child(_dialog_button("タイトルへ", func() -> void: title_requested.emit()))
	_center_dialog()


func dialog_open() -> bool:
	return _dialog != null and is_instance_valid(_dialog)


func _dialog_button(text: String, cb: Callable) -> Button:
	var b := _flat_button(text)
	b.custom_minimum_size = Vector2(260, 60)
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(cb)
	return b


# ---------------- helpers ----------------

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _bar(col: Color, size: Vector2) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = size
	b.value = 100.0
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_stylebox_override("background", _box(Color(1, 1, 1, 0.08), 6, 0))
	b.add_theme_stylebox_override("fill", _box(Color(col.r * 1.2, col.g * 1.2, col.b * 1.2), 6, 0))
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
	s.content_margin_left = 14
	return s


func _flat_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.06), 6, 8))
	b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.12), 6, 8))
	b.add_theme_stylebox_override("pressed", _box(Color(1, 1, 1, 0.18), 6, 8))
	b.add_theme_stylebox_override("disabled", _box(Color(1, 1, 1, 0.02), 6, 8))
	b.add_theme_color_override("font_color", TEXT_DIM)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_disabled_color", Color(TEXT_DIM, 0.35))
	return b
