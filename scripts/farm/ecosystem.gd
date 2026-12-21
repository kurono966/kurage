extends RefCounted
## 水そうの生態系:マリンスノーを まん中にした 食べものの めぐり。
##
##   くらげ(食べる・生きる)→ マリンスノー → 微生物が分解 → 栄養塩 → 植物プランクトン → 動物プランクトン → くらげ が食べる
##
## つぶ(マリンスノー・植物プランクトン・動物プランクトン)は GPU のセルとして動く(sand_sim.glsl):
##   - マリンスノー:水の中を ゆれながら沈み、水流に運ばれる。水にふれていると 確率で分解されて水にもどる(数を数えて ここへ届く)
##   - 植物プランクトン:となりの水に 確率で ふえる(日ざしで よく ふえる。数を数えて ここへ届く)。寿命で死ぬと マリンスノー
##   - 動物プランクトン:植物プランクトンを食べて ふえる(反応)。寿命で死ぬと マリンスノー。くらげ・カニが食べる
## 水そう全体の数(ここで持つ):
##   - 栄養塩 N(セル何個ぶんか):分解でふえ、植物プランクトンが ふえる時に へる
##   - 微生物の活発さ M(0〜1):マリンスノーが多いと ゆっくり ふえる(すぐには追いつかない)
##   - 酸素 O2(0〜1):水面から とけこみ、植物プランクトン・水草が出す。分解と くらげの息で へる
## これらから GPU の確率(分解・増殖・寿命)を 0.5 秒ごとに決めて書きこむ(FallingSandSim.set_material_value)。

const TICK := 0.5

# --- 栄養塩・植物プランクトン ---
const N_START := 1200.0         # はじめの栄養塩(水そうの中の 生きものの もとの量)
const N_HALF := 120.0           # 栄養塩が これだけあると 増える速さが半分(半飽和)
const GROW_MAX := 0.0022        # 植物プランクトンが となりの水に ふえる 1ステップの確率の上限(日かげ。日ざしで 2.3 倍)
const PHYTO_CAP_FRAC := 0.03    # 水のセル数に対する 植物プランクトンの上限のめやす(これに近いと 混んで ふえにくい)
const PHYTO_DEATH := 0.00012    # 植物プランクトンが 1ステップに死ぬ確率(水の中。平均 2 分半くらい)
# --- 動物プランクトン ---
const ZOO_DEATH := 0.00008      # 1ステップに死ぬ確率(平均 3 分半くらい。植物プランクトンを食べられないと へっていく)
const ZOO_HYPOXIA := 15.0       # 酸素不足の時 死ぬ確率が 最大で この倍
# --- 分解 ---
const DECOMP_BASE := 0.0006     # マリンスノーが 1ステップに分解される確率(微生物が いちばん活発・20℃・酸素たっぷり の時の ほぼ上限)
const SNOW_HALF := 250.0        # マリンスノーが これだけあると 微生物の活発さの目標が半分
const MICROBE_RATE := 0.03      # 微生物の活発さが 目標に近づく速さ(1 秒あたり)
const MICROBE_MIN := 0.05
# --- 酸素 ---
const O2_AERATION := 0.05       # 水面から とけこむ(1 秒あたり、足りない分に対して)。エアストーン 1 つで +50%
const O2_PER_DECOMP := 60.0     # 分解 1 セルで使う酸素(水 1 セルあたりの量 × 水のセル数 で割る)
const O2_PER_JELLY := 0.15      # くらげ 1 匹が 1 秒に使う酸素(同じ単位)
const O2_PHOTO := 0.02          # 植物プランクトン・水草 1 セルが 1 秒に出す酸素(同じ単位。日ざしがあると 3 倍)
const O2_LOW := 0.3             # これより少ないと 酸素不足
const WATER_PER_JELLY := 3000.0 # 水 これだけで くらげ 1 匹が くらしやすい(水そうの 目安の 数 = 水のセル数 ÷ これ)
# --- 救済(従来の 受け身の供給) ---
const RESCUE := true            # 生態系が くずれても、ときどき どこかから流れつく
const RESCUE_INTERVAL := 25.0
const PHYTO_LOW := 25           # 植物プランクトンが これより少ないと 流れつく
const ZOO_LOW := 12             # 動物プランクトンが これより少ないと(植物プランクトンが いれば)流れつく
const HISTORY_N := 90           # 2 秒ごと × 90 = 3 分ぶんの きろく
# --- 水の きれいさ(マリンスノー = よごれ。そうじ役の エビ・貝が 食べる)---
# マリンスノーは 死んだ プランクトンから どんどん でき、微生物が 1 分に 数百も 分解する(1 つぶ 40 秒ほどで きえる)。
# ふだんの 水そうは 水の 1.1〜1.5% くらいで「ふつう」(きもちに 効かない)。そうじ役 4 匹で 2〜3 割 へって
# 0.95% より 少なくなると「きれい」(0.75 以上)に なり、くらげの きもちが 上がる
const CLEAN_RATIO := 0.006      # 水のセル数に対する マリンスノーが これ以下なら きれい(1)
const DIRTY_RATIO := 0.020      # これ以上なら よごれている(0)
const SNOW_TO_NUTRIENT := 0.5   # そうじ役が 食べた マリンスノー 1 セルが 栄養塩に もどる量(ふんとして 出す)

