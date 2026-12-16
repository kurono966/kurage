extends RefCounted
## かみなり発電:発電機(避雷針つき)と蓄電池。
## - 発電機:銅色の箱の上に 金属の避雷針が立った ひとそろい。避雷針(またはそれに金属でつながった所)に かみなりが落ちると、
##   電気を 蓄電池へ ためる(避雷針や発電機が 水にふれていると 電気が水へもれて 発電できない)。
## - 蓄電池:電気(⚡)を ためておく箱。発電機の まわり LINK_RANGE セル以内(本体の まん中どうし)にある蓄電池だけが 受け取る。クリックすると コマンドで ⚡ を インクに変えられる。
## - ヒーター:近く(LINK_RANGE)の蓄電池の ⚡ を使って まわりの水を温める。オン・オフ、強さ(弱・中・強)、設定水温(まわりの水が
##   この温度に なったら 休む=電気を使わない)を 装置のパネル(中クリック)で 変えられる。
## - 水流ポンプ:近くの蓄電池の ⚡ を使って、えらんだ向き(→ ← ↑ ↓・首ふり)へ 水を 押し出し、水流を つくる。
##   くらげ・ボール・マリンスノー・泡は 流れに 運ばれる。強さ(弱・中・強)と 向きは 装置のパネル(中クリック)で 変えられる。
## - 中継地点:細い柱。まわり RELAY_RANGE セルの 装置(ほかの中継地点も)と つながり、電気の あみを 広げる。
##   中継地点で つながった 装置どうしは 遠くても 同じあみ:発電機は あみの中の 蓄電池に ためて、ヒーターは あみの中の 蓄電池から 使う。
## つながり方:蓄電池と 発電機・ヒーターは LINK_RANGE 以内なら じかに つながる。中継地点は 何とでも RELAY_RANGE 以内なら つながる
##   (蓄電池どうし・発電機どうしは じかには つながらない)。
## どれも 置いた後は ふつうの物質(セル)なので、こわれたり 消したりすると 使えなくなる(粗い地図で見張る)。

const GEN_COST := 500.0
const BAT_COST := 100.0
const HEAT_COST := 200.0
const RELAY_COST := 50.0
const SUN_COST := 300.0
const PUMP_COST := 150.0
const PUMP_SIZE := Vector2(8, 6)
## エアポンプの強さ [名前, 使う ⚡/秒, 水面からの酸素の とけこみを ふやす量(エアストーン 1 つ = 0.5)]
const PUMP_LEVELS := [["弱", 0.15, 1.0], ["強", 0.4, 2.5]]
const PUMP_REST := 0.9
## 水流ポンプ。[名前, 使う ⚡/秒, 押し出す 水の速さ(セル/秒)]
const FLOW_COST := 180.0
const FLOW_SIZE := Vector2(10, 6)
const FLOW_LEVELS := [["弱", 0.2, 16.0], ["中", 0.5, 30.0], ["強", 1.0, 48.0]]
## 向き [名前, 向き](水そうの中の 字には 矢じるしが ないので ことばで)。首ふりは 左右へ ゆっくり 向きを かえる(FLOW_SWING 秒で ひとまわり)
const FLOW_DIRS := [["右へ", Vector2(1, 0)], ["左へ", Vector2(-1, 0)], ["上へ", Vector2(0, -1)], ["下へ", Vector2(0, 1)], ["首ふり", Vector2.ZERO]]
const FLOW_SWING := 16.0
const FLOW_LEN := 56.0          # 出口から これだけ(セル)先まで 押す
const FLOW_R := 6.0             # 流れの 太さ(半径)
## 自動エサやり器(電気は使わない。1 回ごとに インクを使う)。[名前, 間かく(秒)]
const FEED_COST := 200.0
const FEED_SIZE := Vector2(10, 7)
const FEED_LEVELS := [["短い", 8.0], ["ふつう", 15.0], ["長い", 30.0]]
const FEED_INK := 18.0          # 1 回に 使う インク
const FEED_DOTS := 6            # 1 回に まく エサの つぶの かたまり
const FEED_SPREAD := 28.0       # まく はば(左右 それぞれ)
const FEED_FULL := 0.8          # くらげの おなかの へいきんが これ以上なら まかない(食べのこしは マリンスノーになる)          # 酸素が これより多いと 休む(電気を使わない)
const SUN_SIZE := Vector2(16, 3)
const SUN_RATE := 0.8           # 日なた・晴れの時に ためる ⚡/秒
const SUN_TICK := 0.5
## 天気ごとの 日ざし(farm が 出来事の名前で きめる)
const SUN_WEATHER := { "rain": [0.2, "大雨"], "thunder": [0.25, "かみなり雲"], "sand": [0.35, "砂あらし"],
	"wildfire": [0.5, "けむり"], "volcano": [0.4, "噴火の灰"], "bomb": [0.5, "くもり"], "heat": [1.5, "強い日ざし"] }
