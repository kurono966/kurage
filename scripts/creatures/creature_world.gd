class_name CreatureWorld
extends Node2D
## 生き物たちをシミュレーションにつなぐ。
## 毎フレーム:GPU から届いた「体のまわりの様子」で各生き物を動かし、
## 新しい体のドットをシミュレーターに渡す(体は格子に書き込まれ、物質と同じように描かれる)。
## このノード自身が描くのは、ふきだし・水にただよう精子・抱いている卵と(F3 の)状態表示だけ。

## 精子の雲がただよう時間(秒)と、広がる半径(セル。出たときと消えるとき)
const SPERM_LIFE := 14.0
const SPERM_R0 := 5.0
const SPERM_R1 := 34.0

const DOWN_BY_GRAVITY: Array[Vector2] = [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]

## 夜の深さ(0 昼 〜 1 夜。牧場が入れる)。夜は くらげが うとうとしやすい
var night: float = 0.0
var sim: FallingSandSim
var cell_scale: float = 4.0
var creatures: Array[Creature] = []
var occ: OccMap
var debug_visible: bool = false
## つかむ道具でカーソルが乗っている生き物(枠を出す)
var hovered: Creature = null
## プレイヤーの 手(水の中で とまっている カーソルの セル。ない時は null。牧場が 毎フレーム 入れる)
var hand: Variant = null
## テスト・デモ用:ここに 入れると 手を この セルに 固定する(マウスを 動かさずに 試せる)
var hand_pin: Variant = null
## マウスが乗っている生き物(名前・性格などを出す)
var inspected: Creature = null
## マウスを乗せた くらげ の上に出す追加の行(ステータスで チェックした項目。KurageFarm が入れる)
var inspect_lines: PackedStringArray = PackedStringArray()
## くらげ以外で格子に体を書くもの(append_body(px, info, w, h) を持つ。sharks.gd)
var extra_bodies: Array = []
## 水流の場(なければ水流なし)。くらげは流れに運ばれ、泳ぐと流れを起こす
var current_field: CurrentField = null
const JET_GAIN := 1.0        # ひと漕ぎの勢いのうち、水流になる割合
const WAKE_RATE := 0.6       # 泳ぐ体が まわりの水を引きずる強さ(1秒あたり)
## しらべる道具で選んだ生き物(ステータスを出している。枠を出す)
var selected: Creature = null
## 一生(おなか・成長・赤ちゃん・死)を動かすか(牧場だけ)
var lifecycle: bool = false

## いきものの出来事(牧場が使う)
signal born(c: Creature)
signal grew(c: Creature)
signal died(c: Creature)
signal reverted(c: Creature)      ## 死ぬかわりに ポリプに もどった
signal budded(c: Creature)        ## ポリプから また くらげに なった
## ふきだしで何か言った(効果音用)
signal emoted(c: Creature, text: String)
## けんか(わけ)/ 触手が 当たった / おわった(how)/ なかなおり / なだめた
signal quarrel_started(a: Creature, b: Creature, why: String)
signal quarrel_hit(a: Creature, b: Creature, at: Vector2, dmg: float)
signal quarrel_ended(a: Creature, b: Creature, how: String)
signal made_up(a: Creature, b: Creature)
## 手との できごと:fed_first(はじめて 手の エサ)/ tamed(なついた)/ feared(こわがるように なった)/ rescued(助けられた)/ thrown(なげられた)
signal hand_event(c: Creature, kind: String)
signal soothed(peacemaker: Creature, a: Creature)

var _probe: PackedInt32Array = PackedInt32Array()
var _fire_t: float = 0.0
var _grabbed: Creature = null
var _friend_t: float = 0.0
var _rng := RandomNumberGenerator.new()
## 雄が水に出した精子の雲 {pos, vel, t, genes, name, gen, seed}。水にただよって広がり、雌が受け取ると受精する
var _sperm: Array[Dictionary] = []
## 小さなドットのハート(5×4)
const HEART: Array[Vector2i] = [Vector2i(1, 0), Vector2i(3, 0),
		Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1),
		Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2), Vector2i(2, 3)]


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
	# 名前は いまいる くらげ と かぶらないように
	var used := {}
	for o in creatures:
		used[o.nickname] = true
	if used.has(c.nickname):
		for nm in Creature.NICKNAMES:
			if not used.has(nm):
				c.nickname = nm
				break
	creatures.append(c)
	c.say("やあ", 1.2)
	return c


func is_full() -> bool:
	return creatures.size() >= FallingSandSim.MAX_CREATURES


## インクの もとになる しあわせの量:しあわせな子 1 匹ずつ、きもちで 0.75〜1.25 倍
func happy_weight() -> float:
	var t := 0.0
	for c in creatures:
		if c.is_happy():
			t += c.mood_ink()
	return t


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
	# 光の あいての 表は おたがいを さしあう(輪になって 消えのこらないように、外した子の 表は からにする)
	c.glow_mates = []
	for o in creatures:
		o.glow_mates = o.glow_mates.filter(func(m: Array) -> bool: return m[0] != c)
	# probe は番号順なので、並びが変わったら今の分は捨てる(別の いきもの の様子が届かないように)
	_probe = PackedInt32Array()


