class_name Jelly
extends Node2D
## くらげちゃん。セル座標(cell_pos)で動き、画面にはセルの大きさ倍して描く。
## world(KurageGame)から地形の要約と経路の地図をもらって、出口を目指してふよふよ泳ぐ。
##   - 粉や液体はかき分けて進む(sim.push)
##   - 置かれた固体に行く手をふさがれると、しばらくして体当たりで壊す(ステージの壁は壊せない)
##   - 熱い・電気・爆発で「びっくり」して止まり、押し戻される。びっくりするほど怒って速くなる
## world が null ならタイトル画面用の飾り(ふらふら漂うだけ)。

signal passed(jelly: Jelly)
signal stunned(jelly: Jelly, kind: String)

enum Kind { NORMAL, ELECTRIC, FIRE, BOSS }

const KIND_COLORS := {
	Kind.NORMAL: Color(1.0, 0.6, 0.85),
	Kind.ELECTRIC: Color(0.55, 0.8, 1.0),
	Kind.FIRE: Color(1.0, 0.62, 0.32),
	Kind.BOSS: Color(0.78, 0.55, 1.0),
}
const KIND_NAMES := { Kind.NORMAL: "くらげちゃん", Kind.ELECTRIC: "でんきくらげ", Kind.FIRE: "ほのおくらげ", Kind.BOSS: "おおくらげ" }

var kind: int = Kind.NORMAL
var cell_pos: Vector2 = Vector2.ZERO
var vel: Vector2 = Vector2.ZERO
var radius: float = 7.0
var base_speed: float = 15.0
var ram_interval: float = 1.4
var ram_radius: float = 4.5
## びっくりの長さの倍率(強化で長くなる)
var stun_mult: float = 1.0
var anger: float = 0.0
var stun_time: float = 0.0
var stun_kind: String = ""
var done: bool = false
var sulking: bool = false
var cell_scale: float = 4.0
var world: Object = null

var _invuln: float = 0.0
var _ram_timer: float = 0.0
var _phase: float = 0.0
var _knock: Vector2 = Vector2.ZERO
var _ability_timer: float = 0.0
var _squash: float = 0.0
var _fade: float = 1.0
var _spawn_t: float = 0.0
var _flash: float = 0.0
var _wander: float = 0.0


func setup(k: int, pos: Vector2, stage: int) -> void:
	kind = k
	cell_pos = pos
	_phase = randf() * TAU
	_wander = randf() * 100.0
	var lv := float(stage - 1)
	base_speed = minf(24.0 * (1.0 + 0.06 * lv), 40.0)
	ram_interval = maxf(1.5 - 0.07 * lv, 0.6)
	if kind == Kind.BOSS:
		radius = 11.0
		base_speed *= 0.75
		ram_radius = 7.0
		ram_interval *= 0.75
		stun_mult *= 0.5
	_ability_timer = randf_range(2.0, 4.0)
	position = cell_pos * cell_scale


func immune_to(hazard: String) -> bool:
	return (hazard == "hot" and kind == Kind.FIRE) or (hazard == "elec" and kind == Kind.ELECTRIC)


## 爆発に巻き込む
func blast(center: Vector2, r: float, power: float) -> void:
	if done:
		return
	var reach := r * 1.8 + radius
	var d := cell_pos.distance_to(center)
	if d >= reach:
		return
	var k := 1.0 - d / reach
	var dir := (cell_pos - center).normalized() if d > 0.1 else Vector2.UP
	_knock += dir * power * 0.5 * k
	_stun("blast", 1.0 + k, "ドカーン!")


## ステージ終了時:ふてくされて帰っていく
func sulk() -> void:
	sulking = true
	stun_time = 0.0


func _process(delta: float) -> void:
	_spawn_t = minf(_spawn_t + delta * 2.0, 1.0)
	_squash = maxf(_squash - delta * 3.0, 0.0)
	_flash = maxf(_flash - delta * 4.0, 0.0)
	_phase += delta * (4.0 + anger * 0.7)
	if world == null:
		_demo_move(delta)
	elif sulking:
		_fade -= delta * 0.7
		cell_pos += Vector2(0, -10) * delta
		if _fade <= 0.0:
			queue_free()
	elif done:
		_fade -= delta * 2.5
		cell_pos = cell_pos.lerp(world.exit_cell, minf(delta * 4.0, 1.0))
		if _fade <= 0.0:
			queue_free()
	else:
		_game_move(delta)
	position = cell_pos * cell_scale
	queue_redraw()


# ---------------- タイトル画面用 ----------------

var demo_sim: FallingSandSim = null
var demo_bounds: Rect2 = Rect2()


