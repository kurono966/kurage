extends Node2D
## サメたち(出来事「にわかサメ」で空から降ってくる)。KurageFarm が preload して使う。
## サメの体は くらげと同じように、シミュレーションの格子に 1ドット = 1セル で書きこむ(CreatureWorld.extra_bodies。生き物番号 16 から)。
## まわりと同じ光で照らされ、水を押しのけ、砂が積もる。このノードが描くのは ふきだしと選んだ時の枠だけ。
## まわりの様子は OccMap(4セル単位の要約)で見る(サメの体は OccMap に数えられないので、自分の体を壁と思わない)。
##   落ちる:空から重力で落ちる。水に飛びこむと しぶきが上がる。屋根や地面に落ちると陸でばたばたする
##   泳ぐ:水の中で いちばん近い くらげ を追いかけ、追いつくと食べる。食べたあとしばらくは満腹で追わない
##   陸:水の外では ばたばた跳ねて、しばらくすると空へ帰っていく(水の外では生きられない)
##   やっつける:とても熱い所(溶岩)や電気の流れる水に入るとやっつけられる。つかむ道具で つかんで水から出すこともできる
##   帰る:出来事が終わると、残ったサメは しばらくして空へ帰っていく
## くらげは近くのサメから逃げる(Creature.flee_from)

signal ate(shark: Dictionary, c: Creature)
signal left(shark: Dictionary, text: String)
signal splashed(pos: Vector2)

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
## (凍った色は 16 + 色。目 → 紺、ふち → 青灰色、天使の羽 → 青白)。生き物番号 16 からは その子の色に染めない
const PAL := {
	"O": 16 + CreatureArt.C_EYE, "D": CreatureArt.C_SHARK, "B": 16 + CreatureArt.C_OUTLINE,
	"W": 16 + CreatureArt.C_FEATHER, "E": CreatureArt.C_EYE, "T": CreatureArt.C_HIGHLIGHT,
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
var _rng := RandomNumberGenerator.new()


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
			"life": -1.0, "grabbed": false, "hop_t": 0.0, "bob": _rng.randf() * TAU, "chase_t": 0.0, "say": "", "say_t": 0.0, "drunk": 0.0 })


## 出来事が終わったら、残ったサメは少しずつ帰っていく
func send_home() -> void:
	for s in sharks:
		if s["life"] < 0.0:
			s["life"] = _rng.randf_range(2.0, 6.0)


func count() -> int:
	return sharks.size()


# ---------------- つかむ ----------------

func shark_at(cell: Vector2, margin: float = 3.0) -> Dictionary:
	for s in sharks:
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
	# 帰る(出来事が終わった・陸で長くいた)
	if s["life"] >= 0.0:
		s["life"] -= dt
		if s["life"] <= 0.0:
			_leave(s, "サメは 空へ帰っていった")
			return
	# とても熱い所・電気の流れる所ではやっつけられる
	for q in _around(pos) + [pos]:
		var v := _block(q)
		if OccMap.hot(v):
			_leave(s, "サメを やっつけた!(あちち)")
			return
		if OccMap.elec(v) and OccMap.liquid(v) > 0:
			_leave(s, "サメを やっつけた!(しびれた)")
			return
	# 世界の外(奈落)に落ちた
	if pos.y > sim.height - 2 or pos.x < 2 or pos.x > sim.width - 2:
		_leave(s, "")
		return
	if s["grabbed"]:
		var to: Vector2 = _grab_target - pos
		s["vel"] = to / maxf(dt, 0.001) * 0.35
		s["pos"] = pos + to * 0.35
		if absf(to.x) > 0.5:
			s["dir"] = 1 if to.x > 0.0 else -1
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
			var target: Creature = null if s["full_t"] > 0.0 or drunk >= 0.5 else _nearest_prey(pos)
			if target != null:
				s["chase_t"] += dt
				if s["chase_t"] > CHASE_TIME:
					s["chase_t"] = 0.0
					s["full_t"] = REST_TIME
					_say(s, "あきらめた…")
					target = null
			var want: Vector2
			if target != null:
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
				if _rng.randf() < BITE_CHANCE * (0.35 if target.horn > 0 else 1.0):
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
	# 泳ぐサメは まわりの水を引きずって流れを起こす
	var field: CurrentField = creatures.current_field
	if field != null and s["state"] == "swim":
		field.drive_toward(s["pos"], s["vel"], HALF.x, 1.2 * dt)
	# 近くの くらげ は逃げる(眠っているサメ からは逃げない)
	if s["drunk"] >= 0.5:
		return
	for c in creatures.creatures:
		var r := SCARE_RANGE * (1.5 if c.personality == Creature.Trait.TIMID else 1.0)
		if s["state"] == "swim" and c.pos.distance_to(s["pos"]) < r:
			c.flee_from(s["pos"])


## いちばん近い、水の中の くらげ(つかまれている子は狙わない)
func _nearest_prey(p: Vector2) -> Creature:
	var best: Creature = null
	var best_d := CHASE_RANGE
	for c in creatures.creatures:
		if c.dead or c.grabbed or c.submerged < 0.3:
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


func _leave(s: Dictionary, text: String) -> void:
	if s == _grabbed:
		_grabbed = {}
	sharks.erase(s)
	left.emit(s, text)


# ---------------- 体(格子に書きこむ) ----------------

## CreatureWorld が毎フレーム呼ぶ。サメの体のドットを px に、位置・速さなどを info に積む(生き物番号 16 から)
func append_body(px: PackedInt32Array, info: PackedFloat32Array, w: int, h: int) -> void:
	var bw: int = ART[0].length()
	var bh: int = ART.size()
	for i in sharks.size():
		var slot := FallingSandSim.MAX_CREATURES + i
		if slot >= FallingSandSim.MAX_BODY_SLOTS:
			break
		var s: Dictionary = sharks[i]
		var pos: Vector2 = s["pos"]
		var dir: int = s["dir"]
		# しっぽをふる(泳ぐと ゆっくり、陸では ばたばた速く)
		var speed := 1.6 if s["state"] == "swim" else (5.0 if s["state"] == "land" else 0.8)
		var wag := roundi(sin(float(s["bob"]) * speed))
		var o := Vector2i(roundi(pos.x) - bw / 2, roundi(pos.y) - bh / 2)
		for y in bh:
			var row := ART[y]
			for x in bw:
				var ch := row[x]
				if ch == ".":
					continue
				var dy := wag if x < TAIL_W else (roundi(wag * 0.5) if x < TAIL_W + 2 else 0)
				var xx := x if dir > 0 else bw - 1 - x
				var p := o + Vector2i(xx, y + dy)
				if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
					continue
				px.append(p.x | (p.y << 12) | (int(PAL[ch]) << 21) | (slot << 27))
		var k := slot * 8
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
		if s["say_t"] > 0.0:
			var top := (pos - Vector2(0, HALF.y + 3)) * cell_scale
			CreatureWorld.draw_bubble(self, cell_scale, font, top, s["say"], minf(float(s["say_t"]) * 3.0, 1.0))
