extends PanelContainer
## 開発者モードのパネル(F1 で開く・とじる)。FarmHud の子として置き、KurageFarm がボタンの合図を受けて動かす。
##   出来事:好きな出来事を いますぐ起こす(日数の条件は無視。起きている出来事は終わらせてから)
##   そのほか:出来事を終える・次の日へ・日数(出来事の強さ)を変える・インク満タン・くらげを足す
## 開発者モードを使った回は、記録(何日つづいたか・最多の数)を残さない

signal event_requested(id: String)
signal action_requested(action: String)

const BG := Color(0.1, 0.04, 0.12, 0.92)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.7, 0.72, 0.82)
const ACCENT := Color(1.0, 0.75, 0.35)

var _info: Label


func _ready() -> void:
	add_theme_stylebox_override("panel", _box(BG, 8, 14, ACCENT))
	position = Vector2(24, 120)
	custom_minimum_size = Vector2(360, 0)
	visible = false


## events: KurageFarm.EVENTS({id: [名前, 説明, 色, 何日目から]})
func build(events: Dictionary) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	add_child(vb)
	vb.add_child(_label("開発者モード(F1 でとじる)", 20, ACCENT))
	_info = _label("", 15, DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(332, 0)
	vb.add_child(_info)

	vb.add_child(_label("出来事を いますぐ起こす", 16, TEXT))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	vb.add_child(grid)
	for id in events:
		var e: Array = events[id]
		var b := _button(e[0], func() -> void: event_requested.emit(id), e[2])
		b.tooltip_text = e[1]
		b.custom_minimum_size = Vector2(106, 0)
		grid.add_child(b)

	vb.add_child(_label("そのほか", 16, TEXT))
	for row in [[["出来事を終える", "end"], ["次の日へ", "next_day"]],
			[["日数 −1", "day_down"], ["日数 +1", "day_up"]],
			[["インク満タン", "ink"], ["くらげ +1", "jelly"], ["めずらしい +1", "rare"]]]:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		vb.add_child(hb)
		for item in row:
			var act: String = item[1]
			var b := _button(item[0], func() -> void: action_requested.emit(act), DIM)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_child(b)
	vb.add_child(_label("※ 開発者モードを使った回は 記録が残りません", 13, Color(DIM, 0.8)))


func set_info(text: String) -> void:
	if _info != null:
		_info.text = text


func is_point_over(p: Vector2) -> bool:
	return visible and get_global_rect().has_point(p)


func _button(text: String, cb: Callable, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	var n := _box(Color(1, 1, 1, 0.07), 5, 6, col)
	n.set_border_width_all(0)
	n.border_width_left = 4
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(1, 1, 1, 0.16)
	var pr := n.duplicate() as StyleBoxFlat
	pr.bg_color = Color(col, 0.35)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", pr)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", TEXT)
	b.pressed.connect(cb)
	return b


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _box(bg: Color, radius: int, margin: float, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	s.border_color = Color(border, 0.6)
	s.set_border_width_all(1)
	return s
