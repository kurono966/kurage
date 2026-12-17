extends RefCounted
## うごかすツール:範囲の 中の 物質を ドラッグで べつの場所へ うごかす。形は 円・四角・なげなわ(もう一度 V で かえる)。
##   円:ホイールで 円の 大きさを かえ、クリックして そのまま ドラッグ すると、マウスの まわりの 円の中が すぐ うごく(はなすと おく)
##   四角・なげなわ:1. 何もない所から ドラッグで 範囲を えらぶ(四角は かどから かどへ、なげなわは ぐるっと かこむ)
##                  2. えらんだ 範囲の中から ドラッグで うごかす。続けて 何回でも うごかせる
##   どちらも ドラッグ中は うごかす先に 物質の かげ(ドット)が ついてくる。右クリック・ほかの ツールで やめる
## うごくのは 空気でない セルだけ(水・砂・木・氷・植物…)。うごかした 後の 元の場所は 空気になり、
## うごかす先の 物は 上書きされる。こわれない壁・生き物の体は うごかさず、その上にも 書かない(書けない セルは 元の場所に のこる)。
## 装置は 本体が ぜんぶ 範囲に 入っている時だけ いっしょに うごく(とちゅうで 切れた 装置の セルは のこす)。
## 範囲の中の くらげ・サメ・カニ・おもちゃも いっしょに うごく。セルは GPU から 読んで(request_cells)、かわった所だけ 書く(write_cells)

const PowerScript := preload("res://scripts/farm/power.gd")

enum Shape { CIRCLE, RECT, LASSO }
const SHAPE_NAMES := ["円", "四角", "なげなわ"]
enum St { IDLE, SELECTING, SELECTED, DRAGGING, WAITING }
const MIN_SIZE := 2.0           # これより 小さい 範囲は えらばない(セル)
const MAX_CELLS := 60000        # 一度に うごかせる セルの数
const RADIUS_MIN := 2.0         # 円の 大きさ(半径・セル)
const RADIUS_MAX := 60.0

var shape: int = Shape.CIRCLE
## 円の 半径(ホイールで かえる)
var radius: float = 10.0
var state: int = St.IDLE
var farm: Node
## えらんだ 範囲(セルの 座標)。円:_center, _r / 四角:_rect / なげなわ:_poly
var _center: Vector2 = Vector2.ZERO
var _r: float = 0.0
var _rect: Rect2 = Rect2()
var _poly: PackedVector2Array = PackedVector2Array()
var _a: Vector2 = Vector2.ZERO
var _b: Vector2 = Vector2.ZERO
var _grab_from: Vector2 = Vector2.ZERO
var offset: Vector2i = Vector2i.ZERO
var _ghost: ImageTexture = null
var _ghost_box: Rect2i = Rect2i()
## 最後に うごかした セルの数(試験・表示用)
var last_moved: int = 0
var last_blocked: int = 0


func _init(f: Node) -> void:
	farm = f


func shape_name() -> String:
	return SHAPE_NAMES[shape]


func next_shape() -> void:
	shape = (shape + 1) % SHAPE_NAMES.size()
	cancel()


## ホイール:円を 大きく(up)・小さく
func change_radius(up: bool) -> void:
	var step := maxf(1.0, radius * 0.12)
	radius = clampf(radius + (step if up else -step), RADIUS_MIN, RADIUS_MAX)


## 円で、マウスの まわりを すぐ うごかす 形か
func is_quick() -> bool:
	return shape == Shape.CIRCLE


func cancel() -> void:
	state = St.IDLE
	_ghost = null
	offset = Vector2i.ZERO


func has_selection() -> bool:
	return state == St.SELECTED or state == St.DRAGGING or state == St.WAITING


# ---------------- 範囲 ----------------

## 点(セルの まん中)が 範囲に 入っているか。off だけ ずらした 範囲で しらべる
func contains(p: Vector2, off: Vector2 = Vector2.ZERO) -> bool:
	var q := p - off
	match shape:
		Shape.CIRCLE:
			return q.distance_to(_center) <= _r
		Shape.RECT:
			return _rect.has_point(q)
	return _poly.size() >= 3 and Geometry2D.is_point_in_polygon(q, _poly)


