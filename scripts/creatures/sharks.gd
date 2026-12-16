extends Node2D
## サメたち(出来事「にわかサメ」で空から降ってくる)。KurageFarm が preload して使う。
## サメの体は くらげと同じように、シミュレーションの格子に 1ドット = 1セル で書きこむ(CreatureWorld.extra_bodies。生き物番号 MAX_CREATURES(100)から)。
## まわりと同じ光で照らされ、水を押しのけ、砂が積もる。このノードが描くのは ふきだしと選んだ時の枠だけ。
## まわりの様子は OccMap(4セル単位の要約)で見る(サメの体は OccMap に数えられないので、自分の体を壁と思わない)。
##   落ちる:空から重力で落ちる。水に飛びこむと しぶきが上がる。屋根や地面に落ちると陸でばたばたする
##   泳ぐ:水の中で いちばん近い くらげ を追いかけ、追いつくと食べる。食べたあとしばらくは満腹で追わない
##   陸:水の外では ばたばた跳ねて、しばらくすると空へ帰っていく(水の外では生きられない)
##   やっつける:とても熱い所(溶岩)や電気の流れる水に入るとやっつけられる。つかむ道具で つかんで水から出すこともできる
##   帰る:出来事が終わると、残ったサメは しばらくして空へ帰っていく
## くらげは近くのサメから逃げる(Creature.flee_from)。強い くらげ(Creature.fights)は逃げずに触手で はたいて反撃する:
##   当たるとサメは体力が減り、はね飛ばされて少し しびれ、追うのを少しやめる。体力がなくなると逃げていく(撃退)

signal ate(shark: Dictionary, c: Creature)
signal left(shark: Dictionary, text: String)
## 撃退された・やっつけられた(死骸になって残る)
signal died(shark: Dictionary, text: String)
## 死骸が分解されて エサ(熱い所では灰)になった
signal decayed(pos: Vector2, text: String)
signal splashed(pos: Vector2)
## くらげの触手が当たった(hit = 当たった所、routed = これで撃退した)
signal whipped(shark: Dictionary, c: Creature, hit: Vector2, damage: float, routed: bool)

const G := 110.0                # 重力(セル/秒²。くらげと同じ)
const SWIM_SPEED := 36.0        # くらげ(ひと漕ぎ 30 くらい)と同じくらい。逃げる くらげ(×1.3〜1.6)には なかなか追いつけない
const CHASE_RANGE := 140.0      # くらげに気づく距離
const SCARE_RANGE := 45.0       # くらげが逃げだす距離(こわがりは 1.5 倍)
const FULL_TIME := 14.0         # 食べたあと追わない時間
const CHASE_TIME := 5.0         # これだけ追って食べられないと、あきらめて少し休む
const REST_TIME := 4.0
const BITE_CHANCE := 0.45       # 追いついたとき食べられる確率(はずれると くらげは逃げる)
const LAND_TIME := 6.0          # 水の外で生きていられる時間
const HALF := Vector2(13.0, 7.0) # 体の半分の大きさ(セル)
const HP_MAX := 100.0
const HP_REGEN := 0.8            # 体力の戻り(毎秒)
const GRUDGE_TIME := 8.0         # はたかれると、その くらげ を この時間 ねらい続ける(怒って仕返しに来る)
const WHIP_DAMAGE := 15.0        # 触手 1回のダメージ(× くらげの fight_power)
const STUN_TIME := 0.6           # 触手が当たると しびれて動けない時間
const GUARD_RANGE := 45.0        # 強い くらげ が、狩りをしているサメに向かっていく距離(触手の届く距離より これだけ先まで)
const CORPSE_TIME := 45.0        # 死骸が分解されて エサになるまで(秒)
const LEAVE_JUMP := 150.0        # 帰るときに跳び上がる速さ(セル/秒)
const LEAVE_ACCEL := 90.0        # そのあと空へ のぼっていく加速(セル/秒²)
const TAIL_W := 4               # しっぽの列(右向きの絵で左から)。泳ぐと上下にふる

