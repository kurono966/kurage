class_name CreatureWorld
extends Node2D
## 生き物たちをシミュレーションにつなぐ。
## 毎フレーム:GPU から届いた「体のまわりの様子」で各生き物を動かし、
## 新しい体のドットをシミュレーターに渡す(体は格子に書き込まれ、物質と同じように描かれる)。
## このノード自身が描くのは、ふきだしと(F3 の)状態表示だけ。

const DOWN_BY_GRAVITY: Array[Vector2] = [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]

var sim: FallingSandSim
var cell_scale: float = 4.0
var creatures: Array[Creature] = []
var occ: OccMap
var debug_visible: bool = false
## つかむ道具でカーソルが乗っている生き物(枠を出す)
var hovered: Creature = null
## 一生(おなか・成長・赤ちゃん・死)を動かすか(牧場だけ)
var lifecycle: bool = false

## いきものの出来事(牧場が使う)
signal born(c: Creature)
signal grew(c: Creature)
signal died(c: Creature)
## ふきだしで何か言った(効果音用)
signal emoted(c: Creature, text: String)

var _probe: PackedInt32Array = PackedInt32Array()
var _grabbed: Creature = null


func setup(s: FallingSandSim, scale: float) -> void:
	sim = s
	cell_scale = scale
	sim.bodies_enabled = true
	sim.occupancy_enabled = true
	occ = OccMap.new(sim.occ_size)
	sim.occupancy_updated.connect(func(d: PackedInt32Array) -> void: occ.set_data(d))
	sim.probe_updated.connect(func(d: PackedInt32Array) -> void: _probe = d)
	z_index = 6


func spawn(cell: Vector2, baby: bool = false) -> Creature:
	if creatures.size() >= FallingSandSim.MAX_CREATURES:
		return null
	var c := Creature.new(cell, baby)
	c.lifecycle = lifecycle
	creatures.append(c)
	c.say("やあ", 1.2)
	return c


func is_full() -> bool:
	return creatures.size() >= FallingSandSim.MAX_CREATURES


func happy_count() -> int:
	var n := 0
	for c in creatures:
		if c.is_happy():
			n += 1
	return n


func remove(c: Creature) -> void:
	if c == _grabbed:
		_grabbed = null
	creatures.erase(c)
	# probe は番号順なので、並びが変わったら今の分は捨てる(別の いきもの の様子が届かないように)
	_probe = PackedInt32Array()


func clear() -> void:
	creatures.clear()
	_grabbed = null


func creature_at(cell: Vector2, margin: float = 2.0) -> Creature:
	var best: Creature = null
	var best_d := INF
	for c in creatures:
		var d := (cell - c.pos) / (c.half_size + Vector2(margin, margin + 3.0))
		var l := d.length()
		if l < 1.0 and l < best_d:
			best = c
			best_d = l
	return best


func grab(c: Creature) -> void:
	release()
	if c == null:
		return
	_grabbed = c
	c.grabbed = true
	c.say("わわっ", 1.0)


func is_grabbing() -> bool:
	return _grabbed != null


func release() -> void:
	if _grabbed != null:
		_grabbed.grabbed = false
	_grabbed = null


func set_grab_target(cell: Vector2) -> void:
	if _grabbed != null:
		_grabbed.grab_target = cell


func blast(center: Vector2, r: float, power: float) -> void:
	for c in creatures:
		c.blast(center, r, power)


func erase_at(cell: Vector2, r: float) -> void:
	for c in creatures.duplicate():
		if c.pos.distance_to(cell) < r + 2.0:
			remove(c)


## 赤ちゃんを置く場所:親の横で、水の中で、親との間に壁がない所(なければ親の真下)
func _birth_spot(c: Creature) -> Vector2:
	var s := 1.0 if randf() < 0.5 else -1.0
	for side in [s, -s]:
		var p: Vector2 = c.pos + Vector2(side * (c.half_size.x + 4.0), 2.0)
		if occ == null:
			return p
		# 親から置き場所まで、途中に壁がないか細かく調べる
		var ok := _open_water(p)
		for k in range(1, 7):
			if ok and not _open_water(c.pos.lerp(p, k / 6.0)):
				ok = false
		if ok:
			return p
	return c.pos + Vector2(0, 2)