func clear() -> void:
	_unlink_all()
	creatures.clear()
	_sperm.clear()
	_grabbed = null
	hovered = null
	inspected = null
	selected = null
	inspect_lines = PackedStringArray()
	# probe は番号順なので、並びが変わったら今の分は捨てる(remove と同じ)
	_probe = PackedInt32Array()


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


## 手が cell の あたりに エサを まいた:近くの くらげは「手の エサ」と おぼえる
const HAND_FEED_RANGE := 45.0


func hand_fed(cell: Vector2) -> void:
	for c in creatures:
		if not c.dead and not c.polyp and c.pos.distance_to(cell) < HAND_FEED_RANGE:
			c.hand_fed()


func set_grab_target(cell: Vector2) -> void:
	if _grabbed != null:
		_grabbed.grab_target = cell


func blast(center: Vector2, r: float, power: float) -> void:
	for c in creatures:
		c.blast(center, r, power)


## 地震でみんなをゆさぶる(power 0..1)
func quake(power: float) -> void:
	for c in creatures:
		c.quake(power)


# ---------------- けんか ----------------

const QUARREL_RATE := 0.006      ## ぶつかった 2 匹が 1 秒に けんかに なる 確率の もと(おこりやすさ 2 匹ぶんを かける)
const FOOD_FIGHT := 0.05         ## 同じエサを ねらって ぶつかった時
const LOVE_FIGHT := 0.03         ## 同じ 女の子の そばの 男の子どうし
const GRUDGE_FIGHT := 0.12       ## おこっている 相手と また 会った時
const SLAP_DMG := 6.0            ## 触手 1 回の ダメージ(けんかの 強さで 0.6〜1.5 倍)


## 1 秒ごと:けんかの はじまり・なかなおり・まわりの 反応
func _update_quarrels(dt: float) -> void:
	var n := creatures.size()
	for i in n:
		var a := creatures[i]
		for j in range(i + 1, n):
			var b := creatures[j]
			if a.dead or b.dead:
				continue
			var d := a.pos.distance_to(b.pos)
			var touch := d < a.half_size.x + b.half_size.x + 6.0
			var ga: bool = a.grudge.has(b.nickname)
			var gb: bool = b.grudge.has(a.nickname)
			# おこっている 相手が 近いと よける
			if (ga or gb) and d < 30.0:
				if ga:
					a._avoid = b.pos
					a._avoid_t = 1.2
				if gb:
					b._avoid = a.pos
					b._avoid_t = 1.2
			# なかなおり:おこっている時間が 半分 すぎて、2 匹とも 落ちついていて、そばで 会ったら
			if (ga or gb) and d < 28.0 and a.rival == null and b.rival == null and a.mood >= 45.0 and b.mood >= 45.0:
				var left := maxf(float(a.grudge.get(b.nickname, 0.0)), float(b.grudge.get(a.nickname, 0.0)))
				if left < Creature.GRUDGE_TIME * 0.5 and _rng.randf() < 0.15 * dt:
					a.make_up(b)
					b.make_up(a)
					a.say("ごめんね", 1.5)
					b.say("いいよ♡", 1.5)
					made_up.emit(a, b)
					continue
			if not touch or not a.can_quarrel() or not b.can_quarrel():
				continue
			var why := ""
			var p := 0.0
			if ga or gb:
				why = "まだ おこってる"
				p = GRUDGE_FIGHT
			elif _food_rivals(a, b):
				why = "エサの とりあい"
				p = FOOD_FIGHT * (1.5 if a.personality == Creature.Trait.GLUTTON or b.personality == Creature.Trait.GLUTTON else 1.0)
			elif _love_rivals(a, b):
				why = "恋の ライバル"
				p = LOVE_FIGHT
			else:
				why = "ぶつかった" if a.near_n < Creature.MOOD_CROWD else "きゅうくつ"
				p = QUARREL_RATE
			p *= a.temper() * b.temper()
			if _rng.randf() >= p * dt:
				continue
			# こわがりは 言いかえさずに にげる
			for pair in [[a, b], [b, a]]:
				var me: Creature = pair[0]
				if me.personality == Creature.Trait.TIMID and _rng.randf() < 0.7:
					me.flee_from(pair[1].pos, "jelly")
					me.mood_event(-6.0, "%s に おこられた" % pair[1].nickname)
					(pair[1] as Creature).quarrel_cd = 15.0
					why = ""
					break
			if why == "":
				continue
			var dur: float = _rng.randf_range(4.0, 7.0)
			a.start_quarrel(b, why, dur)
			b.start_quarrel(a, why, dur)
			quarrel_started.emit(a, b, why)
	# まわりの 反応:のんびり・さみしがりは なだめに入る、こわがりは こわがる
	for c in creatures:
		if c.rival == null:
			continue
		for o in creatures:
			if o == c or o == c.rival or o.rival != null or o.dead or o.baby or o.state != Creature.State.SWIM:
				continue
			if o.pos.distance_to(c.pos) > 40.0:
				continue
			match o.personality:
				Creature.Trait.CALM, Creature.Trait.SOCIAL:
					if o.mood >= 50.0 and _rng.randf() < 0.2 * dt:
						o.say(["まあまあ", "けんかは やめて〜", "なかよく しよ?"][_rng.randi() % 3], 1.4)
						o.mood_event(2.0, "")
						c.quarrel_t -= 2.5
						c.rival.quarrel_t -= 2.5
						soothed.emit(o, c)
				Creature.Trait.TIMID:
					if _rng.randf() < 0.3 * dt:
						o.mood_event(-3.0, "けんかを 見て こわかった")
						if o.emote_t <= 0.0:
							o.say("こわい…", 1.0)