## ドット絵(右向き、1ドット = 1セル)。. 透明 / O ふち / D 背中 / B 体 / W おなか / E 目 / T 歯
const ART: Array[String] = [
	"...........O..............",
	"..........OO..............",
	".........ODO..............",
	"O.......ODDO..............",
	"OO....OOODDDOOOOOOO.......",
	"ODO.OODDDDDDDDDDDDDOOO....",
	".ODODDDDDDDDDDDDDDDDDDOO..",
	"..ODDDDBBBBBBBBBBBBBBEBBO.",
	"..OBBBBBBBBBBBBBBBBBBBBBBO",
	".ODOWWWWWWWWWWWWWWWWOTTTO.",
	"ODO..OWWWWWWWWWWWWWWWWWO..",
	"OO....OOOOOWWOOOOOOOOOO...",
	"O.........OWO.............",
	"..........OO..............",
]
## 色番号(CreatureArt のパレット)。サメの背中は専用の色、ほかは くらげの色の「凍った時」の色を借りる
## (凍った色は 16 + 色。目 → 紺、ふち → 青灰色、天使の羽 → 青白)。生き物番号 MAX_CREATURES(100)からは その子の色に染めない
## 死骸の絵:目を × にする(上下さかさまに描く = おなかを上にして ひっくり返る)
static var DEAD_ART: Array[String] = _make_dead_art()


static func _make_dead_art() -> Array[String]:
	var out: Array[String] = []
	for row in ART:
		out.append(row.replace("E", "B"))
	# 目(21, 7)を中心に × (ふちの色 X)
	for d in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(0, 0), Vector2i(-1, 1), Vector2i(1, 1)]:
		var x: int = 21 + d.x
		var y: int = 7 + d.y
		var r := out[y]
		out[y] = r.substr(0, x) + "X" + r.substr(x + 1)
	return out


const PAL := {
	"O": 16 + CreatureArt.C_EYE, "D": CreatureArt.C_SHARK, "B": 16 + CreatureArt.C_OUTLINE,
	"W": 16 + CreatureArt.C_FEATHER, "E": CreatureArt.C_EYE, "T": CreatureArt.C_HIGHLIGHT, "X": CreatureArt.C_EYE,
}

var sim: FallingSandSim
var creatures: CreatureWorld
var cell_scale: float = 4.0
## サメ {pos, vel, dir(1 右 / -1 左), state("fall"|"swim"|"land"), out_t, full_t, life, grabbed, hop_t, bob}
var sharks: Array[Dictionary] = []
var _grabbed: Dictionary = {}
## しらべる道具で選んだサメ(枠を出す)
var selected: Dictionary = {}
var _grab_target: Vector2 = Vector2.ZERO
## マウスを乗せたサメと、その上に出す行(ステータスで チェックした項目。KurageFarm が入れる)
var hovered: Dictionary = {}
var hover_lines: PackedStringArray = PackedStringArray()
var _rng := RandomNumberGenerator.new()
## 分解を待つ死骸の場所(体が格子から消えてから エサを置く){pos, t, hot}
var _decay: Array[Dictionary] = []
var _key: int = 3000000         # sim.request_floor の番号(サメごと)


func _next_key() -> int:
	_key += 1
	return _key


func setup(s: FallingSandSim, cw: CreatureWorld, scale: float) -> void:
	sim = s
	creatures = cw
	cell_scale = scale
	z_index = 6
	_rng.randomize()


func clear() -> void:
	sharks.clear()
	_grabbed = {}


## 空からサメを1匹落とす
func drop(x: float, y: float) -> void:
	sharks.append({ "pos": Vector2(x, y), "vel": Vector2(_rng.randf_range(-8.0, 8.0), 0.0),
			"dir": 1 if _rng.randf() < 0.5 else -1, "state": "fall", "out_t": 0.0, "full_t": 0.0,
			"life": -1.0, "grabbed": false, "hop_t": 0.0, "bob": _rng.randf() * TAU, "chase_t": 0.0, "say": "", "say_t": 0.0, "drunk": 0.0,
			"hp": HP_MAX, "stun_t": 0.0, "hurt_t": 0.0, "routed": false, "grudge": null, "grudge_t": 0.0,
			"dead": false, "dead_t": 0.0, "leaving": false, "qid": _next_key() })


## 出来事が終わったら、残ったサメは少しずつ帰っていく
func send_home() -> void:
	for s in sharks:
		if s["life"] < 0.0 and not s["dead"] and not s["leaving"]:
			s["life"] = _rng.randf_range(2.0, 6.0)


## 生きていて、まだ帰っていないサメの数(死骸・帰っていくサメは数えない)
func count() -> int:
	var n := 0
	for s in sharks:
		if not s["dead"] and not s["leaving"]:
			n += 1
	return n