var nutrient: float = N_START
var microbes: float = 0.2
var oxygen: float = 1.0
# GPU から届いた数(20 フレームごと)
var snow: int = 0
var phyto: int = 0
var zoo: int = 0
var food: int = 0
var water: int = 1
var plants: int = 0
# 流れ(この 1 秒ぶん → 1 分あたりに直して出す)
var decomp_rate: float = 0.0     # 分解(セル/秒)
var grow_rate: float = 0.0       # 植物プランクトンの増加(セル/秒)
var eaten_rate: float = 0.0      # くらげ・カニが食べた量(セル/秒)
var excrete_rate: float = 0.0    # くらげが出した マリンスノー(セル/秒)
var water_temp: float = 20.0
## 日の明るさ(0 夜 〜 1 昼。牧場が入れる)。植物プランクトンの ふえ方と 光合成の酸素が かわる(夜 0.5 倍 〜 昼 1.3 倍。1日の平均は ほぼ 1 倍)
var daylight: float = 1.0
# きろく(グラフ用):{ "snow": [...], "nutrient": [...], "phyto": [...], "zoo": [...], "oxygen": [...] }
var history: Dictionary = {}
## 酸素の 出入りの うちわけ(しんだん用。air:水面から とける / photo:植物が つくる / decomp:分解で つかう / jelly:くらげが つかう)
var budget: Dictionary = {}
## ときめきの ブレーキ(増えすぎの ブレーキ):くらげの ときめきが たまる 速さの 倍率(0..1。水そうの みんなに 同じ)。
## 水そうが きゅうくつ・酸素が すくない・エサが たりない と 小さくなり、赤ちゃんが できにくくなる
var love: float = 1.0
var love_parts: Dictionary = { "crowd": 1.0, "oxygen": 1.0, "food": 1.0 }

var _tick_t: float = 0.0
var _hist_t: float = 0.0
var _rescue_t: float = 8.0
var _dec_acc: int = 0
var _grow_acc: int = 0
var _eat_acc: int = 0
var _exc_acc: int = 0
var _flow_t: float = 0.0
var _ids := {}
## 煙のセルの数(火事)。多いと 水面から 酸素が とけにくい
var smoke: int = 0
const SMOKE_FULL := 1200.0      # 煙が これだけあると 水面からの酸素が いちばん へる
const SMOKE_BLOCK := 0.6        # いちばん へった時に へる割合


## 煙で 水面からの酸素が へる割合(1 = へらない)
func smoke_factor() -> float:
	return 1.0 - SMOKE_BLOCK * clampf(float(smoke) / SMOKE_FULL, 0.0, 1.0)


func _init() -> void:
	for k in ["marine_snow", "plankton", "daphnia", "food", "water", "brine", "plant", "smoke"]:
		_ids[k] = MaterialDB.id_of(k)
	reset()


func reset() -> void:
	nutrient = N_START
	microbes = 0.2
	oxygen = 1.0
	snow = 0
	phyto = 0
	zoo = 0
	_rescue_t = 3.0
	history = { "snow": [], "nutrient": [], "phyto": [], "zoo": [], "oxygen": [] }
	decomp_rate = 0.0
	grow_rate = 0.0
	eaten_rate = 0.0
	excrete_rate = 0.0


