extends Node2D
## そうじ役の いきもの:エビ と 貝(上の帯の「そうじ」から インクで 置く)。KurageFarm が preload して使う。
## 体は カニと同じように シミュレーションの格子に 1ドット = 1セル で書きこむ
## (CreatureWorld.extra_bodies。生き物番号 FallingSandSim.CLEANER_SLOT_BASE から MAX_CLEANERS 匹)。このノードが描くのは ふきだしだけ。
##   エビ:底を ちょこちょこ歩き、底に しずんだ エサの残りへ 向かう。体に ふれた エサ と マリンスノー(よごれ)を 食べる
##        (sand_sim.glsl の CLEANER_SLOTS_FROM。マリンスノーを 食べるのは そうじ役だけ。マリンスノーは 床にしないので、
##        つもった よごれの中に もぐって 食べる)
##   貝:底で じっとしている。水の中で 口を あけている間、まわりの マリンスノーを 少しずつ 吸いこむ(こしとって 食べる)。
##       くらげ・サメが 近くに来たり、つかまれたり、しびれたりすると 口を とじる
##   どちらも:熱すぎる所では ゆであがって エサになる。電気の流れる水では しびれる。水の外では だんだん弱る(水にもどせば なおる)
## 食べた よごれの 半分は 栄養塩として 水にもどる(ecosystem.gd が eaten_snow を 受けとる)

signal ate(cl: Dictionary)
signal left(cl: Dictionary, text: String)

const MAX_CLEANERS := FallingSandSim.MAX_CLEANERS
const SHRIMP_COST := 120.0
const CLAM_COST := 100.0
const G := 110.0
const SINK_SPEED := 18.0
const WALK_SPEED := 8.0
const LOOK_RANGE := 70.0
const LOOK_DEPTH := 12.0
const STEP_UP := 3
const HUNGER := 0.004
## 1 セル食べると おなかが これだけ ふくれる(エサ・マリンスノー)
const FOOD_PER_CELL := 0.04
## 貝が 1 回に 吸いこむ はんい(半径・セル)と 間かく(秒)
const CLAM_REACH := 24.0          ## 貝が 吸いこむ はんい(口の上の 円の 半径)
const CLAM_EVERY := 0.8           ## 貝が 吸いこむ 間(秒)
## 貝は 口を あけている間、上の 水を 下向きに 引きこむ(水流。まわりの 水が 回りこんで、ただよう よごれが 口へ 運ばれる)
const CLAM_DRAW := 16.0           ## 引きこむ 流れの 速さ(セル/秒)
const CLAM_DRAW_UP := 26.0        ## 口の 上 どれだけの 所を 引くか(セル)
const CLAM_DRAW_R := 10.0
const SHRIMP_REACH := 8.0         ## エビが 口で つまむ はんい(体の前の 円の 半径)
const SHRIMP_EVERY := 0.35        ## エビが つまむ 間(秒)
## 水の外に いられる時間(秒)。こえると 弱って 動かなくなる(水にもどせば なおる)
const DRY_LIMIT := 25.0
const HALF := Vector2(4.5, 2.5)

## ドット絵(右向き。左向きは 左右反転)。. 透明 / A 体 / D かげ・しっぽ / E 目 / W 光 / L あし
const SHRIMP: Array[String] = [
	"......W.A",
	".DAAAAA..",
	"DDAAAAAEA",
	".D.AAAAA.",
	"...L.L.L.",
]
const SHRIMP_LEGS_B := "..L.L.L.."
## 貝(正面)。S から / H からの すじ / R ふち / P 中身
const CLAM_SHUT: Array[String] = [
	"..SSSSS..",
	".SHSHSHS.",
	"SSSSSSSSS",
	"RRRRRRRRR",
	".RRRRRRR.",
]
const CLAM_OPEN: Array[String] = [
	"..SSSSS..",
	".SHSHSHS.",
	"SSSSSSSSS",
	".P.P.P.P.",
	"RRRRRRRRR",
]
const PAL := {
	"A": CreatureArt.C_CRAB, "D": 32 + CreatureArt.C_CRAB, "L": 32 + CreatureArt.C_CRAB,
	"E": CreatureArt.C_EYE, "W": CreatureArt.C_HIGHLIGHT,
	"S": CreatureArt.C_SHARK, "H": CreatureArt.C_HORN, "R": 32 + CreatureArt.C_SHARK, "P": CreatureArt.C_CHEEK,
}
const NAMES := { "shrimp": "エビ", "clam": "貝" }

