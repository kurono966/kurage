extends Control
## 一生の ふりかえりの 表示。
##   - 墓碑の カード(右上):くらげが 死んだ・ポリプに もどった時に 出る(しばらくして 消える。マウスを 乗せている間は 消えない)。
##     いくつも 重なった時は 順番に 出す
##   - おもいでの 一覧(まん中):これまでの 墓碑。行を クリックで その カード

const Memorial := preload("res://scripts/farm/memorial.gd")
const BG := Color(0.05, 0.05, 0.08, 0.95)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const ACCENT := Color(1.0, 0.85, 0.55)
const CARD_W := 540.0
const AUTO_TIME := 14.0
const LIST_SIZE := Vector2(860, 640)

var memorial                       ## memorial.gd
var card: PanelContainer
var _title: Label
var _dates: Label
var _epitaph: Label
var _details: Label
var _story: Label
var _kind: Label
var _auto_t: float = 0.0
var _queue: Array = []
var list: PanelContainer
var _list_box: VBoxContainer
var _list_title: Label
var _scroll: ScrollContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# ---- カード ----
	card = PanelContainer.new()
	var sb := _box(BG, 10, 18)
	sb.border_color = Color(ACCENT, 0.5)
	sb.set_border_width_all(1)
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = Vector2(CARD_W, 0)
	card.position = Vector2(1920 - 24 - CARD_W, 160)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.visible = false
	add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	_kind = _label("", 15, DIM)
	_kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_kind)
	head.add_child(_button("おもいで 一覧", func() -> void:
		_close_card()
		open_list()))
	head.add_child(_button("×", _close_card))
	_title = _label("", 22, TEXT)
	vb.add_child(_title)
	_dates = _label("", 16, DIM)
	vb.add_child(_dates)
	_epitaph = _label("", 19, ACCENT)
	_epitaph.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_epitaph.custom_minimum_size = Vector2(CARD_W - 36, 0)
	vb.add_child(_epitaph)
	vb.add_child(HSeparator.new())
	_details = _label("", 16, TEXT)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.custom_minimum_size = Vector2(CARD_W - 36, 0)
	vb.add_child(_details)
	_story = _label("", 15, DIM)
	_story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story.custom_minimum_size = Vector2(CARD_W - 36, 0)
	vb.add_child(_story)
	# ---- 一覧 ----
	list = PanelContainer.new()
	list.add_theme_stylebox_override("panel", _box(BG, 10, 18))
	list.custom_minimum_size = Vector2(LIST_SIZE.x, 0)
	# 右の 墓碑カードと かさならない 位置
	list.position = Vector2(1920.0 - 24.0 - CARD_W - 20.0 - LIST_SIZE.x, 160)
	list.mouse_filter = Control.MOUSE_FILTER_STOP
	list.visible = false
	add_child(list)
	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 8)
	list.add_child(lvb)
	var lhead := HBoxContainer.new()
	lvb.add_child(lhead)
	_list_title = _label("おもいで", 24, TEXT)
	_list_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lhead.add_child(_list_title)
	lhead.add_child(_button("×", _close_list))
	lvb.add_child(_label("この水そうで 一生を おえた くらげたち(新しい順)。クリックで ふりかえり", 15, DIM))
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lvb.add_child(_scroll)
	var scroll := _scroll
	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 2)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_box)


## 新しい 墓碑(しばらくして 消える。いま 出ていれば 順番待ち)
func announce(r: Dictionary) -> void:
	if card.visible and _auto_t > 0.0:
		if _queue.size() < 4:
			_queue.append(r)
		return
	_show(r, AUTO_TIME)


## 一覧から えらんだ 墓碑(自分で とじるまで 出す)
func show_record(r: Dictionary) -> void:
	_show(r, 0.0)


func _show(r: Dictionary, auto: float) -> void:
	_kind.text = "ポリプに もどった 一生" if r.get("kind", "") == "polyp" else "一生の ふりかえり"
	_title.text = Memorial.title(r)
	_title.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0) if int(r.get("sex", 0)) == 0 else Color(1.0, 0.65, 0.85))
	_dates.text = Memorial.dates(r)
	_epitaph.text = Memorial.epitaph(r)
	_details.text = "\n".join(Memorial.details(r))
	var st := Memorial.story_lines(r)
	_story.text = ("できごと\n" + "\n".join(st)) if not st.is_empty() else ""
	_story.visible = not st.is_empty()
	_auto_t = auto
	card.visible = true
	card.modulate.a = 1.0
	card.reset_size()
	move_to_front()


func _close_card() -> void:
	card.visible = false
	_auto_t = 0.0
	if not _queue.is_empty():
		_show(_queue.pop_front(), AUTO_TIME)


func open_list() -> void:
	# 墓碑の カードは かくす(一覧と かさならないように。順番待ちは 一覧を とじてから)
	card.visible = false
	_auto_t = 0.0
	for ch in _list_box.get_children():
		ch.queue_free()
	var recs: Array = memorial.records if memorial != null else []
	_list_title.text = "おもいで(%d)" % recs.size()
	if recs.is_empty():
		_list_box.add_child(_label("まだ だれも いない", 17, DIM))
	for r in recs:
		var b := Button.new()
		b.text = Memorial.list_line(r)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		b.custom_minimum_size = Vector2(LIST_SIZE.x - 60, 36)
		b.add_theme_font_size_override("font_size", 16)
		b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.04), 4, 6))
		b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.14), 4, 6))
		b.add_theme_stylebox_override("pressed", _box(Color(1, 1, 1, 0.2), 4, 6))
		b.add_theme_color_override("font_color", TEXT if r.get("kind", "") != "polyp" else Color(0.7, 0.9, 1.0))
		var rec: Dictionary = r
		b.pressed.connect(func() -> void: show_record(rec))
		_list_box.add_child(b)
	# 行の数に あわせた 高さ(多い時は スクロール)
	_scroll.custom_minimum_size = Vector2(0, clampf(maxf(recs.size(), 1) * 38.0, 40.0, LIST_SIZE.y - 120.0))
	list.reset_size()
	list.visible = true
	move_to_front()


func toggle_list() -> void:
	if list.visible:
		_close_list()
	else:
		open_list()


func _close_list() -> void:
	list.visible = false
	if not card.visible and not _queue.is_empty():
		_show(_queue.pop_front(), AUTO_TIME)


func is_point_over(p: Vector2) -> bool:
	return (card.visible and card.get_global_rect().has_point(p)) or (list.visible and list.get_global_rect().has_point(p))


func _process(delta: float) -> void:
	if not card.visible or _auto_t <= 0.0:
		return
	# マウスを 乗せている間は 消えない
	if card.get_global_rect().has_point(card.get_global_mouse_position()):
		card.modulate.a = 1.0
		return
	_auto_t -= delta
	card.modulate.a = clampf(_auto_t / 1.5, 0.0, 1.0)
	if _auto_t <= 0.0:
		_close_card()


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	return b


func _box(bg: Color, radius: int, margin: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s
