extends RefCounted
## おもちゃ:くらげが あそぶ。セルではなく 絵だけの物(水の流れ・砂には 影響しない)。
##   - ボール:水の中を ふわふわ ただよい(ほんの少し しずむ)、水流に 運ばれ、かべ・砂で はねる。
##     あそびたい子が 近づいて「ポーン!」と はじく。近くの 仲間へ パスすると、受けた子が また はじいて ラリーになる
##   - わっか:水の中に うかぶ たての わっか。あそびたい子が かたがわから 泳いできて くぐりぬける(「くぐった♪」)
## あそぶと きもちが 上がる(げんきな子は とくに すき)。そばに おもちゃが あるだけでも 少し うれしい。
## つかむツールで 動かせる。消すツールで クリックすると しまう(インクが 半分 もどる)

const BALL_COST := 80.0
const HOOP_COST := 60.0
const BALL_R := 4.5              ## ボールの 半径(セル)
const HOOP_R := 10.0             ## わっかの 半分の 高さ(セル)
const HOOP_W := 3.5              ## わっかの 半分の はば(たての だ円)
const PLAY_RANGE := 90.0         ## この きょりの 子が あそびに来る
const NEAR_RANGE := 60.0         ## 「おもちゃが そばにある」
const PLAY_CHANCE := 0.05        ## 1 秒に あそびに行く 確率の もと
const PLAY_GIVEUP := 14.0        ## これだけ たっても とどかなければ あきらめる
const KICK_SPEED := 46.0
const RALLY_TIME := 7.0          ## この秒数の うちに ほかの子が はじけば パス(ラリー)
const MAX_PLAYERS := { "ball": 2, "hoop": 3 }
const TRAIT_PLAY := [0.6, 2.0, 0.8, 0.6, 1.3]   ## 性格ごとの あそびずき(のんびり・げんき・くいしんぼう・こわがり・さみしがり)

var toys: Array = []             ## { "kind": "ball"/"hoop", "pos", "vel", "spin", "last": 名前, "last_t", "rally", "id" }
var grabbed: Dictionary = {}
var _next_id: int = 1
var _tick: float = 0.0
## このゲームで あそんだ 回数(start / kick / pass / hoop / giveup / lost)
var stats: Dictionary = {}


func _note(k: String) -> void:
	stats[k] = int(stats.get(k, 0)) + 1


static func is_toy(name: String) -> bool:
	return name == "toy_ball" or name == "toy_hoop"


static func cost_of(name: String) -> float:
	return BALL_COST if name == "toy_ball" else HOOP_COST


static func kind_of(name: String) -> String:
	return "ball" if name == "toy_ball" else "hoop"


func place(name: String, cell: Vector2) -> Dictionary:
	var t := { "kind": kind_of(name), "pos": cell, "vel": Vector2.ZERO, "spin": 0.0, "last": "", "last_t": 99.0, "rally": 0, "id": _next_id }
	_next_id += 1
	toys.append(t)
	return t


func clear() -> void:
	toys.clear()
	grabbed = {}


func load_from(arr: Array) -> void:
	toys.assign(arr)
	grabbed = {}
	for t in toys:
		_next_id = maxi(_next_id, int(t.get("id", 0)) + 1)


func toy_at(cell: Vector2) -> Dictionary:
	for t in toys:
		if _hit(t, cell, 3.0):
			return t
	return {}


func _hit(t: Dictionary, p: Vector2, pad: float) -> bool:
	var d: Vector2 = p - t["pos"]
	if t["kind"] == "ball":
		return d.length() <= BALL_R + pad
	return absf(d.x) <= HOOP_W + pad and absf(d.y) <= HOOP_R + pad


func remove(t: Dictionary) -> void:
	toys.erase(t)
	if grabbed == t:
		grabbed = {}


func grab(t: Dictionary) -> void:
	grabbed = t


func release() -> void:
	grabbed = {}