## 範囲を かこむ 四角(セル。世界の中に おさめる)
func bounds() -> Rect2i:
	var r: Rect2
	match shape:
		Shape.CIRCLE:
			r = Rect2(_center - Vector2(_r, _r), Vector2(_r, _r) * 2.0)
		Shape.RECT:
			r = _rect
		_:
			r = Rect2(_poly[0], Vector2.ZERO)
			for p in _poly:
				r = r.expand(p)
	var w: int = farm.sim.width
	var h: int = farm.sim.height
	var a := Vector2i(floori(r.position.x), floori(r.position.y))
	var e := Vector2i(ceili(r.end.x) + 1, ceili(r.end.y) + 1)
	return Rect2i(a, e - a).intersection(Rect2i(0, 0, w, h))


func _make_selection() -> bool:
	match shape:
		Shape.CIRCLE:
			_center = _a
			_r = _a.distance_to(_b)
			return _r >= MIN_SIZE
		Shape.RECT:
			_rect = Rect2(_a, Vector2.ZERO).expand(_b)
			return _rect.size.x >= MIN_SIZE and _rect.size.y >= MIN_SIZE
	if _poly.size() < 3:
		return false
	var box := Rect2(_poly[0], Vector2.ZERO)
	for p in _poly:
		box = box.expand(p)
	return box.size.x >= MIN_SIZE and box.size.y >= MIN_SIZE


func _shift_selection(off: Vector2) -> void:
	_center += off
	_rect.position += off
	for i in _poly.size():
		_poly[i] += off


# ---------------- マウス ----------------

## 左ボタンを おした(cell = マウスの セル)
func press(cell: Vector2) -> void:
	if state == St.WAITING:
		return
	# 円:マウスの まわりを その場で えらんで すぐ ドラッグ
	if is_quick():
		_center = cell
		_r = radius
		state = St.SELECTED
	if state == St.SELECTED and contains(cell):
		state = St.DRAGGING
		_grab_from = cell
		offset = Vector2i.ZERO
		_ghost = null
		farm.sim.request_cells(_on_cells_ghost)
		return
	state = St.SELECTING
	_a = cell
	_b = cell
	_poly = PackedVector2Array([cell])


## 毎フレーム(マウスの セル)
func update(cell: Vector2) -> void:
	match state:
		St.SELECTING:
			_b = cell
			if shape == Shape.LASSO and _poly[_poly.size() - 1].distance_to(cell) >= 1.5:
				_poly.append(cell)
		St.DRAGGING:
			var d := cell - _grab_from
			offset = Vector2i(roundi(d.x), roundi(d.y))


## 左ボタンを はなした
func release(cell: Vector2) -> void:
	match state:
		St.SELECTING:
			_b = cell
			if shape == Shape.LASSO:
				_poly.append(cell)
			state = St.SELECTED if _make_selection() else St.IDLE
			if state == St.SELECTED:
				farm.sfx.play("click")
		St.DRAGGING:
			update(cell)
			if offset == Vector2i.ZERO:
				state = St.IDLE if is_quick() else St.SELECTED
				_ghost = null
				return
			state = St.WAITING
			farm.sim.request_cells(_on_cells_apply.bind(offset))


# ---------------- セルを 読んで うごかす ----------------

## 物質ごとに「うごかさない」(こわれない壁・生き物の体)
func _fixed_table() -> PackedByteArray:
	var all := MaterialDB.all()
	var t := PackedByteArray()
	t.resize(all.size())
	for i in all.size():
		var d: Dictionary = all[i]
		t[i] = 1 if d.get("indestructible", false) or d.get("name", "") == "body" else 0
	return t


## 装置の セルの 物質
func _device_table() -> PackedByteArray:
	var all := MaterialDB.all()
	var t := PackedByteArray()
	t.resize(all.size())
	for i in all.size():
		t[i] = 1 if PowerScript.is_device(all[i].get("name", "")) else 0
	return t


## 範囲に 本体(発電機は 避雷針も)が ぜんぶ 入っている 装置
func _moving_devices() -> Array:
	var out: Array = []
	for d in farm.power.devices:
		var rs: Array[Rect2] = [PowerScript.body_rect(d)]
		if d["kind"] == "gen":
			rs.append(PowerScript.rod_rect(d))
		var inside := true
		for r in rs:
			for c in [r.position, Vector2(r.end.x - 1, r.position.y), Vector2(r.position.x, r.end.y - 1), r.end - Vector2.ONE]:
				if not contains(c + Vector2(0.5, 0.5)):
					inside = false
		if inside:
			out.append(d)
	return out


## うごかせる セルか(a = セルの 整数の ならび、i = セルの 番号)
func _movable(m: int, x: int, y: int, fixed: PackedByteArray, dev: PackedByteArray, moving_devs: Array) -> bool:
	if m == 0 or fixed[m] == 1:
		return false
	if dev[m] == 1:
		var p := Vector2(x + 0.5, y + 0.5)
		for d in moving_devs:
			if PowerScript.body_rect(d).has_point(p):
				return true
		return false
	return true