func _food_rivals(a: Creature, b: Creature) -> bool:
	if a._food_target == null or b._food_target == null:
		return false
	return (a._food_target as Vector2).distance_to(b._food_target as Vector2) < 12.0


func _love_rivals(a: Creature, b: Creature) -> bool:
	if a.sex != Creature.Sex.MALE or b.sex != Creature.Sex.MALE:
		return false
	for o in creatures:
		if o.sex == Creature.Sex.FEMALE and o.is_fertile() and o.pos.distance_to(a.pos) < 35.0 and o.pos.distance_to(b.pos) < 35.0:
			return true
	return false


## 毎フレーム:けんか中の子(はたく・おわる)
func _quarrel_step(c: Creature, dt: float) -> void:
	var o := c.rival
	# おわり:相手が いない・つかまれた(はなされた)・気絶・にげた・はなれすぎ・時間ぎれ・まいった
	if o == null or o.dead or o.rival != c:
		c.end_quarrel("draw")
		return
	var how := ""
	if c.grabbed or o.grabbed:
		how = "split"
	elif c.state != Creature.State.SWIM and c.state != Creature.State.GRABBED or c.pos.distance_to(o.pos) > 70.0:
		how = "draw"
	elif c.hp <= Creature.QUARREL_MIN_HP or o.hp <= Creature.QUARREL_MIN_HP:
		how = "ko"
	elif c.quarrel_t <= 0.0:
		how = "calm" if c.quarrel_t < -1.0 else "draw"
	if how != "":
		if how == "ko":
			var c_lost := c.hp <= o.hp
			c.end_quarrel("lose" if c_lost else "win")
			o.end_quarrel("win" if c_lost else "lose")
			quarrel_ended.emit(o if c_lost else c, c if c_lost else o, "ko")
		else:
			c.end_quarrel(how)
			o.end_quarrel(how)
			quarrel_ended.emit(c, o, how)
		return
	c.quarrel_t -= dt
	# 触手が 届いたら はたく(当たる 瞬間に 判定)
	var d := c.pos.distance_to(o.pos)
	if c.whip_t <= 0.0 and c.whip_cd <= 0.0 and d <= c.whip_reach() + o.half_size.x:
		c.start_whip(o.pos, o)
		c.whip_cd = _rng.randf_range(0.9, 1.8)
	if c.whip_target == o and c.whip_strike_due():
		c.whip_done = true
		if d <= (c.whip_reach() + o.half_size.x) * 1.25:
			var dmg := SLAP_DMG * clampf(c.fight_power(), 0.6, 1.5)
			if c.elem == 1:
				dmg *= 1.3
				c.spark_t = 0.4
			o.take_slap(c, dmg)
			quarrel_hit.emit(c, o, (c.pos + o.pos) / 2.0, dmg)


## だれかが いなくなると、家族・なかよし・そばに いた子が かなしむ
func _grieve(d: Creature) -> void:
	if d.rival != null and d.rival.rival == d:
		d.rival.end_quarrel("draw")
	for o in creatures:
		if o == d or o.dead:
			continue
		var fam := o.nickname == d.father_name or o.nickname == d.mother_name \
				or o.father_name == d.nickname or o.mother_name == d.nickname
		if fam:
			o.mood_event(-30.0, "家族の %s が いなくなった" % d.nickname)
		elif o.friend == d and o.pos.distance_to(d.pos) < Creature.MOOD_NEAR * 2.0:
			# さみしがりが よりそっていた 相手(遠くに はなれていたら ただの「いちばん近い子」なので 数えない)
			o.mood_event(-25.0, "なかよしの %s が いなくなった" % d.nickname)
		elif o.pos.distance_to(d.pos) < Creature.MOOD_NEAR:
			o.mood_event(-10.0, "そばの %s が いなくなった" % d.nickname)


## いきもの どうしの 参照(光の あいて・なかよし・けんか相手)を はずす(おたがいを さしあう 輪が のこらないように)
func _unlink_all() -> void:
	for c in creatures:
		c.glow_mates = []
		c.friend = null
		c.rival = null


func _exit_tree() -> void:
	_unlink_all()


