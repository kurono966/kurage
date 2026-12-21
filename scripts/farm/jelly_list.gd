extends PanelContainer
## いま水そうにいる くらげの一覧(L キー、または左上の「くらげ ○匹」をクリックで開く)。
## 1 匹 1 行:性別・名前・性格と大きさ・いまの様子・元気・おなか・しあわせ。行をクリックすると その子を選んで カメラが追いかける。
## しらべる画面(くわしく)で ☑ を付けた項目は、各行の下に 色つきの札で ならべる(pin_items で もらう)

signal picked(c: Creature)
signal memorial_requested

const BG := Color(0.04, 0.05, 0.08, 0.92)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const ACCENT := Color(1.0, 0.62, 0.85)
const MAX_H := 600.0
const SORTS := ["生まれた順", "おなかが空いている順", "元気がない順", "名前順", "きもちが しずんでいる順"]
## チェックした項目での並び:「並び」ボタンを押すと メニューで えらぶ。▼ / ▲ で 大きい順・小さい順
const SHORT_STATES := ["およいでいる", "陸にいる", "にげている", "うまっている", "しびれている", "こおっている", "きぜつ", "つかまれている"]

var _title: Label
var _sort_btn: Button
var _scroll: ScrollContainer
var _rows_box: VBoxContainer
var _sort: int = 0
## チェックした項目で並べる時の キー(""= 上の SORTS で並べる)と 向き(true = 大きい順)
var _sort_key: String = ""
var _sort_desc: bool = true
var _sort_menu: PopupMenu
var _dir_btn: Button
## [キー, 名前] の並び(creature_panel.pin_sorts)と 値(CreaturePanel.pin_sort_value)
var pin_sorts: Callable
var pin_value: Callable
var _menu_keys: Array = []
var _rows: Array = []           # [{ "c": Creature, "btn", "name", "info", "state", "hp", "food", "happy" }]
var _shown: Array = []          # いま並んでいる くらげ(並び順)
var _refresh_t: float = 0.0
## チェックした項目:Callable(c: Creature) -> Array[[キー, 文]] と、チェックの数(0 の時は 案内を出す)
var pin_items: Callable
var pin_count: Callable
var _pin_hint: Label
const ROW_BG := Color(1, 1, 1, 0.04)
const ROW_HOVER := Color(1, 1, 1, 0.14)
const ROW_SEL := Color(1.0, 0.62, 0.85, 0.25)


func _ready() -> void:
	add_theme_stylebox_override("panel", _box(BG, 8, 14))
	position = Vector2(24, 160)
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
	_sort_btn = _button("", _open_sort_menu)
	head.add_child(_sort_btn)
	_dir_btn = _button("▼", func() -> void:
		_sort_desc = not _sort_desc
		_refresh_t = 0.0)
	_dir_btn.tooltip_text = "大きい順 / 小さい順(チェックした項目で並べている時)"
	head.add_child(_dir_btn)
	_sort_menu = PopupMenu.new()
	_sort_menu.add_theme_font_size_override("font_size", 17)
	_sort_menu.id_pressed.connect(_on_sort_picked)
	add_child(_sort_menu)
	var mem := _button("おもいで", func() -> void: memorial_requested.emit())
	mem.tooltip_text = "一生を おえた くらげたちの ふりかえり"
	head.add_child(mem)
	head.add_child(_button("×", func() -> void: visible = false))
	_pin_hint = _label("", 14, DIM)
	vb.add_child(_pin_hint)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 2)
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows_box)
	visible = false


## 並びのメニュー:ふだんの並び + チェックした項目
func _open_sort_menu() -> void:
	_sort_menu.clear()
	_menu_keys.clear()
	for i in SORTS.size():
		_sort_menu.add_radio_check_item(SORTS[i], i)
		_sort_menu.set_item_checked(i, _sort_key == "" and _sort == i)
	var items: Array = pin_sorts.call() if pin_sorts.is_valid() else []
	_sort_menu.add_separator("チェックした項目")
	if items.is_empty():
		_sort_menu.add_item("(しらべる画面の「くわしく」で ☑ を付けると ここで並べられる)", 999)
		_sort_menu.set_item_disabled(_sort_menu.item_count - 1, true)
	for k in items.size():
		_menu_keys.append(items[k][0])
		_sort_menu.add_radio_check_item("%s 順" % items[k][1], 100 + k)
		_sort_menu.set_item_checked(_sort_menu.item_count - 1, _sort_key == items[k][0])
	var r := _sort_btn.get_global_rect()
	_sort_menu.popup(Rect2i(Vector2i(r.position + Vector2(0, r.size.y)), Vector2i.ZERO))


