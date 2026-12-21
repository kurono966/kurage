extends Control
## 研究の 表示(research.gd)。
##   - 小さな帯(いつも 左上):いまの 研究と すすみ具合。えらんでいない時は「研究を えらぼう」。クリック(K キー)で 研究の 一覧
##   - 一覧:段階ごとの 列に 研究の ボタン。えらべる 研究を クリックすると その研究を はじめる。マウスを 乗せると くわしい 説明
##   - 発見:見つけた 発見は 名前、まだの 発見は「？？？」。マウスを 乗せると 見つけた こと / ヒント
##   - かくれた 研究は、その 発見を するまで「？？？」

const Research := preload("res://scripts/farm/research.gd")
const BG := Color(0.04, 0.05, 0.08, 0.94)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const DONE_COL := Color(0.55, 0.95, 0.6)
const CUR_COL := Color(1.0, 0.62, 0.85)
const OPEN_COL := Color(0.6, 0.85, 1.0)
const LOCK_COL := Color(0.45, 0.48, 0.56)
const PANEL_SIZE := Vector2(1180, 760)
const FIND_COL := Color(1.0, 0.85, 0.5)
const TIER_NAMES := ["", "段階 1", "段階 2", "段階 3", "段階 4"]

signal chosen(id: String)
signal notebook_requested

var research                       ## research.gd
var label_of: Callable             ## 物質の 名前 → 表示名
var strip: PanelContainer
var _strip_label: Label
var _strip_bar: ProgressBar
var panel: PanelContainer
var _head: Label
var _detail: Label
var _buttons: Dictionary = {}      ## id → Button
var _finds: Dictionary = {}        ## 発見の id → Button
var _find_head: Label
var _hover: String = ""
var _hover_find: String = ""
var _refresh_t: float = 0.0
## くらげ一覧が 開いている時は 帯を かくす(同じ 場所に 出るので)
var hide_strip: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# ---- 帯 ----
	strip = PanelContainer.new()
	strip.add_theme_stylebox_override("panel", _box(Color(0.04, 0.05, 0.08, 0.8), 6, 8))
	strip.position = Vector2(24, 160)
	strip.custom_minimum_size = Vector2(380, 0)
	strip.mouse_filter = Control.MOUSE_FILTER_STOP
	strip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	strip.tooltip_text = "クリック(K キー)で 研究の 一覧"
	strip.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			toggle())
	add_child(strip)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 3)
	svb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(svb)
	_strip_label = _label("", 16, TEXT)
	svb.add_child(_strip_label)
	_strip_bar = ProgressBar.new()
	_strip_bar.show_percentage = false
	_strip_bar.custom_minimum_size = Vector2(360, 6)
	_strip_bar.max_value = 1.0
	_strip_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = CUR_COL
	_strip_bar.add_theme_stylebox_override("fill", fill)
	var bgb := StyleBoxFlat.new()
	bgb.bg_color = Color(1, 1, 1, 0.08)
	_strip_bar.add_theme_stylebox_override("background", bgb)
	svb.add_child(_strip_bar)
	# ---- 一覧 ----
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(BG, 10, 18))
	panel.custom_minimum_size = PANEL_SIZE
	panel.position = Vector2((1920.0 - PANEL_SIZE.x) / 2.0, 170)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	var title_row := HBoxContainer.new()
	vb.add_child(title_row)
	var title := _label("研究", 26, TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var note := Button.new()
	note.text = "観察ノート [J]"
	note.focus_mode = Control.FOCUS_NONE
	note.pressed.connect(func() -> void: notebook_requested.emit())
	title_row.add_child(note)
	var close := Button.new()
	close.text = "とじる [K]"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle)
	title_row.add_child(close)
	_head = _label("", 16, DIM)
	vb.add_child(_head)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(cols)
	for tier in range(1, 5):
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 6)
		col.custom_minimum_size = Vector2(275, 0)
		cols.add_child(col)
		col.add_child(_label(TIER_NAMES[tier], 17, DIM))
		for p in Research.PROJECTS:
			if int(p["tier"]) != tier:
				continue
			var id: String = p["id"]
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(275, 58)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.add_theme_font_size_override("font_size", 15)
			b.pressed.connect(func() -> void: chosen.emit(id))
			b.mouse_entered.connect(func() -> void:
				_hover = id
				_refresh())
			b.mouse_exited.connect(func() -> void:
				if _hover == id:
					_hover = ""
					_refresh())
			col.add_child(b)
			_buttons[id] = b
	# ---- 発見 ----
	_find_head = _label("", 17, FIND_COL)
	vb.add_child(_find_head)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	vb.add_child(grid)
	for d in Research.DISCOVERIES:
		var fid: String = d["id"]
		var fb := Button.new()
		fb.focus_mode = Control.FOCUS_NONE
		fb.custom_minimum_size = Vector2(184, 34)
		fb.add_theme_font_size_override("font_size", 14)
		fb.clip_text = true
		fb.mouse_entered.connect(func() -> void:
			_hover_find = fid
			_refresh())
		fb.mouse_exited.connect(func() -> void:
			if _hover_find == fid:
				_hover_find = ""
				_refresh())
		grid.add_child(fb)
		_finds[fid] = fb
	_detail = _label("", 16, TEXT)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.custom_minimum_size = Vector2(PANEL_SIZE.x - 40, 72)
	vb.add_child(_detail)