## ポリプに もどった子の 家族・なかよしは さみしい(でも いなくなったわけでは ない)
func _mourn_revert(d: Creature) -> void:
	for o in creatures:
		if o == d or o.dead:
			continue
		var fam := o.nickname == d.father_name or o.nickname == d.mother_name \
				or o.father_name == d.nickname or o.mother_name == d.nickname
		if fam:
			o.mood_event(-12.0, "家族の %s が ポリプに もどった" % d.nickname)
		elif o.friend == d:
			o.mood_event(-10.0, "なかよしの %s が ポリプに もどった" % d.nickname)
		if o.friend == d:
			o.friend = null


## 赤ちゃんが うまれると パパ・ママは うれしい
func _rejoice(baby: Creature) -> void:
	for o in creatures:
		if o != baby and (o.nickname == baby.father_name or o.nickname == baby.mother_name):
			o.mood_event(20.0, "赤ちゃん %s が うまれた" % baby.nickname)


## さみしがりが寄っていく いちばん近い仲間(おとなの異性を少し好む)
func _update_friends() -> void:
	# 近くの仲間の数(きもち に使う)
	var r2 := Creature.MOOD_NEAR * Creature.MOOD_NEAR
	for c in creatures:
		var n := 0
		for o in creatures:
			if o != c and not o.dead and c.pos.distance_squared_to(o.pos) < r2:
				n += 1
				# 一生の きろく:だれと 長く いっしょに いたか(ポリプは 数えない)
				if not c.polyp and not o.polyp:
					c.add_company(o, 1.0)
		c.near_n = n
	_update_glow_mates()
	_teach_babies()
	for c in creatures:
		if c.personality != Creature.Trait.SOCIAL or c.polyp:
			c.friend = null
			continue
		var best: Creature = null
		var best_d := INF
		for o in creatures:
			if o == c or o.dead or o.polyp:
				continue
			var d := c.pos.distance_squared_to(o.pos)
			if not c.baby and not o.baby and o.sex != c.sex:
				d *= 0.4
			if d < best_d:
				best_d = d
				best = o
		c.friend = best


## 光の リズムを あわせる 相手(そばの 仲間 6 匹まで)。なかよし・家族は 強く、けんか相手・おこっている相手とは ずらす
const GLOW_MATES := 6


func _update_glow_mates() -> void:
	var r2 := Creature.MOOD_NEAR * Creature.MOOD_NEAR
	for c in creatures:
		var near: Array = []
		for o in creatures:
			if o == c or o.dead:
				continue
			var d2 := c.pos.distance_squared_to(o.pos)
			if d2 < r2:
				near.append([o, d2])
		near.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
		var mates: Array = []
		for e in near.slice(0, GLOW_MATES):
			var o: Creature = e[0]
			var k := Creature.GLOW_PULL
			var fam := o.nickname == c.father_name or o.nickname == c.mother_name \
					or o.father_name == c.nickname or o.mother_name == c.nickname
			if c.rival == o or c.grudge.has(o.nickname):
				k = -0.6
			elif fam or c.friend == o:
				k *= 2.0
			mates.append([o, k])
		c.glow_mates = mates


## ママの そばにいる 赤ちゃんは、ママの 思い出を 少しずつ おぼえる
func _teach_babies() -> void:
	for c in creatures:
		if not c.baby or c.polyp or c.mother_name == "":
			continue
		for o in creatures:
			if o.nickname == c.mother_name and not o.dead and not o.polyp and o.pos.distance_to(c.pos) < 40.0:
				c.learn_from(o, 0.04)
				break


# ---------------- 繁殖(精子と受精) ----------------

## 雄が水に精子を出す。精子の雲は雄の遺伝子を持っていて、雄の動きを少し受け継いで ただよい出す
func _release_sperm(c: Creature) -> void:
	_sperm.append({ "pos": c.pos + Vector2(0, c.half_size.y * 0.5), "vel": c.vel * 0.3 + Vector2(randf_range(-3.0, 3.0), randf_range(-2.0, 2.0)),
			"t": 0.0, "genes": c.genes.duplicate(true), "name": c.nickname, "gen": c.generation, "seed": randi() })
	c.say("すき〜♡", 1.2)


## 精子の雲:水の流れにまかせて ゆっくり ただよい、だんだん広がって薄くなる。水の外ではすぐ死ぬ。
## 雲の中に卵を受け取れる雌がいると、薄くなるほど低い確率で受精する(1つの雲で受精するのは1匹だけ)
func _update_sperm(dt: float) -> void:
	for sp in _sperm.duplicate():
		sp["t"] += dt
		var v: Vector2 = sp["vel"]
		v = v * pow(0.6, dt) + Vector2(0, 0.6) * dt + sim.wind * 6.0 * dt
		sp["vel"] = v
		sp["pos"] += v * dt
		if not _in_water(sp["pos"]):
			sp["t"] += dt * 5.0
		var life: float = sp["t"] / SPERM_LIFE
		if life >= 1.0:
			_sperm.erase(sp)
			continue
		var r := lerpf(SPERM_R0, SPERM_R1, sqrt(life))
		for c in creatures:
			if not c.is_fertile():
				continue
			if c.pos.distance_to(sp["pos"]) > r + c.half_size.x:
				continue
			if randf() < 0.9 * (1.0 - life) * dt * c.ph_fert:
				c.fertilize(sp["genes"], sp["name"], sp["gen"])
				_sperm.erase(sp)
				break