# ---------------- つかむ ----------------

func shark_at(cell: Vector2, margin: float = 3.0) -> Dictionary:
	for s in sharks:
		if s["leaving"]:
			continue
		var d: Vector2 = (cell - s["pos"]).abs()
		if d.x <= HALF.x + margin and d.y <= HALF.y + margin:
			return s
	return {}


func grab(s: Dictionary) -> void:
	release()
	if s.is_empty():
		return
	_grabbed = s
	s["grabbed"] = true


func is_grabbing() -> bool:
	return not _grabbed.is_empty()


func release() -> void:
	if not _grabbed.is_empty():
		_grabbed["grabbed"] = false
		_grabbed["state"] = "fall"
	_grabbed = {}


func set_grab_target(cell: Vector2) -> void:
	_grab_target = cell


# ---------------- まわりの様子(4セル単位の要約) ----------------

func _block(p: Vector2) -> int:
	var occ := creatures.occ
	if occ == null:
		return 0
	return occ.raw(occ.block_of(p))


func _water(p: Vector2) -> bool:
	return OccMap.liquid(_block(p)) >= 6


## 体のまわり4か所(上下左右のすぐ外)
func _around(p: Vector2) -> Array[Vector2]:
	return [p + Vector2(HALF.x + 2.0, 0), p - Vector2(HALF.x + 2.0, 0), p + Vector2(0, HALF.y + 2.0), p - Vector2(0, HALF.y + 2.0)]


## 水の中にいるか(体のまわりの半分以上が水)
func _in_water(p: Vector2) -> bool:
	var n := 0
	for q in _around(p):
		if _water(q):
			n += 1
	return n >= 2


func _blocked(p: Vector2) -> bool:
	var v := _block(p)
	return OccMap.solid(v) + OccMap.hard(v) + OccMap.powder(v) >= 6


# ---------------- 毎フレーム ----------------

func _process(delta: float) -> void:
	var dt := 0.0 if sim == null or sim.paused else minf(delta, 1.0 / 30.0) * sim.speed
	if dt > 0.0:
		for s in sharks.duplicate():
			_update(s, dt, FallingSandSim.MAX_CREATURES + sharks.find(s))
		# 死骸の分解:体が格子から消えた後に、その場所へ エサ(熱い所では灰)を置く
		for d in _decay.duplicate():
			d["t"] -= dt
			if d["t"] <= 0.0:
				_decay.erase(d)
				var m := MaterialDB.id_of("ash" if d["hot"] else "food")
				var c: Vector2 = d["pos"]
				sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, c - Vector2(7, 0), c + Vector2(7, 0), 4.0, m, 0)
				decayed.emit(c, "サメの死骸は 灰になった" if d["hot"] else "サメの死骸が 分解されて エサになった")
	queue_redraw()