var sim: FallingSandSim
var creatures: CreatureWorld
var cell_scale: float = 4.0
## そうじ役 {kind("shrimp"|"clam"), pos, vel, dir, state("fall"|"walk"), food, target, look_t, wander_t, bob,
##   say, say_t, stun_t, grabbed, eaten_n, open, suck_t, dry_t, ignore, ignore_t, stay_t, qid}
var cleaners: Array[Dictionary] = []
## このフレームまでに 食べた マリンスノーの セル数(ecosystem.gd が 受けとって 0 にもどす)
var eaten_snow: int = 0
## 水の よごれ具合 0..1(KurageFarm が 生態系から 毎フレーム入れる)
var dirt: float = 0.0
## きょう(1 日)食べた よごれの セル数(生態系の パネルに 出す。KurageFarm が 日が かわると 0 にする)
var eaten_today: int = 0
## こしとった(STAMP_DISSOLVE を 出した)そうじ役の 待ち行列 [[そうじ役, 時刻], ...]。GPU から 数が 届いたら 分ける
var _suck_queue: Array = []
var _clock: float = 0.0
var _grabbed: Dictionary = {}
var _grab_target: Vector2 = Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _key: int = 3000000
var _snow_id: int = -1


static func is_cleaner(name: String) -> bool:
	return name == "shrimp" or name == "clam"


static func cost_of(name: String) -> float:
	return SHRIMP_COST if name == "shrimp" else (CLAM_COST if name == "clam" else 0.0)


func setup(s: FallingSandSim, cw: CreatureWorld, scale: float) -> void:
	sim = s
	creatures = cw
	cell_scale = scale
	z_index = 6
	_rng.randomize()
	_snow_id = MaterialDB.id_of("marine_snow")
	sim.dissolved_counted.connect(_on_dissolved)


## GPU から 届いた「こしとった セルの数」を、さっき 吸いこんだ そうじ役で 分ける
func _on_dissolved(n: int) -> void:
	_suck_queue = _suck_queue.filter(func(e: Array) -> bool: return _clock - float(e[1]) < 1.0 and cleaners.has(e[0]))
	if _suck_queue.is_empty():
		eaten_snow += n
		eaten_today += n
		return
	var share := n / _suck_queue.size()
	var rest := n - share * _suck_queue.size()
	for i in _suck_queue.size():
		_fed(_suck_queue[i][0], share + (1 if i < rest else 0))
	_suck_queue.clear()


## 口の まわりの マリンスノーを こしとって 水にもどす(数は あとで GPU から 届く)
func _suck(c: Dictionary, at: Vector2, r: float) -> void:
	sim.stamp(FallingSandSim.BRUSH_ERASE, FallingSandSim.SHAPE_ROUND, at, at, r, _snow_id,
			FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_ONLY_MAT | FallingSandSim.STAMP_DISSOLVE)
	_suck_queue.append([c, _clock])


func clear() -> void:
	for c in cleaners:
		sim.forget_floor(c["qid"])
	cleaners.clear()
	_grabbed = {}
	eaten_snow = 0
	_suck_queue.clear()


func count() -> int:
	return cleaners.size()


func count_kind(kind: String) -> int:
	var n := 0
	for c in cleaners:
		if c["kind"] == kind:
			n += 1
	return n


func is_full() -> bool:
	return cleaners.size() >= MAX_CLEANERS


func place(kind: String, cell: Vector2) -> Dictionary:
	if is_full() or not is_cleaner(kind):
		return {}
	var c := { "kind": kind, "pos": cell, "vel": Vector2.ZERO, "dir": 1 if _rng.randf() < 0.5 else -1,
			"state": "fall", "food": 0.7, "target": null, "look_t": 0.0, "wander_t": _rng.randf_range(1.0, 3.0),
			"bob": _rng.randf() * TAU, "say": "", "say_t": 0.0, "stun_t": 0.0, "grabbed": false,
			"eaten_n": 0, "open": false, "suck_t": _rng.randf_range(0.0, CLAM_EVERY), "dry_t": 0.0,
			"ignore": null, "ignore_t": 0.0, "stay_t": 0.0, "qid": _next_key() }
	cleaners.append(c)
	return c