func is_grabbing() -> bool:
	return not grabbed.is_empty()


## 毎フレーム。くらげ(world)、粗い地図(occ)、水の流れ(cur)。できごとを 返す:
##   [{ "type": "kick"/"pass"/"hoop"/"giveup", "c": Creature, "other": Creature, "toy": Dictionary }]
func update(dt: float, world: Node, occ: OccMap, cur: CurrentField, mouse: Vector2, rng: RandomNumberGenerator) -> Array:
	var ev: Array = []
	var cs: Array = world.creatures
	for t in toys:
		t["last_t"] = float(t["last_t"]) + dt
		if t == grabbed:
			var np: Vector2 = t["pos"].lerp(mouse, minf(dt * 18.0, 1.0))
			t["vel"] = (np - t["pos"]) / maxf(dt, 0.001)
			t["pos"] = np
			continue
		if t["kind"] == "ball":
			_ball_physics(t, dt, occ, cur)
			_ball_touch(t, cs, ev, rng)
		else:
			_hoop_touch(t, cs, ev, rng)
	# あそびに行く子を えらぶ(1 秒ごと)・まいフレーム 目あてを 動かす
	_tick -= dt
	if _tick <= 0.0:
		_tick = 1.0
		_choose_players(cs, rng)
	for c in cs:
		if c.play_toy == 0:
			continue
		var t := _by_id(c.play_toy)
		if t.is_empty() or not _can_keep_playing(c):
			_note("lost")
			_stop(c, rng)
			continue
		c.play_t += dt
		if c.play_t > PLAY_GIVEUP:
			ev.append({ "type": "giveup", "c": c, "toy": t })
			_note("giveup")
			_stop(c, rng)
			continue
		if t["kind"] == "ball":
			# ボールの すこし 手前(パスしたい 相手と 反対がわ)から ぶつかりに行く
			c.play_point = t["pos"]
		else:
			c.play_point = t["pos"] + Vector2(c.play_side * (HOOP_W + c.half_size.x + 8.0), 0.0) if c.play_stage == 0 \
					else t["pos"] - Vector2(c.play_side * (HOOP_W + c.half_size.x + 10.0), 0.0)
			if c.play_stage == 0 and c.pos.distance_to(c.play_point) < 6.0:
				c.play_stage = 1
	return ev


func _by_id(id: int) -> Dictionary:
	for t in toys:
		if int(t["id"]) == id:
			return t
	return {}


static func _can_keep_playing(c: Creature) -> bool:
	return not c.dead and not c.grabbed and c.state == Creature.State.SWIM and c.rival == null and c.food > 0.25 and c._danger_t <= 0.0


static func _can_start(c: Creature) -> bool:
	return _can_keep_playing(c) and c.play_toy == 0 and c.play_cd <= 0.0 and c.submerged > 0.6 and c.hp > 50.0 \
			and not c.wants_food() and c.mood >= 30.0 and not c.brooding


func _stop(c: Creature, rng: RandomNumberGenerator) -> void:
	c.play_toy = 0
	c.play_stage = 0
	c.play_t = 0.0
	c.play_cd = rng.randf_range(10.0, 24.0)


func _choose_players(cs: Array, rng: RandomNumberGenerator) -> void:
	for c in cs:
		c.toy_near = false
	for t in toys:
		var n := 0
		for c in cs:
			if c.play_toy == int(t["id"]):
				n += 1
		for c in cs:
			var d: float = c.pos.distance_to(t["pos"])
			if d < NEAR_RANGE:
				c.toy_near = true
			if n >= int(MAX_PLAYERS[t["kind"]]) or d > PLAY_RANGE or not _can_start(c):
				continue
			var p: float = PLAY_CHANCE * TRAIT_PLAY[c.personality] * (1.5 if c.baby else 1.0) * clampf(c.mood / 60.0, 0.5, 1.6)
			# こわがりは きもちが 上向きの時だけ
			if c.personality == Creature.Trait.TIMID and c.mood < 55.0:
				p *= 0.3
			if rng.randf() < p:
				c.play_toy = int(t["id"])
				c.play_t = 0.0
				c.play_stage = 0
				c.play_side = 1.0 if c.pos.x > t["pos"].x else -1.0
				c.play_point = t["pos"]
				n += 1
				_note("start")
				if c.emote_t <= 0.0:
					c.say(["あそぼ!", "ボールだ〜" if t["kind"] == "ball" else "わっかだ〜", "わくわく"][rng.randi() % 3], 1.2)