## うごかす先の かげ(ドット)を 作る
func _on_cells_ghost(data: PackedByteArray) -> void:
	if state != St.DRAGGING:
		return
	var a := data.to_int32_array()
	var w: int = farm.sim.width
	var box := bounds()
	if box.size.x <= 0 or box.size.y <= 0:
		return
	var fixed := _fixed_table()
	var dev := _device_table()
	var devs := _moving_devices()
	var all := MaterialDB.all()
	var img := Image.create(box.size.x, box.size.y, false, Image.FORMAT_RGBA8)
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			if not contains(Vector2(x + 0.5, y + 0.5)):
				continue
			var m := a[(y * w + x) * 2] & 0xFF
			if not _movable(m, x, y, fixed, dev, devs):
				continue
			# 液体・気体は うすく(かたまりの 形が 見えるように)。色は 少し 明るく
			var col: Color = (all[m]["color_a"] as Color).lightened(0.25)
			var bh: String = all[m].get("behavior", "")
			img.set_pixel(x - box.position.x, y - box.position.y, Color(col, 0.3 if bh == "liquid" or bh == "gas" else 0.9))
	_ghost = ImageTexture.create_from_image(img)
	_ghost_box = box


## うごかす:元の セルを 空気に、うごかす先に 書く。かわった 所だけ 書きこむ
func _on_cells_apply(data: PackedByteArray, off: Vector2i) -> void:
	if state != St.WAITING:
		return
	var a := data.to_int32_array()
	var w: int = farm.sim.width
	var h: int = farm.sim.height
	var box := bounds()
	var fixed := _fixed_table()
	var dev := _device_table()
	var devs := _moving_devices()
	# うごかす セル(元の 番号)
	var src := PackedInt32Array()
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			if not contains(Vector2(x + 0.5, y + 0.5)):
				continue
			var m := a[(y * w + x) * 2] & 0xFF
			if _movable(m, x, y, fixed, dev, devs):
				src.append(y * w + x)
	if src.size() > MAX_CELLS:
		farm.popup("大きすぎて うごかせない(%d セルまで)" % MAX_CELLS, Vector2(_grab_from) + Vector2(off), Color(1.5, 0.7, 0.6))
		state = St.IDLE if is_quick() else St.SELECTED
		_ghost = null
		return
	# 書けるか:うごかす先が 世界の中で、こわれない壁・体・うごかない 装置 でない
	var srcset := {}
	for i in src:
		srcset[i] = true
	var changes := {}       # 番号 → [int0, int1]
	var placed := PackedInt32Array()
	var blocked := 0
	for i in src:
		var x := i % w + off.x
		var y := i / w + off.y
		if x < 0 or y < 0 or x >= w or y >= h:
			blocked += 1
			continue
		var j := y * w + x
		var mj := a[j * 2] & 0xFF
		if not srcset.has(j) and (fixed[mj] == 1 or dev[mj] == 1):
			blocked += 1
			continue
		placed.append(i)
	for i in placed:
		changes[i] = [0, a[i * 2 + 1]]
	for i in placed:
		var j := (i / w + off.y) * w + (i % w + off.x)
		changes[j] = [a[i * 2], a[i * 2 + 1]]
	# かわった所を 行ごとの つながりに まとめて 書く
	var keys: Array = changes.keys()
	keys.sort()
	var runs: Array = []
	var k := 0
	while k < keys.size():
		var start: int = keys[k]
		var vals := PackedInt32Array()
		var prev := start - 1
		# 行の はしから 次の行の はじめも メモリでは となり なので そのまま つなげる
		while k < keys.size() and int(keys[k]) == prev + 1:
			var v: Array = changes[keys[k]]
			vals.append(v[0])
			vals.append(v[1])
			prev = keys[k]
			k += 1
		runs.append([start, vals.to_byte_array()])
	farm.sim.write_cells(runs)
	# 生き物・おもちゃ・装置も いっしょに
	var fo := Vector2(off)
	var carried := 0
	for c in farm.creatures.creatures:
		if contains(c.pos):
			c.pos += fo
			carried += 1
	for s in farm.sharks.sharks:
		if contains(s["pos"]):
			s["pos"] = s["pos"] + fo
			carried += 1
	for c in farm.crabs.crabs:
		if contains(c["pos"]):
			c["pos"] = c["pos"] + fo
			carried += 1
	for c in farm.cleaners.cleaners:
		if contains(c["pos"]):
			c["pos"] = c["pos"] + fo
			carried += 1
	for t in farm.toys.toys:
		if contains(t["pos"]):
			t["pos"] = t["pos"] + fo
			carried += 1
	for d in devs:
		d["pos"] = d["pos"] + fo
		d["t"] = 0.0
	last_moved = placed.size()
	last_blocked = blocked
	_shift_selection(fo)
	# 円は 1 回ごとに おわり(次の クリックで また マウスの まわりを うごかす)
	state = St.IDLE if is_quick() else St.SELECTED
	_ghost = null
	var msg := "%d セル うごかした" % placed.size()
	if carried > 0:
		msg += "(いきもの・おもちゃ %d)" % carried
	if devs.size() > 0:
		msg += "(装置 %d)" % devs.size()
	if blocked > 0:
		msg += "  %d セルは 先が ふさがっていて のこした" % blocked
	farm.popup(msg, (_center if shape == Shape.CIRCLE else Vector2(bounds().get_center())) + Vector2(0, -_r - 4.0 if shape == Shape.CIRCLE else -4.0), Color(0.9, 1.3, 1.6))
	farm.sfx.play("place", 0.8, -2.0)