## セーブから もどす(足りない欄は 足す。番号は 作りなおす)
func load_from(list: Array) -> void:
	clear()
	for d in list:
		if not (d is Dictionary) or not is_cleaner(str(d.get("kind", ""))) or is_full():
			continue
		var c := place(str(d["kind"]), d.get("pos", Vector2.ZERO))
		for k in ["food", "eaten_n", "dir", "dry_t"]:
			if d.has(k):
				c[k] = d[k]


func remove(c: Dictionary) -> void:
	if c == _grabbed:
		_grabbed = {}
	sim.forget_floor(c["qid"])
	cleaners.erase(c)


func _next_key() -> int:
	_key += 1
	return _key


# ---------------- つかむ ----------------

func cleaner_at(cell: Vector2, margin: float = 3.0) -> Dictionary:
	for c in cleaners:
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
	c["open"] = false
	_say(c, "わわっ" if c["kind"] == "shrimp" else "……(とじた)")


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


func _blocked(p: Vector2) -> bool:
	var v := _block(p)
	if OccMap.food(v) and OccMap.solid(v) + OccMap.hard(v) < 6:
		return false
	return OccMap.solid(v) + OccMap.hard(v) + OccMap.powder(v) >= 6


## 水の中か。体のセルは 粗い地図で 数えられないので、体の上と 左右も 見る
## 固い壁(水そうの壁・ガラス・木など。砂や エサは ちがう)
func _wall(p: Vector2) -> bool:
	var v := _block(p)
	return OccMap.solid(v) + OccMap.hard(v) >= 6


## 体の 横(side = -1 左 / 1 右)の すぐ先に 固い壁が あるか(うすい壁も 見のがさない)
func _near_wall(p: Vector2, side: float) -> bool:
	for dy in [-HALF.y, 0.0, HALF.y - 1.0]:
		var v := _block(p + Vector2(side * (HALF.x + 2.0), dy))
		if OccMap.solid(v) + OccMap.hard(v) >= 3:
			return true
	return false


func _water(p: Vector2) -> bool:
	for q in [p, p - Vector2(0, HALF.y + 3.0), p + Vector2(HALF.x + 3.0, 0), p - Vector2(HALF.x + 3.0, 0)]:
		if OccMap.liquid(_block(q)) >= 6:
			return true
	return false


func _on_ground(p: Vector2) -> bool:
	for dx in [-HALF.x + 1.0, 0.0, HALF.x - 1.0]:
		if _blocked(p + Vector2(dx, HALF.y + 1.5)):
			return true
	return false


## 近くの底の エサ(エサの残り)。見つからなければ null
func _find_food(p: Vector2, ignore: Variant) -> Variant:
	var occ := creatures.occ
	if occ == null:
		return null
	var B := float(FallingSandSim.OCC_BLOCK)
	var best: Variant = null
	var best_d := LOOK_RANGE
	for by in range(maxi(int((p.y - LOOK_DEPTH) / B), 0), mini(int((p.y + LOOK_DEPTH) / B) + 1, occ.size.y)):
		for bx in range(maxi(int((p.x - LOOK_RANGE) / B), 0), mini(int((p.x + LOOK_RANGE) / B) + 1, occ.size.x)):
			if OccMap.food(occ.raw(Vector2i(bx, by))):
				var c := Vector2((bx + 0.5) * B, (by + 0.5) * B)
				if ignore != null and c.distance_to(ignore) < 10.0:
					continue
				var d := absf(c.x - p.x) + absf(c.y - p.y) * 0.5
				if d < best_d:
					best_d = d
					best = c
	return best


## 近くに くらげ・サメが いるか(貝が 口を とじる)
func _disturbed(p: Vector2, sharks: Array) -> bool:
	for c in creatures.creatures:
		if not c.dead and c.pos.distance_to(p) < 14.0:
			return true
	for s in sharks:
		if (s["pos"] as Vector2).distance_to(p) < 30.0:
			return true
	return false