## GPU の数(sim.stats_updated)
func on_stats(counts: PackedInt32Array) -> void:
	if counts.size() <= _ids["marine_snow"]:
		return
	snow = counts[_ids["marine_snow"]]
	phyto = counts[_ids["plankton"]]
	zoo = counts[_ids["daphnia"]]
	food = counts[_ids["food"]]
	water = maxi(counts[_ids["water"]] + counts[_ids["brine"]], 1)
	plants = counts[_ids["plant"]]
	smoke = counts[_ids["smoke"]]


## GPU で このフレームに 分解された マリンスノー / ふえた 植物プランクトン(sim.eco_counted)
func on_counted(decomposed: int, grown: int) -> void:
	_dec_acc += decomposed
	_grow_acc += grown
	nutrient += decomposed
	nutrient = maxf(nutrient - grown, 0.0)


## 毎フレーム。creatures = くらげ、eaten_other = カニなどが このフレームに食べた数
func update(dt: float, sim: FallingSandSim, creatures: Array, air_stones: float, rng: RandomNumberGenerator,
		tank: Rect2) -> void:
	# くらげ:食べた数を数え、ためた分を マリンスノーとして出す
	for c in creatures:
		_eat_acc += c.eaten
		if c.snow_store >= 1.0 and c.submerged > 0.5 and not c.grabbed:
			var n := mini(int(c.snow_store), 3)
			c.snow_store -= n
			for k in n:
				var p: Vector2 = c.pos + Vector2(rng.randf_range(-c.half_size.x * 0.6, c.half_size.x * 0.6),
						c.half_size.y + rng.randf_range(1.0, 3.0))
				# 水を 上へ おしのけて 置く(上書きすると 食べた分だけ 水が へっていく)
				sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, p, p, 1.0, _ids["marine_snow"],
						FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_DISPLACE)
			_exc_acc += n
	_flow_t += dt
	if _flow_t >= 1.0:
		# 1 秒ごとに 流れの速さを なめらかに更新
		var k := 0.3
		decomp_rate = lerpf(decomp_rate, _dec_acc / _flow_t, k)
		grow_rate = lerpf(grow_rate, _grow_acc / _flow_t, k)
		eaten_rate = lerpf(eaten_rate, _eat_acc / _flow_t, k)
		excrete_rate = lerpf(excrete_rate, _exc_acc / _flow_t, k)
		_dec_acc = 0
		_grow_acc = 0
		_eat_acc = 0
		_exc_acc = 0
		_flow_t = 0.0
	# 水温:くらげの まわりの水(いなければ 気温)
	var t_sum := 0.0
	var t_n := 0
	for c in creatures:
		if c.submerged > 0.5:
			t_sum += c.temp
			t_n += 1
	water_temp = t_sum / t_n if t_n > 0 else sim.ambient_temp

	_tick_t -= dt
	if _tick_t <= 0.0:
		_tick(TICK - _tick_t, sim, creatures, air_stones)
		_tick_t = TICK
	_hist_t -= dt
	if _hist_t <= 0.0:
		_hist_t = 2.0
		_record()
	if RESCUE:
		_rescue(dt, sim, rng, tank)


