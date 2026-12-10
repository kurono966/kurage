class_name Creature
extends RefCounted
## 生き物1匹(いまは くらげちゃん だけ)。
## 体はシミュレーションの格子に書き込まれ、GPU が数えた「体のまわりの様子」(probe)を受け取って動く。
##   物理:重力、浮力(まわりの液体の量と密度)、水と空気の抵抗、固体・粉との接触、
##         上に積もった粉の重さ、風、吸い込み、爆発、マウスでつかんで投げる
##   体調:体温(まわりから熱が伝わる)、電気、乾き、元気
##   行動:水の中では傘をすぼめて泳ぎ、陸では水へ向かって跳ね、熱いものから逃げ、埋まるともがく
##   一生:おなかが空くとエサを探して食べる。赤ちゃんは食べて育ち、おとなは元気でおなかいっぱいだと赤ちゃんを産む。
##         気絶したまま熱い・冷たい・乾く・しびれる・おなかが空いている状態が続くと、おほしさまになる(死ぬ)

enum State { SWIM, LAND, FLEE, BURIED, SHOCKED, FROZEN, FAINT, GRABBED }

const G := 110.0           # 重力加速度(セル/秒²)
const MAX_SPEED := 150.0
const DIRS: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]

# 種のパラメーター
var density: float = 1.04         # 水よりほんの少し重い:泳がないとゆっくり沈む
var swim_power: float = 30.0
var half_size: Vector2 = Vector2(7.5, 5.5)

const ADULT_SIZE := Vector2(7.5, 5.5)
const BABY_SIZE := Vector2(4.5, 3.5)
const GROW_TIME := 45.0       # 赤ちゃんがおとなになるまで(よく食べているときの秒数)
const BREED_TIME := 35.0      # しあわせな状態がこれだけ続くと赤ちゃんを産む
const DOOM_TIME := 5.0        # 気絶したまま、つらい状態がこれだけ続くと死ぬ

## 一生(おなか・成長・赤ちゃん・死)を動かすか。牧場だけ true(タイトルとラボでは false)
var lifecycle: bool = false
var baby: bool = false
var grow: float = 0.0
var food: float = 0.7          # おなか(0..1)
var dead: bool = false
var wants_baby: bool = false   # CreatureWorld が見て赤ちゃんを産ませる
var just_grew: bool = false
var eaten: int = 0             # このフレームに食べたエサのセル数
var _breed_t: float = 0.0
var _doom: float = 0.0
var _food_target: Variant = null
var _food_search_t: float = 0.0
var _hungry_say_t: float = 0.0

var pos: Vector2
var vel: Vector2 = Vector2.ZERO
var temp: float = 20.0
var hp: float = 100.0
var hydration: float = 1.0
var submerged: float = 0.0
var state: int = State.SWIM
var age: float = 0.0
var pulse_t: float = 0.0
var jitter: Vector2 = Vector2.ZERO
var emote: String = ""
var emote_t: float = 0.0
var grabbed: bool = false
var grab_target: Vector2 = Vector2.ZERO
var grounded: bool = false
var load: int = 0

var _action_t: float = 0.0
var _shock_t: float = 0.0
var _buried_t: float = 0.0
var _faint_t: float = 0.0
var _blink_t: float = 2.0
var _water_target: Variant = null
var _search_t: float = 0.0
var _rng := RandomNumberGenerator.new()
var _hot_dir: Vector2 = Vector2.ZERO
var _contact_static: Array[int] = [0, 0, 0, 0]
var _contact_powder: Array[int] = [0, 0, 0, 0]


func _init(p: Vector2, is_baby: bool = false) -> void:
	pos = p
	set_baby(is_baby)
	_rng.randomize()
	age = _rng.randf() * 10.0
	_action_t = _rng.randf_range(0.3, 1.0)


func set_baby(b: bool) -> void:
	baby = b
	half_size = BABY_SIZE if b else ADULT_SIZE
	swim_power = 22.0 if b else 30.0


## しあわせ:水の中で、おなかが満ちていて、元気で、暑くも寒くもない(インクを生む)
func is_happy() -> bool:
	return not dead and state == State.SWIM and food > 0.3 and hp > 60.0 and temp > 5.0 and temp < 35.0