func _update(s: Dictionary, dt: float, slot: int) -> void:
	var pos: Vector2 = s["pos"]
	var vel: Vector2 = s["vel"]
	# アルコールに触れると酔う(体が大きいので くらげより強い)。0.5 で狩りをやめ、1.0 で眠りこむ
	var pr := creatures.probe_for(slot)
	if pr.size() >= FallingSandSim.PROBE_FIELDS and pr[3] > 0:
		var ix := pr[26] / 10.0 / pr[3]
		if ix > 0.0:
			var before: float = s["drunk"]
			s["drunk"] = minf(before + ix * 0.35 * dt, 1.4)
			if before < 0.5 and s["drunk"] >= 0.5:
				_say(s, "ひっく… おなか いっぱいかも")
			elif before < 1.0 and s["drunk"] >= 1.0:
				_say(s, "zzz…")
	if s["drunk"] > 0.0:
		var b: float = s["drunk"]
		s["drunk"] = maxf(b - dt * 0.02, 0.0)
		if b >= 0.5 and s["drunk"] < 0.5:
			_say(s, "はっ! ねてた")
	s["bob"] += dt * 6.0
	s["say_t"] = maxf(s["say_t"] - dt, 0.0)
	if s["leaving"]:
		_update_leaving(s, dt)
		return
	if s["dead"]:
		_update_corpse(s, dt)
		return
	# 帰る(出来事が終わった・陸で長くいた):大きく跳び上がって空へ
	if s["life"] >= 0.0:
		s["life"] -= dt
		if s["life"] <= 0.0:
			_start_leave(s)
			return
	s["hp"] = minf(float(s["hp"]) + HP_REGEN * dt, HP_MAX)
	s["stun_t"] = maxf(float(s["stun_t"]) - dt, 0.0)
	s["hurt_t"] = maxf(float(s["hurt_t"]) - dt, 0.0)
	s["grudge_t"] = maxf(float(s["grudge_t"]) - dt, 0.0)
	# とても熱い所・電気の流れる所ではやっつけられる
	for q in _around(pos) + [pos]:
		var v := _block(q)
		if OccMap.hot(v):
			_kill(s, "サメを やっつけた!(あちち)")
			return
		if OccMap.elec(v) and OccMap.liquid(v) > 0:
			_kill(s, "サメを やっつけた!(しびれた)")
			return
	# 世界の外(奈落)に落ちた
	if pos.y > sim.height - 2 or pos.x < 2 or pos.x > sim.width - 2:
		_leave(s, "")
		return
	if s["grabbed"]:
		_follow_grab(s, dt)
		return

	var in_water := _in_water(pos)
	var was: String = s["state"]
	if in_water:
		s["state"] = "swim"
		s["out_t"] = 0.0
		if was == "fall" and vel.y > 40.0:
			# 水に飛びこんだ:しぶき
			sim.push(pos + Vector2(0, -2), 7.0, minf(vel.y * 1.2, 160.0), 0.8)
			splashed.emit(pos)
	else:
		var below := pos + Vector2(0, HALF.y + 2.0)
		s["state"] = "land" if _blocked(below) else "fall"
		if s["state"] == "land":
			s["out_t"] += dt
			if s["out_t"] > LAND_TIME and s["life"] < 0.0:
				s["life"] = 0.6
	match s["state"]:
		"fall":
			vel.y += G * dt
			vel.x *= pow(0.8, dt)
		"land":
			# ばたばた跳ねる
			vel.x *= pow(0.05, dt)
			vel.y = minf(vel.y, 0.0) + G * dt
			s["hop_t"] -= dt
			if s["hop_t"] <= 0.0:
				s["hop_t"] = _rng.randf_range(0.4, 0.9)
				vel = Vector2(_rng.randf_range(-25.0, 25.0), -_rng.randf_range(25.0, 45.0))
				s["dir"] = 1 if vel.x > 0.0 else -1
		"swim":
			var field_v := creatures.current_field.sample(pos) if creatures.current_field != null else Vector2.ZERO
			s["full_t"] = maxf(s["full_t"] - dt, 0.0)
			var drunk: float = s["drunk"]
			var stunned: bool = s["stun_t"] > 0.0
			var target: Creature = null if s["full_t"] > 0.0 or drunk >= 0.5 or stunned or s["routed"] else _nearest_prey(pos)
			# 怒っている:はたいた くらげ に仕返しに行く
			var g: Variant = s["grudge"]
			if target != null and s["grudge_t"] > 0.0 and g is Creature and not (g as Creature).dead \
					and (g as Creature).submerged > 0.3 and not (g as Creature).is_hidden():
				target = g
			if target != null:
				s["chase_t"] += dt
				if s["chase_t"] > CHASE_TIME:
					s["chase_t"] = 0.0
					s["full_t"] = REST_TIME
					_say(s, "あきらめた…")
					target = null
			var want: Vector2
			if s["routed"]:
				# 撃退された:くらげから はなれるように速く泳いで、しばらくすると帰る
				want = Vector2(s["dir"] * SWIM_SPEED * 1.5, -8.0)
			elif stunned:
				# しびれて ふらふら(はね飛ばされた勢いのまま)
				want = vel * 0.6
			elif target != null:
				want = (target.pos - pos).normalized() * SWIM_SPEED
			else:
				# うろうろ泳ぐ
				want = Vector2(s["dir"] * SWIM_SPEED * 0.45, sin(s["bob"] * 0.3) * 6.0)
			# 酔うと のろのろ ふらふら、眠ると ゆっくり沈む
			if drunk >= 1.0:
				want = Vector2(0, 6.0)
			elif drunk > 0.2:
				want = want * (1.0 - drunk * 0.6) + Vector2(sin(s["bob"] * 0.4) * 12.0 * drunk, cos(s["bob"] * 0.27) * 8.0 * drunk)
			# 水面から飛び出さない・底にぶつからない
			if not _water(pos + Vector2(0, -HALF.y - 3.0)):
				want.y = maxf(want.y, 10.0)
			# 水流に流されながら泳ぐ(サメは力が強いので くらげほど流されない)
			if field_v != Vector2.ZERO:
				want += field_v * 0.5
			vel = vel.lerp(want, minf(dt * 2.2, 1.0))
			if absf(vel.x) > 2.0:
				s["dir"] = 1 if vel.x > 0.0 else -1
			# 口(頭の先)が くらげに届いたら かみつく
			var mouth := pos + Vector2(s["dir"] * (HALF.x - 2.0), 1.0)
			if target != null and target.pos.distance_to(mouth) < target.half_size.x + 6.0:
				s["chase_t"] = 0.0
				# 角のある くらげ は つついて身を守るので、食べられにくい
				# 触手で立ち向かう くらげ も、かみつかれる前に押し返すので食べられにくい
				if target.elem > 0 and _rng.randf() < 0.7 and not target.baby:
					# 電気クラゲは しびれさせ、炎クラゲは やけどさせて 身を守る
					s["stun_t"] = STUN_TIME * (1.5 if target.elem == 1 else 1.0)
					s["full_t"] = 3.0
					s["hp"] = float(s["hp"]) - (8.0 if target.elem == 2 else 4.0)
					_say(s, "しびれた〜!" if target.elem == 1 else "あっちっち!")
					if target.elem == 1:
						target.spark_t = 0.8
					target.flee_from(pos)
					target.vel += (target.pos - pos).normalized() * 50.0
					if float(s["hp"]) <= 0.0:
						_kill(s, "サメを やっつけた!(%s)" % ("しびれた" if target.elem == 1 else "あちち"))
				elif _rng.randf() < BITE_CHANCE * (0.35 if target.horn > 0 else 1.0) * (0.5 if target.fights() else 1.0):
					_eat(s, target)
				else:
					# はずれ:くらげは びっくりして逃げ、サメは少し休む
					s["full_t"] = 1.5 if target.horn == 0 else 4.0
					_say(s, "ガブッ…はずれ" if target.horn == 0 else "いてっ! つのだ")
					target.flee_from(pos)
					target.vel += (target.pos - pos).normalized() * 50.0
	# 壁・固体にぶつかったら止まる・はね返る
	var nx := pos + Vector2(vel.x * dt + signf(vel.x) * (HALF.x + 2.0), 0)
	if _blocked(nx):
		vel.x = -vel.x * 0.3
		s["dir"] = -s["dir"]
	var ny := pos + Vector2(0, vel.y * dt + signf(vel.y) * (HALF.y + 2.0))
	if _blocked(ny):
		vel.y = 0.0
	s["vel"] = vel
	s["pos"] = pos + vel * dt
	_settle(s, dt)
	# 泳ぐサメは まわりの水を引きずって流れを起こす
	var field: CurrentField = creatures.current_field
	if field != null and s["state"] == "swim":
		field.drive_toward(s["pos"], s["vel"], HALF.x, 1.2 * dt)
	# 触手の反撃:打ちつける瞬間に まだ届いていれば当たる
	if s["state"] == "swim":
		for c in creatures.creatures:
			if c.whip_target is Dictionary and is_same(c.whip_target, s) and c.whip_strike_due():
				c.whip_done = true
				if _rect_dist(s["pos"], c.pos) <= c.whip_reach() * 1.25:
					_whipped(s, c)
					if not sharks.has(s):
						return
	# 近くの くらげ は逃げる(眠っているサメ・撃退されたサメ からは逃げない)。強い くらげ は逃げずに はたく
	if s["drunk"] >= 0.5 or s["routed"]:
		return
	var threat: bool = s["state"] == "swim" and s["full_t"] <= 0.0 and s["stun_t"] <= 0.0
	for c in creatures.creatures:
		if s["state"] != "swim":
			break
		var d := _rect_dist(s["pos"], c.pos)
		if c.fights():
			if threat and c.whip_cd <= 0.0 and c.whip_t <= 0.0 and d <= c.whip_reach():
				c.start_whip(_closest_point(s["pos"], c.pos), s)
			elif threat and d > c.whip_reach() * 0.8 and d < c.whip_reach() + GUARD_RANGE:
				c.guard_against(_closest_point(s["pos"], c.pos))
			continue
		var r := SCARE_RANGE * (1.5 if c.personality == Creature.Trait.TIMID else 1.0)
		if c.pos.distance_to(s["pos"]) < r:
			c.flee_from(s["pos"])