## 中継地点が つながる 距離(セル。本体の まん中どうし)
const RELAY_RANGE := 80.0
const RELAY_SIZE := Vector2(4, 18)
## ヒーターの強さ:名前・使う ⚡/秒・0.1 秒ごとに まわりを 温める ℃
const HEAT_LEVELS := [["弱", 0.5, 3], ["中", 1.0, 6], ["強", 2.0, 12]]
const HEAT_TICK := 0.1
const HEAT_SIZE := Vector2(12, 5)
const HEAT_REACH := 5.0          # 本体の まわり これだけ(セル)を 温める
const TARGET_MIN := 10.0
const TARGET_MAX := 40.0
const TARGET_STEP := 1.0
## ヒーターの表面は 設定水温 + これ(℃)より 熱くならない(やけど・沸とうしないように)
const SURFACE_OVER := 30.0
const BAT_CAP := 500.0          # 蓄電池 1 つに ためられる ⚡
const STRIKE_CHARGE := 120.0    # かみなり 1 回の ⚡
## 発電機から 電気が届く 距離(セル。本体の まん中どうし)。これより遠い蓄電池には ためられない
const LINK_RANGE := 60.0
const INK_PER_CHARGE := 1.0     # ⚡ 1 → インク
## 形(セル)。発電機の本体と 避雷針、蓄電池の本体。置く位置 = 本体の下はしの まん中
const GEN_SIZE := Vector2(12, 8)
const ROD_W := 2.0
const ROD_H := 34.0
const BAT_SIZE := Vector2(8, 12)
## 置いてから この秒数は 見張らない(粗い地図に 反映されるまで)
const GRACE := 1.0
## 本体のブロックの これより少ない割合しか 残っていなければ こわれた
const BROKEN_FRAC := 0.4

## {kind: "gen"/"bat"/"heat"/"relay"/"sun", pos: Vector2(下はしの まん中), charge: float, t: 置いてからの秒数, glow: 光る残り秒,
##  発電機:strikes(発電した回数)、ヒーター:on, level(0..2), target(℃), state("off"/"nopower"/"rest"/"heat"), water_t(℃), _tick}
var devices: Array[Dictionary] = []
## 電気クラゲから 蓄電池への 線(絵に使う。[くらげの位置, 蓄電池の まん中] の並び。毎フレーム 作りなおす)
var jelly_links: Array = []
var _check_t: float = 0.0


func reset() -> void:
	devices.clear()


static func is_device(name: String) -> bool:
	return name == "generator" or name == "battery" or name == "heater" or name == "relay" or name == "solar" or name == "air_pump" or name == "feeder" or name == "flow_pump"


static func cost_of(name: String) -> float:
	match name:
		"generator": return GEN_COST
		"heater": return HEAT_COST
		"relay": return RELAY_COST
		"solar": return SUN_COST
		"air_pump": return PUMP_COST
		"feeder": return FEED_COST
		"flow_pump": return FLOW_COST
	return BAT_COST


static func kind_of(name: String) -> String:
	match name:
		"generator": return "gen"
		"heater": return "heat"
		"relay": return "relay"
		"solar": return "sun"
		"air_pump": return "pump"
		"feeder": return "feed"
		"flow_pump": return "flow"
	return "bat"


static func size_of(kind: String) -> Vector2:
	match kind:
		"gen": return GEN_SIZE
		"heat": return HEAT_SIZE
		"relay": return RELAY_SIZE
		"sun": return SUN_SIZE
		"pump": return PUMP_SIZE
		"feed": return FEED_SIZE
		"flow": return FLOW_SIZE
	return BAT_SIZE


static func label_of(kind: String) -> String:
	match kind:
		"gen": return "発電機"
		"heat": return "ヒーター"
		"relay": return "中継地点"
		"sun": return "ソーラーパネル"
		"pump": return "エアポンプ"
		"feed": return "自動エサやり器"
		"flow": return "水流ポンプ"
	return "蓄電池"


static func body_rect(d: Dictionary) -> Rect2:
	var s: Vector2 = size_of(d["kind"])
	var p: Vector2 = d["pos"]
	return Rect2(Vector2(p.x - s.x / 2.0, p.y - s.y), s)


static func rod_rect(d: Dictionary) -> Rect2:
	var b := body_rect(d)
	return Rect2(Vector2(b.get_center().x - ROD_W / 2.0, b.position.y - ROD_H), Vector2(ROD_W, ROD_H))


## 置く。cell = マウスの位置(本体の まん中)。まわりの物は どかして(こわれない壁は残す)置く
func place(sim: FallingSandSim, name: String, cell: Vector2) -> Dictionary:
	var kind := kind_of(name)
	var s: Vector2 = size_of(kind)
	var d := { "kind": kind, "pos": (cell + Vector2(0, s.y / 2.0)).floor(), "charge": 0.0, "t": 0.0, "glow": 0.0,
		"strikes": 0, "on": true, "level": 0 if kind == "pump" else 1, "target": 26.0, "_drop": 3.0, "drops": 0, "state": "off", "water_t": NAN, "_tick": 0.0, "dir": 0 }
	var rects: Array[Rect2] = [body_rect(d)]
	if kind == "gen":
		rects.append(rod_rect(d))
	var keep := FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_KEEP_WALLS
	for r in rects:
		sim.stamp(FallingSandSim.BRUSH_ERASE, FallingSandSim.SHAPE_RECT, r.position, r.end - Vector2.ONE, 1.0, 0, keep)
	var body_mat := MaterialDB.id_of(name)
	var rb: Rect2 = rects[0]
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, rb.position, rb.end - Vector2.ONE, 1.0, body_mat, FallingSandSim.STAMP_SOLID)
	if kind == "gen":
		var rr: Rect2 = rects[1]
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, rr.position, rr.end - Vector2.ONE, 1.0,
				MaterialDB.id_of("metal"), FallingSandSim.STAMP_SOLID)
	devices.append(d)
	return d


func count(kind: String) -> int:
	var n := 0
	for d in devices:
		if d["kind"] == kind:
			n += 1
	return n


func total_charge() -> float:
	var t := 0.0
	for d in devices:
		if d["kind"] == "bat":
			t += d["charge"]
	return t


func total_capacity() -> float:
	return BAT_CAP * count("bat")


## マウスの下の蓄電池(なければ {})
func battery_at(cell: Vector2) -> Dictionary:
	var d := device_at(cell)
	return d if not d.is_empty() and d["kind"] == "bat" else {}