func _tick(dt: float, sim: FallingSandSim, creatures: Array, air_stones: float) -> void:
	var w := float(water)
	var light := 0.5 + 0.8 * daylight
	var sun := (3.0 if sim.sun_power > 0.0 else 1.0) * light
	# 微生物:マリンスノーが多いほど 活発になる(ゆっくり)。暖かいと少し速く
	var target := maxf(float(snow) / (snow + SNOW_HALF), MICROBE_MIN)
	microbes = clampf(microbes + (target - microbes) * MICROBE_RATE * temp_factor() * dt, MICROBE_MIN, 1.0)
	# 酸素
	var supply := O2_AERATION * smoke_factor() * (1.0 + 0.5 * air_stones) * (1.0 - oxygen) \
			+ O2_PHOTO * sun * (phyto + plants * 0.3) / w
	var demand := (O2_PER_DECOMP * decomp_rate + O2_PER_JELLY * creatures.size()) / w
	oxygen = clampf(oxygen + (supply - demand) * dt, 0.0, 1.0)
	# しんだん用:酸素の 出入りの うちわけ(1 秒あたり)
	budget = { "air": O2_AERATION * smoke_factor() * (1.0 + 0.5 * air_stones) * (1.0 - oxygen),
		"photo": O2_PHOTO * sun * (phyto + plants * 0.3) / w,
		"decomp": O2_PER_DECOMP * decomp_rate / w, "jelly": O2_PER_JELLY * creatures.size() / w }
	# GPU の確率
	var dec := DECOMP_BASE * (0.15 + microbes) * temp_factor() * oxygen / (oxygen + 0.15) * 1.15
	sim.set_material_value(_ids["marine_snow"], MaterialDB.F_LO, 2, dec)
	var n := nutrient / (nutrient + N_HALF) if nutrient >= 1.0 else 0.0
	var crowd := clampf(1.0 - phyto / (PHYTO_CAP_FRAC * w), 0.0, 1.0)
	sim.set_material_value(_ids["plankton"], MaterialDB.F_LO, 2, GROW_MAX * n * crowd * phyto_temp_factor() * light)
	sim.set_material_value(_ids["plankton"], MaterialDB.F_LIFE, 0, PHYTO_DEATH)
	sim.set_material_value(_ids["daphnia"], MaterialDB.F_LIFE, 0, ZOO_DEATH * (1.0 + ZOO_HYPOXIA * hypoxia()))
	# 水草のそばからも 植物プランクトンが湧く(栄養塩があって 混んでいない時だけ)
	sim.world_flags = FallingSandSim.WORLD_PLANT_PLANKTON if nutrient >= 5.0 and crowd > 0.2 else 0
	var clean := cleanliness()
	_love_n = creatures.size()
	_update_love(creatures)
	var why := love_why_text()
	for c in creatures:
		c.env_oxygen = oxygen
		c.env_clean = clean
		c.love_brake = love
		c.love_why = why


## 水そうの 目安の 数(この水の 量で くらしやすい くらげの 数)
func room() -> int:
	return maxi(3, roundi(water / WATER_PER_JELLY))


## ときめきの ブレーキを きめる。
## きゅうくつ:目安の 半分までは そのまま、目安で 2 割、目安の 1.1 倍で とまる / 酸素:50% から だんだん、20% 以下で とまる /
## エサ:おとなの おなかの 平均が 0.5 より すくないと ゆっくり(2 割 まで)
func _update_love(creatures: Array) -> void:
	var r := creatures.size() / float(room())
	var m_c := clampf(1.0 - (r - 0.5) / 0.6, 0.0, 1.0)
	var m_o := clampf((oxygen - 0.2) / 0.3, 0.0, 1.0)
	var fs := 0.0
	var k := 0
	for c in creatures:
		if c.lifecycle and not c.baby and not c.polyp:
			fs += c.food
			k += 1
	var m_f := clampf((fs / k - 0.2) / 0.3, 0.2, 1.0) if k > 0 else 1.0
	love_parts = { "crowd": m_c, "oxygen": m_o, "food": m_f }
	love = m_c * m_o * m_f


## ときめきを おそくしている わけ(きいている 順)[[キー, 文], ...]。ブレーキが ほとんど なければ 空
func love_why(n: int) -> Array:
	var out := []
	for k in ["crowd", "oxygen", "food"]:
		var m: float = love_parts[k]
		if m < 0.9:
			out.append([k, m])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var res := []
	for e in out:
		match e[0]:
			"crowd":
				res.append(["crowd", "水そうが きゅうくつ(%d匹 / 目安 %d匹)" % [n, room()]])
			"oxygen":
				res.append(["oxygen", "水の 酸素が すくない"])
			"food":
				res.append(["food", "エサが たりない"])
	return res


func love_why_text() -> String:
	var parts := []
	for e in love_why(_love_n):
		parts.append(e[1])
	return "・".join(parts)


var _love_n: int = 0


## 0(たっぷり)〜1(とても足りない)
func hypoxia() -> float:
	return clampf((O2_LOW - oxygen) / O2_LOW, 0.0, 1.0)