## サメの体(四角)の いちばん近い点
func _closest_point(sp: Vector2, p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, sp.x - HALF.x, sp.x + HALF.x), clampf(p.y, sp.y - HALF.y, sp.y + HALF.y))


## サメの体(四角)までの距離
func _rect_dist(sp: Vector2, p: Vector2) -> float:
	return p.distance_to(_closest_point(sp, p))


## 触手が当たった:体力が減り、はね飛ばされて しびれる。体力がなくなると撃退
func _whipped(s: Dictionary, c: Creature) -> void:
	var power := c.fight_power()
	var dmg := WHIP_DAMAGE * power
	var hit := _closest_point(s["pos"], c.pos)
	var away: Vector2 = (s["pos"] - c.pos).normalized()
	s["hp"] = float(s["hp"]) - dmg
	s["vel"] = s["vel"] + away * (35.0 + 25.0 * power)
	s["stun_t"] = STUN_TIME * (2.0 if c.elem == 1 else 1.0)
	s["hurt_t"] = 0.3
	s["full_t"] = maxf(s["full_t"], 1.0)
	if c.elem == 1:
		c.spark_t = 0.8
	s["chase_t"] = 0.0
	s["grudge"] = c
	s["grudge_t"] = GRUDGE_TIME
	# 打ちつけた所の水が はじける
	sim.push(hit, 4.0 + power * 2.0, 50.0 + power * 30.0, 0.6)
	var routed: bool = s["hp"] <= 0.0
	if routed:
		_kill(s, "")
		_say(s, "もう こりごり〜!")
	else:
		match c.elem:
			1: _say(s, ["しびびびっ!", "ビリビリする〜!"][_rng.randi_range(0, 1)])
			2: _say(s, ["あちちっ!", "こげる〜!"][_rng.randi_range(0, 1)])
			_: _say(s, ["いてっ!", "ぎゃっ", "しびれる〜", "いたた…"][_rng.randi_range(0, 3)])
	whipped.emit(s, c, hit, dmg, routed)