## マウスの下の装置(発電機は 避雷針も ふくむ。なければ {})
func device_at(cell: Vector2) -> Dictionary:
	for d in devices:
		if body_rect(d).grow(1.0).has_point(cell):
			return d
		if d["kind"] == "gen" and rod_rect(d).grow(1.0).has_point(cell):
			return d
	return {}


## 毎フレーム:こわれていないか 粗い地図で見張る。こわれた物の一覧を返す
func update(dt: float, occ: OccMap) -> Array[Dictionary]:
	var broken: Array[Dictionary] = []
	for d in devices:
		d["t"] += dt
		d["glow"] = maxf(d["glow"] - dt, 0.0)
	_check_t -= dt
	if _check_t > 0.0 or occ == null:
		return broken
	_check_t = 0.5
	for d in devices.duplicate():
		if d["t"] < GRACE:
			continue
		if _intact_frac(occ, body_rect(d)) < BROKEN_FRAC:
			devices.erase(d)
			broken.append(d)
	return broken


## 本体の中の(4 セル単位の)ブロックのうち、金属(電気を通す固体)が入っている割合
static func _intact_frac(occ: OccMap, r: Rect2) -> float:
	var a := occ.block_of(r.position)
	var b := occ.block_of(r.end - Vector2.ONE)
	var n := 0
	var ok := 0
	for by in range(a.y, b.y + 1):
		for bx in range(a.x, b.x + 1):
			n += 1
			if OccMap.metal(occ.raw(Vector2i(bx, by))):
				ok += 1
	return float(ok) / float(maxi(n, 1))


## かみなりが 金属のあみ(seen:4 セル単位のブロック)に落ちた。発電機の本体が そのあみの中にあれば 発電する。
## 返り値:{ "gen": 発電機(なければ {}), "stored": 蓄電池に入った ⚡, "lost": 入りきらなかった ⚡ }
func on_strike(seen: Dictionary) -> Dictionary:
	var gen: Dictionary = {}
	for d in devices:
		if d["kind"] != "gen":
			continue
		var r := body_rect(d)
		var a := Vector2i(floori(r.position.x / OccMap.B), floori(r.position.y / OccMap.B))
		var b := Vector2i(floori((r.end.x - 1.0) / OccMap.B), floori((r.end.y - 1.0) / OccMap.B))
		for by in range(a.y, b.y + 1):
			for bx in range(a.x, b.x + 1):
				if seen.has(Vector2i(bx, by)):
					gen = d
					break
			if not gen.is_empty():
				break
		if not gen.is_empty():
			break
	if gen.is_empty():
		return { "gen": {}, "stored": 0.0, "lost": 0.0 }
	gen["glow"] = 1.2
	gen["strikes"] = int(gen.get("strikes", 0)) + 1
	for d in network(gen):
		if d["kind"] == "relay":
			d["glow"] = 1.2
	var left := STRIKE_CHARGE
	# 空きの多い蓄電池から 順に ためる
	var bats: Array = batteries_near(gen)
	bats.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["charge"] < y["charge"])
	for d in bats:
		var room: float = BAT_CAP - d["charge"]
		var put := minf(room, left)
		if put > 0.0:
			d["charge"] += put
			d["glow"] = 1.2
			left -= put
	return { "gen": gen, "stored": STRIKE_CHARGE - left, "lost": left }


## 2 つの装置が じかに つながるか
static func linked(a: Dictionary, b: Dictionary) -> bool:
	var ka: String = a["kind"]
	var kb: String = b["kind"]
	# エサやり器は 電気を使わない(つながらない)
	if ka == "feed" or kb == "feed":
		return false
	var dist := body_rect(a).get_center().distance_to(body_rect(b).get_center())
	if ka == "relay" or kb == "relay":
		return dist <= RELAY_RANGE
	if (ka == "bat") != (kb == "bat"):
		return dist <= LINK_RANGE
	return false


## dev と 同じ 電気の あみに ある 装置(dev も ふくむ。中継地点を たどる)
func network(dev: Dictionary) -> Array:
	if dev.is_empty():
		return []
	var seen: Array = [dev]
	var i := 0
	while i < seen.size():
		var a: Dictionary = seen[i]
		i += 1
		# 中継地点でない 装置からは じかの相手まで(蓄電池 → 発電機 → 別の蓄電池、のようには たどらない)
		if a["kind"] != "relay" and a != dev:
			continue
		for b in devices:
			if not seen.has(b) and linked(a, b):
				seen.append(b)
	return seen


## 装置 dev(発電機・ヒーター)と 電気を やりとりできる 蓄電池(じかに、または 中継地点を とおって)
func batteries_near(dev: Dictionary) -> Array:
	return network(dev).filter(func(d: Dictionary) -> bool: return d["kind"] == "bat" and d != dev)


## 蓄電池 bat に 電気を届けられる 発電機の数
func gens_near(bat: Dictionary) -> int:
	return network(bat).filter(func(d: Dictionary) -> bool: return d["kind"] == "gen").size()


## あみの中の 装置の数(種類ごと)
func net_counts(dev: Dictionary) -> Dictionary:
	var out := { "gen": 0, "bat": 0, "heat": 0, "relay": 0, "sun": 0, "pump": 0, "flow": 0 }
	for d in network(dev):
		if d != dev:
			out[d["kind"]] += 1
	return out


## ヒーターが 使える ⚡(近くの蓄電池の合計)
func charge_near(dev: Dictionary) -> float:
	var t := 0.0
	for b in batteries_near(dev):
		t += b["charge"]
	return t


