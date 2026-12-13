extends PanelContainer
## いま水そうにいる くらげの一覧(L キー、または左上の「くらげ ○匹」をクリックで開く)。
## 1 匹 1 行:性別・名前・性格と大きさ・いまの様子・元気・おなか・しあわせ。行をクリックすると その子を選んで カメラが追いかける

signal picked(c: Creature)

const BG := Color(0.04, 0.05, 0.08, 0.92)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const ACCENT := Color(1.0, 0.62, 0.85)
const MAX_H := 600.0
const SORTS := ["生まれた順", "おなかが空いている順", "元気がない順", "名前順"]
const SHORT_STATES := ["およいでいる", "陸にいる", "にげている", "うまっている", "しびれている", "こおっている", "きぜつ", "つかまれている"]

var _title: Label
var _sort_btn: Button
var _scroll: ScrollContainer
var _rows_box: VBoxContainer
var _sort: int = 0
var _rows: Array = []           # [{ "c": Creature, "btn", "name", "info", "state", "hp", "food", "happy" }]
var _shown: Array = []          # いま並んでいる くらげ(並び順)
var _refresh_t: float = 0.0


func _ready() -> void:
	add_theme_stylebox_override("panel", _box(BG, 8, 14))
	position = Vector2(24, 110)
	custom_minimum_size = Vector2(740, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	add_child(vb)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	vb.add_child(head)
	_title = _label("", 22, TEXT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_sort_btn = _button("", func() -> void:
		_sort = (_sort + 1) % SORTS.size()
		_refresh_t = 0.0)
	head.add_child(_sort_btn)
	head.add_child(_button("×", func() -> void: visible = false))
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 2)
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows_box)
	visible = false


func toggle() -> void:
	visible = not visible
	_refresh_t = 0.0


func is_point_over(p: Vector2) -> bool:
	return visible and get_global_rect().has_point(p)


## 毎フレーム呼ぶ(開いている時だけ 0.25 秒ごとに書きかえる)。bottom:一覧の下はし(ステータスのカードに重ならないよう)
func refresh(list: Array[Creature], selected: Variant, dt: float, bottom: float = 1000.0) -> void:
	if not visible:
		return
	_refresh_t -= dt
	if _refresh_t > 0.0:
		return
	_refresh_t = 0.25
	var order: Array = list.duplicate()
	match _sort:
		1:
			order.sort_custom(func(a: Creature, b: Creature) -> bool: return a.food < b.food)
		2:
			order.sort_custom(func(a: Creature, b: Creature) -> bool: return a.hp < b.hp)
		3:
			order.sort_custom(func(a: Creature, b: Creature) -> bool: return a.nickname < b.nickname)
	var happy := 0
	for c in list:
		if c.is_happy():
			happy += 1
	_title.text = "くらげ一覧  %d匹  (しあわせ %d)" % [list.size(), happy]
	_sort_btn.text = "並び:" + SORTS[_sort]
	if order != _shown:
		_rebuild(order)
	for r in _rows:
		_fill(r, r["c"] == selected)
	# 行が多い時は 一覧の高さを おさえて スクロール
	var h := 0.0
	for r in _rows:
		h += (r["btn"] as Control).get_combined_minimum_size().y + 2.0
	var room := bottom - position.y - 70.0
	_scroll.custom_minimum_size = Vector2(0, maxf(minf(h, minf(MAX_H, room)), 120.0))
	reset_size()


func _rebuild(order: Array) -> void:
	for r in _rows:
		(r["btn"] as Node).queue_free()
	_rows.clear()
	_shown = order.duplicate()
	for c in order:
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 36)
		btn.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.04), 5, 4))
		btn.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.14), 5, 4))
		btn.add_theme_stylebox_override("pressed", _box(Color(1, 1, 1, 0.2), 5, 4))
		var cc: Creature = c
		btn.pressed.connect(func() -> void: picked.emit(cc))
		_rows_box.add_child(btn)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 8
		hb.offset_right = -20
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(hb)
		var name_l := _label("", 18, TEXT)
		name_l.custom_minimum_size = Vector2(150, 0)
		name_l.clip_text = true
		var info := _label("", 15, DIM)
		info.custom_minimum_size = Vector2(170, 0)
		info.clip_text = true
		var st := _label("", 15, TEXT)
		st.custom_minimum_size = Vector2(110, 0)
		st.clip_text = true
		var hp := _bar(Color(0.55, 0.95, 0.6))
		var food := _bar(Color(1.0, 0.8, 0.4))
		var hap := _label("", 18, ACCENT)
		hap.custom_minimum_size = Vector2(20, 0)
		for n in [name_l, info, st, hp, food, hap]:
			(n as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hb.add_child(n)
		_rows.append({ "c": c, "btn": btn, "name": name_l, "info": info, "state": st, "hp": hp, "food": food, "happy": hap })


func _fill(r: Dictionary, sel: bool) -> void:
	var c: Creature = r["c"]
	var name_l: Label = r["name"]
	name_l.text = "%s %s" % [Creature.SEX_MARKS[c.sex], c.nickname]
	name_l.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0) if c.sex == Creature.Sex.MALE else Color(1.0, 0.65, 0.85))
	var kind: String = "赤ちゃん" if c.baby else c.size_name()
	(r["info"] as Label).text = "%s・%s%s" % [Creature.TRAIT_NAMES[c.personality], kind, "  ★" if c.rare_look() != "" else ""]
	var st: String = SHORT_STATES[c.state]
	if c.state == Creature.State.SWIM and c.face() == "sad":
		st = "しょんぼり"
	(r["state"] as Label).text = st
	(r["hp"] as ProgressBar).value = c.hp
	(r["food"] as ProgressBar).value = c.food * 100.0
	(r["happy"] as Label).text = "♪" if c.is_happy() else ""
	(r["btn"] as Button).add_theme_stylebox_override("normal",
			_box(Color(1.0, 0.62, 0.85, 0.25) if sel else Color(1, 1, 1, 0.04), 5, 4))


func _bar(col: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(90, 10)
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


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.08), 6, 8))
	b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.16), 6, 8))
	b.add_theme_stylebox_override("pressed", _box(Color(1.0, 0.62, 0.85, 0.35), 6, 8))
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.pressed.connect(cb)
	return b


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _box(bg: Color, radius: int, margin: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin
	s.content_margin_bottom = margin
	return s