func tint() -> int:
	if _shock_t > 0.0 and int(age * 16.0) % 2 == 0:
		return CreatureArt.Tint.SHOCK
	if state == State.FROZEN:
		return CreatureArt.Tint.FROZEN
	if hp < 35.0 and temp > 45.0 or hp < 15.0:
		return CreatureArt.Tint.BURNT
	return CreatureArt.Tint.NORMAL


func face() -> String:
	match state:
		State.FAINT:
			return "faint"
		State.SHOCKED, State.FLEE:
			return "ouch"
		State.BURIED:
			return "ouch" if int(age * 3.0) % 2 == 0 else "normal"
		State.FROZEN:
			return "normal"
	if hydration < 0.4 or hp < 40.0 or food <= 0.05:
		return "sad"
	if eaten > 0 or (emote == "もぐもぐ" and emote_t > 0.0):
		return "happy"
	if _blink_t < 0.12:
		return "blink"
	if state == State.SWIM and submerged > 0.8 and fmod(age, 9.0) < 1.2:
		return "happy"
	return "normal"


func say(text: String, t: float = 1.2) -> void:
	emote = text
	emote_t = t
	said = text


## このフレームに言ったこと(CreatureWorld が emoted で知らせて空にする。効果音用)
var said: String = ""


## 爆発に巻き込まれた
func blast(center: Vector2, r: float, power: float) -> void:
	var reach := r * 2.0 + half_size.x
	var d := pos.distance_to(center)
	if d >= reach:
		return
	var k := 1.0 - d / reach
	var dir := (pos - center).normalized() if d > 0.1 else Vector2.UP
	vel += dir * power * k
	hp -= 25.0 * k
	say("!!", 1.0)


## gv: 重力の向き, wind: 外からの力(風・吸い込み)
func update(dt: float, pr: PackedInt32Array, gv: Vector2, ext: Vector2, world: Node) -> void:
	age += dt
	emote_t = maxf(emote_t - dt, 0.0)
	pulse_t = maxf(pulse_t - dt, 0.0)
	_blink_t -= dt
	if _blink_t < 0.0:
		_blink_t = _rng.randf_range(2.0, 5.0)
	_read_probe(pr, dt)
	_update_condition(dt)
	_update_life(dt)
	_decide(dt, gv, world)
	_physics(dt, gv, ext, pr)
	jitter = Vector2(_rng.randf_range(-1, 1), 0) if _shock_t > 0.0 else Vector2.ZERO


# ---------------- まわりの様子 ----------------

var _liquid_above: int = 0
var _hot_n: int = 0
var _cold_n: int = 0
var _charge_n: int = 0


func _read_probe(pr: PackedInt32Array, dt: float) -> void:
	if pr.size() < FallingSandSim.PROBE_FIELDS:
		return
	var n := pr[0]
	if n > 0:
		temp = float(pr[1]) / 64.0 / n - 1000.0
	_charge_n = pr[2]
	var bt := maxi(pr[3], 1)
	var liquid := 0
	for k in 4:
		_contact_static[k] = pr[4 + k]
		_contact_powder[k] = pr[8 + k]
		liquid += pr[12 + k]
	_liquid_above = pr[15]
	submerged = lerpf(submerged, clampf(liquid / float(bt) * 1.15, 0.0, 1.0), minf(dt * 8.0, 1.0))
	_hot_n = pr[17]
	if _hot_n > 0:
		_hot_dir = (pos - Vector2(pr[18], pr[19]) / _hot_n).normalized()
	_cold_n = pr[20]
	load = pr[21]
	eaten = pr[25]


func _liquid_density(pr: PackedInt32Array) -> float:
	var liquid := pr[12] + pr[13] + pr[14] + pr[15]
	return pr[16] / 10.0 / liquid if liquid > 0 else 1.0


# ---------------- 体調 ----------------