# ---------------- 絵 ----------------

func draw(ci: CanvasItem, cell_px: float) -> void:
	if state == St.IDLE:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var col := Color(1.0, 1.0, 1.0, 0.85)
	var col2 := Color(0.3, 0.9, 1.4, 0.9)
	if state == St.SELECTING:
		match shape:
			Shape.CIRCLE:
				ci.draw_arc(_a * cell_px, _a.distance_to(_b) * cell_px, 0.0, TAU, 72, col, cell_px * 0.35)
			Shape.RECT:
				var r := Rect2(_a, Vector2.ZERO).expand(_b)
				ci.draw_rect(Rect2(r.position * cell_px, r.size * cell_px), col, false, cell_px * 0.35)
			_:
				var pts := PackedVector2Array()
				for p in _poly:
					pts.append(p * cell_px)
				pts.append(_b * cell_px)
				if pts.size() >= 2:
					ci.draw_polyline(pts, col, cell_px * 0.35)
		return
	# えらんだ 範囲:ちらちら うごく 点線
	var o := Vector2(offset) if state == St.DRAGGING else Vector2.ZERO
	if state == St.DRAGGING and _ghost != null:
		ci.draw_texture_rect(_ghost, Rect2((Vector2(_ghost_box.position) + o) * cell_px, Vector2(_ghost_box.size) * cell_px), false)
	for k in 2:
		var off := o if k == 1 else Vector2.ZERO
		if k == 1 and state != St.DRAGGING:
			continue
		var c := col2 if k == 0 else col
		var pts := _outline(off)
		var dash := fmod(t * 6.0, 2.0)
		for i in pts.size() - 1:
			if (i + int(dash)) % 2 == 0:
				ci.draw_line(pts[i] * cell_px, pts[i + 1] * cell_px, c, cell_px * 0.35)
	if state == St.SELECTED:
		var top := Vector2(bounds().get_center().x, bounds().position.y - 3) * cell_px
		var font := ThemeDB.fallback_font
		ci.draw_string(font, top - Vector2(150, 0), "ドラッグで うごかす・右クリックで やめる", HORIZONTAL_ALIGNMENT_CENTER, 300, 16, Color(0.9, 1.2, 1.5, 0.9))


## ふちの 点の ならび(点線に するため こまかく 分ける)
func _outline(off: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match shape:
		Shape.CIRCLE:
			var n := clampi(int(_r * 1.2), 24, 160)
			for i in n + 1:
				pts.append(_center + off + Vector2.from_angle(TAU * i / n) * _r)
		Shape.RECT:
			var cs := [_rect.position, Vector2(_rect.end.x, _rect.position.y), _rect.end, Vector2(_rect.position.x, _rect.end.y), _rect.position]
			for i in 4:
				var p0: Vector2 = cs[i]
				var p1: Vector2 = cs[i + 1]
				var n := maxi(int(p0.distance_to(p1) / 2.0), 1)
				for k in n:
					pts.append(p0.lerp(p1, float(k) / n) + off)
			pts.append(cs[0] + off)
		_:
			var loop := _poly.duplicate()
			loop.append(_poly[0])
			for i in loop.size() - 1:
				var n := maxi(int(loop[i].distance_to(loop[i + 1]) / 2.0), 1)
				for k in n:
					pts.append(loop[i].lerp(loop[i + 1], float(k) / n) + off)
			pts.append(loop[0] + off)
	return pts
