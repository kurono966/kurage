extends RefCounted
## おもちゃ:くらげが あそぶ。体は くらげ・サメ・カニと 同じく、シミュレーションの格子に 1 ドット = 1 セル で 書きこむ
## (CreatureWorld.extra_bodies。体の番号 FallingSandSim.TOY_SLOT_BASE から MAX_TOYS こ)。
## だから 水や砂を おしのけ、砂に のり、くらげ・サメ・カニと ぶつかる。まわりの ようすは GPU の しらべ(probe)で 知る。
## おもちゃは エサを 食べない(おしのける。sand_sim.glsl の TOY_SLOTS_FROM)
##   - ボール:ビーチボール(直径 9 ドット)。水より 少し重いので ゆっくり しずむ。水流に のり、かべ・砂で はねて ころがる。
##     あそびたい子が 近づいて「ポーン!」と はじく。近くの 仲間へ パスすると、受けた子が また はじいて ラリーになる
##   - トンネル:よこに ねかせた 土管(長さ 34・高さ 23 ドット、内がわの 高さ 17)。重いので しずんで 動かない。
##     あそびたい子が かたがわの 口から 泳いで入り、反対がわの 口へ ぬける(横から見た 2D なので、左右が あいた 形でないと 通れない)
## あそぶと きもちが 上がる(げんきな子は とくに すき)。そばに おもちゃが あるだけでも 少し うれしい。
## つかむツールで 動かせる。消すツールで クリックすると しまう(インクが 半分 もどる)

const BALL_COST := 80.0
const TUNNEL_COST := 60.0
const BALL_R := 4.6              ## ボールの 半径(ドット)
const TUNNEL_W := 34             ## トンネルの 長さ・高さ・かべの あつさ(ドット)
const TUNNEL_H := 23
const TUNNEL_T := 3
const BALL_DENSITY := 1.06       ## 水より 少し重い(ゆっくり しずむ)
const TUNNEL_DENSITY := 2.5        ## 重い(しずんで 動かない)
const PLAY_RANGE := 90.0         ## この きょりの 子が あそびに来る
const NEAR_RANGE := 60.0         ## 「おもちゃが そばにある」
const PLAY_CHANCE := 0.05        ## 1 秒に あそびに行く 確率の もと
const PLAY_GIVEUP := 14.0        ## これだけ たっても とどかなければ あきらめる
const KICK_SPEED := 50.0
const RALLY_TIME := 7.0          ## この秒数の うちに ほかの子が はじけば パス(ラリー)
const MAX_PLAYERS := { "ball": 2, "tunnel": 3 }
const TRAIT_PLAY := [0.6, 2.0, 0.8, 0.6, 1.3]   ## 性格ごとの あそびずき(のんびり・げんき・くいしんぼう・こわがり・さみしがり)
const G := 110.0

## 体の色(生き物のパレット CreatureArt。16 + 色 = こおった色、32 + 色 = こげた色 を 借りる)
const COL_PINK := CreatureArt.C_CHEEK
const COL_WHITE := CreatureArt.C_FEATHER
const COL_YELLOW := CreatureArt.C_HORN_TIP
const COL_BLUE := 16 + CreatureArt.C_SHARK
const COL_LINE := 32 + CreatureArt.C_SHARK
const COL_SHINE := CreatureArt.C_HIGHLIGHT
const BALL_COLS := [COL_PINK, COL_WHITE, COL_BLUE, COL_WHITE, COL_YELLOW, COL_WHITE]
const TUNNEL_COLS := [COL_PINK, COL_WHITE, COL_YELLOW, COL_WHITE, COL_BLUE, COL_WHITE]

## { "kind": "ball"/"tunnel", "pos", "vel", "spin", "temp", "slot", "grounded", "last": 名前, "last_t", "rally", "id" }
var toys: Array = []
var grabbed: Dictionary = {}
var _grab_target: Vector2 = Vector2.ZERO
var _next_id: int = 1
var _tick: float = 0.0
## このゲームで あそんだ 回数(start / kick / pass / tunnel / giveup / lost)
var stats: Dictionary = {}


func _note(k: String) -> void:
	stats[k] = int(stats.get(k, 0)) + 1


static func is_toy(name: String) -> bool:
	return name == "toy_ball" or name == "toy_tunnel"


static func cost_of(name: String) -> float:
	return BALL_COST if name == "toy_ball" else TUNNEL_COST