func toggle() -> void:
	panel.visible = not panel.visible
	if panel.visible:
		move_to_front()
	_refresh()


func is_open() -> bool:
	return panel.visible


func is_point_over(p: Vector2) -> bool:
	return (strip.visible and strip.get_global_rect().has_point(p)) or (panel.visible and panel.get_global_rect().has_point(p))


func _process(delta: float) -> void:
	if research == null:
		return
	_refresh_t -= delta
	if _refresh_t > 0.0:
		return
	_refresh_t = 0.25
	_refresh()


func _refresh() -> void:
	if research == null:
		return
	var r = research
	# 帯
	var all_done: bool = r.done_count() >= Research.PROJECTS.size()
	strip.visible = not r.dev and not all_done and not hide_strip
	if r.current != "":
		var p := Research.project(r.current)
		var left: float = (float(p["cost"]) - r.progress_of(r.current)) / maxf(r.rate, 0.01)
		_strip_label.text = "研究中:%s  %d%%  (あと %d秒)  [K]" % [p["name"], roundi(r.ratio_of(r.current) * 100.0), ceili(left)]
		_strip_label.add_theme_color_override("font_color", TEXT)
		_strip_bar.value = r.ratio_of(r.current)
	else:
		# えらんでいない:目立つ色で さそう(たくわえは 次の研究に すぐ入る)
		var blink := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 250.0)
		_strip_label.text = "研究を えらぼう [K]" + ("  (たくわえ %d)" % roundi(r.stored) if r.stored >= 1.0 else "")
		_strip_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.4, blink))
		_strip_bar.value = 0.0
	strip.reset_size()
	if not panel.visible:
		return
	var per_happy: float = Research.RATE_PER_HAPPY * (Research.PERK_RATE if r.is_done("light_lang") else 1.0)
	_head.text = "研究力 %.1f / 秒(いつも %.1f + しあわせな くらげ 1 匹ごとに %.2f)   たくわえ %d   完了 %d / %d   赤ちゃんが うまれると +%d、おとなになると +%d" % [
		r.rate, Research.RATE_BASE, per_happy, roundi(r.stored), r.done_count(), Research.PROJECTS.size(),
		roundi(r.born_bonus()), roundi(r.grow_bonus())]
	for id in _buttons:
		var b: Button = _buttons[id]
		var p := Research.project(id)
		var state := ""
		var col := LOCK_COL
		if r.hidden(id):
			b.text = "？？？\nかくれた 研究(発見で あらわれる)"
			b.disabled = true
			b.add_theme_color_override("font_disabled_color", LOCK_COL)
			var hs := _box(Color(LOCK_COL, 0.03), 6, 8)
			hs.border_color = Color(LOCK_COL, 0.25)
			hs.set_border_width_all(1)
			for s in ["normal", "disabled", "pressed", "hover"]:
				b.add_theme_stylebox_override(s, hs)
			continue
		if r.is_done(id):
			state = "✔ 完了"
			col = DONE_COL
		elif r.current == id:
			state = "研究中 %d%%" % roundi(r.ratio_of(id) * 100.0)
			col = CUR_COL
		elif r.available(id):
			var pv: float = r.progress_of(id)
			state = "ひらめき %d" % roundi(float(p["cost"])) + ("(とちゅう %d%%)" % roundi(r.ratio_of(id) * 100.0) if pv > 0.0 else "")
			col = OPEN_COL
		else:
			state = "🔒 " + _needs_text(p)
		b.text = "%s\n%s" % [p["name"], state]
		b.disabled = not r.available(id) or r.current == id
		b.add_theme_color_override("font_color", col)
		b.add_theme_color_override("font_disabled_color", col)
		b.add_theme_color_override("font_hover_color", TEXT)
		var sb := _box(Color(col, 0.10 if col != LOCK_COL else 0.04), 6, 8)
		sb.border_color = Color(col, 0.9 if r.current == id else 0.35)
		sb.set_border_width_all(2 if r.current == id else 1)
		for s in ["normal", "disabled", "pressed"]:
			b.add_theme_stylebox_override(s, sb)
		var hv := sb.duplicate()
		hv.bg_color = Color(col, 0.22)
		b.add_theme_stylebox_override("hover", hv)
	# 発見
	_find_head.text = "発見 %d / %d   水そうを よく 見よう。しらべるツール(R)で 見た 物や、はじめての できごとで 見つかる(ひらめき+関係する 研究が すすむ)" % [
		r.found.size(), Research.DISCOVERIES.size()]
	for fid in _finds:
		var fb: Button = _finds[fid]
		var d := Research.discovery(fid)
		var got: bool = r.is_found(fid)
		fb.text = ("★ " + d["name"]) if got else "？？？"
		var fc := FIND_COL if got else LOCK_COL
		fb.add_theme_color_override("font_color", fc)
		fb.add_theme_color_override("font_hover_color", TEXT)
		var fs := _box(Color(fc, 0.12 if got else 0.04), 6, 6)
		fs.border_color = Color(fc, 0.4)
		fs.set_border_width_all(1)
		for s in ["normal", "pressed"]:
			fb.add_theme_stylebox_override(s, fs)
		var fh := fs.duplicate()
		fh.bg_color = Color(fc, 0.22)
		fb.add_theme_stylebox_override("hover", fh)
	if _hover_find != "":
		var d := Research.discovery(_hover_find)
		if r.is_found(_hover_find):
			_detail.text = "★ %s(%d日目):%s%s" % [d["name"], int(r.found[_hover_find]), d["text"], _boost_text(d)]
		else:
			_detail.text = "？？？  ヒント:%s%s" % [d["hint"], _boost_text(d)]
		return
	var show: String = _hover if _hover != "" else r.current
	if r.hidden(show):
		show = ""
	if show == "":
		_detail.text = "研究を えらぶと、くらげが しあわせな ほど はやく すすむ。マウスを 乗せると くわしい 説明"
	else:
		var p := Research.project(show)
		var un := Research.unlock_names(p, label_of)
		var t := "%s:%s" % [p["name"], p["desc"]] + ("\n使えるようになる:" + un if un != "" else "")
		if not (p["needs"] as Array).is_empty():
			t += "   さきに ひつよう:" + _needs_text(p, true)
		_detail.text = t


## 発見で すすむ 研究(表示用)
func _boost_text(d: Dictionary) -> String:
	var parts := PackedStringArray()
	for pid in d["boost"]:
		var p := Research.project(pid)
		if not p.is_empty():
			parts.append(p["name"])
	return ("\n見つけると:ひらめき +%d" % roundi(float(d["bonus"]))) + ("、すすむ 研究:" + "・".join(parts) if not parts.is_empty() else "")


## 前の研究の 名前(all = false なら まだ 終わっていない物だけ)
func _needs_text(p: Dictionary, all: bool = false) -> String:
	var parts := PackedStringArray()
	for n in p["needs"]:
		if all or not research.is_done(n):
			parts.append(Research.project(n)["name"])
	return "・".join(parts)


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