func _update_condition(dt: float) -> void:
	# 水の中にいると潤い、外にいると少しずつ乾く
	if submerged > 0.3:
		hydration = minf(hydration + dt * 0.5, 1.0)
	else:
		hydration = maxf(hydration - dt * 0.025, 0.0)
	# 熱い・冷たい
	if temp > 50.0:
		hp -= (temp - 50.0) * 0.25 * dt
	if state != State.FROZEN and state != State.FAINT and temp < -3.0:
		state = State.FROZEN
		say("❄", 1.5)
	if state == State.FROZEN:
		hp -= 2.5 * dt
	elif state == State.FROZEN and temp > 4.0:
		state = State.LAND
		say("ぷはっ", 1.2)
	# 電気
	if _charge_n > 0:
		if _shock_t <= 0.0:
			say("ビリビリ", 1.0)
		_shock_t = 0.7
		hp -= 6.0 * dt
	_shock_t = maxf(_shock_t - dt, 0.0)
	if hydration <= 0.0:
		hp -= 2.0 * dt
	if food <= 0.0 and lifecycle:
		hp -= 1.5 * dt
	# 水の中で落ち着いていると元気が戻る(おなかが空っぽだと戻らない)
	if submerged > 0.5 and temp < 40.0 and temp > 0.0 and (food > 0.05 or not lifecycle):
		hp = minf(hp + 3.0 * dt, 100.0)
	if hp <= 0.0 and state != State.FAINT:
		state = State.FAINT
		_faint_t = 6.0
		hp = 0.0
		say("きゅう…", 2.0)


# ---------------- 一生 ----------------

func _update_life(dt: float) -> void:
	just_grew = false
	if not lifecycle:
		food = 0.7
		return
	# おなか
	food = maxf(food - dt / (80.0 if baby else 100.0), 0.0)
	if eaten > 0 and state != State.FAINT:
		food = minf(food + eaten * 0.04, 1.0)
		if emote_t <= 0.2:
			say("もぐもぐ", 0.8)
	_hungry_say_t -= dt
	if food < 0.2 and _hungry_say_t <= 0.0 and state != State.FAINT:
		_hungry_say_t = 6.0
		say("おなかすいた", 1.5)
	# 成長
	if baby and food > 0.25 and state != State.FAINT:
		grow += dt / GROW_TIME
		if grow >= 1.0:
			set_baby(false)
			just_grew = true
			say("おとなになった!", 2.0)
	# 赤ちゃん
	if not baby and is_happy() and food > 0.6:
		_breed_t += dt
		if _breed_t >= BREED_TIME:
			_breed_t = 0.0
			wants_baby = true
			food -= 0.35
	# 気絶したまま、つらい状態が続くと死ぬ
	if state == State.FAINT:
		var harsh := temp > 50.0 or temp < -3.0 or (hydration <= 0.0 and submerged < 0.3) \
				or food <= 0.0 or _charge_n > 0 or load >= 6
		_doom = _doom + dt if harsh else maxf(_doom - dt * 0.5, 0.0)
		if _doom >= DOOM_TIME:
			dead = true
	else:
		_doom = 0.0


## いまの つらさ(0..1)。気絶中に表示する
func doom_ratio() -> float:
	return clampf(_doom / DOOM_TIME, 0.0, 1.0)


# ---------------- 行動 ----------------

