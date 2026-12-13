extends Node2D
## カニたち(出来事「蟹曜日」で空から降ってくる)。KurageFarm が preload して使う。
## カニの体も サメと同じように、シミュレーションの格子に 1ドット = 1セル で書きこむ
## (CreatureWorld.extra_bodies。生き物番号 SLOT_BASE から MAX_CRABS 匹)。このノードが描くのは ふきだしだけ。
##   落ちる:空から重力で落ちる(水の中では ゆっくり しずむ)
##   歩く:底や地面を横歩きする。近くの底に エサ・プランクトン・落ち葉のエサ があれば そこへ向かう。
##        体が エサに重なると食べる(くらげと同じしくみ。格子の体の書き込みで エサのセルが消える)
##   住みつく:出来事が終わっても帰らない。おなかが空くと しょんぼりする
##   苦手:とても熱い所(溶岩)では ゆであがって エサになる。電気の流れる水では しびれて止まる
## くらげは カニを こわがらない(エサの取り合いの相手)

signal ate(crab: Dictionary)
signal left(crab: Dictionary, text: String)
signal splashed(pos: Vector2)

const MAX_CRABS := 10
## カニの生き物番号のはじめ(くらげ 100 匹 + サメ 8 匹の後)
const SLOT_BASE := FallingSandSim.MAX_CREATURES + 8
const G := 110.0
const SINK_SPEED := 22.0        # 水の中で しずむ速さ
const WALK_SPEED := 11.0        # 横歩きの速さ(セル/秒)
const LOOK_RANGE := 90.0        # エサに気づく横の距離
const LOOK_DEPTH := 14.0        # エサに気づく上下の距離(底に落ちたエサだけ)
const STEP_UP := 4              # 歩いて のりこえられる段差(セル)
const HUNGER := 0.006           # おなかの減り(毎秒)
const HALF := Vector2(6.5, 3.5)

## ドット絵(正面、1ドット = 1セル)。. 透明 / R 甲羅 / D かげ・あし / E 目 / W 目の光 / C はさみ
const ART: Array[String] = [
	".CC.......CC.",
	"C..C.W.W.C..C",
	".CCC.E.E.CCC.",
	"...RRDRDRR...",
	"..RRRRRRRRR..",
	"..DRRRRRRRD..",
	".D.D.D.D.D.D.",
]
## はさみを閉じた絵(食べている時・おこった時に ちょきちょき)
const ART_SNIP: Array[String] = [
	"..C.......C..",
	".CCC.W.W.CCC.",
	".CCC.E.E.CCC.",
	"...RRDRDRR...",
	"..RRRRRRRRR..",
	"..DRRRRRRRD..",
	".D.D.D.D.D.D.",
]
## 歩いている時の足(1行目と交互)
const LEGS_B := "D.D.D...D.D.D"
## 色番号(CreatureArt のパレット)。甲羅は C_CRAB(赤)、かげは その「こげた色」(暗い赤)
const PAL := {
	"R": CreatureArt.C_CRAB, "D": 32 + CreatureArt.C_CRAB, "C": CreatureArt.C_CRAB,
	"E": CreatureArt.C_EYE, "W": CreatureArt.C_HIGHLIGHT,
}

var sim: FallingSandSim
var creatures: CreatureWorld
var cell_scale: float = 4.0
## カニ {pos, vel, dir, state("fall"|"walk"), food, target(Vector2 または null), look_t, wander_t, bob, say, say_t, snip_t, stun_t, grabbed, eaten_n}
var crabs: Array[Dictionary] = []
var _grabbed: Dictionary = {}
var _grab_target: Vector2 = Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _key: int = 2000000         # sim.request_floor の番号(カニごと)


func setup(s: FallingSandSim, cw: CreatureWorld, scale: float) -> void:
	sim = s
	creatures = cw
	cell_scale = scale
	z_index = 6
	_rng.randomize()


func clear() -> void:
	crabs.clear()
	_grabbed = {}


func count() -> int:
	return crabs.size()


func drop(x: float, y: float) -> void:
	if crabs.size() >= MAX_CRABS:
		return
	crabs.append({ "pos": Vector2(x, y), "vel": Vector2(_rng.randf_range(-8.0, 8.0), 0.0), "dir": 1 if _rng.randf() < 0.5 else -1,
			"state": "fall", "food": 0.6, "target": null, "look_t": 0.0, "wander_t": _rng.randf_range(1.0, 3.0),
			"bob": _rng.randf() * TAU, "say": "", "say_t": 0.0, "snip_t": 0.0, "stun_t": 0.0, "grabbed": false,
			"eaten_n": 0, "was_water": false, "stay_t": 0.0, "ignore": null, "ignore_t": 0.0, "qid": _next_key() })


