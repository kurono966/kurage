extends Control
## 観察ノートの 表示(journal.gd)。J キー・研究の 一覧の ボタンで 開く。
## 日ごとに 見出しを つけて、新しい 日が 上。上の タブで 種類を しぼれる(ぜんぶ・発見・研究・いのち・出来事)

const Journal := preload("res://scripts/farm/journal.gd")
const Research := preload("res://scripts/farm/research.gd")
const BG := Color(0.05, 0.05, 0.08, 0.95)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const PAPER := Color(1.0, 0.93, 0.78)
const SIZE := Vector2(940, 700)

var journal                        ## journal.gd
var research                       ## research.gd(発見の 数を 出す)
var panel: PanelContainer
var _box_list: VBoxContainer
var _scroll: ScrollContainer
var _title: Label
var _sub: Label
var _tabs: Dictionary = {}         ## 種類("" = ぜんぶ) → Button
var _kind: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	var sb := _box(BG, 10, 18)
	sb.border_color = Color(PAPER, 0.35)
	sb.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(SIZE.x, 0)
	panel.position = Vector2((1920.0 - SIZE.x) / 2.0, 160)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	_title = _label("観察ノート", 26, PAPER)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var close := Button.new()
	close.text = "とじる [J]"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle)
	head.add_child(close)
	_sub = _label("", 15, DIM)
	vb.add_child(_sub)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	vb.add_child(tabs)
	for k in [""] + Journal.KINDS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(120, 34)
		b.add_theme_font_size_override("font_size", 15)
		var kind: String = k
		b.pressed.connect(func() -> void:
			_kind = kind
			rebuild())
		tabs.add_child(b)
		_tabs[kind] = b
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, SIZE.y - 170)
	vb.add_child(_scroll)
	_box_list = VBoxContainer.new()
	_box_list.add_theme_constant_override("separation", 3)
	_box_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_box_list)


func toggle() -> void:
	if panel.visible:
		close()
	else:
		open()


func open() -> void:
	panel.visible = true
	move_to_front()
	rebuild()
	_scroll.scroll_vertical = 0


func close() -> void:
	panel.visible = false


func is_open() -> bool:
	return panel.visible


func is_point_over(p: Vector2) -> bool:
	return panel.visible and panel.get_global_rect().has_point(p)


## 書きこまれた時(開いていれば 書きなおす)
func on_added(_e: Array) -> void:
	if panel.visible:
		rebuild()


func rebuild() -> void:
	if journal == null:
		return
	journal.unread = 0
	for ch in _box_list.get_children():
		ch.queue_free()
	for k in _tabs:
		var b: Button = _tabs[k]
		var n: int = journal.count(k)
		b.text = ("ぜんぶ" if k == "" else Journal.KIND_NAMES[k]) + " %d" % n
		b.set_pressed_no_signal(k == _kind)
		var col: Color = TEXT if k == "" else Journal.KIND_COLORS[k]
		b.add_theme_color_override("font_color", Color(col, 0.75))
		b.add_theme_color_override("font_pressed_color", col)
		var on := _box(Color(col, 0.18), 6, 6)
		on.border_color = Color(col, 0.7)
		on.set_border_width_all(1)
		b.add_theme_stylebox_override("pressed", on)
		b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.04), 6, 6))
		b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.12), 6, 6))
	var found_n: int = research.found.size() if research != null else 0
	_sub.text = "水そうで あった ことを 自動で 書きとめる。発見 %d / %d(ヒントは 研究の 一覧 [K])" % [found_n, Research.DISCOVERIES.size()]
	# 新しい 日を 上に。同じ 日の 中は 書いた 順
	var by_day: Dictionary = {}
	var days: Array = []
	for e in journal.entries:
		if _kind != "" and e[1] != _kind:
			continue
		var d: int = e[0]
		if not by_day.has(d):
			by_day[d] = []
			days.append(d)
		by_day[d].append(e)
	days.sort()
	days.reverse()
	if days.is_empty():
		_box_list.add_child(_label("まだ 何も 書かれていない", 17, DIM))
		return
	for d in days:
		var h := _label("%d日目" % d, 18, PAPER)
		_box_list.add_child(h)
		for e in by_day[d]:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var tag := _label(Journal.KIND_NAMES.get(e[1], ""), 14, Journal.KIND_COLORS.get(e[1], DIM))
			tag.custom_minimum_size = Vector2(64, 0)
			tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(tag)
			var t := _label(e[2], 16, TEXT)
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			t.custom_minimum_size = Vector2(SIZE.x - 140, 0)
			row.add_child(t)
			_box_list.add_child(row)
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 6)
		_box_list.add_child(gap)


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
	s.set_content_margin_all(margin)
	return s
