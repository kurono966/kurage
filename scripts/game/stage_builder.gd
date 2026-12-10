class_name StageBuilder
extends RefCounted
## ステージの地形をランダムに作る。
## 壁は壊れない(くらげの体当たりでも残る)ので、置くたびに「入口から出口へ、くらげの体が通れる道」が
## 残っているかを CPU 側の粗い地図で確かめ、ふさいでしまう壁は置かない。

const B := FallingSandSim.OCC_BLOCK
const FRAME := 4         # 外枠の厚さ(セル)
const GATE_HALF := 22    # 入口・出口の開口部の半分の高さ(セル)
const GATE_CLEAR := 34.0 # 入口・出口のまわりに壁を置かない距離(セル)
const GATE_Y_MIN := 62.0
const GATE_Y_MARGIN_BOTTOM := 75.0

var sim: FallingSandSim
var rng: RandomNumberGenerator
var w: int
var h: int
var entry: Vector2
var exit: Vector2
## 壁が詰まっているブロック(粗い地図)
var _hard: PackedByteArray
var _bw: int
var _bh: int


func _init(s: FallingSandSim, r: RandomNumberGenerator) -> void:
	sim = s
	rng = r
	w = s.width
	h = s.height
	_bw = ceili(w / float(B))
	_bh = ceili(h / float(B))
	_hard.resize(_bw * _bh)


## ゲームのステージ。戻り値 { entry, exit, modifier }
func build_stage(stage: int, modifier: String) -> Dictionary:
	_hard.fill(0)
	var flip := rng.randf() < 0.5 and stage >= 2
	# 入口・出口は画面上下の HUD(上:時間、下:道具)に隠れない高さにする
	var ey := rng.randf_range(GATE_Y_MIN, h - GATE_Y_MARGIN_BOTTOM)
	var xy := rng.randf_range(GATE_Y_MIN, h - GATE_Y_MARGIN_BOTTOM)
	entry = Vector2(FRAME + 8, ey)
	exit = Vector2(w - FRAME - 4, xy)
	if flip:
		entry = Vector2(w - FRAME - 8, ey)
		exit = Vector2(FRAME + 4, xy)

	_frame_walls()
	var wall := MaterialDB.id_of("wall")
	var tries := 0
	var placed := 0
	var want := mini(5 + stage, 13)
	while placed < want and tries < 80:
		tries += 1
		var shape := _random_obstacle()
		if _try_place(shape):
			placed += 1
			_stamp_shape(shape, wall)

	_decorate(stage, modifier)
	return { "entry": entry, "exit": exit }


## タイトル画面の背景用:ゆるい足場をいくつか置くだけ
func build_title() -> void:
	_hard.fill(0)
	entry = Vector2(-100, -100)
	exit = Vector2(-100, -100)
	var wall := MaterialDB.id_of("wall")
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, Vector2(0, h - 3), Vector2(w, h), 1, wall)
	for i in 5:
		var cx := rng.randf_range(w * 0.1, w * 0.9)
		var cy := rng.randf_range(h * 0.45, h * 0.85)
		var len := rng.randf_range(30, 80)
		var tilt := rng.randf_range(-12, 12)
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(cx - len / 2, cy - tilt), Vector2(cx + len / 2, cy + tilt), 2, wall)


# ---------------- 内部 ----------------

func _frame_walls() -> void:
	var wall := MaterialDB.id_of("wall")
	var rect := func(a: Vector2, b: Vector2) -> void:
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, a, b, 1, wall)
		_mark_rect(Rect2(a, b - a).abs())
	rect.call(Vector2(0, 0), Vector2(w - 1, FRAME - 1))
	rect.call(Vector2(0, h - FRAME), Vector2(w - 1, h - 1))
	for side in [0, 1]:
		var x0: float = 0.0 if side == 0 else w - FRAME
		var gate: Vector2 = entry if (entry.x < w / 2.0) == (side == 0) else exit
		rect.call(Vector2(x0, 0), Vector2(x0 + FRAME - 1, gate.y - GATE_HALF))
		rect.call(Vector2(x0, gate.y + GATE_HALF), Vector2(x0 + FRAME - 1, h - 1))


## { type: "rect"/"line", a, b, r }
func _random_obstacle() -> Dictionary:
	var t := rng.randi_range(0, 3)
	var th := rng.randf_range(4, 6)
	match t:
		0:  # 横の足場
			var len := rng.randf_range(40, 120)
			var x := rng.randf_range(40, w - 40 - len)
			var y := rng.randf_range(30, h - 30)
			return { "type": "rect", "a": Vector2(x, y), "b": Vector2(x + len, y + th) }
		1:  # 上か下から伸びる柱
			var hh := rng.randf_range(50, h * 0.55)
			var x := rng.randf_range(60, w - 60)
			if rng.randf() < 0.5:
				return { "type": "rect", "a": Vector2(x, FRAME), "b": Vector2(x + th, FRAME + hh) }
			return { "type": "rect", "a": Vector2(x, h - FRAME - hh), "b": Vector2(x + th, h - FRAME) }
		2:  # かたまり
			var s := rng.randf_range(14, 30)
			var x := rng.randf_range(50, w - 50 - s)
			var y := rng.randf_range(20, h - 20 - s)
			return { "type": "rect", "a": Vector2(x, y), "b": Vector2(x + s * rng.randf_range(0.8, 1.6), y + s) }
		_:  # 斜めの板
			var c := Vector2(rng.randf_range(60, w - 60), rng.randf_range(40, h - 40))
			var d := Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(25, 55)
			return { "type": "line", "a": c - d, "b": c + d, "r": 2.0 }


