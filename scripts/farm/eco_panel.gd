extends Control
## 生態系の表示(ecosystem.gd)。
##   - 小さな帯(いつも右上):マリンスノー・栄養塩・植物プランクトン・動物プランクトン・酸素 と、増えている↑ / へっている↓。困った事があると ⚠
##   - くわしい表示(O キー、または帯をクリック):食べものの めぐりの図(流れの速さつき)、3 分ぶんの グラフ、ようす

const BG := Color(0.04, 0.05, 0.08, 0.9)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const GOOD := Color(0.55, 0.95, 0.6)
const BAD := Color(1.0, 0.55, 0.45)
const WARN := Color(1.0, 0.82, 0.4)
## 表示する 5 つ:[きろくの名前, 短い名前, 色]
const ITEMS := [
	["snow", "マリンスノー", Color(0.82, 0.9, 1.0)],
	["nutrient", "栄養塩", Color(0.95, 0.85, 0.5)],
	["phyto", "植物プランクトン", Color(0.45, 1.0, 0.8)],
	["zoo", "動物プランクトン", Color(1.0, 0.6, 0.4)],
	["oxygen", "酸素", Color(0.55, 0.8, 1.0)],
]
const STRIP_W := 600.0
## 名前をクリックすると 画面で さがす(点滅)。くらげ / マリンスノー / 植物・動物プランクトン は 見える。栄養塩・酸素は 水に とけていて 見えない
signal highlight_requested(key: String)
## 帯の 先頭(しんだん)を クリックした
signal diagnosis_requested
## 水そうの しんだん(diagnosis.gd)。帯の 先頭に いちばん 気になる ことを 出す
var diag
var active_key: String = ""
var _meta_frame: int = -1
var _node_rects: Array = []      # [[key, Rect2]](くわしい表示の めぐりの図の 箱)
const DETAIL_SIZE := Vector2(600, 600)

var eco                      # ecosystem.gd
var strip: PanelContainer
var _strip_label: RichTextLabel
var detail: Control
var _detail_open: bool = false
var _refresh_t: float = 0.0
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = get_theme_default_font()
	strip = PanelContainer.new()
	strip.add_theme_stylebox_override("panel", _box(BG, 6, 8))
	strip.custom_minimum_size = Vector2(STRIP_W, 0)
	strip.position = Vector2(1920 - 24 - STRIP_W, 112)
	strip.mouse_filter = Control.MOUSE_FILTER_STOP
	strip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	strip.tooltip_text = "先頭(⚠ / ● 順調)を クリック(I キー)で 水そうの しんだん / 名前を クリックで 画面の中の その物を 点滅させる / それ以外を クリック(O キー)で 生態系のようす"
	strip.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			if Engine.get_process_frames() == _meta_frame:
				return
			toggle())
	add_child(strip)
	_strip_label = RichTextLabel.new()
	_strip_label.bbcode_enabled = true
	_strip_label.fit_content = true
	_strip_label.scroll_active = false
	_strip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_strip_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_strip_label.meta_underlined = false
	_strip_label.meta_clicked.connect(func(meta: Variant) -> void:
		_meta_frame = Engine.get_process_frames()
		if str(meta) == "diag":
			diagnosis_requested.emit()
		else:
			highlight_requested.emit(str(meta)))
	_strip_label.add_theme_font_size_override("normal_font_size", 16)
	strip.add_child(_strip_label)
	detail = Control.new()
	detail.custom_minimum_size = DETAIL_SIZE
	detail.size = DETAIL_SIZE
	detail.position = Vector2(1920 - 24 - DETAIL_SIZE.x, 160)
	detail.mouse_filter = Control.MOUSE_FILTER_STOP
	detail.draw.connect(_draw_detail)
	detail.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			for nr in _node_rects:
				if (nr[1] as Rect2).has_point(e.position):
					highlight_requested.emit(nr[0])
					return)
	detail.visible = false
	add_child(detail)


## くわしい表示を 開いた時に よぶ(同じ 場所に 出る しんだんの 画面を とじる)
var on_open: Callable


func toggle() -> void:
	_detail_open = not _detail_open
	detail.visible = _detail_open
	_refresh_t = 0.0
	if _detail_open and on_open.is_valid():
		on_open.call()


func is_point_over(p: Vector2) -> bool:
	return (strip.visible and strip.get_global_rect().has_point(p)) or (detail.visible and detail.get_global_rect().has_point(p))


func _process(delta: float) -> void:
	if eco == null:
		return
	_refresh_t -= delta
	if _refresh_t > 0.0:
		return
	_refresh_t = 0.5
	var parts := PackedStringArray()
	for it in ITEMS:
		var key: String = it[0]
		var col: Color = it[2]
		var short: String = { "snow": "❄", "nutrient": "栄", "phyto": "植", "zoo": "動", "oxygen": "O₂" }[key]
		var item := "[color=#%s]%s[/color] %s%s" % [col.to_html(false), short, _value_text(key), _arrow_bb(key)]
		# えらんでいる物は 明るい わくで かこむ
		if key == active_key:
			item = "[bgcolor=#ffd84a40]%s[/bgcolor]" % item
		parts.append("[url=%s]%s[/url]" % [key, item])
	_strip_label.text = _diag_head() + "   ".join(parts)
	if detail.visible:
		detail.queue_redraw()


