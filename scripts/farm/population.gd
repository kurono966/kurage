extends RefCounted
## 水そうの くらげ 集団の記録(進化の表示 evo_panel.gd が見る)。
##   - 世代ごとの 形質の平均(その世代に生まれた子の 表現型)
##   - 日ごとの 形質の平均・最小・最大(1 日 1 回)
##   - 突然変異の記録(新しい順に 60 件)、生まれた数・死んだ数(理由ごと)

const Genetics := preload("res://scripts/creatures/genetics.gd")
const DAY_KEEP := 400
const MUT_KEEP := 60

var births: int = 0
var rescued: int = 0                 # 海から流れついた数(繁殖の救済)
var deaths: Dictionary = {}          # 理由 → 数("old" / "shark" / "" = そのほか)
var mutation_log: Array = []         # [{day, name, gen, locus, from, to, kind}](新しいものが先)
var mutation_count: int = 0
var gen_stats: Dictionary = {}       # 世代 → { "n": 数, 形質: 合計 }
var day_hist: Array = []             # [{ "day": d, "n": 数, 形質: [平均, 最小, 最大] }]


func reset() -> void:
	births = 0
	rescued = 0
	deaths = {}
	mutation_log = []
	mutation_count = 0
	gen_stats = {}
	day_hist = []


const SAVE_KEYS := ["births", "rescued", "deaths", "mutation_log", "mutation_count", "gen_stats", "day_hist"]


## セーブ・ロード
func to_dict() -> Dictionary:
	var d := {}
	for k in SAVE_KEYS:
		d[k] = get(k)
	return d.duplicate(true)


func from_dict(d: Dictionary) -> void:
	reset()
	for k in SAVE_KEYS:
		if d.has(k):
			set(k, (d[k] as Variant).duplicate(true) if d[k] is Array or d[k] is Dictionary else d[k])


## はじめから いる くらげ(1 代目)を 世代の記録に入れる
## 海から流れついた子(繁殖の救済)
func add_rescued(c, day: int) -> void:
	rescued += 1
	on_born(c, day)
	births -= 1      # 水そうで 生まれた数には 入れない


func add_founder(c) -> void:
	_add_gen(c)


func on_born(c, day: int) -> void:
	births += 1
	_add_gen(c)
	for m in c.mutations:
		mutation_count += 1
		mutation_log.push_front({ "day": day, "name": c.nickname, "gen": c.generation, "locus": m["locus"],
			"from": m["from"], "to": m["to"], "kind": m["kind"] })
	if mutation_log.size() > MUT_KEEP:
		mutation_log.resize(MUT_KEEP)


func on_died(c, _day: int) -> void:
	var k: String = c.cause
	deaths[k] = int(deaths.get(k, 0)) + 1


func death_total() -> int:
	var n := 0
	for k in deaths:
		n += int(deaths[k])
	return n


func _add_gen(c) -> void:
	var g: int = c.generation
	if not gen_stats.has(g):
		var e := { "n": 0 }
		for l in Genetics.ORDER:
			e[l] = 0.0
		gen_stats[g] = e
	var s: Dictionary = gen_stats[g]
	s["n"] += 1
	for l in Genetics.ORDER:
		s[l] += float(c.traits.get(l, 1.0))


## 世代ごとの平均 [[世代, 平均], ...](世代の順)
func gen_means(locus: String) -> Array:
	var keys := gen_stats.keys()
	keys.sort()
	var out := []
	for g in keys:
		var s: Dictionary = gen_stats[g]
		if s["n"] > 0:
			out.append([g, s[locus] / s["n"]])
	return out


## いまの集団の 形質ごとの [平均, 最小, 最大](くらげが いなければ 空)
static func summary(creatures: Array) -> Dictionary:
	var out := {}
	if creatures.is_empty():
		return out
	for l in Genetics.ORDER:
		var sum := 0.0
		var lo := INF
		var hi := -INF
		for c in creatures:
			var v: float = c.traits.get(l, 1.0)
			sum += v
			lo = minf(lo, v)
			hi = maxf(hi, v)
		out[l] = [sum / creatures.size(), lo, hi]
	return out


## 1 日の終わりに 記録する
func sample_day(creatures: Array, day: int) -> void:
	var e := { "day": day, "n": creatures.size() }
	var s := summary(creatures)
	for l in s:
		e[l] = s[l]
	day_hist.append(e)
	if day_hist.size() > DAY_KEEP:
		day_hist.pop_front()