# ---------------- 毎フレーム ----------------

## sharks = サメの一覧(貝が こわがる)
func update(delta: float, sharks: Array) -> void:
	var dt := 0.0 if sim == null or sim.paused else minf(delta, 1.0 / 30.0) * sim.speed
	_clock += delta
	if dt > 0.0:
		for i in range(cleaners.size() - 1, -1, -1):
			if i < cleaners.size():
				_update(cleaners[i], dt, FallingSandSim.CLEANER_SLOT_BASE + i, sharks)
	queue_redraw()


func _update(c: Dictionary, dt: float, slot: int, sharks: Array) -> void:
	var pos: Vector2 = c["pos"]
	var vel: Vector2 = c["vel"]
	var shrimp: bool = c["kind"] == "shrimp"
	c["bob"] += dt * 6.0
	c["say_t"] = maxf(c["say_t"] - dt, 0.0)
	c["stun_t"] = maxf(c["stun_t"] - dt, 0.0)
	var before: float = c["food"]
	c["food"] = maxf(before - HUNGER * dt, 0.0)
	if before >= 0.15 and c["food"] < 0.15:
		_say(c, "おなか すいた…")
	# 食べた(体に ふれた エサ・マリンスノー)
	var pr := creatures.probe_for(slot)
	if pr.size() >= FallingSandSim.PROBE_FIELDS and pr[25] > 0:
		_fed(c, pr[25])
	# 熱い所では ゆであがる・電気の流れる水では しびれる
	for q in [pos, pos + Vector2(0, HALF.y + 2.0), pos + Vector2(HALF.x + 2.0, 0), pos - Vector2(HALF.x + 2.0, 0)]:
		var v := _block(q)
		if OccMap.hot(v):
			_leave(c, "%sが ゆであがった…(エサになった)" % NAMES[c["kind"]])
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, pos - Vector2(3, 0), pos + Vector2(3, 0), 2.5, MaterialDB.id_of("food"), 0)
			return
		if OccMap.elec(v) and OccMap.liquid(v) > 0 and c["stun_t"] <= 0.0:
			c["stun_t"] = 1.5
			c["open"] = false
			_say(c, "ビリビリ〜")
	if pos.y > sim.height - 2 or pos.x < 2 or pos.x > sim.width - 2:
		_leave(c, "")
		return
	var in_water := _water(pos)
	# 水の外では だんだん弱る(水にもどせば なおる)
	if in_water:
		c["dry_t"] = maxf(float(c["dry_t"]) - dt * 3.0, 0.0)
	else:
		var was: float = c["dry_t"]
		c["dry_t"] = was + dt
		if was < DRY_LIMIT * 0.5 and c["dry_t"] >= DRY_LIMIT * 0.5:
			_say(c, "みずー…")
	var weak: bool = c["dry_t"] >= DRY_LIMIT
	if c["grabbed"]:
		var to: Vector2 = _grab_target - pos
		c["vel"] = to / maxf(dt, 0.001) * 0.35
		c["pos"] = pos + to * 0.35
		sim.forget_floor(c["qid"])
		return

	var grounded := false
	var fl: int = sim.floor_of(c["qid"])
	if fl == -2:
		grounded = _on_ground(pos)
	elif fl >= 0:
		var gap: int = fl - 1 - (roundi(pos.y) + 2)
		if gap <= 0 or (c["state"] == "walk" and gap <= 2):
			pos.y = fl - 3.0
			grounded = true
	if not grounded:
		c["state"] = "fall"
		c["open"] = false
		vel.y = minf(vel.y + G * dt, SINK_SPEED) if in_water else vel.y + G * dt
		vel.x *= pow(0.5, dt)
	else:
		if c["state"] == "fall":
			c["state"] = "walk"
			if in_water:
				_say(c, (["ここを きれいにするよ", "そうじ そうじ", "ぴょこっ"] if shrimp else ["…(ここに すむ)", "ぱかっ"])[_rng.randi_range(0, 1)])
		vel.y = 0.0
		var want := 0.0
		if shrimp:
			want = _shrimp_walk(c, pos, dt, in_water and not weak)
		else:
			_clam_feed(c, pos, dt, in_water and not weak, sharks)
		vel.x = lerpf(vel.x, want, minf(dt * 6.0, 1.0))
		# 砂の坂は 床さがし(セル単位。前の 2 セルまで 見る)で のぼるので、止まるのは 固い壁だけ
		if absf(vel.x) > 0.5 and _wall(pos + Vector2(signf(vel.x) * (HALF.x + 1.5), -1.0)):
			if c["target"] != null:
				c["ignore"] = c["target"]
				c["ignore_t"] = 12.0
			c["dir"] = -int(signf(vel.x))
			vel.x = 0.0
			c["target"] = null
			c["look_t"] = 1.5
	if vel.y < 0.0 and _blocked(pos + Vector2(0, vel.y * dt - HALF.y - 1.5)):
		vel.y = 0.0
	var np := pos + vel * dt
	if fl >= 0 and vel.y > 0.0 and roundi(np.y) + 2 >= fl - 1:
		np.y = fl - 3.0
		vel.y = 0.0
	c["vel"] = vel
	c["pos"] = np
	if absf(vel.x) > 0.5:
		c["dir"] = int(signf(vel.x))
	var depth := STEP_UP + 8 + ceili(absf(vel.y) * dt * 3.0)
	# 進む向きの 2 セル先まで 床を見る(砂の坂を のぼる)。その先が 壁なら 見ない(壁を のぼらない)
	var ext_l := 2 if vel.x < -0.5 and not _near_wall(np, -1.0) else 0
	var ext_r := 2 if vel.x > 0.5 and not _near_wall(np, 1.0) else 0
	sim.request_floor(c["qid"], Rect2i(roundi(np.x) - 4 - ext_l, roundi(np.y) + 2 - STEP_UP, 9 + ext_l + ext_r, depth))