## まわり(4セル単位で 3×3)に水があるか。くらげの体がいるブロックは水として数えられないので、まわりも見る
func _in_water(p: Vector2) -> bool:
	if occ == null:
		return true
	var b := occ.block_of(p)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if OccMap.liquid(occ.raw(b + Vector2i(dx, dy))) >= 4:
				return true
	return false


func sperm_count() -> int:
	return _sperm.size()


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
## 水の中を たどって いちばん近い エサの場所(セル座標)。見つからなければ null。
## own_r:自分の体の はんい(この中は 固体でも 通れる。くらげの体は 粗い地図では 固体なので、そうしないと 自分の体に とじこめられる)
## max_d:これより遠い(まっすぐの距離)ブロックは 見ない(つまみ食い用)
func nearest_food(cell: Vector2, own_r: float = 12.0, max_d: float = INF) -> Variant:
	if occ == null:
		return null
	var start := occ.block_of(cell)
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size() and head < 6000:
		var b := queue[head]
		head += 1
		var v := occ.raw(b)
		if OccMap.food(v):
			return OccMap.center_of(b)
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = b + o
			if seen.has(n) or n.x < 0 or n.y < 0 or n.x >= occ.size.x or n.y >= occ.size.y:
				continue
			var d := OccMap.center_of(n).distance_to(cell)
			if d > max_d:
				continue
			var nv := occ.raw(n)
			var own := d <= own_r
			if not OccMap.food(nv) and not own and (OccMap.hard(nv) + OccMap.solid(nv) >= 10 or OccMap.liquid(nv) < 4):
				continue
			if own and OccMap.hard(nv) >= 10:
				continue
			seen[n] = true
			queue.append(n)
	return null


## 場所 p(セル)の ブロックに まだ エサが あるか
func food_at(p: Vector2) -> bool:
	return occ != null and OccMap.food(occ.raw(occ.block_of(p)))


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
		_friend_t -= dt
		if _friend_t <= 0.0:
			_friend_t = 1.0
			_update_friends()
			_update_quarrels(1.0)
		for i in creatures.size():
			var c := creatures[i]
			var pr := PackedInt32Array()
			var base := i * FallingSandSim.PROBE_FIELDS
			if _probe.size() >= base + FallingSandSim.PROBE_FIELDS:
				pr = _probe.slice(base, base + FallingSandSim.PROBE_FIELDS)
			if current_field != null:
				c.current = current_field.sample_water(c.pos)
			c.update(dt, pr, gv, external_force(c), self)
			if c.rival != null:
				_quarrel_step(c, dt)
			if current_field != null and not c.dead:
				# ひと漕ぎ:体の後ろへ水を押し出す
				if c.jet != Vector2.ZERO:
					var back := c.pos - c.jet.normalized() * c.half_size.y
					current_field.add_velocity(back, c.jet * JET_GAIN, c.half_size.x + 2.0)
					c.jet = Vector2.ZERO
				# 動く体は まわりの水を少し引きずる
				if c.submerged > 0.3 and not c.grabbed:
					current_field.drive_toward(c.pos, c.vel, c.half_size.x, WAKE_RATE * dt * c.submerged)
			_alcohol_fx(c, dt, gv)
			if c.elem == 2 and not c.dead:
				_fire_fx(c, dt)
			c.pos = c.pos.clamp(c.half_size + Vector2(1, 1), Vector2(w, h) - c.half_size - Vector2(1, 1))
		# probe は番号順なので、並びが変わる処理(死ぬ・産む)は全員を動かした後にまとめて行う。
		# 並びが変わったフレームの probe は捨てる(別の いきもの の様子が届いてしまうため)
		var changed := false
		for c in creatures.duplicate():
			if c.dead:
				_grieve(c)
				remove(c)
				died.emit(c)
				changed = true
			elif c.just_grew:
				grew.emit(c)
			if c.just_reverted:
				c.just_reverted = false
				_mourn_revert(c)
				reverted.emit(c)
			if c.just_budded:
				c.just_budded = false
				budded.emit(c)
			if not c.hand_events.is_empty() and not c.dead:
				var evs: Array = c.hand_events.duplicate()
				c.hand_events.clear()
				for k in evs:
					hand_event.emit(c, k)
			if c.wants_spawn and not c.dead:
				c.wants_spawn = false
				_release_sperm(c)
			if c.wants_baby and not c.dead:
				c.wants_baby = false
				for k in c.babies_due:
					if is_full():
						c.say("せまいよ…", 1.5)
						break
					var m: Array = c.mate_info()
					var b := spawn(_birth_spot(c), true)
					b.inherit(c, m[0], m[1], m[2])
					# 赤ちゃんは ママの 思い出(こわい所・好きな所)を 半分くらい 受けつぐ
					b.learn_from(c, 0.5)
					c.remember(c.pos, 0.4, "赤ちゃんが うまれた")
					c.children += 1
					for o in creatures:
						if o != b and o.nickname == m[1] and o.sex == Creature.Sex.MALE:
							o.children += 1
							break
					b.say("ぷかっ", 1.5)
					c.say("うまれた!" if c.babies_due == 1 else "ふたごだ!", 1.5)
					_rejoice(b)
					born.emit(b)
					changed = true
		_update_sperm(dt)
		if changed:
			_probe = PackedInt32Array()

	var px := PackedInt32Array()
	var info := PackedFloat32Array()
	info.resize(FallingSandSim.MAX_BODY_SLOTS * FallingSandSim.INFO_STRIDE)
	for i in creatures.size():
		var c := creatures[i]
		var org := CreatureArt.build(c, i, px, w, h)
		var o := i * FallingSandSim.INFO_STRIDE
		info[o + 8] = org.x
		info[o + 9] = org.y
		info[o] = c.pos.x
		info[o + 1] = c.pos.y
		info[o + 2] = c.vel.x
		info[o + 3] = c.vel.y
		info[o + 4] = c.temp
		info[o + 5] = c.half_size.x
		info[o + 6] = c.half_size.y
		info[o + 7] = c.color_code()
		# 光の個性:強さ・色(sand_sim.glsl の cell_emission)
		info[o + 10] = maxf(c.glow_level, 0.01)
		info[o + 11] = c.glow_hue
	# サメなど、くらげ以外の体も同じ格子に書く(生き物番号 MAX_CREATURES から)
	for b in extra_bodies:
		b.append_body(px, info, w, h)
	sim.body_pixels = px
	sim.creature_info = info
	for c in creatures:
		if c.said != "":
			var t := c.said
			c.said = ""
			emoted.emit(c, t)
	queue_redraw()