func _on_sort_picked(id: int) -> void:
	if id >= 100:
		_sort_key = _menu_keys[id - 100]
		_sort_desc = true
	else:
		_sort_key = ""
		_sort = id
	_refresh_t = 0.0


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
	# チェックを はずした項目で 並べていたら ふだんの並びに もどす
	var names := {}
	if pin_sorts.is_valid():
		for it in pin_sorts.call():
			names[it[0]] = it[1]
	if _sort_key != "" and not names.has(_sort_key):
		_sort_key = ""
	if _sort_key != "" and pin_value.is_valid():
		var key := _sort_key
		var vals := {}
		for c in order:
			vals[c] = pin_value.call(c, key)
		var desc := _sort_desc
		# 同じ値なら 生まれた順(並びが ちらちら 入れかわらないように)
		var idx := {}
		for i in order.size():
			idx[order[i]] = i
		order.sort_custom(func(a: Creature, b: Creature) -> bool:
			if vals[a] != vals[b]:
				return vals[a] > vals[b] if desc else vals[a] < vals[b]
			return idx[a] < idx[b])
	else:
		match _sort:
			1:
				order.sort_custom(func(a: Creature, b: Creature) -> bool: return a.food < b.food)
			2:
				order.sort_custom(func(a: Creature, b: Creature) -> bool: return a.hp < b.hp)
			3:
				order.sort_custom(func(a: Creature, b: Creature) -> bool: return a.nickname < b.nickname)
			4:
				order.sort_custom(func(a: Creature, b: Creature) -> bool: return a.mood < b.mood)
	_dir_btn.visible = _sort_key != ""
	_dir_btn.text = "▼ 大きい順" if _sort_desc else "▲ 小さい順"
	var happy := 0
	for c in list:
		if c.is_happy():
			happy += 1
	_title.text = "くらげ一覧  %d匹  (しあわせ %d)" % [list.size(), happy]
	_sort_btn.text = "並び:" + (names[_sort_key] if _sort_key != "" else SORTS[_sort]) + " ▾"
	var n: int = pin_count.call() if pin_count.is_valid() else 0
	_pin_hint.text = "☑ チェックした項目 %d こを 下に表示中(しらべる画面の「くわしく」で えらぶ)" % n if n > 0 \
			else "しらべる画面の「くわしく」で ☑ を付けた項目は、ここにも 1 匹ずつ表示されます"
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
		# 行:上の段(名前・様子・元気・おなか)と、下の段(チェックした項目の札)。クリックで その子を選ぶ
		var btn := PanelContainer.new()
		btn.mouse_filter = Control.MOUSE_FILTER_PASS    # ホイールは スクロールへ通す
		btn.add_theme_stylebox_override("panel", _box(ROW_BG, 5, 4))
		var cc: Creature = c
		btn.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				picked.emit(cc)
				btn.accept_event())
		btn.mouse_entered.connect(func() -> void: btn.set_meta("hover", true); _restyle(btn))
		btn.mouse_exited.connect(func() -> void: btn.set_meta("hover", false); _restyle(btn))
		_rows_box.add_child(btn)
		var rv := VBoxContainer.new()
		rv.add_theme_constant_override("separation", 3)
		rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(rv)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		hb.custom_minimum_size = Vector2(0, 28)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rv.add_child(hb)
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
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 4)
		flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flow.visible = false
		rv.add_child(flow)
		_rows.append({ "c": c, "btn": btn, "name": name_l, "info": info, "state": st, "hp": hp, "food": food, "happy": hap, "flow": flow, "chips": [] })