## エビ:底の エサの残りへ 向かう。なければ うろうろ(歩くと 体が つもった よごれに ふれて 食べる)。歩く速さを返す
func _shrimp_walk(c: Dictionary, pos: Vector2, dt: float, active: bool) -> float:
	if not active or c["stun_t"] > 0.0:
		return 0.0
	# 歩きながら 体の前の 底を 口で つまんで、つもった よごれを 食べる(おなかが いっぱいでも そうじは つづける)
	c["suck_t"] -= dt
	if c["suck_t"] <= 0.0:
		c["suck_t"] = SHRIMP_EVERY
		_suck(c, pos + Vector2(c["dir"] * (HALF.x + 1.0), 1.0), SHRIMP_REACH)
	c["look_t"] -= dt
	if c["look_t"] <= 0.0:
		c["look_t"] = 1.0
		c["ignore_t"] = maxf(float(c["ignore_t"]) - 1.0, 0.0)
		if c["ignore_t"] <= 0.0:
			c["ignore"] = null
		c["target"] = _find_food(pos, c["ignore"]) if c["food"] < 0.97 else null
	var tgt: Variant = c["target"]
	c["dig"] = 0
	if tgt != null:
		var dx: float = (tgt as Vector2).x - pos.x
		if absf(dx) > 1.0:
			c["stay_t"] = 0.0
			return signf(dx) * WALK_SPEED * 1.3
		c["stay_t"] += dt
		# 着いた:砂に うまった エサへ 体を しずめて ほる(体が 砂を おしのけて、ふれた エサを 食べる)
		if c["stay_t"] > 0.4:
			c["dig"] = 2
		if c["stay_t"] > 4.0:
			c["ignore"] = tgt
			c["ignore_t"] = 12.0
			c["target"] = null
			c["stay_t"] = 0.0
		return 0.0
	c["wander_t"] -= dt
	if c["wander_t"] <= 0.0:
		c["wander_t"] = _rng.randf_range(1.0, 3.5)
		var r := _rng.randf()
		# ほとんど 歩きつづけて 底を 見まわる(つもった よごれを 口で つまむ)
		c["dir"] = 0 if r < 0.08 else (1 if r < 0.54 else -1)
	return c["dir"] * WALK_SPEED * (0.6 if c["food"] < 0.15 else 1.0)