## 帯の 先頭:しんだんの いちばん 気になる こと(クリックで しんだんの 画面)
func _diag_head() -> String:
	if diag == null:
		var w: PackedStringArray = eco.warnings()
		return "[color=#%s]⚠[/color] " % WARN.to_html(false) if w.size() > 0 else ""
	var top: Dictionary = diag.top()
	if top.is_empty():
		return "[url=diag][color=#%s]● 順調[/color][/url]    " % GOOD.to_html(false)
	var col := BAD if int(top["level"]) >= 2 else WARN
	var more := "  ほか%d" % (diag.issues.size() - 1) if diag.issues.size() > 1 else ""
	return "[url=diag][color=#%s]⚠ %s[/color][color=#%s]%s[/color][/url]    " % [col.to_html(false), top["title"], DIM.to_html(false), more]


func _value(key: String) -> float:
	match key:
		"snow":
			return eco.snow
		"nutrient":
			return eco.nutrient
		"phyto":
			return eco.phyto
		"zoo":
			return eco.zoo
	return eco.oxygen


func _value_text(key: String) -> String:
	if key == "oxygen":
		return "%d%%" % roundi(eco.oxygen * 100.0)
	return str(roundi(_value(key)))


## 30 秒前とくらべた 向き。量に対して 5% より大きく変われば ↑↓
func _arrow(key: String) -> int:
	var d: float = eco.trend(key)
	var base := maxf(absf(_value(key)), 20.0) if key != "oxygen" else 1.0
	if d > base * 0.05:
		return 1
	if d < -base * 0.05:
		return -1
	return 0


func _arrow_bb(key: String) -> String:
	match _arrow(key):
		1:
			return "[color=#%s]↑[/color]" % GOOD.to_html(false)
		-1:
			return "[color=#%s]↓[/color]" % BAD.to_html(false)
	return "[color=#%s]→[/color]" % DIM.to_html(false)


# ---------------- くわしい表示 ----------------