func _decide(dt: float, gv: Vector2, world: Node) -> void:
	if grabbed:
		state = State.GRABBED
		return
	if state == State.GRABBED:
		state = State.LAND
	if state == State.FROZEN:
		return
	if state == State.FAINT:
		_faint_t -= dt
		if _faint_t <= 0.0 and temp < 45.0 and temp > 0.0 and (hydration > 0.1 or submerged > 0.3) and food > 0.0:
			hp = 35.0
			state = State.LAND
			say("…はっ", 1.2)
		return
	if _shock_t > 0.0:
		state = State.SHOCKED
		return

	var in_water := submerged > 0.35
	_buried_t = _buried_t + dt if load >= 6 else 0.0
	if load >= 6:
		state = State.BURIED
	elif _hot_n > 0 or temp > 42.0:
		state = State.FLEE
	elif in_water:
		state = State.SWIM
	else:
		state = State.LAND

	_action_t -= dt
	if _action_t > 0.0:
		return
	var up := -gv
	match state:
		State.BURIED:
			# もがくほど強くなる
			_action_t = 0.45
			vel += up * minf(30.0 + _buried_t * 12.0, 90.0) + Vector2(_rng.randf_range(-15, 15), 0)
			pulse_t = 0.3
			if emote_t <= 0.0:
				say("むぎゅ", 1.0)
		State.FLEE:
			_action_t = 0.5
			var away := _hot_dir if _hot_dir != Vector2.ZERO else up
			vel += (away + up * (0.0 if in_water else 0.6)).normalized() * swim_power * 1.3
			pulse_t = 0.35
			if emote_t <= 0.0:
				say("あちち", 1.0)
		State.SWIM:
			_action_t = _rng.randf_range(0.8, 1.6)
			var dir := Vector2.from_angle(_rng.randf() * TAU)
			# 水面に出そうなら下か横へ
			if _liquid_above == 0 and dir.dot(up) > 0.0:
				dir -= up * dir.dot(up) * 1.6
			# 沈みすぎないよう、少し上向きを好む
			dir += up * 0.35
			# おなかが空いていたらエサのほうへ
			if food < 0.65:
				_food_search_t -= _action_t
				if _food_search_t <= 0.0:
					_food_search_t = 1.5
					_food_target = world.nearest_food(pos)
				if _food_target != null:
					var tf: Vector2 = (_food_target as Vector2) - pos
					if tf.length() > 1.0:
						dir = tf.normalized() * 1.5 + dir * 0.4
						_action_t *= 0.7
			vel += dir.normalized() * swim_power * (1.0 if hydration > 0.3 else 0.6)
			pulse_t = 0.35
		State.LAND:
			_action_t = _rng.randf_range(1.0, 1.8)
			if not grounded:
				_action_t = 0.2
				return
			_search_t -= 1.0
			if _search_t <= 0.0 or _water_target == null:
				_search_t = 2.0
				_water_target = world.nearest_liquid(pos)
			var side := Vector2(-up.y, up.x)
			var s := _rng.randf_range(-1.0, 1.0)
			if _water_target != null:
				var to: Vector2 = (_water_target as Vector2) - pos
				s = signf(to.dot(side))
			vel += up * 34.0 + side * s * 26.0
			pulse_t = 0.35
			if hydration < 0.5 and emote_t <= 0.0:
				say("みず…", 1.2)


# ---------------- 物理 ----------------

func _physics(dt: float, gv: Vector2, ext: Vector2, pr: PackedInt32Array) -> void:
	var down_k := DIRS.find(gv)
	var rho := density * (0.92 if state == State.FROZEN else 1.0)
	var rho_l := _liquid_density(pr) if pr.size() >= FallingSandSim.PROBE_FIELDS else 1.0
	# 重力と浮力
	var buoy := submerged * rho_l / rho
	vel += gv * G * (1.0 - buoy) * dt
	# 風などは水の中ではあまり効かない
	vel += ext * (1.0 - submerged * 0.7) * dt
	# 上に積もった粉に押される
	vel += gv * minf(load, 40) * 1.5 * dt
	# 抵抗
	vel *= exp(-(0.4 + 3.5 * submerged) * dt)

	if grabbed:
		vel = (grab_target - pos) * 14.0

	# 接触:固体の面にはめり込まない。粉は下なら乗れる、横・上なら押しのけながら進む
	grounded = false
	for k in 4:
		var d := DIRS[k]
		var into := vel.dot(d)
		var st := _contact_static[k]
		var pw := _contact_powder[k]
		if k == down_k and st + pw >= 3:
			grounded = true
		if into <= 0.0:
			continue
		if st >= 2:
			vel -= d * into * (1.15 if not grabbed else 1.0)
		elif pw >= 2:
			if k == down_k:
				vel -= d * into
			else:
				# 粉の中は重いが、もがけば少しずつ進める(押しのけた粉は体の後ろへ回る)
				var rate := pw * (2.0 if state != State.BURIED else 0.8)
				vel -= d * into * minf(rate * dt, 0.9)
	if grounded and not grabbed:
		var tangent := vel - gv * vel.dot(gv)
		vel -= tangent * minf(dt * 5.0, 1.0)

	# 壁にめり込んでいたら押し戻す
	if pr.size() >= FallingSandSim.PROBE_FIELDS and pr[22] > 2:
		var bc := Vector2(pr[23], pr[24]) / pr[22]
		var out := (pos - bc).normalized()
		pos += out * minf(pr[22] * 0.06, 1.2)
		var into_wall := vel.dot(-out)
		if into_wall > 0.0:
			vel += out * into_wall

	vel = vel.limit_length(MAX_SPEED)
	pos += vel * dt