static func kind_of(name: String) -> String:
	return "ball" if name == "toy_ball" else "tunnel"


static func half_of(kind: String) -> Vector2:
	return Vector2(BALL_R, BALL_R) if kind == "ball" else Vector2(TUNNEL_W / 2.0, TUNNEL_H / 2.0)


func is_full() -> bool:
	return toys.size() >= FallingSandSim.MAX_TOYS


func _free_slot() -> int:
	for k in FallingSandSim.MAX_TOYS:
		var s := FallingSandSim.TOY_SLOT_BASE + k
		var used := false
		for t in toys:
			if int(t.get("slot", -1)) == s:
				used = true
				break
		if not used:
			return s
	return -1


func place(name: String, cell: Vector2) -> Dictionary:
	var slot := _free_slot()
	if slot < 0:
		return {}
	var t := { "kind": kind_of(name), "pos": cell, "vel": Vector2.ZERO, "spin": 0.0, "temp": 20.0, "slot": slot, "grounded": false,
		"last": "", "last_t": 99.0, "rally": 0, "id": _next_id }
	_next_id += 1
	toys.append(t)
	return t


func clear() -> void:
	toys.clear()
	grabbed = {}


func load_from(arr: Array) -> void:
	toys.clear()
	grabbed = {}
	for t in arr:
		var d: Dictionary = t
		# 前の版の「わっか」は トンネルに する
		if d.get("kind", "") == "hoop":
			d["kind"] = "tunnel"
		d["slot"] = -1
		for k in ["temp", "grounded", "spin"]:
			if not d.has(k):
				d[k] = { "temp": 20.0, "grounded": false, "spin": 0.0 }[k]
		d["slot"] = _free_slot()
		if int(d["slot"]) < 0:
			continue
		toys.append(d)
		_next_id = maxi(_next_id, int(d.get("id", 0)) + 1)


func toy_at(cell: Vector2) -> Dictionary:
	for t in toys:
		var d: Vector2 = cell - t["pos"]
		var h := half_of(t["kind"]) + Vector2(2, 2)
		if absf(d.x) <= h.x and absf(d.y) <= h.y:
			return t
	return {}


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


func set_grab_target(cell: Vector2) -> void:
	_grab_target = cell


## 毎フレーム。くらげ(world)、水の流れ(cur)。できごとを 返す:
##   [{ "type": "kick"/"pass"/"tunnel"/"giveup", "c": Creature, "other": Creature, "toy": Dictionary }]
func update(dt: float, world: Node, cur: CurrentField, w: int, h: int, rng: RandomNumberGenerator) -> Array:
	var ev: Array = []
	var cs: Array = world.creatures
	for t in toys:
		t["last_t"] = float(t["last_t"]) + dt
		_physics(t, dt, world, cur, w, h)
		if t["kind"] == "ball":
			_ball_touch(t, cs, ev, rng)
		else:
			_tunnel_touch(t, cs, ev, rng)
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
			c.play_point = t["pos"]
		else:
			# トンネル:かたがわの 口の前 → 中を 通って 反対がわの 口の外へ
			var mid: Vector2 = t["pos"]
			var off: float = TUNNEL_W / 2.0 + c.half_size.x + 6.0
			c.play_point = mid + Vector2(c.play_side * off, 0.0) if c.play_stage == 0 else mid - Vector2(c.play_side * (off + 4.0), 0.0)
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
			if n >= int(MAX_PLAYERS[t["kind"]]) or d > PLAY_RANGE or not _can_start(c) or t == grabbed:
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
					c.say(["あそぼ!", "ボールだ〜" if t["kind"] == "ball" else "トンネルだ〜", "わくわく"][rng.randi() % 3], 1.2)


# ---------------- 物理(くらげと同じ しらべ probe を使う) ----------------

const DIRS: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]