func _next_key() -> int:
	_key += 1
	return _key


# ---------------- つかむ ----------------

func crab_at(cell: Vector2, margin: float = 3.0) -> Dictionary:
	for c in crabs:
		var d: Vector2 = (cell - c["pos"]).abs()
		if d.x <= HALF.x + margin and d.y <= HALF.y + margin:
			return c
	return {}


func grab(c: Dictionary) -> void:
	release()
	if c.is_empty():
		return
	_grabbed = c
	c["grabbed"] = true
	_say(c, "はなせ〜!")


func is_grabbing() -> bool:
	return not _grabbed.is_empty()


func release() -> void:
	if not _grabbed.is_empty():
		_grabbed["grabbed"] = false
		_grabbed["state"] = "fall"
	_grabbed = {}


func set_grab_target(cell: Vector2) -> void:
	_grab_target = cell


# ---------------- まわりの様子 ----------------

func _block(p: Vector2) -> int:
	var occ := creatures.occ
	if occ == null:
		return 0
	return occ.raw(occ.block_of(p))


## 通れないか。エサの入ったブロックは通れる(エサの山に もぐりこんで食べる)
func _blocked(p: Vector2) -> bool:
	var v := _block(p)
	if OccMap.food(v) and OccMap.solid(v) + OccMap.hard(v) < 6:
		return false
	return OccMap.solid(v) + OccMap.hard(v) + OccMap.powder(v) >= 6


func _water(p: Vector2) -> bool:
	return OccMap.liquid(_block(p)) >= 6


## 足もと(体の下の左・まん中・右)に何かあるか
func _on_ground(p: Vector2) -> bool:
	for dx in [-HALF.x + 1.0, 0.0, HALF.x - 1.0]:
		if _blocked(p + Vector2(dx, HALF.y + 1.5)):
			return true
	return false


## 近くの底にあるエサ(4セル単位で探す)。見つからなければ null
func _find_food(p: Vector2, ignore: Variant = null) -> Variant:
	var occ := creatures.occ
	if occ == null:
		return null
	var B := float(FallingSandSim.OCC_BLOCK)
	var best: Variant = null
	var best_d := LOOK_RANGE
	var by0 := int((p.y - LOOK_DEPTH) / B)
	var by1 := int((p.y + LOOK_DEPTH) / B)
	var bx0 := int((p.x - LOOK_RANGE) / B)
	var bx1 := int((p.x + LOOK_RANGE) / B)
	for by in range(maxi(by0, 0), mini(by1 + 1, occ.size.y)):
		for bx in range(maxi(bx0, 0), mini(bx1 + 1, occ.size.x)):
			if OccMap.food(occ.raw(Vector2i(bx, by))):
				var c := Vector2((bx + 0.5) * B, (by + 0.5) * B)
				# 食べられなかった所(砂に うまったエサなど)は しばらく あきらめる
				if ignore != null and c.distance_to(ignore) < 10.0:
					continue
				var d := absf(c.x - p.x) + absf(c.y - p.y) * 0.5
				if d < best_d:
					best_d = d
					best = c
	return best


# ---------------- 毎フレーム ----------------

func _process(delta: float) -> void:
	var dt := 0.0 if sim == null or sim.paused else minf(delta, 1.0 / 30.0) * sim.speed
	if dt > 0.0:
		for i in range(crabs.size() - 1, -1, -1):
			if i < crabs.size():
				_update(crabs[i], dt, SLOT_BASE + i)
	queue_redraw()