func _try_place(shape: Dictionary) -> bool:
	var a: Vector2 = shape["a"]
	var b: Vector2 = shape["b"]
	# 入口・出口のそばには置かない
	for g in [entry, exit]:
		if _dist_to_shape(g, shape) < GATE_CLEAR:
			return false
	var saved := _hard.duplicate()
	if shape["type"] == "rect":
		_mark_rect(Rect2(a, b - a).abs())
	else:
		var n := int(a.distance_to(b))
		for i in n + 1:
			var p := a.lerp(b, i / float(maxi(n, 1)))
			_mark_rect(Rect2(p - Vector2(2.5, 2.5), Vector2(5, 5)))
	if _connected():
		return true
	_hard = saved
	return false


func _stamp_shape(shape: Dictionary, mat: int) -> void:
	if shape["type"] == "rect":
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, shape["a"], shape["b"], 1, mat)
	else:
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, shape["a"], shape["b"], shape["r"], mat)


func _dist_to_shape(p: Vector2, shape: Dictionary) -> float:
	var a: Vector2 = shape["a"]
	var b: Vector2 = shape["b"]
	if shape["type"] == "rect":
		var r := Rect2(a, b - a).abs()
		var q := p.clamp(r.position, r.end)
		return p.distance_to(q)
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


func _mark_rect(r: Rect2) -> void:
	var b0 := Vector2i(floori(r.position.x / B), floori(r.position.y / B))
	var b1 := Vector2i(floori(r.end.x / B), floori(r.end.y / B))
	for by in range(maxi(b0.y, 0), mini(b1.y, _bh - 1) + 1):
		for bx in range(maxi(b0.x, 0), mini(b1.x, _bw - 1) + 1):
			var cell_rect := Rect2(Vector2(bx, by) * B, Vector2(B, B))
			var inter := cell_rect.intersection(r)
			# 4×4 のうちおよそ 6 セル以上を覆えば「壁」(sand_sim の HARD_LIMIT と合わせる)
			if inter.get_area() >= 5.0:
				_hard[by * _bw + bx] = 1


## くらげ(3×3 ブロック)が入口から出口まで通れるか
func _connected() -> bool:
	var passable := func(x: int, y: int) -> bool:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var xx := x + dx
				var yy := y + dy
				if xx < 0 or yy < 0 or xx >= _bw or yy >= _bh:
					return false
				if _hard[yy * _bw + xx] != 0:
					return false
		return true
	var s := Vector2i(clampi(int(entry.x / B), 1, _bw - 2), clampi(int(entry.y / B), 1, _bh - 2))
	var g := Vector2i(clampi(int(exit.x / B), 1, _bw - 2), clampi(int(exit.y / B), 1, _bh - 2))
	var seen := PackedByteArray()
	seen.resize(_bw * _bh)
	var queue: Array[Vector2i] = [s]
	seen[s.y * _bw + s.x] = 1
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		if absi(c.x - g.x) <= 1 and absi(c.y - g.y) <= 1:
			return true
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + o
			if n.x < 0 or n.y < 0 or n.x >= _bw or n.y >= _bh:
				continue
			var i := n.y * _bw + n.x
			if seen[i] != 0 or not passable.call(n.x, n.y):
				continue
			seen[i] = 1
			queue.append(n)
	return false


## 押しのけられる物・危ない物を置く
func _decorate(stage: int, modifier: String) -> void:
	var paint := func(mat: String, a: Vector2, b: Vector2) -> void:
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, a, b, 1, MaterialDB.id_of(mat))
	# 底の水たまり
	if rng.randf() < 0.7:
		var x := rng.randf_range(60, w - 160)
		paint.call("water", Vector2(x, h - FRAME - rng.randf_range(10, 22)), Vector2(x + rng.randf_range(60, 140), h - FRAME - 1))
	# 砂山
	for i in rng.randi_range(1, 3):
		var x := rng.randf_range(60, w - 100)
		var y := rng.randf_range(20, h * 0.5)
		paint.call("sand", Vector2(x, y), Vector2(x + rng.randf_range(15, 40), y + rng.randf_range(8, 20)))
	# 結晶(電気で光る)
	if stage >= 3 and rng.randf() < 0.5:
		var c := Vector2(rng.randf_range(80, w - 80), rng.randf_range(40, h - 40))
		if c.distance_to(entry) > GATE_CLEAR and c.distance_to(exit) > GATE_CLEAR:
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, c, c, 5, MaterialDB.id_of("crystal"))
	# 溶岩だまり
	var lava_n := 0
	if stage >= 4:
		lava_n = 1
	if modifier == "lava":
		lava_n = 3
	for i in lava_n:
		var x := rng.randf_range(80, w - 120)
		paint.call("lava", Vector2(x, h - FRAME - 8), Vector2(x + rng.randf_range(20, 40), h - FRAME - 1))