## 爆発に巻き込まれた(爆弾低気圧)。近いほど痛く、体力がなくなると逃げ帰る
func blast(center: Vector2, r: float) -> void:
	for s in sharks:
		var d: float = (s["pos"] as Vector2).distance_to(center)
		var reach := r * 2.0 + HALF.x
		if d >= reach or s["dead"] or s["leaving"]:
			continue
		var k := 1.0 - d / reach
		var away: Vector2 = ((s["pos"] as Vector2) - center).normalized() if d > 0.1 else Vector2.UP
		s["hp"] = float(s["hp"]) - 60.0 * k
		s["vel"] = s["vel"] + away * 120.0 * k
		s["stun_t"] = STUN_TIME * 1.5
		s["hurt_t"] = 0.4
		if s["hp"] <= 0.0:
			_kill(s, "サメを やっつけた!(ドカン)")
			_say(s, "ひえ〜っ!")
		else:
			_say(s, "あちちっ!")


## いちばん近い、水の中の くらげ(つかまれている子は狙わない)
func _nearest_prey(p: Vector2) -> Creature:
	var best: Creature = null
	var best_d := CHASE_RANGE
	for c in creatures.creatures:
		# 水草に隠れている くらげ は見えない
		if c.dead or c.grabbed or c.submerged < 0.3 or c.is_hidden():
			continue
		var d := c.pos.distance_to(p)
		if d < best_d:
			best_d = d
			best = c
	return best


func _eat(s: Dictionary, c: Creature) -> void:
	c.dead = true
	c.cause = "shark"
	s["full_t"] = FULL_TIME
	_say(s, "ぱくっ")
	ate.emit(s, c)


func _say(s: Dictionary, text: String) -> void:
	s["say"] = text
	s["say_t"] = 1.4


## つかまれている:マウスについていく
func _follow_grab(s: Dictionary, dt: float) -> void:
	# つかんで動かした後の古い床は使わない
	sim.forget_floor(s["qid"])
	var pos: Vector2 = s["pos"]
	var to: Vector2 = _grab_target - pos
	s["vel"] = to / maxf(dt, 0.001) * 0.35
	s["pos"] = pos + to * 0.35
	if absf(to.x) > 0.5:
		s["dir"] = 1 if to.x > 0.0 else -1