func _fill(r: Dictionary, sel: bool) -> void:
	var c: Creature = r["c"]
	var name_l: Label = r["name"]
	name_l.text = "%s %s" % [Creature.SEX_MARKS[c.sex], c.nickname]
	name_l.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0) if c.sex == Creature.Sex.MALE else Color(1.0, 0.65, 0.85))
	var kind: String = "赤ちゃん" if c.baby else c.size_name()
	(r["info"] as Label).text = "%s・%s%s%s" % [Creature.TRAIT_NAMES[c.personality], kind, "  ★" if c.rare_look() != "" else "",
			"  ♥" if c.trust >= Creature.TRUST_LIKE else ""]
	var st: String = SHORT_STATES[c.state]
	if c.state == Creature.State.SWIM and c.face() == "sad":
		st = "しょんぼり"
	if c.rival != null:
		st = "けんか中!"
	(r["state"] as Label).text = st
	(r["hp"] as ProgressBar).value = c.hp
	(r["food"] as ProgressBar).value = c.food * 100.0
	(r["happy"] as Label).text = "♪" if c.is_happy() else ("…" if c.mood < Creature.MOOD_LOW else "")
	(r["happy"] as Label).tooltip_text = "きもち %d(%s)" % [roundi(c.mood), Creature.MOOD_NAMES[c.mood_level()]]
	var btn: PanelContainer = r["btn"]
	if btn.get_meta("sel", false) != sel:
		btn.set_meta("sel", sel)
		_restyle(btn)
	_fill_chips(r, pin_items.call(c) if pin_items.is_valid() else [], _sort_key)


func _restyle(btn: PanelContainer) -> void:
	var col := ROW_SEL if btn.get_meta("sel", false) else (ROW_HOVER if btn.get_meta("hover", false) else ROW_BG)
	btn.add_theme_stylebox_override("panel", _box(col, 5, 4))


## チェックした項目を 札にして ならべる(札は 使いまわす)
func _fill_chips(r: Dictionary, items: Array, sort_key: String = "") -> void:
	var flow: HFlowContainer = r["flow"]
	var chips: Array = r["chips"]
	while chips.size() < items.size():
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l := _label("", 14, TEXT)
		chip.add_child(l)
		flow.add_child(chip)
		chips.append(chip)
	for i in chips.size():
		var chip: PanelContainer = chips[i]
		chip.visible = i < items.size()
		if not chip.visible:
			continue
		var key: String = items[i][0]
		var l: Label = chip.get_child(0)
		var text: String = items[i][1]
		if l.text != text:
			l.text = text
		# 並びに使っている項目の札は 明るく ふちを太く
		var on := key == sort_key
		if chip.get_meta("key", "") != key or chip.get_meta("on", false) != on:
			chip.set_meta("key", key)
			chip.set_meta("on", on)
			var col := _chip_color(key)
			var sb := _box(Color(col, 0.38 if on else 0.16), 4, 0)
			sb.content_margin_left = 7
			sb.content_margin_right = 7
			sb.content_margin_top = 1
			sb.content_margin_bottom = 1
			sb.border_color = Color(col, 1.0 if on else 0.55)
			sb.set_border_width_all(2 if on else 1)
			chip.add_theme_stylebox_override("panel", sb)
			l.add_theme_color_override("font_color", col.lerp(Color.WHITE, 0.45))
	flow.visible = not items.is_empty()


## 項目の なかまごとの 札の色
static func _chip_color(key: String) -> Color:
	if key.begins_with("gene_"):
		return Color(0.75, 0.6, 1.0)
	match key:
		"body", "water":
			return Color(0.45, 0.8, 1.0)
		"age":
			return Color(1.0, 0.75, 0.45)
		"standout":
			return Color(0.55, 1.0, 0.6)
		"fight":
			return Color(1.0, 0.5, 0.45)
		"family", "children":
			return Color(1.0, 0.62, 0.85)
	return Color(0.85, 0.9, 1.0)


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
	UiStyle.style_button(b, UiStyle.ACCENT, 8, 8)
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
	return UiStyle.box(bg, radius, margin)