func _open_water(cell: Vector2) -> bool:
	var v := occ.raw(occ.block_of(cell))
	return OccMap.hard(v) + OccMap.solid(v) < 2 and OccMap.liquid(v) >= 6


## 風・吸い込みの力(セル/秒²)
func external_force(c: Creature) -> Vector2:
	var f := sim.wind * 60.0
	if sim.tool_mode == FallingSandSim.FX_WIND:
		var d := c.pos.distance_to(sim.tool_pos)
		if d < sim.tool_radius + c.half_size.x:
			f += sim.tool_dir * 220.0 * (1.0 - d / (sim.tool_radius + c.half_size.x))
	elif sim.tool_mode == FallingSandSim.FX_SUCTION:
		var to := sim.tool_pos - c.pos
		var d := to.length()
		var reach := sim.tool_radius * 1.5
		if d < reach and d > 1.0:
			f += to / d * 260.0 * sim.tool_dir.x * (1.0 - d / reach * 0.5)
	return f


## いちばん近いエサの場所(水の中を通って行ける所だけ)。見つからなければ null
func nearest_food(cell: Vector2) -> Variant:
	if occ == null:
		return null
	var start := occ.block_of(cell)
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size() and head < 4000:
		var b := queue[head]
		head += 1
		var v := occ.raw(b)
		if OccMap.food(v):
			return OccMap.center_of(b)
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = b + o
			if seen.has(n):
				continue
			var nv := occ.raw(n)
			if OccMap.hard(nv) + OccMap.solid(nv) >= 10 or (OccMap.liquid(nv) < 4 and not OccMap.food(nv)):
				continue
			seen[n] = true
			queue.append(n)
	return null


## いちばん近い液体の場所(セル座標)。見つからなければ null
func nearest_liquid(cell: Vector2) -> Variant:
	if occ == null:
		return null
	var start := occ.block_of(cell)
	var seen := {}
	var queue: Array[Vector2i] = [start]
	seen[start] = true
	var head := 0
	while head < queue.size() and head < 3000:
		var b := queue[head]
		head += 1
		var v := occ.raw(b)
		if OccMap.liquid(v) >= 8 and b != start:
			return OccMap.center_of(b)
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = b + o
			if seen.has(n):
				continue
			var nv := occ.raw(n)
			if OccMap.hard(nv) + OccMap.solid(nv) >= 10:
				continue
			seen[n] = true
			queue.append(n)
	return null


func _process(delta: float) -> void:
	if sim == null:
		return
	var dt := 0.0 if sim.paused else minf(delta, 1.0 / 30.0) * sim.speed
	var gv := DOWN_BY_GRAVITY[clampi(sim.gravity, 0, 3)]
	var w := sim.width
	var h := sim.height
	if dt > 0.0:
		for i in creatures.size():
			var c := creatures[i]
			var pr := PackedInt32Array()
			var base := i * FallingSandSim.PROBE_FIELDS
			if _probe.size() >= base + FallingSandSim.PROBE_FIELDS:
				pr = _probe.slice(base, base + FallingSandSim.PROBE_FIELDS)
			c.update(dt, pr, gv, external_force(c), self)
			c.pos = c.pos.clamp(c.half_size + Vector2(1, 1), Vector2(w, h) - c.half_size - Vector2(1, 1))
		# probe は番号順なので、並びが変わる処理(死ぬ・産む)は全員を動かした後にまとめて行う。
		# 並びが変わったフレームの probe は捨てる(別の いきもの の様子が届いてしまうため)
		var changed := false
		for c in creatures.duplicate():
			if c.dead:
				remove(c)
				died.emit(c)
				changed = true
			elif c.just_grew:
				grew.emit(c)
			if c.wants_baby and not c.dead:
				c.wants_baby = false
				if is_full():
					c.say("せまいよ…", 1.5)
				else:
					var b := spawn(_birth_spot(c), true)
					b.say("ぷかっ", 1.5)
					c.say("うまれた!", 1.5)
					born.emit(b)
					changed = true
		if changed:
			_probe = PackedInt32Array()

	var px := PackedInt32Array()
	var info := PackedFloat32Array()
	info.resize(FallingSandSim.MAX_CREATURES * 8)
	for i in creatures.size():
		var c := creatures[i]
		CreatureArt.build(c, i, px, w, h)
		var o := i * 8
		info[o] = c.pos.x
		info[o + 1] = c.pos.y
		info[o + 2] = c.vel.x
		info[o + 3] = c.vel.y
		info[o + 4] = c.temp
		info[o + 5] = c.half_size.x
		info[o + 6] = c.half_size.y
	sim.body_pixels = px
	sim.creature_info = info
	for c in creatures:
		if c.said != "":
			var t := c.said
			c.said = ""
			emoted.emit(c, t)
	queue_redraw()