# ---------------- ボール ----------------

static func _solid_at(occ: OccMap, p: Vector2) -> bool:
	if occ == null:
		return false
	var v := occ.raw(occ.block_of(p))
	return OccMap.metal(v) or OccMap.solid(v) + OccMap.hard(v) + OccMap.powder(v) >= 6


static func _blocked(occ: OccMap, p: Vector2) -> bool:
	for k in 8:
		if _solid_at(occ, p + Vector2.from_angle(TAU * k / 8.0) * BALL_R):
			return true
	return false


func _ball_physics(t: Dictionary, dt: float, occ: OccMap, cur: CurrentField) -> void:
	var p: Vector2 = t["pos"]
	var v: Vector2 = t["vel"]
	var wet := occ != null and OccMap.liquid(occ.raw(occ.block_of(p))) >= 8
	if wet:
		# 水の中:ほとんど うく(ほんの少し しずむ)。水の流れに のる。水の ていこうで おそくなる
		v += Vector2(0, 4.0) * dt
		if cur != null:
			v += (cur.sample_water(p) - v) * minf(0.6 * dt, 1.0)
		v *= exp(-0.9 * dt)
	else:
		v += Vector2(0, 70.0) * dt
		v *= exp(-0.1 * dt)
	v = v.limit_length(90.0)
	# うまってしまったら 上へ にげる
	if _blocked(occ, p):
		p += Vector2(0, -1.0)
		v = Vector2(v.x * 0.5, minf(v.y, 0.0))
	else:
		var nx := p + Vector2(v.x * dt, 0)
		if _blocked(occ, nx):
			v.x = -v.x * 0.55
		else:
			p = nx
		var ny := p + Vector2(0, v.y * dt)
		if _blocked(occ, ny):
			if v.y > 0.0:
				v.x *= 1.0 - minf(2.5 * dt, 1.0)     # ころがる まさつ
			v.y = -v.y * 0.5
		else:
			p = ny
	t["spin"] = fmod(float(t["spin"]) + v.x * dt / BALL_R, TAU)
	t["pos"] = p
	t["vel"] = v


func _ball_touch(t: Dictionary, cs: Array, ev: Array, rng: RandomNumberGenerator) -> void:
	for c in cs:
		if c.dead or c.grabbed:
			continue
		var p: Vector2 = t["pos"]
		var d: float = c.pos.distance_to(p)
		var reach: float = BALL_R + c.half_size.x * 0.8
		if d >= reach:
			continue
		var n: Vector2 = (p - c.pos).normalized() if d > 0.1 else Vector2.UP
		# かさならないように おしだす
		t["pos"] = c.pos + n * reach
		if c.play_toy == int(t["id"]):
			# あそびに来た子:ポーン!(近くの 仲間へ パス)
			var mate: Creature = null
			var best := 80.0
			for o in cs:
				if o != c and not o.dead and o.pos.distance_to(c.pos) < best:
					best = o.pos.distance_to(c.pos)
					mate = o
			var dir: Vector2 = (mate.pos - p).normalized() if mate != null else (n + Vector2(rng.randf_range(-0.6, 0.6), -0.5)).normalized()
			dir = (dir + Vector2(0, -0.25)).normalized()
			t["vel"] = dir * KICK_SPEED * rng.randf_range(0.85, 1.15)
			c.pulse_t = 0.3
			var passed: bool = t["last"] != "" and t["last"] != c.nickname and float(t["last_t"]) < RALLY_TIME
			var from: Creature = null
			if passed:
				for o in cs:
					if o.nickname == t["last"]:
						from = o
				t["rally"] = int(t["rally"]) + 1
			else:
				t["rally"] = 0
			t["last"] = c.nickname
			t["last_t"] = 0.0
			ev.append({ "type": "pass" if passed and from != null else "kick", "c": c, "other": from, "toy": t })
			_note("pass" if passed and from != null else "kick")
			_stop(c, rng)
			# げんきな子は すぐ また あそびたい
			if c.personality == Creature.Trait.LIVELY:
				c.play_cd *= 0.4
		else:
			# たまたま ぶつかった:かるく おされる
			t["vel"] = t["vel"] + n * 12.0 + c.vel * 0.3