func _physics(t: Dictionary, dt: float, world: Node, cur: CurrentField, w: int, h: int) -> void:
	var p: Vector2 = t["pos"]
	var v: Vector2 = t["vel"]
	var hs := half_of(t["kind"])
	if t == grabbed:
		var to := _grab_target - p
		t["vel"] = to / maxf(dt, 0.001) * 0.35
		t["pos"] = (p + to * 0.35).clamp(hs + Vector2(1, 1), Vector2(w, h) - hs - Vector2(1, 1))
		return
	var pr: PackedInt32Array = world.probe_for(int(t["slot"])) if world != null else PackedInt32Array()
	var ok := pr.size() >= FallingSandSim.PROBE_FIELDS and pr[0] > 0
	var sub := 0.0
	var rho_l := 1.0
	if ok:
		var liquid := pr[12] + pr[13] + pr[14] + pr[15]
		sub = clampf(liquid / float(maxi(pr[3], 1)) * 1.15, 0.0, 1.0)
		rho_l = pr[16] / 10.0 / liquid if liquid > 0 else 1.0
		t["temp"] = float(pr[1]) / 64.0 / pr[0] - 1000.0
	var dens := BALL_DENSITY if t["kind"] == "ball" else TUNNEL_DENSITY
	# 重力と浮力・上に積もった粉の重さ
	v += Vector2(0, G * (1.0 - sub * rho_l / dens)) * dt
	if ok:
		v += Vector2(0, minf(pr[21], 40) * 1.5) * dt
	# 抵抗(水の中では まわりの水に対して。流れがあれば運ばれる)
	var flow: Vector2 = (cur.sample_water(p) if cur != null else Vector2.ZERO) * sub
	v = flow + (v - flow) * exp(-(0.2 + 1.6 * sub) * dt)
	# 接触:固い物・ほかの体には はね返り、粉には のる
	var grounded := false
	if ok:
		for k in 4:
			var d := DIRS[k]
			var into := v.dot(d)
			var st := pr[4 + k]
			var pw := pr[8 + k]
			if k == 2 and st + pw >= 2:
				grounded = true
			if into <= 0.0:
				continue
			if st >= 1 or (pw >= 2 and k == 2):
				v -= d * into * (1.45 if t["kind"] == "ball" else 1.0)     # ボールは はねる
			elif pw >= 2:
				v -= d * into * minf(pw * 2.0 * dt, 0.9)
		if grounded:
			# ころがる(ボール)・止まる(トンネル)
			v.x *= exp(-(1.2 if t["kind"] == "ball" else 12.0) * dt)
		# めり込んだら 押し戻す(トンネルは 重いので、中を 通る くらげに おされて 動かない)
		if pr[22] > 2 and t["kind"] == "ball":
			var bc := Vector2(pr[23], pr[24]) / pr[22]
			var out := (p - bc).normalized() if (p - bc).length() > 0.01 else Vector2.UP
			p += out * minf(pr[22] * 0.04, 1.0)
			var iw := v.dot(-out)
			if iw > 0.0:
				v += out * iw
	t["grounded"] = grounded
	v = v.limit_length(120.0)
	p += v * dt
	p = p.clamp(hs + Vector2(1, 1), Vector2(w, h) - hs - Vector2(1, 1))
	if t["kind"] == "ball":
		t["spin"] = fmod(float(t["spin"]) + v.x * dt / BALL_R, TAU)
	t["pos"] = p
	t["vel"] = v


func _ball_touch(t: Dictionary, cs: Array, ev: Array, rng: RandomNumberGenerator) -> void:
	if t == grabbed:
		return
	for c in cs:
		if c.dead or c.grabbed:
			continue
		var p: Vector2 = t["pos"]
		var d: float = c.pos.distance_to(p)
		var reach: float = BALL_R + maxf(c.half_size.x, c.half_size.y) + 2.5
		if d >= reach:
			continue
		var n: Vector2 = (p - c.pos).normalized() if d > 0.1 else Vector2.UP
		if c.play_toy == int(t["id"]):
			# あそびに来た子:ポーン!(近くの 仲間へ パス)
			var mate: Creature = null
			var best := 80.0
			for o in cs:
				if o != c and not o.dead and o.pos.distance_to(c.pos) < best:
					best = o.pos.distance_to(c.pos)
					mate = o
			var dir: Vector2 = (mate.pos - p).normalized() if mate != null else (n + Vector2(rng.randf_range(-0.6, 0.6), -0.5)).normalized()
			dir = (dir + Vector2(0, -0.3)).normalized()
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
			# たまたま ぶつかった:泳いできた いきおいで おされる
			var push := maxf(c.vel.dot(n), 0.0)
			if push > 0.0:
				t["vel"] = t["vel"] + n * push * 0.6