func _update(c: Dictionary, dt: float, slot: int) -> void:
	var pos: Vector2 = c["pos"]
	var vel: Vector2 = c["vel"]
	c["bob"] += dt * 6.0
	c["say_t"] = maxf(c["say_t"] - dt, 0.0)
	c["snip_t"] = maxf(c["snip_t"] - dt, 0.0)
	c["stun_t"] = maxf(c["stun_t"] - dt, 0.0)
	var before: float = c["food"]
	c["food"] = maxf(before - HUNGER * dt, 0.0)
	if before >= 0.2 and c["food"] < 0.2:
		_say(c, "おなか すいた…")
	# 食べた(体が エサに重なった)
	var pr := creatures.probe_for(slot)
	if pr.size() >= FallingSandSim.PROBE_FIELDS and pr[25] > 0:
		c["food"] = minf(c["food"] + pr[25] * 0.05, 1.0)
		c["eaten_n"] += pr[25]
		c["snip_t"] = 0.8
		if c["say_t"] <= 0.0:
			_say(c, ["もぐもぐ", "チョキチョキ", "うまい!"][_rng.randi_range(0, 2)])
		ate.emit(c)
	# 熱い所では ゆであがる・電気の流れる水では しびれる
	for q in [pos, pos + Vector2(0, HALF.y + 2.0), pos + Vector2(HALF.x + 2.0, 0), pos - Vector2(HALF.x + 2.0, 0)]:
		var v := _block(q)
		if OccMap.hot(v):
			_leave(c, "カニが ゆであがった…(エサになった)")
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, pos - Vector2(4, 0), pos + Vector2(4, 0), 3.0, MaterialDB.id_of("food"), 0)
			return
		if OccMap.elec(v) and OccMap.liquid(v) > 0 and c["stun_t"] <= 0.0:
			c["stun_t"] = 1.5
			_say(c, "ビリビリ〜")
	if pos.y > sim.height - 2 or pos.x < 2 or pos.x > sim.width - 2:
		_leave(c, "")
		return
	if c["grabbed"]:
		var to: Vector2 = _grab_target - pos
		c["vel"] = to / maxf(dt, 0.001) * 0.35
		c["pos"] = pos + to * 0.35
		# つかんで動かした後の古い床は使わない(はなした直後は 4セル単位の要約で見る)
		sim.forget_floor(c["qid"])
		return

	var in_water := _water(pos)
	if in_water and not c["was_water"] and vel.y > 40.0:
		sim.push(pos + Vector2(0, -2), 5.0, minf(vel.y, 120.0), 0.7)
		splashed.emit(pos)
	c["was_water"] = in_water
	# 接地はセル単位:足(絵の いちばん下の行 = round(pos.y) + 3)のすぐ下に 床になるセルがあるか(sim.request_floor)。
	# 小さな段差(STEP_UP まで)は のぼり、歩いていて 2 セルまでの下り坂は そのまま下りる
	var grounded := false
	var fl: int = sim.floor_of(c["qid"])
	if fl == -2:
		grounded = _on_ground(pos)
	elif fl >= 0:
		var gap: int = fl - 1 - (roundi(pos.y) + 3)
		if gap <= 0 or (c["state"] == "walk" and gap <= 2):
			pos.y = fl - 4.0
			grounded = true
	if not grounded:
		c["state"] = "fall"
		vel.y = minf(vel.y + G * dt, SINK_SPEED) if in_water else vel.y + G * dt
		vel.x *= pow(0.5, dt)
	else:
		if c["state"] == "fall":
			c["state"] = "walk"
			_say(c, ["ここに すむ!", "カニっ", "よいしょ"][_rng.randi_range(0, 2)])
		vel.y = 0.0
		# 行き先:近くの底のエサ。なければ うろうろ
		c["look_t"] -= dt
		if c["look_t"] <= 0.0:
			c["look_t"] = 1.0
			c["ignore_t"] = maxf(float(c["ignore_t"]) - 1.0, 0.0)
			if c["ignore_t"] <= 0.0:
				c["ignore"] = null
			c["target"] = _find_food(pos, c["ignore"]) if c["food"] < 0.95 else null
		var want := 0.0
		var tgt: Variant = c["target"]
		if c["stun_t"] > 0.0:
			want = 0.0
		elif tgt != null:
			var dx: float = (tgt as Vector2).x - pos.x
			if absf(dx) > 1.0:
				want = signf(dx) * WALK_SPEED * 1.3
				c["stay_t"] = 0.0
			else:
				c["stay_t"] += dt
				if c["snip_t"] > 0.5:
					c["stay_t"] = 0.0   # 食べている間は いる
				elif c["stay_t"] > 2.5:
					c["ignore"] = tgt
					c["ignore_t"] = 12.0
					c["target"] = null
					c["stay_t"] = 0.0
				# 着いた:はさみで ちょきちょき(エサが体に重なると食べる)
				c["snip_t"] = maxf(c["snip_t"], 0.3)
				c["look_t"] = minf(c["look_t"], 0.3)
		else:
			c["wander_t"] -= dt
			if c["wander_t"] <= 0.0:
				c["wander_t"] = _rng.randf_range(1.5, 4.0)
				var r := _rng.randf()
				c["dir"] = 0 if r < 0.35 else (1 if r < 0.67 else -1)
			want = c["dir"] * WALK_SPEED * (0.6 if c["food"] < 0.2 else 1.0)
		vel.x = lerpf(vel.x, want, minf(dt * 6.0, 1.0))
		# 段差:前が ふさがっていたら のりこえる。高すぎたら向きを変える
		if absf(vel.x) > 0.5:
			var side := signf(vel.x)
			var front := pos + Vector2(side * (HALF.x + 1.5), HALF.y - 0.5)
			if _blocked(front):
				var climbed := false
				for k in range(1, STEP_UP + 1):
					if not _blocked(front - Vector2(0, k)) and not _blocked(pos + Vector2(side * (HALF.x + 1.5), -HALF.y - k)):
						pos.y -= k
						climbed = true
						break
				if not climbed:
					vel.x = 0.0
					c["dir"] = -int(side)
					c["target"] = null
					c["look_t"] = 1.5
	var nx := pos + Vector2(vel.x * dt + signf(vel.x) * (HALF.x + 1.5), 0)
	if _blocked(nx):
		vel.x = 0.0
	if vel.y < 0.0 and _blocked(pos + Vector2(0, vel.y * dt - HALF.y - 1.5)):
		vel.y = 0.0
	var np := pos + vel * dt
	# 落ちてきて床をこえそうなら、床の上で止める
	if fl >= 0 and vel.y > 0.0 and roundi(np.y) + 3 >= fl - 1:
		np.y = fl - 4.0
		vel.y = 0.0
	c["vel"] = vel
	c["pos"] = np
	# 次のフレームの床さがし:足の STEP_UP 上から 下へ(横は足の幅)
	var depth := STEP_UP + 8 + ceili(absf(vel.y) * dt * 3.0)
	sim.request_floor(c["qid"], Rect2i(roundi(np.x) - 5, roundi(np.y) + 3 - STEP_UP, 11, depth))


