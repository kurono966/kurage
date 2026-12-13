extends Control
## 進化の表示(G キー)。くらげ 集団の 形質の いま(平均・最小〜最大)、世代ごとの うつりかわり、
## 日ごとの うつりかわり、突然変異の記録、生まれた数・おほしさまになった数。
## 形質の行を クリックすると その形質の グラフになる。

const Genetics := preload("res://scripts/creatures/genetics.gd")
const PopulationScript := preload("res://scripts/farm/population.gd")
const BG := Color(0.04, 0.05, 0.08, 0.97)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const ACCENT := Color(1.0, 0.62, 0.85)
const UP := Color(0.55, 0.95, 0.6)
const DOWN := Color(1.0, 0.6, 0.45)
const SIZE := Vector2(1120, 820)
const ROW_Y := 118.0
const ROW_H := 34.0
const BAR_X := 230.0
const BAR_W := 280.0
const LO := 0.6
const HI := 1.6
## 表の幅(行のクリック・ハイライト)と 右の説明の左はし
const TABLE_W := 660.0
const DESC_X := 690.0

var population            # population.gd
var creatures             # CreatureWorld
var selected: String = "heat"
var _refresh_t: float = 0.0
var _font: Font
var _box_rect: Rect2


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = get_theme_default_font()
	_box_rect = Rect2(Vector2((1920.0 - SIZE.x) / 2.0, 150.0), SIZE)
	visible = false


func toggle() -> void:
	visible = not visible
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func is_point_over(p: Vector2) -> bool:
	return visible and _box_rect.has_point(p)


func _input(e: InputEvent) -> void:
	if not visible:
		return
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var p := get_local_mouse_position()
		if not _box_rect.has_point(p):
			return
		var lp := p - _box_rect.position
		# とじるボタン
		if Rect2(SIZE.x - 50, 12, 38, 34).has_point(lp):
			toggle()
			get_viewport().set_input_as_handled()
			return
		for i in Genetics.ORDER.size():
			if Rect2(16, ROW_Y + i * ROW_H - 4, TABLE_W, ROW_H).has_point(lp):
				selected = Genetics.ORDER[i]
				queue_redraw()
				get_viewport().set_input_as_handled()
				return


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.5
		queue_redraw()