## 近くの蓄電池から ⚡ を amount 使う(多い蓄電池から)。足りなければ 使わずに false
func _draw_charge(dev: Dictionary, amount: float) -> bool:
	var bats := batteries_near(dev)
	var have := 0.0
	for b in bats:
		have += b["charge"]
	if have < amount:
		return false
	bats.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["charge"] > y["charge"])
	var left := amount
	for b in bats:
		var take := minf(b["charge"], left)
		b["charge"] -= take
		left -= take
		if left <= 0.0:
			break
	return true


## 電気クラゲ:いちばん近い蓄電池(Creature.ELEC_RANGE セル以内)に ⚡ を ためる。元気・おなかが 少ないと 出ない
func update_jellies(dt: float, jellies: Array) -> float:
	jelly_links.clear()
	var total := 0.0
	for c in jellies:
		if c.elem != 1 or c.dead or c.hp < 30.0 or c.food < 0.15 or c.state == Creature.State.FAINT:
			continue
		var best: Dictionary = {}
		var bd := Creature.ELEC_RANGE
		for d in devices:
			if d["kind"] != "bat":
				continue
			var dist: float = body_rect(d).get_center().distance_to(c.pos)
			if dist <= bd:
				bd = dist
				best = d
		if best.is_empty():
			continue
		var add := Creature.ELEC_CHARGE * dt * (0.3 if c.baby else 1.0)
		var put := minf(add, BAT_CAP - float(best["charge"]))
		jelly_links.append([c.pos, body_rect(best).get_center(), put > 0.0])
		if put > 0.0:
			best["charge"] += put
			total += put
	return total


## ソーラーパネル(毎フレーム)。上が ひらけているほど・天気が よいほど ⚡ を つながった蓄電池に ためる。
## weather:[日ざしの倍率, 理由]。返り値:この フレームに ためた ⚡
func update_solar(dt: float, occ: OccMap, weather: Array) -> float:
	var total := 0.0
	for d in devices:
		if d["kind"] != "sun":
			continue
		d["_tick"] = float(d.get("_tick", 0.0)) - dt
		if d["_tick"] <= 0.0 and occ != null:
			d["_tick"] = SUN_TICK
			d["light"] = sky_light(occ, body_rect(d))
		var light: float = d.get("light", 1.0)
		var rate := SUN_RATE * light * float(weather[0])
		d["rate"] = rate
		d["weather"] = weather[1]
		var bats: Array = batteries_near(d)
		if rate <= 0.0 or bats.is_empty():
			d["state"] = "dark" if rate <= 0.0 else "nobat"
			continue
		# 空きの多い蓄電池から ためる
		bats.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["charge"] < y["charge"])
		var b: Dictionary = bats[0]
		var put := minf(rate * dt, BAT_CAP - float(b["charge"]))
		if put <= 0.0:
			d["state"] = "full"
			continue
		b["charge"] += put
		d["made"] = float(d.get("made", 0.0)) + put
		d["state"] = "sun"
		total += put
	return total


## 本体の 上の 空が どれだけ ひらけているか(0..1)。4 セルごとの 列を 見上げて、固体(こわれない壁も)・粉が つまった ブロックが あれば その列は 日かげ。
## 水の 中は 深いほど 暗い(4 セルごとに 2.5% へる。水そうの底で 2 割くらい)
static func sky_light(occ: OccMap, r: Rect2) -> float:
	var a := occ.block_of(r.position)
	var b := occ.block_of(r.end - Vector2.ONE)
	var sum := 0.0
	var n := 0
	for bx in range(a.x, b.x + 1):
		n += 1
		var l := 1.0
		for by in range(a.y - 1, -1, -1):
			var v := occ.raw(Vector2i(bx, by))
			if OccMap.solid(v) + OccMap.hard(v) + OccMap.powder(v) >= 5:
				l = 0.0
				break
			if OccMap.liquid(v) >= 8:
				l *= 0.975
		# 本体の ブロック にも 水が あれば 少し 暗い
		if OccMap.liquid(occ.raw(Vector2i(bx, a.y))) >= 8:
			l *= 0.8
		sum += l
	return sum / float(maxi(n, 1))


static func sun_state_text(d: Dictionary) -> String:
	match d.get("state", ""):
		"sun": return "発電中"
		"full": return "蓄電池が いっぱい"
		"nobat": return "蓄電池に つながっていない"
		"dark": return "日かげ"
	return "--"


## ヒーターを動かす(毎フレーム)。まわりの水温を見て、設定水温より低ければ ⚡ を使って 温める
func update_heaters(dt: float, sim: FallingSandSim, field: CurrentField) -> void:
	for d in devices:
		if d["kind"] != "heat":
			continue
		var r := body_rect(d)
		if field != null:
			# まわりの水温:本体の上と横の 水のマスの へいきん(本体や砂の マスは 水ではないので とばす)
			var sum := 0.0
			var n := 0
			var c := r.get_center()
			for dy in [-20.0, -12.0, -4.0]:
				for dx in [-20.0, -10.0, 0.0, 10.0, 20.0]:
					var v: float = field.temp_at(c + Vector2(dx, dy))
					if not is_nan(v):
						sum += v
						n += 1
			d["water_t"] = sum / n if n > 0 else NAN
		if not d["on"]:
			d["state"] = "off"
			continue
		var wt: float = d["water_t"]
		if not is_nan(wt) and wt >= d["target"]:
			d["state"] = "rest"
			continue
		var lv: Array = HEAT_LEVELS[d["level"]]
		if not _draw_charge(d, float(lv[1]) * dt):
			d["state"] = "nopower"
			continue
		d["state"] = "heat"
		d["_tick"] += dt
		while d["_tick"] >= HEAT_TICK:
			d["_tick"] -= HEAT_TICK
			var hr := r.grow(HEAT_REACH)
			sim.stamp(FallingSandSim.BRUSH_HEAT, FallingSandSim.SHAPE_RECT, hr.position, hr.end - Vector2.ONE,
					minf(float(d["target"]) + SURFACE_OVER, 70.0), int(lv[2]), 0)