## やっつけた・撃退した:ひっくり返って(目は ×)死骸になる。しばらくすると分解されて エサになる
func _kill(s: Dictionary, text: String) -> void:
	if s["dead"]:
		return
	s["dead"] = true
	s["routed"] = true
	s["hp"] = 0.0
	s["life"] = -1.0
	s["dead_t"] = CORPSE_TIME
	s["stun_t"] = 0.0
	s["hurt_t"] = 0.4
	s["grudge"] = null
	s["vel"] = (s["vel"] as Vector2) * 0.5 + Vector2(0, -20.0)
	died.emit(s, text)


## 死骸:水の中では ぷかぷか浮かんで水面にただよう、水の外では落ちて横たわる。熱い所では早く灰になる
func _update_corpse(s: Dictionary, dt: float) -> void:
	s["hurt_t"] = maxf(float(s["hurt_t"]) - dt, 0.0)
	s["dead_t"] = float(s["dead_t"]) - dt
	var pos: Vector2 = s["pos"]
	if pos.y > sim.height - 2 or pos.x < 2 or pos.x > sim.width - 2:
		_leave(s, "")
		return
	var hot := false
	for q in _around(pos) + [pos]:
		if OccMap.hot(_block(q)):
			hot = true
	if hot:
		s["dead_t"] = minf(float(s["dead_t"]), 1.5)
	if float(s["dead_t"]) <= 0.0:
		_decay.append({ "pos": pos, "t": 0.15, "hot": hot })
		_leave(s, "")
		return
	if s["grabbed"]:
		_follow_grab(s, dt)
		return
	var vel: Vector2 = s["vel"]
	if _in_water(pos):
		s["state"] = "swim"
		var field_v := creatures.current_field.sample(pos) if creatures.current_field != null else Vector2.ZERO
		# おなか(さかさまなので上)が水面に出るまで浮かぶ。水面では ゆらゆら
		var surf := not _water(pos + Vector2(0, -HALF.y - 1.0))
		var want := Vector2(field_v.x * 0.8, sin(float(s["bob"]) * 0.25) * 2.0 if surf else -14.0)
		vel = vel.lerp(want, minf(dt * 1.5, 1.0))
	else:
		var below := pos + Vector2(0, HALF.y + 2.0)
		s["state"] = "land" if _blocked(below) else "fall"
		vel.y = (0.0 if s["state"] == "land" else vel.y) + G * dt
		vel.x *= pow(0.05 if s["state"] == "land" else 0.8, dt)
	var nx := pos + Vector2(vel.x * dt + signf(vel.x) * (HALF.x + 2.0), 0)
	if _blocked(nx):
		vel.x = -vel.x * 0.3
	var ny := pos + Vector2(0, vel.y * dt + signf(vel.y) * (HALF.y + 2.0))
	if _blocked(ny):
		vel.y = 0.0
	s["vel"] = vel
	s["pos"] = pos + vel * dt
	_settle(s, dt)


## 帰る:大きく跳び上がり、空へ のぼって画面の上から出ていく(屋根も すりぬける)
func _start_leave(s: Dictionary) -> void:
	if s == _grabbed:
		release()
	s["leaving"] = true
	s["grabbed"] = false
	var pos: Vector2 = s["pos"]
	s["vel"] = Vector2(s["dir"] * 22.0, -LEAVE_JUMP)
	if _in_water(pos):
		# 水から飛び出す:しぶき
		sim.push(pos + Vector2(0, -2), 8.0, 120.0, 0.8)
		splashed.emit(pos)
	_say(s, ["とうっ!", "またね〜", "さらばだ!"][_rng.randi_range(0, 2)])


func _update_leaving(s: Dictionary, dt: float) -> void:
	var vel: Vector2 = s["vel"]
	vel.y -= LEAVE_ACCEL * dt
	s["vel"] = vel
	s["pos"] = (s["pos"] as Vector2) + vel * dt
	s["state"] = "fall"
	if (s["pos"] as Vector2).y < -HALF.y * 2.0 - 4.0:
		_leave(s, "サメは 空へ帰っていった")