## 電気クラゲの まわりに ぱちぱち 光る 小さな いなずま、炎クラゲの 頭に ゆらめく 火の粉
func _draw_elem() -> void:
	var s := cell_scale
	var tick := int(Time.get_ticks_msec() / 90)
	for i in creatures.size():
		var c := creatures[i]
		if c.elem == 0 or c.dead:
			continue
		var rs := RandomNumberGenerator.new()
		rs.seed = tick * 131 + i * 7919
		var hs := c.half_size
		if c.elem == 1:
			var n := 3 if c.spark_t > 0.0 else 1
			for k in n:
				if c.spark_t <= 0.0 and rs.randf() < 0.45:
					continue
				var ang := rs.randf() * TAU
				var p := c.pos + Vector2(cos(ang) * (hs.x + 1.0), sin(ang) * (hs.y + 1.0))
				var pts := PackedVector2Array([p * s])
				var q := p
				for j in 3:
					q += Vector2(cos(ang), sin(ang)) * rs.randf_range(1.0, 2.2) + Vector2(rs.randf_range(-1.2, 1.2), rs.randf_range(-1.2, 1.2))
					pts.append(q * s)
				var col := Color(1.6, 1.5, 0.5, 0.95) if c.spark_t > 0.0 else Color(0.9, 1.2, 1.8, 0.75)
				draw_polyline(pts, col, s * 0.45)
		else:
			var top := c.pos - Vector2(0, hs.y)
			for k in 3:
				var off := Vector2(rs.randf_range(-hs.x * 0.6, hs.x * 0.6), -rs.randf_range(0.5, 3.0))
				var col := Color(1.8, 0.8 + rs.randf() * 0.5, 0.2, 0.55 if c.submerged > 0.5 else 0.9)
				draw_rect(Rect2((top + off).floor() * s, Vector2(s, s)), col)


# ---------------- ふきだし ----------------

## 四すみの かぎ形の枠(セルの大きさのドットで)
func _corners(r: Rect2, col: Color) -> void:
	draw_corners(self, cell_scale, r, col)


static func draw_corners(ci: CanvasItem, s: float, r: Rect2, col: Color) -> void:
	for c in [r.position, Vector2(r.end.x - s, r.position.y), Vector2(r.position.x, r.end.y - s), r.end - Vector2(s, s)]:
		var sx := 1.0 if c.x <= r.position.x else -1.0
		var sy := 1.0 if c.y <= r.position.y else -1.0
		ci.draw_rect(Rect2(c, Vector2(s, s)), col)
		ci.draw_rect(Rect2(c + Vector2(sx * s, 0), Vector2(s, s)), col)
		ci.draw_rect(Rect2(c + Vector2(sx * s * 2, 0), Vector2(s, s)), col)
		ci.draw_rect(Rect2(c + Vector2(0, sy * s), Vector2(s, s)), col)
		ci.draw_rect(Rect2(c + Vector2(0, sy * s * 2), Vector2(s, s)), col)