func _tunnel_touch(t: Dictionary, cs: Array, ev: Array, rng: RandomNumberGenerator) -> void:
	var ap: Vector2 = t["pos"]
	for c in cs:
		if c.play_toy != int(t["id"]) or c.play_stage != 1:
			continue
		# 反対がわの 口から 出たら くぐった(トンネルの 中の 高さを 通った時だけ)
		var side := signf(c.pos.x - ap.x)
		var out_of := absf(c.pos.x - ap.x) > TUNNEL_W / 2.0
		if side != 0.0 and side != c.play_side and out_of and absf(c.pos.y - ap.y) < TUNNEL_H / 2.0 - TUNNEL_T:
			ev.append({ "type": "tunnel", "c": c, "toy": t })
			_note("tunnel")
			c.pulse_t = 0.35
			# げんきな子は もう いっかい
			if c.personality == Creature.Trait.LIVELY and rng.randf() < 0.5:
				c.play_side = side
				c.play_stage = 0
				c.play_t = 0.0
			else:
				_stop(c, rng)


# ---------------- 体(格子に書きこむ) ----------------

## [体の中心からの ずれ, 色] の ならび
static func pixels(kind: String, spin: float) -> Array:
	var out: Array = []
	if kind == "ball":
		var r := BALL_R
		var n := int(ceil(r))
		for y in range(-n, n + 1):
			for x in range(-n, n + 1):
				var d := Vector2(x, y).length()
				if d > r:
					continue
				var col: int
				if d > r - 1.0:
					col = COL_LINE
				elif x == -2 and y == -2:
					col = COL_SHINE
				else:
					var a := fposmod(atan2(float(y), float(x)) - spin, TAU)
					col = BALL_COLS[int(a / TAU * 6.0) % 6]
				out.append([Vector2i(x, y), col])
	else:
		# 土管:上と下の かべ(あつさ TUNNEL_T)。左右の 口は あいている。かべは しまもよう、口の ふちは 少し 太い
		var hw := TUNNEL_W / 2
		var hh := TUNNEL_H / 2
		for y in range(-hh, hh + 1):
			var wall := y < -hh + TUNNEL_T or y > hh - TUNNEL_T
			for x in range(-hw, hw):
				var rim := x < -hw + 2 or x >= hw - 2
				# 口の ふち(つば):かべより 1 ドット 内がわへ
				var lip := rim and (y == -hh + TUNNEL_T or y == hh - TUNNEL_T)
				if not wall and not lip:
					continue
				var col: int
				if y == -hh or y == hh or x == -hw or x == hw - 1 or lip:
					col = COL_LINE
				elif rim:
					col = COL_YELLOW
				else:
					col = TUNNEL_COLS[((hw + x) / 3) % TUNNEL_COLS.size()]
				out.append([Vector2i(x, y), col])
	return out


## CreatureWorld が毎フレーム呼ぶ。おもちゃの体のドットを px に、位置・速さなどを info に積む
func append_body(px: PackedInt32Array, info: PackedFloat32Array, w: int, h: int) -> void:
	for t in toys:
		var slot := int(t["slot"])
		if slot < FallingSandSim.TOY_SLOT_BASE or slot >= FallingSandSim.MAX_BODY_SLOTS:
			continue
		var pos: Vector2 = t["pos"]
		var o := Vector2i(roundi(pos.x), roundi(pos.y))
		for e in pixels(t["kind"], float(t["spin"])):
			var p: Vector2i = o + (e[0] as Vector2i)
			if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
				continue
			FallingSandSim.encode_pix(px, p, int(e[1]), slot)
		var k := slot * FallingSandSim.INFO_STRIDE
		var v: Vector2 = t["vel"]
		var hs := half_of(t["kind"])
		info[k] = pos.x
		info[k + 1] = pos.y
		info[k + 2] = v.x
		info[k + 3] = v.y
		info[k + 4] = float(t["temp"])
		info[k + 5] = hs.x
		info[k + 6] = hs.y
		info[k + 7] = 0.0


# ---------------- 置く前の かげ ----------------

## 置く場所の かげ(体と同じ ドットで うすく)
func draw_ghost(canvas: CanvasItem, cell_px: float, ghost: String, mouse: Vector2, ok: bool) -> void:
	if not is_toy(ghost):
		return
	var o := Vector2i(roundi(mouse.x), roundi(mouse.y))
	var a := 0.45 if ok else 0.2
	for e in pixels(kind_of(ghost), 0.0):
		var p: Vector2i = o + (e[0] as Vector2i)
		var col: Color = CreatureArt.BASE.get(int(e[1]) & 15, [Color.WHITE])[0]
		canvas.draw_rect(Rect2(Vector2(p) * cell_px, Vector2(cell_px, cell_px)), Color(col, a))