func _demo_move(delta: float) -> void:
	_wander += delta
	var target := demo_bounds.get_center() + Vector2(
			sin(_wander * 0.23) * demo_bounds.size.x * 0.42,
			sin(_wander * 0.37 + 1.0) * demo_bounds.size.y * 0.35)
	var pulse := 0.5 + 0.5 * maxf(sin(_phase), 0.0)
	vel = vel.lerp((target - cell_pos).limit_length(1.0) * 18.0 * pulse, minf(delta * 2.0, 1.0))
	cell_pos += (vel + _knock) * delta
	_knock *= exp(-delta * 2.5)
	if demo_sim != null:
		demo_sim.push(cell_pos, radius + 1.5, 35.0, 0.25)


func knock(v: Vector2) -> void:
	_knock += v


# ---------------- ゲーム ----------------

func _game_move(delta: float) -> void:
	var occ: OccMap = world.occ
	_invuln = maxf(_invuln - delta, 0.0)
	anger = maxf(anger - delta / 8.0, 0.0)

	# 体の周りの粉・液体をかき分ける
	world.sim.push(cell_pos, radius + 1.5, 30.0 + base_speed, 0.22)

	if stun_time > 0.0:
		stun_time -= delta
	else:
		_check_hazards(occ)

	var desired := Vector2.ZERO
	if stun_time <= 0.0:
		desired = _desired_dir(occ)

	var spd := base_speed * (1.0 + 0.12 * anger)
	var here := occ.raw(occ.block_of(cell_pos))
	if OccMap.liquid(here) >= 6:
		spd *= 1.3   # 水の中は得意
	if OccMap.powder(here) >= 6:
		spd *= 0.6   # 砂に埋もれると遅い
	var pulse := 0.45 + 0.55 * maxf(sin(_phase), 0.0)
	vel = vel.lerp(desired * spd * pulse * 1.5, minf(delta * 3.0, 1.0))
	var total: Vector2 = vel + _knock + world.external_force(self)
	_knock *= exp(-delta * 3.0)
	_move(total * delta, occ)

	if stun_time <= 0.0 and desired != Vector2.ZERO:
		_try_ram(delta, desired, occ)
		_use_ability(delta)

	if cell_pos.distance_to(world.exit_cell) < radius + 4.0:
		done = true
		passed.emit(self)


func _check_hazards(occ: OccMap) -> void:
	if _invuln > 0.0:
		return
	var r := radius + 1.5
	var b0 := occ.block_of(cell_pos - Vector2(r, r))
	var b1 := occ.block_of(cell_pos + Vector2(r, r))
	var hot_sum := Vector2.ZERO
	var hot_n := 0
	var elec_sum := Vector2.ZERO
	var elec_n := 0
	for by in range(b0.y, b1.y + 1):
		for bx in range(b0.x, b1.x + 1):
			var b := Vector2i(bx, by)
			var c := OccMap.center_of(b)
			if c.distance_to(cell_pos) > r + 2.0:
				continue
			var v := occ.raw(b)
			if OccMap.hot(v):
				hot_sum += c
				hot_n += 1
			if OccMap.elec(v):
				elec_sum += c
				elec_n += 1
	if elec_n > 0 and not immune_to("elec"):
		var away := (cell_pos - elec_sum / elec_n).normalized()
		_knock += away * 25.0
		_stun("elec", 1.6, "ビリビリ!")
	elif hot_n > 0 and not immune_to("hot"):
		var away := (cell_pos - hot_sum / hot_n).normalized()
		_knock += away * 45.0
		_stun("hot", 1.1, "あちっ!")


func _stun(k: String, t: float, text: String) -> void:
	if _invuln > 0.0 and k != "blast":
		return
	stun_kind = k
	stun_time = maxf(stun_time, t * stun_mult)
	_invuln = stun_time + 0.6
	anger = minf(anger + 1.0, 5.0)
	_flash = 1.0
	_ram_timer = 0.0
	if world != null:
		world.popup(text, cell_pos + Vector2(0, -radius - 3), Color(1.4, 1.2, 0.6) if k != "elec" else Color(0.8, 1.2, 1.8))
	stunned.emit(self, k)


## 経路の地図で、周り 5×5 ブロックのうち一番出口に近いところへ向かう
func _desired_dir(occ: OccMap) -> Vector2:
	var field: PackedInt32Array = world.field
	var to_exit: Vector2 = (world.exit_cell - cell_pos).normalized()
	if field.size() < occ.size.x * occ.size.y:
		return to_exit
	var bc := occ.block_of(cell_pos)
	var best := PathField.INF
	var best_b := bc
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var b := bc + Vector2i(dx, dy)
			if b.x < 0 or b.y < 0 or b.x >= occ.size.x or b.y >= occ.size.y:
				continue
			var d := field[b.y * occ.size.x + b.x]
			# 同じくらいなら近い方を選ぶ
			d += absi(dx) + absi(dy)
			if d < best:
				best = d
				best_b = b
	if best >= PathField.INF or best_b == bc:
		return to_exit
	var dir := OccMap.center_of(best_b) - cell_pos
	return dir.normalized() if dir.length() > 0.5 else to_exit