## 貝:水の中で じっとして 口を あけ、まわりの マリンスノーを 吸いこむ
func _clam_feed(c: Dictionary, pos: Vector2, dt: float, active: bool, sharks: Array) -> void:
	var can_open: bool = active and c["stun_t"] <= 0.0 and not _disturbed(pos, sharks)
	if c["open"] and not can_open:
		c["open"] = false
		if active and c["say_t"] <= 0.0 and _rng.randf() < 0.3:
			_say(c, "(ぱたん)")
	elif not c["open"] and can_open and _rng.randf() < dt * 0.8:
		c["open"] = true
	if not c["open"]:
		return
	# 上の 水を 口へ 引きこむ(水流の場。ただよう よごれが 運ばれてくる)
	var cf: CurrentField = creatures.current_field
	if cf != null:
		cf.drive_toward(pos - Vector2(0, HALF.y + CLAM_DRAW_UP), Vector2(0, CLAM_DRAW), CLAM_DRAW_R, minf(dt * 3.0, 1.0))
	c["suck_t"] -= dt
	if c["suck_t"] > 0.0:
		return
	c["suck_t"] = CLAM_EVERY
	# 口の上の まるい はんいの マリンスノーだけを こしとって 水にもどす(STAMP_DISSOLVE。消すと 水が へる)。
	# おなかが いっぱいでも こしとりは つづける(よけいな ぶんは 水へ)。食べた数は GPU から 届く(_on_dissolved)
	_suck(c, pos - Vector2(0, HALF.y + CLAM_REACH * 0.5), CLAM_REACH)


func _fed(c: Dictionary, n: int) -> void:
	c["food"] = minf(float(c["food"]) + n * FOOD_PER_CELL, 1.0)
	c["eaten_n"] = int(c["eaten_n"]) + n
	eaten_snow += n
	eaten_today += n
	if c["say_t"] <= 0.0 and _rng.randf() < 0.25:
		_say(c, (["もぐもぐ", "ぴかぴかに するよ", "おいしい"] if c["kind"] == "shrimp" else ["ぱくぱく", "こしこし"])[_rng.randi_range(0, 1)])
	ate.emit(c)


func _say(c: Dictionary, text: String) -> void:
	c["say"] = text
	c["say_t"] = 1.4


func _leave(c: Dictionary, text: String) -> void:
	remove(c)
	left.emit(c, text)


# ---------------- 体(格子に書きこむ) ----------------

func append_body(px: PackedInt32Array, info: PackedFloat32Array, w: int, h: int) -> void:
	for i in cleaners.size():
		var slot := FallingSandSim.CLEANER_SLOT_BASE + i
		if i >= MAX_CLEANERS or slot >= FallingSandSim.MAX_BODY_SLOTS:
			break
		var c: Dictionary = cleaners[i]
		var pos: Vector2 = c["pos"]
		var art: Array[String]
		var flip := false
		var legs := ""
		if c["kind"] == "shrimp":
			art = SHRIMP
			flip = int(c["dir"]) < 0
			var walking: bool = c["state"] == "walk" and absf((c["vel"] as Vector2).x) > 2.0
			if walking and fmod(float(c["bob"]) * 1.5, 2.0) < 1.0:
				legs = SHRIMP_LEGS_B
		else:
			art = CLAM_OPEN if c["open"] else CLAM_SHUT
		var bw: int = art[0].length()
		var bh: int = art.size()
		var o := Vector2i(roundi(pos.x) - bw / 2, roundi(pos.y) - bh / 2 + int(c.get("dig", 0)))
		if c["stun_t"] > 0.0:
			o.x += _rng.randi_range(-1, 1)
		for y in bh:
			var row: String = legs if (y == bh - 1 and legs != "") else art[y]
			for x in bw:
				var ch := row[bw - 1 - x] if flip else row[x]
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
	for c in cleaners:
		if c["say_t"] > 0.0:
			var top := ((c["pos"] as Vector2) - Vector2(0, HALF.y + 3)) * cell_scale
			CreatureWorld.draw_bubble(self, cell_scale, font, top, c["say"], minf(float(c["say_t"]) * 3.0, 1.0))