func _draw() -> void:
	var font := ThemeDB.fallback_font
	_draw_elem()
	# 精子の雲(画面では「ハート」):小さなドットのハートが きらきら ゆらゆら広がる
	for sp in _sperm:
		var life: float = sp["t"] / SPERM_LIFE
		var r := lerpf(SPERM_R0, SPERM_R1, sqrt(life))
		var a := 0.9 * (1.0 - life) * minf(sp["t"] * 4.0, 1.0)
		var rs := RandomNumberGenerator.new()
		rs.seed = sp["seed"]
		var tt: float = sp["t"]
		for i in 9:
			var ang := rs.randf() * TAU + tt * rs.randf_range(-0.6, 0.6)
			var d := sqrt(rs.randf()) * r
			var q: Vector2 = (sp["pos"] + Vector2(cos(ang), sin(ang)) * d - Vector2(2, 2)).floor()
			var tw := 0.6 + 0.4 * sin(tt * 5.0 + i)
			var col := Color(1.5, 0.55, 0.85, a * tw) if i % 3 != 0 else Color(1.5, 1.1, 1.3, a * tw)
			for hp in HEART:
				draw_rect(Rect2((q + Vector2(hp)) * cell_scale, Vector2(cell_scale, cell_scale)), col)
	for c in creatures:
		# 卵を抱いている雌:傘の下に小さな卵のつぶ
		if c.brooding:
			for i in 5:
				var q := (c.pos + Vector2(-3.0 + i * 1.5, c.half_size.y * 0.8 + (i % 2) * 1.0)).floor() * cell_scale
				draw_rect(Rect2(q, Vector2(cell_scale, cell_scale)), Color(1.3, 1.05, 0.6, 0.95))
		var top := (c.pos - Vector2(0, c.half_size.y + 4)) * cell_scale
		if c.emote_t > 0.0 and c.emote != "":
			_bubble(font, top, c.emote, minf(c.emote_t * 3.0, 1.0))
		if debug_visible:
			var names := ["およぐ", "りく", "にげる", "うまった", "しびれ", "こおった", "きぜつ", "つかまれ"]
			var t := "%s  %s  元気%d  %d℃  おなか%d%%" % [c.nickname, names[c.state], int(c.hp), int(c.temp), int(c.food * 100)]
			var p := (c.pos + Vector2(0, c.half_size.y + 10)) * cell_scale
			var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			draw_string_outline(font, p - Vector2(tw / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color(0, 0, 0, 0.8))
			draw_string(font, p - Vector2(tw / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.9, 0.95, 1.0))
	if inspected != null and creatures.has(inspected) and not debug_visible:
		var t := inspected.profile()
		# 体の上(ふきだしより さらに上)。下はカーソルの温度表示とかさなるので避ける
		var p := (inspected.pos - Vector2(0, inspected.half_size.y + 16)) * cell_scale
		var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_string_outline(font, p - Vector2(tw / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 6, Color(0, 0, 0, 0.85))
		draw_string(font, p - Vector2(tw / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1.0, 0.95, 1.0))
		var lin := inspected.lineage()
		if lin != "":
			var p2 := p - Vector2(0, 20)
			var tw2 := font.get_string_size(lin, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_string_outline(font, p2 - Vector2(tw2 / 2, 0), lin, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.85))
			draw_string(font, p2 - Vector2(tw2 / 2, 0), lin, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.9, 1.0))
		# チェックした項目:さらに上へ積む(最後の項目が いちばん上)
		var py := p.y - (40.0 if lin != "" else 20.0)
		for line in inspect_lines:
			var tw3 := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			var p3 := Vector2(p.x - tw3 / 2, py)
			draw_string_outline(font, p3, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.85))
			draw_string(font, p3, line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.95, 1.0))
			py -= 19.0
	if selected != null and creatures.has(selected) and show_memory:
		_draw_memory(selected)
	if selected != null and creatures.has(selected):
		# 選んでいる生き物:四すみのかぎ
		var r := Rect2((selected.pos - selected.half_size - Vector2(3, 3)).round() * cell_scale,
				(selected.half_size * 2.0 + Vector2(6, 12)).round() * cell_scale)
		_corners(r, Color(1.0, 0.75, 0.95, 0.95))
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


## 選んだ子の 思い出の地図:こわい所は 赤、好きな所は 金色の 点の わく(強いほど こく)
var show_memory: bool = true


func _draw_memory(c: Creature) -> void:
	var s := cell_scale
	for k in c.place_mem:
		var v := float(c.place_mem[k][0])
		if absf(v) < 0.15:
			continue
		var col := Color(1.0, 0.3, 0.25) if v < 0.0 else Color(1.0, 0.85, 0.35)
		col.a = clampf(absf(v), 0.15, 1.0) * 0.5
		var r := Rect2(Vector2(k) * Creature.MEM_CELL * s, Vector2(Creature.MEM_CELL, Creature.MEM_CELL) * s).grow(-s)
		# 中を うすく ぬって、わくを 点線(セルの 格子に そろえる)
		draw_rect(r, Color(col.r, col.g, col.b, col.a * 0.25))
		var x := r.position.x
		while x < r.end.x:
			draw_rect(Rect2(x, r.position.y, s, s), col)
			draw_rect(Rect2(x, r.end.y - s, s, s), col)
			x += s * 2.0
		var y := r.position.y
		while y < r.end.y:
			draw_rect(Rect2(r.position.x, y, s, s), col)
			draw_rect(Rect2(r.end.x - s, y, s, s), col)
			y += s * 2.0