## エアポンプ(毎フレーム)。水の中で オンなら ⚡ を使って 泡を出し、水面から 酸素が とけこみやすくなる。
## oxygen:いまの酸素(0..1)。返り値:酸素の とけこみを ふやす量の合計(エアストーンの数と同じ はかり)
func update_pumps(dt: float, occ: OccMap, oxygen: float) -> float:
	var total := 0.0
	for d in devices:
		if d["kind"] != "pump":
			continue
		var lv: Array = PUMP_LEVELS[clampi(int(d.get("level", 0)), 0, PUMP_LEVELS.size() - 1)]
		_check_wet(d, dt, occ)
		if not d.get("on", true):
			d["state"] = "off"
		elif not d.get("wet", false):
			d["state"] = "dry"
		elif oxygen >= PUMP_REST:
			d["state"] = "rest"
		elif not _draw_charge(d, float(lv[1]) * dt):
			d["state"] = "nopower"
		else:
			d["state"] = "pump"
			total += float(lv[2])
	return total


## 本体の 上と 横の ブロック(4 セルずつ)の どこかに 水が たっぷり あれば 水の中(0.5 秒ごとに 見なおす)
static func _check_wet(d: Dictionary, dt: float, occ: OccMap) -> void:
	d["_tick"] = float(d.get("_tick", 0.0)) - dt
	if d["_tick"] > 0.0 or occ == null:
		return
	d["_tick"] = 0.5
	var r := body_rect(d)
	var a := occ.block_of(r.position)
	var e := occ.block_of(r.end - Vector2.ONE)
	var wet := false
	for by in range(a.y - 3, e.y + 2):
		for bx in range(a.x - 1, e.x + 2):
			if OccMap.liquid(occ.raw(Vector2i(bx, by))) >= 8:
				wet = true
	d["wet"] = wet


## 水流ポンプの いまの 向き(首ふりは 時間で かわる。少し 上向きに ふる)
static func flow_dir(d: Dictionary) -> Vector2:
	var k := clampi(int(d.get("dir", 0)), 0, FLOW_DIRS.size() - 1)
	var v: Vector2 = FLOW_DIRS[k][1]
	if v != Vector2.ZERO:
		return v
	var ph := float(d.get("t", 0.0)) / FLOW_SWING * TAU
	return Vector2(sin(ph), -0.35 * absf(cos(ph))).normalized()


## 水流の 出口(本体の まわり、向きの がわ)
static func flow_outlet(d: Dictionary) -> Vector2:
	var r := body_rect(d)
	var dir := flow_dir(d)
	var h := r.size / 2.0
	return r.get_center() + Vector2(dir.x * (h.x + 1.5), dir.y * (h.y + 1.5))


## 水流ポンプ(毎フレーム)。水の中で オンなら ⚡ を使って 出口から 向きの方へ 水を 押し出す
func update_flows(dt: float, occ: OccMap, field: CurrentField) -> void:
	for d in devices:
		if d["kind"] != "flow":
			continue
		var lv: Array = FLOW_LEVELS[clampi(int(d.get("level", 1)), 0, FLOW_LEVELS.size() - 1)]
		_check_wet(d, dt, occ)
		if not d.get("on", true):
			d["state"] = "off"
		elif not d.get("wet", false):
			d["state"] = "dry"
		elif not _draw_charge(d, float(lv[1]) * dt):
			d["state"] = "nopower"
		else:
			d["state"] = "flow"
			d["spin"] = fmod(float(d.get("spin", 0.0)) + dt * float(lv[2]) * 0.4, TAU)
			if field == null:
				continue
			var dir := flow_dir(d)
			var o := flow_outlet(d)
			var sp: float = lv[2]
			var k := 0.0
			# 出口に 近いほど 速く、先へ行くほど ひろがって 弱まる
			while k <= FLOW_LEN:
				var f := 1.0 - 0.55 * k / FLOW_LEN
				field.drive_toward(o + dir * k, dir * sp * f, FLOW_R + k * 0.08, minf(dt * 4.0, 1.0))
				k += 7.0


static func flow_state_text(d: Dictionary) -> String:
	match d.get("state", "off"):
		"off": return "オフ"
		"dry": return "水の中に 置こう"
		"nopower": return "電気がない"
		"flow": return "水を 押し出している"
	return "--"


static func feed_state_text(d: Dictionary) -> String:
	match d.get("state", "wait"):
		"off": return "オフ"
		"full": return "みんな おなかいっぱい(まかずに 待つ)"
		"noink": return "インクが 足りない"
		"wait": return "つぎまで %d 秒" % ceili(float(d.get("_drop", 0.0)))
	return "--"


static func pump_state_text(d: Dictionary) -> String:
	match d.get("state", "off"):
		"off": return "オフ"
		"dry": return "水の中に 置こう"
		"rest": return "酸素が たっぷりなので 休んでいる"
		"nopower": return "電気がない"
		"pump": return "泡を 出している"
	return "--"


static func state_text(d: Dictionary) -> String:
	match d.get("state", "off"):
		"off": return "オフ"
		"nopower": return "電気がない"
		"rest": return "設定水温に なったので 休んでいる"
		"heat": return "温めている"
	return ""