func _draw() -> void:
	if population == null or creatures == null:
		return
	var o := _box_rect.position
	draw_style_box(_box(BG, 12), _box_rect)
	var list: Array = creatures.creatures
	var gens: Array = population.gen_stats.keys()
	var max_gen := 1
	for g in gens:
		max_gen = maxi(max_gen, int(g))
	_text(o + Vector2(22, 40), "くらげの進化", 26, ACCENT)
	_text(o + Vector2(SIZE.x - 40, 40), "×", 26, DIM)
	var d: Dictionary = population.deaths
	var line := "いま %d匹    いちばん新しい世代 %d代目    生まれた %d匹    おほしさま %d匹(寿命 %d・サメ %d・そのほか %d)    突然変異 %d回" % [
		list.size(), max_gen, population.births, population.death_total(), int(d.get("old", 0)), int(d.get("shark", 0)),
		population.death_total() - int(d.get("old", 0)) - int(d.get("shark", 0)), population.mutation_count]
	_text(o + Vector2(22, 72), line, 15, DIM)
	# ---- 形質の表 ----
	_text(o + Vector2(22, ROW_Y - 14), "形質", 14, DIM)
	_text(o + Vector2(BAR_X, ROW_Y - 14), "いまの集団(線=最小〜最大 ●=平均 |=1.00)", 14, DIM)
	_text(o + Vector2(BAR_X + BAR_W + 20, ROW_Y - 14), "平均  1代目から", 14, DIM)
	var summ: Dictionary = PopulationScript.summary(list)
	for i in Genetics.ORDER.size():
		var l: String = Genetics.ORDER[i]
		var y := o.y + ROW_Y + i * ROW_H
		var sel := l == selected
		if sel:
			draw_rect(Rect2(o.x + 12, y - 4, TABLE_W, ROW_H - 2), Color(1, 0.62, 0.85, 0.12))
		_text(Vector2(o.x + 22, y + 20), Genetics.TRAITS[l]["name"], 17, ACCENT if sel else TEXT)
		var bx := o.x + BAR_X
		var by := y + 14
		draw_line(Vector2(bx, by), Vector2(bx + BAR_W, by), Color(1, 1, 1, 0.12), 2.0)
		var one := bx + _fx(1.0)
		draw_line(Vector2(one, by - 9), Vector2(one, by + 9), Color(1, 1, 1, 0.35), 1.0)
		if summ.has(l):
			var s: Array = summ[l]
			draw_line(Vector2(bx + _fx(s[1]), by), Vector2(bx + _fx(s[2]), by), Color(0.6, 0.85, 1.0, 0.8), 4.0)
			# 一匹ずつの点
			for c in list:
				var v: float = c.traits.get(l, 1.0)
				draw_rect(Rect2(bx + _fx(v) - 1, by - 7, 2, 4), Color(1, 1, 1, 0.35))
			draw_circle(Vector2(bx + _fx(s[0]), by), 6.0, ACCENT)
			_text(Vector2(bx + BAR_W + 20, y + 20), "%.2f" % s[0], 16, TEXT)
			var g1: Array = population.gen_means(l)
			if g1.size() > 0:
				var diff: float = s[0] - float(g1[0][1])
				var col := DIM
				if diff > 0.03:
					col = UP
				elif diff < -0.03:
					col = DOWN
				_text(Vector2(bx + BAR_W + 76, y + 20), "%+.2f" % diff, 16, col)
	# ---- 右:えらんだ形質の説明 ----
	var rx := o.x + DESC_X
	var t: Dictionary = Genetics.TRAITS[selected]
	_text(Vector2(rx, o.y + ROW_Y + 6), t["name"], 20, ACCENT)
	_text(Vector2(rx, o.y + ROW_Y + 36), "高いと:" + t["good"], 14, UP)
	_text(Vector2(rx, o.y + ROW_Y + 58), "かわりに:" + t["bad"], 14, DOWN)
	_text(Vector2(rx, o.y + ROW_Y + 88), "行をクリックで グラフの形質を かえる", 13, DIM)
	# ---- グラフ:世代ごと / 日ごと ----
	var gy := o.y + ROW_Y + Genetics.ORDER.size() * ROW_H + 26
	var gw := (SIZE.x - 66) / 2.0
	var r1 := Rect2(o.x + 22, gy + 22, gw, 150)
	var r2 := Rect2(o.x + 44 + gw, gy + 22, gw, 150)
	_text(Vector2(r1.position.x, gy + 12), "%s:世代ごとの平均(生まれた子)" % t["name"], 15, DIM)
	_text(Vector2(r2.position.x, gy + 12), "%s:日ごとの集団(線 = 平均、帯 = 最小〜最大)" % t["name"], 15, DIM)
	_chart_bg(r1)
	_chart_bg(r2)
	var gm: Array = population.gen_means(selected)
	if gm.size() >= 1:
		var n := gm.size()
		var pts := PackedVector2Array()
		for k in n:
			var x := r1.position.x + (r1.size.x * k / float(maxi(n - 1, 1)) if n > 1 else r1.size.x / 2.0)
			pts.append(Vector2(x, _gy(r1, gm[k][1])))
		if n > 1:
			draw_polyline(pts, ACCENT, 2.0, true)
		for k in n:
			draw_circle(pts[k], 3.5, ACCENT)
		_text(Vector2(r1.position.x, r1.end.y + 16), "1代目", 12, DIM)
		_text(Vector2(r1.end.x - 50, r1.end.y + 16), "%d代目" % int(gm[n - 1][0]), 12, DIM)
	var dh: Array = population.day_hist
	var hist := []
	for e in dh:
		if e.has(selected):
			hist.append(e)
	if hist.size() >= 1:
		var n := hist.size()
		var band := PackedVector2Array()
		var mean := PackedVector2Array()
		for k in n:
			var x := r2.position.x + (r2.size.x * k / float(maxi(n - 1, 1)) if n > 1 else r2.size.x / 2.0)
			band.append(Vector2(x, _gy(r2, hist[k][selected][2])))
			mean.append(Vector2(x, _gy(r2, hist[k][selected][0])))
		for k in range(n - 1, -1, -1):
			var x := r2.position.x + (r2.size.x * k / float(maxi(n - 1, 1)) if n > 1 else r2.size.x / 2.0)
			band.append(Vector2(x, _gy(r2, hist[k][selected][1])))
		if n > 1:
			draw_colored_polygon(band, Color(0.6, 0.85, 1.0, 0.18))
			draw_polyline(mean, Color(0.6, 0.85, 1.0), 2.0, true)
		else:
			draw_circle(mean[0], 3.5, Color(0.6, 0.85, 1.0))
		_text(Vector2(r2.position.x, r2.end.y + 16), "%d日目" % int(hist[0]["day"]), 12, DIM)
		_text(Vector2(r2.end.x - 60, r2.end.y + 16), "%d日目" % int(hist[n - 1]["day"]), 12, DIM)
	else:
		_text(r2.position + Vector2(12, 80), "1 日たつと 記録が はじまる", 14, DIM)
	# ---- 突然変異の記録 ----
	var my := r1.end.y + 44
	_text(Vector2(o.x + 22, my), "突然変異の記録(新しい順)", 15, DIM)
	var log: Array = population.mutation_log
	if log.is_empty():
		_text(Vector2(o.x + 22, my + 26), "まだない(子どもが生まれる時に ときどき起きる)", 14, DIM)
	for k in mini(log.size(), 4):
		var m: Dictionary = log[k]
		var lname: String = Genetics.TRAITS[m["locus"]]["name"] if Genetics.TRAITS.has(m["locus"]) else {"horn": "角", "wing": "羽"}.get(m["locus"], m["locus"])
		var kind: String = { "小": "少し", "大": "大きく", "反転": "反対がわへ", "見た目": "" }.get(m["kind"], "")
		var txt: String
		if m["kind"] == "見た目":
			txt = "%d日目  %s(%d代目)  %s の遺伝子が 変わった" % [m["day"], m["name"], m["gen"], lname]
		else:
			txt = "%d日目  %s(%d代目)  %s  %.2f → %.2f(%s)" % [m["day"], m["name"], m["gen"], lname, m["from"], m["to"], kind]
		var col := TEXT
		if m["kind"] != "見た目":
			col = UP if float(m["to"]) > float(m["from"]) else DOWN
		_text(Vector2(o.x + 22 + (k % 2) * (SIZE.x / 2.0 - 10), my + 26 + (k / 2) * 22), txt, 14, col)


func _fx(v: float) -> float:
	return clampf((v - LO) / (HI - LO), 0.0, 1.0) * BAR_W


func _gy(r: Rect2, v: float) -> float:
	return r.end.y - clampf((v - LO) / (HI - LO), 0.0, 1.0) * r.size.y


func _chart_bg(r: Rect2) -> void:
	draw_rect(r, Color(1, 1, 1, 0.04))
	for v in [0.8, 1.0, 1.2, 1.4]:
		var y := _gy(r, v)
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(1, 1, 1, 0.12 if v == 1.0 else 0.05), 1.0)
		_text(Vector2(r.position.x - 2 + r.size.x - 34, y - 3), "%.1f" % v, 11, Color(1, 1, 1, 0.3))


func _text(p: Vector2, s: String, size: int, col: Color) -> void:
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _box(bg: Color, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	return s