## ドット絵風のふきだし(角を欠いた四角+しっぽ)
func _bubble(font: Font, bottom_center: Vector2, text: String, a: float) -> void:
	draw_bubble(self, cell_scale, font, bottom_center, text, a)


## ドットの ふきだし(サメなど ほかのノードからも使う)
static func draw_bubble(ci: CanvasItem, s: float, font: Font, bottom_center: Vector2, text: String, a: float) -> void:
	var size := 18
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var w := ceilf((tw + s * 4.0) / s) * s
	var h := s * 7.0
	var p := (bottom_center - Vector2(w / 2.0, h + s * 2.0)).snapped(Vector2(s, s))
	var fill := Color(1.0, 1.0, 1.0, 0.92 * a)
	var edge := Color(0.25, 0.1, 0.3, a)
	ci.draw_rect(Rect2(p + Vector2(s, 0), Vector2(w - s * 2.0, h)), edge)
	ci.draw_rect(Rect2(p + Vector2(0, s), Vector2(w, h - s * 2.0)), edge)
	ci.draw_rect(Rect2(p + Vector2(s, s), Vector2(w - s * 2.0, h - s * 2.0)), fill)
	var tail := p + Vector2((w / 2.0 / s) * s - s, h)
	ci.draw_rect(Rect2(tail, Vector2(s * 2.0, s)), edge)
	ci.draw_rect(Rect2(tail + Vector2(s * 0.0, 0), Vector2(s, s)), fill)
	ci.draw_rect(Rect2(tail + Vector2(0, s), Vector2(s, s)), edge)
	ci.draw_string(font, p + Vector2((w - tw) / 2.0, h / 2.0 + size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.2, 0.08, 0.25, a))


## 体のまわりの様子(くらげ以外の体の番号でも読める。サメなど)
func probe_for(slot: int) -> PackedInt32Array:
	var base := slot * FallingSandSim.PROBE_FIELDS
	if _probe.size() >= base + FallingSandSim.PROBE_FIELDS:
		return _probe.slice(base, base + FallingSandSim.PROBE_FIELDS)
	return PackedInt32Array()


## よっぱらいの「ひっく」はアルコールの息(蒸気)を吐き、燃えている子の頭には青い炎が上がる。
## どちらも空いている所にだけ置かれるので、水の中では何も起きない
## 炎クラゲ:水の中では まわりの水を ほんのり温め(FIRE_WARM_TO ℃ まで)、水の外では ときどき 火を ふく
func _fire_fx(c: Creature, dt: float) -> void:
	c.power_t -= dt
	if c.power_t > 0.0 or c.state == Creature.State.FAINT or c.state == Creature.State.FROZEN:
		return
	if c.submerged > 0.5:
		c.power_t = 0.5
		var r := Rect2(c.pos - c.half_size, c.half_size * 2.0).grow(3.0)
		sim.stamp(FallingSandSim.BRUSH_HEAT, FallingSandSim.SHAPE_RECT, r.position, r.end - Vector2.ONE,
				Creature.FIRE_WARM_TO, 1 if c.baby else 2, 0)
	elif c.submerged < 0.3:
		c.power_t = Creature.FIRE_BREATH * randf_range(0.7, 1.3) * (1.6 if c.baby else 1.0)
		# 向いている(動いている)ほうへ 火を ふく
		var side := signf(c.vel.x) if absf(c.vel.x) > 2.0 else (1.0 if randf() < 0.5 else -1.0)
		var a := c.pos + Vector2(side * (c.half_size.x + 2.0), 1.0)
		var b := a + Vector2(side * (4.0 if c.baby else 8.0), randf_range(-2.0, 2.0))
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, a, b, 1.2, MaterialDB.id_of("fire"), 0)
		if c.emote_t <= 0.0 and randf() < 0.4:
			c.say("ぼわっ", 0.8)


func _alcohol_fx(c: Creature, dt: float, gv: Vector2) -> void:
	var head := c.pos - gv * (c.half_size.y + 2.0)
	if c.wants_hiccup:
		c.wants_hiccup = false
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, head, head, 1.5, MaterialDB.id_of("alcohol_vapor"))
	if c.burning_t > 0.0:
		_fire_t -= dt
		if _fire_t <= 0.0:
			_fire_t = 0.08
			var p := head + Vector2(randf_range(-c.half_size.x, c.half_size.x) * 0.7, 0)
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, 1.0, MaterialDB.id_of("blue_fire"))