## 分解・微生物の 水温による速さ(20℃ で 1、10℃ 上がるごとに 2 倍)
func temp_factor() -> float:
	return clampf(pow(2.0, (water_temp - 20.0) / 10.0), 0.25, 2.5)


## 植物プランクトンの 水温による ふえやすさ(15〜28℃ が ちょうどいい)
func phyto_temp_factor() -> float:
	if water_temp < 15.0:
		return clampf(0.3 + (water_temp - 5.0) / 10.0 * 0.7, 0.3, 1.0)
	if water_temp > 28.0:
		return clampf(1.0 - (water_temp - 28.0) / 10.0, 0.2, 1.0)
	return 1.0


func _record() -> void:
	var vals := { "snow": snow, "nutrient": nutrient, "phyto": phyto, "zoo": zoo, "oxygen": oxygen }
	for k in vals:
		var a: Array = history[k]
		a.append(float(vals[k]))
		if a.size() > HISTORY_N:
			a.pop_front()


## きろくの さいごの値と、少し前(30 秒前)の値の差(増えている > 0)
func trend(key: String) -> float:
	var a: Array = history.get(key, [])
	if a.size() < 2:
		return 0.0
	var back := mini(15, a.size() - 1)
	return float(a[a.size() - 1]) - float(a[a.size() - 1 - back])


## 水の きれいさ 0(よごれている)〜 1(きれい)。マリンスノーの 多さ(水のセル数に対する割合)で 決まる
## そうじ役の 数と きょう 食べた よごれ(KurageFarm が 毎フレーム 入れる。パネルに 出す)
var cleaner_count: int = 0
var cleaned_today: int = 0


## 水の きれいさの 名前(0.75 以上 きれい / 0.4 未満 よごれている。creature.gd の きもちと 同じ)
func cleanliness_name() -> String:
	var c := cleanliness()
	return "きれい" if c >= 0.75 else ("よごれている" if c < 0.4 else "ふつう")


func cleanliness() -> float:
	var r := float(snow) / float(maxi(water, 1))
	return clampf(1.0 - (r - CLEAN_RATIO) / (DIRTY_RATIO - CLEAN_RATIO), 0.0, 1.0)


## そうじ役が マリンスノーを 食べた(半分ほどは ふんとして 栄養塩に もどる)
func on_cleaned(n: int) -> void:
	if n > 0:
		nutrient += n * SNOW_TO_NUTRIENT


## 生態系の ようす(UI に出す。いちばん大事なものから)
func warnings() -> PackedStringArray:
	var out := PackedStringArray()
	if cleanliness() < 0.25:
		out.append("水が よごれている(エビ・貝が そうじしてくれる)")
	if oxygen < O2_LOW:
		out.append("酸素が足りない(分解が多すぎる)" if smoke_factor() > 0.8 else "酸素が足りない(煙で 水面から とけにくい)")
	if smoke_factor() < 0.8:
		out.append("煙が水面をおおっている(酸素が とけにくい)")
	if snow > 600 and decomp_rate * 60.0 < excrete_rate * 60.0 + 30.0 and microbes > 0.6:
		out.append("マリンスノーの分解が追いつかない")
	if phyto > PHYTO_CAP_FRAC * water * 0.85:
		out.append("植物プランクトンが増えすぎて 水がにごっている")
	if nutrient < 20.0 and phyto < 80:
		out.append("栄養塩が足りない")
	if zoo < ZOO_LOW * 2 and eaten_rate > 0.2:
		out.append("動物プランクトンが足りない(食べられすぎ)")
	return out


## 生態系が くずれても ときどき 流れつく(植物プランクトン・動物プランクトンの 小さな群れ)
func _rescue(dt: float, sim: FallingSandSim, rng: RandomNumberGenerator, tank: Rect2) -> void:
	_rescue_t -= dt
	if _rescue_t > 0.0:
		return
	_rescue_t = RESCUE_INTERVAL * rng.randf_range(0.7, 1.3)
	if tank.size.y < 12.0:
		return
	var p := Vector2(rng.randf_range(tank.position.x + 12, tank.end.x - 12), rng.randf_range(tank.position.y + 6, tank.end.y - 10))
	if phyto < PHYTO_LOW:
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, 4.0, _ids["plankton"], 0)
	elif zoo < ZOO_LOW:
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, 2.5, _ids["daphnia"], 0)