## 蓄電池 bat の ⚡ を インクに変える。amount < 0 なら できるだけ。room = インクの空き。変えたインクの量を返す
func convert(bat: Dictionary, amount: float, room: float) -> float:
	if bat.is_empty() or not devices.has(bat):
		return 0.0
	var want: float = bat["charge"] if amount < 0.0 else minf(amount, bat["charge"])
	var use := minf(want, room / INK_PER_CHARGE)
	if use <= 0.0:
		return 0.0
	bat["charge"] -= use
	return use * INK_PER_CHARGE


## 水流ポンプの 絵(ドット):まん中で まわる 羽根、出口がわの ふち(向きの しるし)。上に 状態
func _draw_flow(ci: CanvasItem, cell_px: float, d: Dictionary, font: Font) -> void:
	var r := body_rect(d)
	var on: bool = d.get("state", "") == "flow"
	var dot := func(p: Vector2i, col: Color) -> void:
		ci.draw_rect(Rect2(Vector2(p) * cell_px, Vector2(cell_px, cell_px)), col)
	var c := Vector2i(floori(r.get_center().x), floori(r.get_center().y))
	# 羽根:まん中の 3×3 の まわりの 8 マスを 2 本の 羽根が まわる
	dot.call(c, Color(0.85, 0.9, 0.95))
	var ring: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
	var step := int(float(d.get("spin", 0.0)) / TAU * 8.0) % 8
	for k in 8:
		var blade := k == step or k == (step + 4) % 8
		var col := (Color(0.5, 1.3, 1.6) if on else Color(0.6, 0.66, 0.7)) if blade else Color(0.12, 0.2, 0.24)
		dot.call(c + ring[k], col)
	# 出口:向きの がわの ふちを 1 列 光らせる(首ふりは いまの 向きに 近い がわ)
	var dir := flow_dir(d)
	var x0 := floori(r.position.x)
	var y0 := floori(r.position.y)
	var x1 := floori(r.end.x) - 1
	var y1 := floori(r.end.y) - 1
	var lit := Color(0.6, 1.5, 1.8) if on else Color(0.4, 0.5, 0.55)
	if absf(dir.x) >= absf(dir.y):
		var ex := x1 if dir.x > 0.0 else x0
		for y in range(y0 + 1, y1):
			dot.call(Vector2i(ex, y), lit)
	else:
		var ey := y1 if dir.y > 0.0 else y0
		for x in range(x0 + 1, x1):
			dot.call(Vector2i(x, ey), lit)
	var lv: Array = FLOW_LEVELS[clampi(int(d.get("level", 1)), 0, FLOW_LEVELS.size() - 1)]
	var dn: String = FLOW_DIRS[clampi(int(d.get("dir", 0)), 0, FLOW_DIRS.size() - 1)][0]
	var st: String = d.get("state", "")
	var txt: String = { "flow": "水流 %s %s" % [dn, lv[0]], "off": "OFF", "dry": "水の外", "nopower": "⚡なし" }.get(st, "")
	var tc := Color(0.6, 1.3, 1.6) if st == "flow" else Color(1.4, 0.7, 0.6)
	var w := 150.0
	ci.draw_string(font, Vector2(r.get_center().x * cell_px - w / 2.0, (r.position.y - 1.5) * cell_px), txt, HORIZONTAL_ALIGNMENT_CENTER, w, 17, tc)


