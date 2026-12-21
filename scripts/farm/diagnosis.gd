extends RefCounted
## 水そうの しんだん:いま 困っている ことを さがして、わけ と 手当て を みじかい ことばで 出す。
## 生態系の 帯(右上)の 先頭・しんだんの 画面(I キー)・あぶない時の 知らせ に つかう。
## ひとつの 困りごと(issue):
##   { "id", "level"(2 あぶない / 1 気をつけて), "score"(同じ level の 中の 順), "title", "value"(数字。なくてもよい),
##     "why": [わけ], "fix": [[手当て, つかう 物の 名前(研究で まだなら そう出す。""= いつでも)]], "at": 場所(セル。なければ null) }

const DANGER := 2
const CAUTION := 1

var issues: Array = []
## 水の 量の めやす(さいきんの 多い時。ゆっくり 下がる)
var _water_ref: float = 0.0


func reset() -> void:
	issues.clear()
	_water_ref = 0.0


## いちばん 気になる 物(なければ {})
func top() -> Dictionary:
	return issues[0] if not issues.is_empty() else {}


func update(dt: float, f: Node) -> void:
	var eco = f.eco
	var tw := float(f.tank_water()) if f.has_method("tank_water") else float(eco.water)
	_water_ref = maxf(_water_ref - _water_ref * dt / 900.0, tw)
	var out: Array = []
	var cs: Array = f.creatures.creatures.filter(func(c: Creature) -> bool: return not c.dead and not c.polyp)
	_oxygen(f, eco, cs, out)
	_water(f, tw, cs, out)
	_predators(f, out)
	_temp(eco, cs, out)
	_hunger(f, eco, cs, out)
	_dirty(f, eco, out)
	_crowd(eco, cs, out)
	_bloom(eco, out)
	_sad(cs, out)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["level"]) > int(b["level"]) or (int(a["level"]) == int(b["level"]) and float(a["score"]) > float(b["score"])))
	issues = out


func _issue(id: String, level: int, score: float, title: String, value: String, why: Array, fix: Array, at: Variant = null) -> Dictionary:
	return { "id": id, "level": level, "score": score, "title": title, "value": value, "why": why, "fix": fix, "at": at }


# ---------------- それぞれの しらべ ----------------

func _oxygen(f: Node, eco, cs: Array, out: Array) -> void:
	var o: float = eco.oxygen
	var falling: bool = eco.trend("oxygen") < -0.03
	if o >= eco.O2_LOW and not (o < 0.55 and falling):
		return
	var b: Dictionary = eco.budget
	var dec := float(b.get("decomp", 0.0))
	var jel := float(b.get("jelly", 0.0))
	var pho := float(b.get("photo", 0.0))
	var why := []
	var fix := []
	if eco.smoke_factor() < 0.8:
		why.append("煙が 水面を おおって、空気から 酸素が とけこみにくい")
		fix.append(["火を 消す(煙が はれると もどる)", ""])
	if dec >= jel and dec > 0.0:
		why.append("たまった マリンスノー(%d)を 微生物が 分解する時に 酸素を たくさん つかっている" % eco.snow)
	elif jel > 0.0:
		why.append("くらげが %d匹 いて、みんなで いきを している" % cs.size())
	if pho < (dec + jel) * 0.3:
		why.append("水草や 植物プランクトンが すくなく、酸素を つくる 物が たりない")
	if eco.water_temp > 28.0:
		why.append("水が あたたかく(%d℃)、分解が はやい" % roundi(eco.water_temp))
	fix.append(["水草を ふやす(昼に 酸素を つくる)", "plant"])
	if eco.snow > 150:
		fix.append(["そうじ役(エビ・貝)に マリンスノーを 食べてもらう", "shrimp"])
		fix.append(["消すツールで 底の マリンスノー(白い つぶ)を へらす", ""])
	fix.append(["エアポンプ(電気で 泡を 出して 酸素を とかす)", "air_pump"])
	if cs.size() >= 8:
		fix.append(["くらげが 多い 時は 水そうを 広げて 水を ふやす", "water"])
	var danger: bool = o < eco.O2_LOW
	out.append(_issue("oxygen", DANGER if danger else CAUTION, 10.0 - o * 10.0,
			"酸素が たりない" if danger else "酸素が へってきた", "O₂ %d%%" % roundi(o * 100.0), why, fix))