## 水の外では、体の いちばん下の行(round(pos.y) + 6)を セル単位の床(sim.request_floor)の すぐ上に合わせる。
## 4セル単位の要約だけだと 床から少し浮いて止まって見えるため
func _settle(s: Dictionary, dt: float) -> void:
	var pos: Vector2 = s["pos"]
	var vel: Vector2 = s["vel"]
	var fl: int = sim.floor_of(s["qid"])
	if fl >= 0 and vel.y >= 0.0 and not _in_water(pos):
		var gap: int = fl - 1 - (roundi(pos.y) + 6)
		if gap >= -4 and gap <= 5:
			pos.y = fl - 7.0
			vel.y = 0.0
			s["pos"] = pos
			s["vel"] = vel
	var depth := 14 + ceili(absf(vel.y) * dt * 3.0)
	sim.request_floor(s["qid"], Rect2i(roundi(pos.x) - 10, roundi(pos.y) + 3, 21, depth))


func _leave(s: Dictionary, text: String) -> void:
	sim.forget_floor(s["qid"])
	if s == _grabbed:
		_grabbed = {}
	sharks.erase(s)
	left.emit(s, text)


# ---------------- 体(格子に書きこむ) ----------------

## CreatureWorld が毎フレーム呼ぶ。サメの体のドットを px に、位置・速さなどを info に積む(生き物番号 MAX_CREATURES(100)から)
func append_body(px: PackedInt32Array, info: PackedFloat32Array, w: int, h: int) -> void:
	var bw: int = ART[0].length()
	var bh: int = ART.size()
	for i in sharks.size():
		var slot := FallingSandSim.MAX_CREATURES + i
		# サメの番号は 8 つまで(その後ろは カニ。crabs.gd の SLOT_BASE)
		if i >= 8 or slot >= FallingSandSim.MAX_BODY_SLOTS:
			break
		var s: Dictionary = sharks[i]
		var pos: Vector2 = s["pos"]
		var dir: int = s["dir"]
		# しっぽをふる(泳ぐと ゆっくり、陸では ばたばた速く)
		var speed := 1.6 if s["state"] == "swim" else (5.0 if s["state"] == "land" else 0.8)
		if s["leaving"]:
			speed = 4.0
		var dead: bool = s["dead"]
		var wag := 0 if dead else roundi(sin(float(s["bob"]) * speed))
		var art: Array[String] = DEAD_ART if dead else ART
		var o := Vector2i(roundi(pos.x) - bw / 2, roundi(pos.y) - bh / 2)
		if s.get("hurt_t", 0.0) > 0.0 or s.get("stun_t", 0.0) > 0.0:
			# 当たった・しびれている:ぶるぶる ふるえる
			o.x += _rng.randi_range(-1, 1)
		for y in bh:
			var row := art[y]
			for x in bw:
				var ch := row[x]
				if ch == ".":
					continue
				var dy := wag if x < TAIL_W else (roundi(wag * 0.5) if x < TAIL_W + 2 else 0)
				var xx := x if dir > 0 else bw - 1 - x
				# 死骸は上下さかさま(おなかが上)
				var yy := (bh - 1 - y) if dead else y + dy
				var p := o + Vector2i(xx, yy)
				if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
					continue
				FallingSandSim.encode_pix(px, p, int(PAL[ch]), slot)
		var k := slot * FallingSandSim.INFO_STRIDE
		var v: Vector2 = s["vel"]
		info[k] = pos.x
		info[k + 1] = pos.y
		info[k + 2] = v.x
		info[k + 3] = v.y
		info[k + 4] = 20.0
		info[k + 5] = HALF.x
		info[k + 6] = HALF.y
		info[k + 7] = 0.0


# ---------------- 描く(ふきだし・選んだ時の枠だけ) ----------------

func _draw() -> void:
	var font := ThemeDB.fallback_font
	for s in sharks:
		var pos: Vector2 = s["pos"]
		if s == selected:
			var r := Rect2((pos - HALF - Vector2(3, 3)).round() * cell_scale, (HALF * 2.0 + Vector2(6, 6)).round() * cell_scale)
			CreatureWorld.draw_corners(self, cell_scale, r, Color(1.0, 0.75, 0.95, 0.95))
		if is_same(s, hovered) and not hover_lines.is_empty():
			var py := (pos.y - HALF.y - 12.0) * cell_scale
			for line in hover_lines:
				var tw := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
				var p3 := Vector2(pos.x * cell_scale - tw / 2, py)
				draw_string_outline(font, p3, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.85))
				draw_string(font, p3, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.95, 1.0))
				py -= 19.0
		if s["say_t"] > 0.0:
			var top := (pos - Vector2(0, HALF.y + 3)) * cell_scale
			CreatureWorld.draw_bubble(self, cell_scale, font, top, s["say"], minf(float(s["say_t"]) * 3.0, 1.0))