func _blocked_at(p: Vector2, occ: OccMap) -> bool:
	var r := radius * 0.8
	var b0 := occ.block_of(p - Vector2(r, r))
	var b1 := occ.block_of(p + Vector2(r, r))
	for by in range(b0.y, b1.y + 1):
		for bx in range(b0.x, b1.x + 1):
			var b := Vector2i(bx, by)
			if OccMap.center_of(b).distance_to(p) > r + 1.5:
				continue
			var v := occ.raw(b)
			if OccMap.solid(v) + OccMap.hard(v) >= 8:
				return true
	return false


func _move(d: Vector2, occ: OccMap) -> void:
	if d == Vector2.ZERO:
		return
	# いま埋まっている(上に物を置かれた等)ならどこへでも抜け出せる
	if _blocked_at(cell_pos, occ):
		cell_pos += d
		return
	if not _blocked_at(cell_pos + d, occ):
		cell_pos += d
	elif not _blocked_at(cell_pos + Vector2(d.x, 0), occ):
		cell_pos.x += d.x
	elif not _blocked_at(cell_pos + Vector2(0, d.y), occ):
		cell_pos.y += d.y
	else:
		_knock *= 0.5


func _try_ram(delta: float, desired: Vector2, occ: OccMap) -> void:
	if not _blocked_at(cell_pos + desired * 2.0, occ):
		_ram_timer = maxf(_ram_timer - delta, 0.0)
		return
	_ram_timer += delta * (1.0 + 0.15 * anger)
	if _ram_timer < ram_interval:
		return
	_ram_timer = 0.0
	var front := cell_pos + desired * (radius + 1.0)
	world.sim.stamp(FallingSandSim.BRUSH_ERASE, FallingSandSim.SHAPE_ROUND, front, front, ram_radius, 0,
			FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_KEEP_WALLS)
	_knock -= desired * 12.0
	_squash = 1.0
	world.on_ram(self, front)


## でんきくらげは周りに電気を、ほのおくらげは火をまき散らす
func _use_ability(delta: float) -> void:
	if kind != Kind.ELECTRIC and kind != Kind.FIRE:
		return
	_ability_timer -= delta
	if _ability_timer > 0.0:
		return
	_ability_timer = randf_range(3.5, 5.0)
	var mat := MaterialDB.id_of("spark" if kind == Kind.ELECTRIC else "fire")
	world.sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, cell_pos, cell_pos, radius + 4.0, mat, 0)
	world.popup("ビリッ" if kind == Kind.ELECTRIC else "ボッ", cell_pos + Vector2(0, -radius - 3), KIND_COLORS[kind] * 1.4)


# ---------------- 描画 ----------------

func _draw() -> void:
	var R := radius * cell_scale * (0.4 + 0.6 * _spawn_t)
	var a := clampf(_fade, 0.0, 1.0)
	if a <= 0.0:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var pulse := sin(_phase)
	var sx := 1.0 + 0.07 * pulse + _squash * 0.22
	var sy := 1.0 - 0.08 * pulse - _squash * 0.18
	var col: Color = KIND_COLORS[kind]
	col = col.lerp(Color(1.0, 0.3, 0.3), clampf(anger / 5.0, 0.0, 1.0) * 0.45)
	if _flash > 0.0 and int(t * 20.0) % 2 == 0:
		col = col.lerp(Color.WHITE, 0.6)
	var shake := Vector2.ZERO
	if stun_time > 0.0 and stun_kind == "elec":
		shake = Vector2(randf_range(-2, 2), randf_range(-2, 2))
	var o := shake

	# ふんわり光る
	for i in 3:
		draw_circle(o, R * (1.25 + i * 0.25), Color(col, 0.06 * a))

	# 触手(泳ぐ向きと反対へたなびく)
	var trail := -vel.limit_length(30.0) * 0.6
	for i in 5:
		var x0 := lerpf(-0.62, 0.62, i / 4.0) * R * sx
		var pts := PackedVector2Array()
		var segs := 9
		var length := R * (1.15 + 0.15 * sin(i * 1.7))
		for k in segs + 1:
			var u := k / float(segs)
			var wave := sin(t * 4.5 + i * 1.3 - u * 5.0) * 4.0 * u
			pts.append(o + Vector2(x0 + wave + trail.x * u, R * 0.22 * sy + u * length + trail.y * u * 0.5))
		draw_polyline(pts, Color(col.lerp(Color.WHITE, 0.2), 0.65 * a), 2.5 if kind != Kind.BOSS else 3.5, true)

	# 傘
	var bell := PackedVector2Array()
	for k in 21:
		var ang := PI + PI * k / 20.0
		bell.append(o + Vector2(cos(ang) * R * sx, sin(ang) * R * 0.95 * sy))
	for k in 9:
		var u := k / 8.0
		var x := lerpf(R * sx, -R * sx, u)
		var y := R * 0.18 * sy + (sin(u * PI * 4.0 + t * 3.0) * 0.5 + 0.5) * R * 0.09
		bell.append(o + Vector2(x, y))
	draw_colored_polygon(bell, Color(col, 0.72 * a))
	# 内側の明るいところ
	var inner := PackedVector2Array()
	for k in 17:
		var ang := PI + PI * k / 16.0
		inner.append(o + Vector2(cos(ang) * R * 0.7 * sx, sin(ang) * R * 0.62 * sy + R * 0.08))
	draw_colored_polygon(inner, Color(col.lerp(Color.WHITE, 0.45), 0.35 * a))
	# 縁取り(1 を超える明るさで Glow がかかる)
	var rim := bell.duplicate()
	rim.append(bell[0])
	draw_polyline(rim, Color(col.r * 1.7, col.g * 1.7, col.b * 1.7, 0.9 * a), 2.0, true)
	# ハイライト
	draw_circle(o + Vector2(-0.42 * R * sx, -0.55 * R * sy), R * 0.13, Color(1, 1, 1, 0.55 * a))
	draw_circle(o + Vector2(-0.22 * R * sx, -0.72 * R * sy), R * 0.06, Color(1, 1, 1, 0.45 * a))

	_draw_face(o, R, sx, sy, a, t)