func _water(f: Node, w: float, cs: Array, out: Array) -> void:
	# 水の外に いる 子
	var dry := []
	for c in cs:
		if c.submerged < 0.3 and not c.grabbed:
			dry.append(c)
	if not dry.is_empty():
		var worst: Creature = dry[0]
		for c in dry:
			if c.hydration < worst.hydration:
				worst = c
		out.append(_issue("dry", DANGER if worst.hydration < 0.5 else CAUTION, 5.0 + dry.size(),
				"水の外に いる 子が いる", "%d匹" % dry.size(),
				["%s が 水の外に いる(うるおい %d%%)。水が へったり、はねて 出たり、流されたり すると こうなる" % [worst.nickname, roundi(worst.hydration * 100.0)]],
				[["つかむツール(F・中クリック)で 水の中へ もどす", ""], ["水を 足す", "water"]], worst.pos))
	# かべの 穴(水もれ・地震)。くずれていれば あぶない
	var hole: Variant = f.open_hole() if f.has_method("open_hole") else null
	if hole != null:
		var hp: Vector2 = hole["pos"]
		var side := "左" if hp.x < (f.tank_l + f.tank_r) * 0.5 else "右"
		if bool(hole["broken"]):
			out.append(_issue("leak", DANGER, 7.0, "かべが くずれている", side,
					["%sの かべに 穴が あいて、そこから 上の かべが ささえを なくして くずれ落ちた。水が そこまで へる" % side],
					[["なおすツール(B)で くずれた かべを なぞって もとに もどす", "tool:repair"],
					["くずれた ところに かべを つくりなおす(木・石・ガラスなど。下の かべに つなげる)", "wood"], ["水を 足す", "water"]], hp))
		else:
			out.append(_issue("leak", CAUTION, 6.5, "かべに 穴が あいている", side,
					["%sの かべの 穴から 水が もれている" % side],
					[["なおすツール(B)で 穴を ふさぐ", "tool:repair"], ["穴を 木・石・ガラスで ふさぐ", "wood"], ["水を 足す", "water"]], hp))
	# 水が へっている(水そうの 中の 水。もれて 外へ 出た 分は 数えない)
	if _water_ref > 500.0 and w < _water_ref * 0.85:
		var r := w / _water_ref
		var why := ["かべの 穴から もれている" if hole != null else "もれたり、あふれたり、暑さや 溶岩で 蒸発したり して へった"]
		var fix := [["水を 足す", "water"]]
		if hole == null:
			fix.append(["出来事の ない 日には こさめで 少し もどる(屋根が あると 入らない)", ""])
		out.append(_issue("water", DANGER if r < 0.7 else CAUTION, 6.0 + (1.0 - r) * 10.0,
				"水が へっている", "%d%%" % roundi(r * 100.0), why, fix))


func _predators(f: Node, out: Array) -> void:
	var tank := Rect2(f.tank_l, f.water_top - 4.0, f.tank_r - f.tank_l, f.floor_y - f.water_top + 4.0)
	var n := 0
	var at: Variant = null
	for s in f.sharks.sharks:
		if tank.has_point(s["pos"]):
			n += 1
			at = s["pos"]
	if n > 0:
		out.append(_issue("shark", DANGER, 9.0, "サメが いる", "%d匹" % n,
				["くらげを 食べてしまう"],
				[["つかむツール(F・中クリック)で 水の 外へ 出す", ""], ["くらげは 水草に かくれると 見つかりにくい", "plant"]], at))
	var crabs: int = f.crabs.crabs.size()
	if crabs >= 4:
		out.append(_issue("crab", CAUTION, 1.0 + crabs * 0.1, "カニが 多い", "%d匹" % crabs,
				["底に 落ちた エサや プランクトンを 横取りしている"],
				[["つかんで 外へ 出す(溶岩に 落ちると ゆであがる)", ""]]))


func _temp(eco, cs: Array, out: Array) -> void:
	var inwater := cs.filter(func(c: Creature) -> bool: return c.submerged > 0.5)
	if inwater.is_empty():
		return
	var hot := 0
	var cold := 0
	var very := false
	var hot_lim := []
	var cold_lim := []
	for c in inwater:
		hot_lim.append(c.ph_hot)
		cold_lim.append(c.ph_cold)
		if c.temp > c.ph_hot:
			hot += 1
			very = very or c.temp > c.ph_hot + 6.0
		elif c.temp < c.ph_cold:
			cold += 1
			very = very or c.temp < c.ph_cold - 6.0
	var need := maxi(1, ceili(inwater.size() / 3.0))
	hot_lim.sort()
	cold_lim.sort()
	var t := roundi(eco.water_temp)
	if hot >= need:
		out.append(_issue("hot", DANGER if very else CAUTION, 4.0 + hot, "水が あつい", "%d℃" % t,
				["%d匹が あつがっている(平気なのは だいたい %d℃ まで)" % [hot, roundi(hot_lim[hot_lim.size() / 2])]],
				[["屋根で 日かげを つくる", "wood"], ["氷で 冷やす", "ice"], ["水流で 底の 冷たい 水を まぜる", ""]]))
	elif cold >= need:
		out.append(_issue("cold", DANGER if very else CAUTION, 4.0 + cold, "水が つめたい", "%d℃" % t,
				["%d匹が さむがっている(平気なのは だいたい %d℃ から)" % [cold, roundi(cold_lim[cold_lim.size() / 2])]],
				[["ヒーターで あたためる", "heater"], ["溶岩で あたためる(さわらせない)", "lava"]]))