# ---------------- わっか ----------------

func _hoop_touch(t: Dictionary, cs: Array, ev: Array, rng: RandomNumberGenerator) -> void:
	var hp: Vector2 = t["pos"]
	for c in cs:
		if c.play_toy != int(t["id"]) or c.play_stage != 1:
			continue
		# 反対がわへ ぬけたら くぐった(わっかの 高さの 中を 通った時だけ)
		var side := signf(c.pos.x - hp.x)
		if side != 0.0 and side != c.play_side and absf(c.pos.y - hp.y) < HOOP_R * 0.8:
			ev.append({ "type": "hoop", "c": c, "toy": t })
			_note("hoop")
			c.pulse_t = 0.35
			# げんきな子は もう いっかい
			if c.personality == Creature.Trait.LIVELY and rng.randf() < 0.5:
				c.play_side = side
				c.play_stage = 0
				c.play_t = 0.0
			else:
				_stop(c, rng)


# ---------------- 絵 ----------------

func draw(canvas: CanvasItem, cell_px: float, ghost: String, mouse: Vector2, ok: bool) -> void:
	for t in toys:
		_draw_toy(canvas, cell_px, t["kind"], t["pos"], float(t["spin"]), 1.0)
	if is_toy(ghost):
		_draw_toy(canvas, cell_px, kind_of(ghost), mouse, 0.0, 0.45 if ok else 0.25)


static func _draw_toy(c: CanvasItem, px: float, kind: String, pos: Vector2, spin: float, a: float) -> void:
	var at := pos * px
	if kind == "ball":
		var r := BALL_R * px
		# ビーチボール:6 色の くし形が まわる
		var cols := [Color(1.0, 0.45, 0.6), Color(1, 1, 1), Color(0.35, 0.8, 1.0), Color(1, 1, 1), Color(1.0, 0.85, 0.3), Color(1, 1, 1)]
		for k in 6:
			var a0 := spin + TAU * k / 6.0
			var pts := PackedVector2Array([at])
			for s in 7:
				pts.append(at + Vector2.from_angle(a0 + TAU / 6.0 * s / 6.0) * r)
			c.draw_colored_polygon(pts, Color(cols[k], a))
		c.draw_arc(at, r, 0.0, TAU, 28, Color(0.15, 0.15, 0.25, 0.7 * a), px * 0.35, true)
		c.draw_circle(at + Vector2(-r * 0.35, -r * 0.4), r * 0.22, Color(1, 1, 1, 0.55 * a))
	else:
		# たての わっか:にじ色の だ円
		var n := 36
		for k in n:
			var a0 := TAU * k / n
			var a1 := TAU * (k + 1) / n
			var p0 := at + Vector2(cos(a0) * HOOP_W, sin(a0) * HOOP_R) * px
			var p1 := at + Vector2(cos(a1) * HOOP_W, sin(a1) * HOOP_R) * px
			c.draw_line(p0, p1, Color.from_hsv(float(k) / n, 0.55, 1.0, a), px * 0.9, true)