func _draw_detail() -> void:
	var c := detail
	c.draw_style_box(_box(BG, 10, 0), Rect2(Vector2.ZERO, DETAIL_SIZE))
	_text(c, Vector2(18, 34), "水そうの生態系", 24, TEXT)
	_text(c, Vector2(DETAIL_SIZE.x - 150, 32), "水温 %d℃" % roundi(eco.water_temp), 17, DIM)
	_text(c, Vector2(18, 58), "箱を クリックすると 水そうの中で 点滅して 見つけやすくなる", 13, DIM)
	# ---- めぐりの図(わの形)----
	var center := Vector2(DETAIL_SIZE.x / 2.0, 205)
	var rx := 215.0
	var ry := 125.0
	var nodes := [
		["くらげ", Color(1.0, 0.65, 0.85), str(_jelly_count())],
		["マリンスノー", ITEMS[0][2], _value_text("snow") + _arrow_txt("snow")],
		["栄養塩", ITEMS[1][2], _value_text("nutrient") + _arrow_txt("nutrient")],
		["植物プランクトン", ITEMS[2][2], _value_text("phyto") + _arrow_txt("phyto")],
		["動物プランクトン", ITEMS[3][2], _value_text("zoo") + _arrow_txt("zoo")],
	]
	# 流れ(1 分あたり):くらげ→スノー=出した、スノー→栄養塩=分解、栄養塩→植物=増えた、植物→動物=(数の変化)、動物→くらげ=食べた
	var flows := [
		"出す %d/分" % roundi(eco.excrete_rate * 60.0),
		"微生物が分解 %d/分" % roundi(eco.decomp_rate * 60.0),
		"増える %d/分" % roundi(eco.grow_rate * 60.0),
		"食べて増える",
		"食べる %d/分" % roundi(eco.eaten_rate * 60.0),
	]
	var keys := ["jelly", "snow", "nutrient", "phyto", "zoo"]
	_node_rects.clear()
	var pts: Array[Vector2] = []
	for i in nodes.size():
		var a := -PI / 2.0 + TAU * i / nodes.size()
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	for i in nodes.size():
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % nodes.size()]
		var d := (p1 - p0).normalized()
		var a0 := p0 + d * 58.0
		var a1 := p1 - d * 58.0
		c.draw_line(a0, a1, Color(1, 1, 1, 0.35), 2.0, true)
		var n := Vector2(-d.y, d.x)
		c.draw_colored_polygon(PackedVector2Array([a1, a1 - d * 10.0 + n * 6.0, a1 - d * 10.0 - n * 6.0]), Color(1, 1, 1, 0.5))
		var mid := (a0 + a1) / 2.0 + (mid_out(center, (a0 + a1) / 2.0)) * 14.0
		var tw := _font.get_string_size(flows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		_text(c, mid - Vector2(tw / 2.0, -5.0), flows[i], 14, DIM)
	for i in nodes.size():
		var nd: Array = nodes[i]
		var p: Vector2 = pts[i]
		var r := Rect2(p - Vector2(70, 26), Vector2(140, 52))
		_node_rects.append([keys[i], r])
		var nb := _box(Color(nd[1], 0.16), 8, 0)
		if keys[i] == active_key:
			# えらんでいる物:黄色く 光る わく
			nb.border_color = Color(1.0, 0.85, 0.3, 0.9)
			nb.set_border_width_all(2)
		c.draw_style_box(nb, r)
		var lw := _font.get_string_size(nd[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		_text(c, Vector2(p.x - lw / 2.0, p.y - 4), nd[0], 15, nd[1])
		var vw := _font.get_string_size(nd[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		_text(c, Vector2(p.x - vw / 2.0, p.y + 18), nd[2], 17, TEXT)
	# まん中:酸素と微生物
	_bar(c, Rect2(center + Vector2(-90, -18), Vector2(180, 10)), eco.oxygen, ITEMS[4][2] if eco.oxygen >= eco.O2_LOW else BAD, "酸素 %d%%" % roundi(eco.oxygen * 100.0))
	_bar(c, Rect2(center + Vector2(-90, 22), Vector2(180, 10)), eco.microbes, Color(0.8, 0.75, 1.0), "微生物の活発さ %d%%" % roundi(eco.microbes * 100.0))
	# ---- グラフ(3 分)----
	var gy := 360.0
	_text(c, Vector2(18, gy), "この 3 分の うつりかわり", 16, DIM)
	var gw := (DETAIL_SIZE.x - 36.0 - 4 * 10.0) / 5.0
	for i in ITEMS.size():
		var it: Array = ITEMS[i]
		var r := Rect2(Vector2(18 + i * (gw + 10.0), gy + 10), Vector2(gw, 70))
		c.draw_rect(r, Color(1, 1, 1, 0.05))
		var hist: Array = eco.history.get(it[0], [])
		if hist.size() >= 2:
			var mx := 1.0 if it[0] == "oxygen" else maxf(hist.max(), 10.0)
			var line := PackedVector2Array()
			for k in hist.size():
				var x := r.position.x + r.size.x * k / float(eco.HISTORY_N - 1)
				var y := r.end.y - r.size.y * clampf(float(hist[k]) / mx, 0.0, 1.0)
				line.append(Vector2(x, y))
			c.draw_polyline(line, it[2], 2.0, true)
		_text(c, r.position + Vector2(0, r.size.y + 18), it[1], 13, it[2])
		_text(c, r.position + Vector2(0, r.size.y + 36), _value_text(it[0]) + _arrow_txt(it[0]), 15, TEXT)
	# ---- ようす ----
	var sy := 504.0
	var cl: float = eco.cleanliness()
	var clean_line := "水の きれいさ %d%%(%s)" % [roundi(cl * 100.0), eco.cleanliness_name()]
	clean_line += "  そうじ役 %d匹が きょう よごれを %d 食べた" % [eco.cleaner_count, eco.cleaned_today] if eco.cleaner_count > 0 else "  そうじ役(エビ・貝)は いない"
	_text(c, Vector2(18, sy), clean_line, 15, GOOD if cl >= 0.75 else (WARN if cl < 0.4 else TEXT))
	var food_line := "えさ:動物プランクトンが 1 分に %+d、くらげ・カニが %d 食べた" % [roundi(eco.trend("zoo") * 2.0), roundi(eco.eaten_rate * 60.0)]
	_text(c, Vector2(18, sy + 22), food_line, 15, TEXT)
	var w: PackedStringArray = eco.warnings()
	if w.is_empty():
		_text(c, Vector2(18, sy + 48), "● めぐりは 順調", 16, GOOD)
	else:
		for k in mini(w.size(), 2):
			_text(c, Vector2(18, sy + 48 + k * 22), "⚠ " + w[k], 16, WARN)


func mid_out(center: Vector2, p: Vector2) -> Vector2:
	return (p - center).normalized()


func _jelly_count() -> int:
	var f := get_tree().current_scene
	if f != null and "creatures" in f:
		return f.creatures.creatures.size()
	return 0


func _arrow_txt(key: String) -> String:
	match _arrow(key):
		1:
			return " ↑"
		-1:
			return " ↓"
	return ""


func _bar(c: Control, r: Rect2, v: float, col: Color, label: String) -> void:
	_text(c, r.position + Vector2(0, -4), label, 14, DIM)
	c.draw_rect(Rect2(r.position + Vector2(0, 2), r.size), Color(1, 1, 1, 0.1))
	c.draw_rect(Rect2(r.position + Vector2(0, 2), Vector2(r.size.x * clampf(v, 0.0, 1.0), r.size.y)), col)


func _text(c: Control, p: Vector2, s: String, size: int, col: Color) -> void:
	c.draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _box(bg: Color, radius: int, margin: float) -> StyleBoxFlat:
	return UiStyle.box(bg, radius, margin)