func _hunger(f: Node, eco, cs: Array, out: Array) -> void:
	var hungry := 0
	var starving := false
	for c in cs:
		if c.lifecycle and c.food < 0.2:
			hungry += 1
			starving = starving or c.food < 0.05
	if hungry < maxi(1, ceili(cs.size() / 3.0)):
		return
	var why := ["水の中の エサ %d・動物プランクトン %d" % [eco.food, eco.zoo]]
	var crabs: int = f.crabs.crabs.size()
	if crabs > 0:
		why.append("カニ %d匹も 底の エサを 食べている" % crabs)
	out.append(_issue("hunger", DANGER if starving else CAUTION, 3.0 + hungry, "おなかを すかせた 子が 多い", "%d匹" % hungry, why,
			[["エサ・ミジンコを まく(とまった 手の そばで まくと なついてくれる)", "food"], ["自動エサやり器", "feeder"]]))


func _dirty(f: Node, eco, out: Array) -> void:
	var cl: float = eco.cleanliness()
	if cl >= 0.4:
		return
	var why := ["マリンスノー(くらげの ふん・死がい の つぶ)が %d たまっている" % eco.snow]
	if eco.cleaner_count == 0:
		why.append("そうじ役(エビ・貝)が いない")
	out.append(_issue("dirty", CAUTION, 2.0 + (0.4 - cl) * 5.0, "水が よごれている", "きれいさ %d%%" % roundi(cl * 100.0), why,
			[["そうじ役(エビ・貝)を 入れる", "shrimp"], ["消すツールで 底の マリンスノーを へらす", ""]]))


func _crowd(eco, cs: Array, out: Array) -> void:
	# 水そうの 目安より 多い:ときめきが ゆっくりに なって 赤ちゃんが できにくい。多いほど 酸素が へりやすい
	var room: int = eco.room() if eco.has_method("room") else 999
	if cs.size() > room:
		var why := ["水 %d セルで くらしやすいのは %d匹くらい。ときめきが ゆっくりに なって、赤ちゃんが できにくい" % [eco.water, room],
				"多いと ふん(マリンスノー)が ふえて、分解で 酸素が へりやすい"]
		out.append(_issue("full", CAUTION, 2.5 + (cs.size() - room) * 0.2, "くらげが 多い", "%d匹 / 目安 %d匹" % [cs.size(), room], why,
				[["水そうを 広げて 水を ふやす(目安が ふえる)", "water"], ["水草・エアポンプで 酸素を ふやす", "plant"],
				["そうじ役で マリンスノーを へらす", "shrimp"]]))
		return
	if cs.size() < 8:
		return
	var crowded := 0
	for c in cs:
		if c.near_n >= Creature.MOOD_CROWD:
			crowded += 1
	if crowded < cs.size() / 3.0:
		return
	out.append(_issue("crowd", CAUTION, 2.0 + crowded * 0.1, "きゅうくつ", "%d匹" % crowded,
			["%d匹が せまい 所に かたまっている(水 %d セルに くらげ %d匹)" % [crowded, eco.water, cs.size()]],
			[["水そうを 広げて 水を ふやす", "water"], ["水草・おもちゃで 場所を わける", "plant"]]))


func _bloom(eco, out: Array) -> void:
	if eco.phyto <= eco.PHYTO_CAP_FRAC * eco.water * 0.85:
		return
	out.append(_issue("bloom", CAUTION, 1.0, "植物プランクトンが 多すぎる", "%d" % eco.phyto,
			["ふえすぎて 水が にごっている(栄養塩が 多い)"],
			[["ミジンコ(動物プランクトン)を 入れて 食べてもらう", "daphnia"]]))


func _sad(cs: Array, out: Array) -> void:
	var sad := []
	for c in cs:
		if c.mood < Creature.MOOD_LOW:
			sad.append(c)
	if sad.size() < maxi(2, ceili(cs.size() / 3.0)):
		return
	# いちばん 多い つらい わけ
	var count := {}
	for c in sad:
		for r in c.mood_reasons(4):
			if float(r[1]) < 0.0:
				var k := String(r[0])
				count[k] = int(count.get(k, 0)) + 1
	var keys := count.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return count[a] > count[b])
	var why := []
	for k in keys.slice(0, 2):
		why.append("%s(%d匹)" % [k, count[k]])
	if why.is_empty():
		why.append("いろいろな ことが かさなっている")
	out.append(_issue("sad", CAUTION, 1.5 + sad.size() * 0.1, "しょんぼりな 子が 多い", "%d匹" % sad.size(), why,
			[["くらげを クリックすると、きもちの わけが くわしく 見られる", ""]]))