## 絵:蓄電池の目もり・発電機の光・置く前の かげ(ghost_name が装置なら)
func draw(ci: CanvasItem, cell_px: float, ghost_name: String, ghost_cell: Vector2, can_afford: bool) -> void:
	var font := ThemeDB.fallback_font
	# 電気クラゲから 蓄電池へ:ちらちら 光る 細い いなずま
	var tick := int(Time.get_ticks_msec() / 120)
	for l in jelly_links:
		var a: Vector2 = l[0]
		var b: Vector2 = l[1]
		if not l[2]:
			continue
		var pts := PackedVector2Array([a * cell_px])
		var rs := RandomNumberGenerator.new()
		rs.seed = tick + int(a.x) * 31
		var n := 6
		for k in range(1, n):
			var q := a.lerp(b, float(k) / n) + Vector2(rs.randf_range(-1.5, 1.5), rs.randf_range(-1.5, 1.5))
			pts.append(q * cell_px)
		pts.append(b * cell_px)
		ci.draw_polyline(pts, Color(1.4, 1.4, 0.6, 0.35 + 0.3 * rs.randf()), cell_px * 0.3)
	# じかに つながっている 装置どうしを 細い線で つなぐ(中継地点の線は 少し青い)
	for i in devices.size():
		for j in range(i + 1, devices.size()):
			var a: Dictionary = devices[i]
			var b: Dictionary = devices[j]
			if not linked(a, b):
				continue
			var gl := minf(maxf(a["glow"], b["glow"]), 1.0)
			var rel: bool = a["kind"] == "relay" or b["kind"] == "relay"
			var lc := Color(0.5, 1.1, 1.5, 0.35 + 0.5 * gl) if rel else Color(0.5, 1.4, 0.9, 0.35 + 0.4 * gl)
			ci.draw_dashed_line(body_rect(a).get_center() * cell_px, body_rect(b).get_center() * cell_px, lc, cell_px * 0.4, cell_px * 2.0)
	for d in devices:
		var r := body_rect(d)
		var px := Rect2(r.position * cell_px, r.size * cell_px)
		if d["kind"] == "bat":
			var f: float = d["charge"] / BAT_CAP
			# 中の目もり(下から たまる)
			var inner := px.grow(-cell_px * 1.5)
			var h := inner.size.y * f
			ci.draw_rect(Rect2(inner.position.x, inner.end.y - h, inner.size.x, h), Color(0.5, 1.6, 0.9, 0.55 + 0.4 * d["glow"]))
			ci.draw_rect(inner, Color(0.8, 1.0, 0.9, 0.5), false, cell_px * 0.3)
			# 上の ふた(端子)
			ci.draw_rect(Rect2(px.get_center().x - cell_px, px.position.y - cell_px, cell_px * 2.0, cell_px), Color(0.75, 0.8, 0.85))
			# 字は 横に はみだしてよい(幅を広めに とって まん中に)
			var w := 120.0
			ci.draw_string(font, Vector2(px.get_center().x - w / 2.0, px.position.y - cell_px * 2.0),
					"⚡%d" % roundi(d["charge"]), HORIZONTAL_ALIGNMENT_CENTER, w, 18, Color(0.7, 1.5, 0.9))
		elif d["kind"] == "relay":
			# 中継地点:てっぺんの ランプ。あみに 発電機か蓄電池が あれば 緑、なければ 灰色。電気が通ると 明るく光る
			var c := network(d)
			var live := c.any(func(x: Dictionary) -> bool: return x["kind"] == "gen" or x["kind"] == "bat" or x["kind"] == "sun")
			var top := Vector2(px.get_center().x, px.position.y)
			var gl2: float = d["glow"]
			var lamp := Color(0.5 + gl2, 1.4 + gl2, 1.0 + gl2) if live else Color(0.45, 0.48, 0.5)
			if gl2 > 0.0:
				ci.draw_circle(top, cell_px * (2.0 + 2.5 * gl2), Color(0.6, 1.2, 2.0, 0.3 * gl2))
			ci.draw_circle(top, cell_px * 1.6, lamp)
			# 横の 腕
			ci.draw_line(top + Vector2(-cell_px * 3.0, cell_px * 3.0), top + Vector2(cell_px * 3.0, cell_px * 3.0), Color(0.75, 0.78, 0.82), cell_px * 0.8)
		elif d["kind"] == "feed":
			# エサやり器:上が ひらいた ます。中に エサの つぶ。下の 口。上に つぎまでの 秒
			var fx0 := px.position.x
			var fx1 := px.end.x
			var fy0 := px.position.y
			ci.draw_rect(Rect2(fx0 + cell_px, fy0 + cell_px, px.size.x - cell_px * 2.0, cell_px * 2.5), Color(0.55, 0.85, 0.35, 0.9))
			var gl3: float = minf(d["glow"], 1.0)
			ci.draw_rect(Rect2(px.get_center().x - cell_px, px.end.y - cell_px, cell_px * 2.0, cell_px), Color(1.0 + gl3, 0.8 + gl3, 0.4))
			var fst: String = d.get("state", "wait")
			var ftxt: String = { "off": "OFF", "full": "まんぷく", "noink": "インクなし" }.get(fst, "エサ %d秒" % ceili(float(d.get("_drop", 0.0))))
			var fcol := Color(1.2, 1.4, 0.7) if fst == "wait" else Color(0.85, 0.85, 0.95)
			var w5 := 150.0
			ci.draw_string(font, Vector2(px.get_center().x - w5 / 2.0, fy0 - cell_px * 1.5), ftxt, HORIZONTAL_ALIGNMENT_CENTER, w5, 17, fcol)
		elif d["kind"] == "pump":
			# エアポンプ:正面に まるい 窓。動いている時は 泡が のぼり、ランプが 青く光る
			var on: bool = d.get("state", "") == "pump"
			var cc := px.get_center()
			ci.draw_circle(cc, cell_px * 2.0, Color(0.15, 0.25, 0.3))
			ci.draw_circle(cc, cell_px * 1.4, Color(0.5, 1.2, 1.6, 0.9) if on else Color(0.35, 0.45, 0.5))
			if on:
				var tm := Time.get_ticks_msec() / 1000.0
				for k in 9:
					var ph := fmod(tm * 0.7 + k / 9.0, 1.0)
					var bx := cc.x + sin(tm * 3.0 + k * 1.7) * cell_px * 1.5
					var by := px.position.y - ph * cell_px * 40.0
					ci.draw_arc(Vector2(bx, by), cell_px * (0.5 + 0.5 * ph), 0.0, TAU, 10, Color(0.8, 1.1, 1.4, 0.7 * (1.0 - ph)), cell_px * 0.3)
			var pst: String = d.get("state", "")
			var ptxt: String = { "pump": "泡 %s" % PUMP_LEVELS[clampi(int(d.get("level", 0)), 0, 1)][0], "rest": "休み", "off": "OFF", "dry": "水の外", "nopower": "⚡なし" }.get(pst, "")
			var pcol := Color(0.6, 1.3, 1.6) if pst == "pump" else (Color(0.8, 1.2, 0.9) if pst == "rest" else Color(1.4, 0.7, 0.6))
			var w4 := 140.0
			ci.draw_string(font, Vector2(cc.x - w4 / 2.0, px.position.y - cell_px * 1.5), ptxt, HORIZONTAL_ALIGNMENT_CENTER, w4, 17, pcol)
		elif d["kind"] == "flow":
			_draw_flow(ci, cell_px, d, font)
		elif d["kind"] == "sun":
			# ソーラーパネル:青い ます目。日が 当たると 光が すーっと すべる。上に ⚡/秒
			var lt: float = float(d.get("rate", 0.0)) / SUN_RATE
			var cols := 4
			var cw := (px.size.x - cell_px) / cols
			for k in cols:
				var cell := Rect2(px.position.x + cell_px * 0.5 + cw * k + cell_px * 0.25, px.position.y + cell_px * 0.5, cw - cell_px * 0.5, px.size.y - cell_px)
				ci.draw_rect(cell, Color(0.25 + 0.25 * minf(lt, 1.0), 0.45 + 0.35 * minf(lt, 1.0), 1.0 + 0.4 * minf(lt, 1.0), 0.9))
			if lt > 0.05:
				var sweep := fmod(Time.get_ticks_msec() / 1600.0 + px.position.x * 0.003, 1.0)
				var sx := px.position.x + px.size.x * sweep
				ci.draw_line(Vector2(sx, px.position.y), Vector2(sx - cell_px * 2.0, px.end.y), Color(1.6, 1.6, 1.4, 0.6 * minf(lt, 1.0)), cell_px * 0.8)
			# 足
			ci.draw_line(Vector2(px.position.x + cell_px * 2.0, px.end.y), Vector2(px.position.x + cell_px * 2.0, px.end.y + cell_px), Color(0.7, 0.72, 0.78), cell_px * 0.6)
			ci.draw_line(Vector2(px.end.x - cell_px * 2.0, px.end.y), Vector2(px.end.x - cell_px * 2.0, px.end.y + cell_px), Color(0.7, 0.72, 0.78), cell_px * 0.6)
			var st: String = d.get("state", "")
			var stxt := "☀ ⚡%.1f/秒" % float(d.get("rate", 0.0)) if st == "sun" else ("☀ 日かげ" if st == "dark" else ("☀ 蓄電池なし" if st == "nobat" else "☀ 満タン"))
			var sc := Color(1.6, 1.4, 0.5) if st == "sun" else Color(0.75, 0.75, 0.85)
			var w3 := 180.0
			ci.draw_string(font, Vector2(px.get_center().x - w3 / 2.0, px.position.y - cell_px * 1.5), stxt, HORIZONTAL_ALIGNMENT_CENTER, w3, 17, sc)
		elif d["kind"] == "heat":
			# ヒーター:温めている時は 赤く光る しま。上に 状態と 水温
			var on: bool = d["state"] == "heat"
			var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 250.0)
			for k in 2:
				var y := px.position.y + px.size.y * (0.35 + 0.3 * k)
				var col := Color(2.0 * pulse, 0.6 * pulse, 0.2, 0.95) if on else Color(0.45, 0.32, 0.3, 0.8)
				ci.draw_line(Vector2(px.position.x + cell_px * 1.5, y), Vector2(px.end.x - cell_px * 1.5, y), col, cell_px * 0.7)
			var wt: float = d["water_t"]
			var label := "OFF"
			var lc := Color(0.7, 0.72, 0.8)
			match d["state"]:
				"heat":
					label = "%s %s→%d℃" % [HEAT_LEVELS[d["level"]][0], "--" if is_nan(wt) else str(roundi(wt)), roundi(d["target"])]
					lc = Color(1.6, 0.8, 0.4)
				"rest":
					label = "休み %d℃" % roundi(d["target"])
					lc = Color(0.8, 1.2, 0.9)
				"nopower":
					label = "⚡なし"
					lc = Color(1.5, 0.6, 0.5)
			var w2 := 160.0
			ci.draw_string(font, Vector2(px.get_center().x - w2 / 2.0, px.position.y - cell_px * 1.5),
					label, HORIZONTAL_ALIGNMENT_CENTER, w2, 17, lc)
		else:
			# 発電機:正面の コイルの しま。かみなりを受けると 光る
			var g: float = d["glow"]
			for k in 3:
				var y := px.position.y + px.size.y * (0.3 + 0.2 * k)
				ci.draw_line(Vector2(px.position.x + cell_px * 2.0, y), Vector2(px.end.x - cell_px * 2.0, y),
						Color(1.0 + g, 0.7 + g, 0.35 + g * 1.2, 0.6 + 0.4 * minf(g, 1.0)), cell_px * 0.6)
			if g > 0.0:
				ci.draw_rect(px.grow(cell_px * g), Color(0.8, 1.0, 2.0, 0.25 * g), false, cell_px * 0.5)
	if is_device(ghost_name):
		var kind := kind_of(ghost_name)
		var s: Vector2 = size_of(kind)
		var d := { "kind": kind, "pos": (ghost_cell + Vector2(0, s.y / 2.0)).floor() }
		var col := Color(0.7, 1.0, 1.4, 0.8) if can_afford else Color(1.5, 0.5, 0.5, 0.8)
		var rs: Array[Rect2] = [body_rect(d)]
		if kind == "gen":
			rs.append(rod_rect(d))
		for r in rs:
			ci.draw_rect(Rect2(r.position * cell_px, r.size * cell_px), col, false, cell_px * 0.4)
		# 電気が届く はんい:置く物の まわりの円(中継地点は 広い)と、置いたら つながる 装置への線
		var cc := body_rect(d).get_center()
		if kind == "relay":
			ci.draw_arc(cc * cell_px, RELAY_RANGE * cell_px, 0.0, TAU, 64, Color(0.5, 1.1, 1.5, 0.45), cell_px * 0.4)
		elif kind != "bat" and kind != "feed":
			ci.draw_arc(cc * cell_px, LINK_RANGE * cell_px, 0.0, TAU, 64, Color(0.5, 1.3, 0.9, 0.45), cell_px * 0.4)
		else:
			for g in devices:
				if g["kind"] != "bat" and g["kind"] != "relay" and g["kind"] != "feed":
					ci.draw_arc(body_rect(g).get_center() * cell_px, LINK_RANGE * cell_px, 0.0, TAU, 64, Color(0.5, 1.3, 0.9, 0.3), cell_px * 0.3)
		for g in devices:
			if linked(d, g):
				ci.draw_dashed_line(body_rect(g).get_center() * cell_px, cc * cell_px, Color(0.5, 1.4, 1.2, 0.75), cell_px * 0.4, cell_px * 2.0)