# ---------------- ふきだし ----------------

func _draw() -> void:
	var font := ThemeDB.fallback_font
	for c in creatures:
		var top := (c.pos - Vector2(0, c.half_size.y + 4)) * cell_scale
		if c.emote_t > 0.0 and c.emote != "":
			_bubble(font, top, c.emote, minf(c.emote_t * 3.0, 1.0))
		if debug_visible:
			var names := ["およぐ", "りく", "にげる", "うまった", "しびれ", "こおった", "きぜつ", "つかまれ"]
			var t := "%s  元気%d  %d℃  おなか%d%%" % [names[c.state], int(c.hp), int(c.temp), int(c.food * 100)]
			var p := (c.pos + Vector2(0, c.half_size.y + 10)) * cell_scale
			var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			draw_string_outline(font, p - Vector2(tw / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color(0, 0, 0, 0.8))
			draw_string(font, p - Vector2(tw / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.9, 0.95, 1.0))
	if hovered != null and creatures.has(hovered):
		# ドットの枠(セルの格子にそろえる)
		var r := Rect2((hovered.pos - hovered.half_size - Vector2(2, 2)).round() * cell_scale,
				(hovered.half_size * 2.0 + Vector2(4, 10)).round() * cell_scale)
		var col := Color(1.0, 1.0, 1.0, 0.5)
		var s := cell_scale
		var x := r.position.x
		while x < r.end.x:
			draw_rect(Rect2(x, r.position.y, s, s), col)
			draw_rect(Rect2(x, r.end.y - s, s, s), col)
			x += s * 3.0
		var y := r.position.y
		while y < r.end.y:
			draw_rect(Rect2(r.position.x, y, s, s), col)
			draw_rect(Rect2(r.end.x - s, y, s, s), col)
			y += s * 3.0


## ドット絵風のふきだし(角を欠いた四角+しっぽ)
func _bubble(font: Font, bottom_center: Vector2, text: String, a: float) -> void:
	var size := 18
	var s := cell_scale
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var w := ceilf((tw + s * 4.0) / s) * s
	var h := s * 7.0
	var p := (bottom_center - Vector2(w / 2.0, h + s * 2.0)).snapped(Vector2(s, s))
	var fill := Color(1.0, 1.0, 1.0, 0.92 * a)
	var edge := Color(0.25, 0.1, 0.3, a)
	draw_rect(Rect2(p + Vector2(s, 0), Vector2(w - s * 2.0, h)), edge)
	draw_rect(Rect2(p + Vector2(0, s), Vector2(w, h - s * 2.0)), edge)
	draw_rect(Rect2(p + Vector2(s, s), Vector2(w - s * 2.0, h - s * 2.0)), fill)
	var tail := p + Vector2((w / 2.0 / s) * s - s, h)
	draw_rect(Rect2(tail, Vector2(s * 2.0, s)), edge)
	draw_rect(Rect2(tail + Vector2(s * 0.0, 0), Vector2(s, s)), fill)
	draw_rect(Rect2(tail + Vector2(0, s), Vector2(s, s)), edge)
	draw_string(font, p + Vector2((w - tw) / 2.0, h / 2.0 + size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.2, 0.08, 0.25, a))