func _say(c: Dictionary, text: String) -> void:
	c["say"] = text
	c["say_t"] = 1.4


func _leave(c: Dictionary, text: String) -> void:
	if c == _grabbed:
		_grabbed = {}
	sim.forget_floor(c["qid"])
	crabs.erase(c)
	left.emit(c, text)


# ---------------- 体(格子に書きこむ) ----------------

## CreatureWorld が毎フレーム呼ぶ。カニの体のドットを px に、位置・速さなどを info に積む
func append_body(px: PackedInt32Array, info: PackedFloat32Array, w: int, h: int) -> void:
	var bw: int = ART[0].length()
	var bh: int = ART.size()
	for i in crabs.size():
		var slot := SLOT_BASE + i
		if slot >= FallingSandSim.MAX_BODY_SLOTS:
			break
		var c: Dictionary = crabs[i]
		var pos: Vector2 = c["pos"]
		var snip: bool = c["snip_t"] > 0.0 and fmod(float(c["bob"]), 1.6) < 0.8
		var art: Array[String] = ART_SNIP if snip else ART
		var walking: bool = c["state"] == "walk" and absf((c["vel"] as Vector2).x) > 2.0
		var legs_b := walking and fmod(float(c["bob"]) * 1.5, 2.0) < 1.0
		var o := Vector2i(roundi(pos.x) - bw / 2, roundi(pos.y) - bh / 2)
		if c["stun_t"] > 0.0:
			o.x += _rng.randi_range(-1, 1)
		for y in bh:
			var row: String = LEGS_B if (y == bh - 1 and legs_b) else art[y]
			for x in bw:
				var ch := row[x]
				if ch == ".":
					continue
				var p := o + Vector2i(x, y)
				if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
					continue
				FallingSandSim.encode_pix(px, p, int(PAL[ch]), slot)
		var k := slot * FallingSandSim.INFO_STRIDE
		var v: Vector2 = c["vel"]
		info[k] = pos.x
		info[k + 1] = pos.y
		info[k + 2] = v.x
		info[k + 3] = v.y
		info[k + 4] = 20.0
		info[k + 5] = HALF.x
		info[k + 6] = HALF.y
		info[k + 7] = 0.0


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for c in crabs:
		if c["say_t"] > 0.0:
			var top := ((c["pos"] as Vector2) - Vector2(0, HALF.y + 3)) * cell_scale
			CreatureWorld.draw_bubble(self, cell_scale, font, top, c["say"], minf(float(c["say_t"]) * 3.0, 1.0))