func _draw_face(o: Vector2, R: float, sx: float, sy: float, a: float, t: float) -> void:
	var ink := Color(0.16, 0.08, 0.2, a)
	var ey := -0.02 * R * sy
	var ex := 0.3 * R * sx
	var er := R * 0.1
	var stunned_now := stun_time > 0.0
	if sulking:
		# ふてくされ:じとっとした目と、への字口
		for s in [-1.0, 1.0]:
			draw_line(o + Vector2(s * ex - er, ey), o + Vector2(s * ex + er, ey), ink, 2.5, true)
		draw_arc(o + Vector2(0, 0.22 * R), R * 0.08, PI * 1.15, PI * 1.85, 8, ink, 2.0, true)
		return
	if stunned_now:
		# >< の目
		for s in [-1.0, 1.0]:
			var c := o + Vector2(s * ex, ey)
			draw_line(c + Vector2(-er, -er) * Vector2(s, 1), c + Vector2(er * 0.6, 0) * Vector2(s, 1), ink, 2.5, true)
			draw_line(c + Vector2(-er, er) * Vector2(s, 1), c + Vector2(er * 0.6, 0) * Vector2(s, 1), ink, 2.5, true)
		draw_circle(o + Vector2(0, 0.17 * R), R * 0.06, ink)
		# 頭の上を回る星
		for i in 3:
			var ang := t * 4.0 + i * TAU / 3.0
			var p := o + Vector2(cos(ang) * R * 0.6, -R * 1.05 + sin(ang) * R * 0.15)
			_draw_star(p, R * 0.12, Color(1.6, 1.4, 0.5, a))
	else:
		var blink := fmod(t + _wander, 3.7) < 0.12
		for s in [-1.0, 1.0]:
			var c := o + Vector2(s * ex, ey)
			if blink:
				draw_line(c - Vector2(er, 0), c + Vector2(er, 0), ink, 2.5, true)
			else:
				draw_circle(c, er, ink)
				draw_circle(c + Vector2(-er * 0.35, -er * 0.4), er * 0.38, Color(1, 1, 1, 0.9 * a))
			if anger >= 1.5:
				var by := ey - er * 1.9
				draw_line(o + Vector2(s * (ex + er * 1.1), by - er * 0.5), o + Vector2(s * (ex - er * 1.0), by + er * 0.4), ink, 2.5, true)
		if anger >= 1.5:
			draw_arc(o + Vector2(0, 0.24 * R), R * 0.08, PI * 1.15, PI * 1.85, 8, ink, 2.0, true)
		else:
			draw_arc(o + Vector2(0, 0.1 * R), R * 0.08, PI * 0.15, PI * 0.85, 8, ink, 2.0, true)
	# ほっぺ
	for s in [-1.0, 1.0]:
		draw_circle(o + Vector2(s * 0.5 * R * sx, 0.12 * R), R * 0.09, Color(1.0, 0.35, 0.45, 0.45 * a))


func _draw_star(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 10:
		var ang := -PI / 2.0 + k * PI / 5.0
		var rr := r if k % 2 == 0 else r * 0.45
		pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
	draw_colored_polygon(pts, col)
