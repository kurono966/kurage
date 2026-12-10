class_name RunState
extends RefCounted
## ローグライトの1回分の進行(ステージ、残りライフ、強化、解放した物質)。
## ステージを越えても持ち越すものはすべてここに置く。

## 物質ごとのインク消費(置いた1セルあたり)。"time" の物質は置いている間ずっと減る(気体・電気)
const MATERIAL_COST := {
	"sand": 1.0, "water": 0.8, "stone": 1.4, "wood": 1.2, "ice": 1.5, "oil": 0.9,
	"fire": 1.0, "lava": 2.5, "metal": 3.0, "spark": 1.4, "crystal": 2.0,
}
const TIME_COST_MATERIALS := ["fire", "spark"]
## 最初から使える物質
const START_MATERIALS: Array[String] = ["sand", "water", "wood"]
## 報酬で解放できる物質(この順に出やすい)
const UNLOCKABLE: Array[String] = ["stone", "oil", "fire", "ice", "spark", "lava", "crystal", "metal"]

const MATERIAL_HINTS := {
	"stone": "重くて崩れにくい粒",
	"oil": "火をつけると燃え広がる",
	"fire": "あちっ! くらげがびっくりする",
	"ice": "固いけど熱で溶ける",
	"spark": "水や金属を伝わってビリビリ",
	"lava": "熱い! 木や油を燃やす",
	"crystal": "電気で光り、熱で砕ける",
	"metal": "とても固い。電気を通す",
}

var stage: int = 1
var hearts: int = 3
var max_hearts: int = 5
var score: int = 0
var stuns: int = 0

var ink_max: float = 1200.0
var ink_regen: float = 70.0
var bombs_per_stage: int = 2
var brush_max: float = 10.0
var stun_mult: float = 1.0
var time_mult: float = 1.0
var suction_level: int = 0
var wind_unlocked: bool = false
var gravity_charges: int = 0
var prep_time: float = 6.0

var materials: Array[String] = START_MATERIALS.duplicate()


func stage_time() -> float:
	return minf(30.0 + 2.0 * stage, 50.0) * time_mult


## ステージに出てくるくらげ: [{ kind, delay }]
func roster(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var count := mini(1 + (stage - 1) / 2, 4)
	var special := 0.0 if stage < 3 else (0.3 if stage < 6 else 0.5)
	if stage % 5 == 0:
		out.append({ "kind": Jelly.Kind.BOSS, "delay": 0.0 })
		count = mini(count, 2)
	for i in count:
		var k := Jelly.Kind.NORMAL
		if rng.randf() < special:
			k = Jelly.Kind.ELECTRIC if rng.randf() < 0.5 else Jelly.Kind.FIRE
		out.append({ "kind": k, "delay": (out.size()) * 7.0 })
	return out


# ---------------- 報酬 ----------------

## 報酬の候補を n 個えらぶ。戻り値: [{ id, title, desc, arg }]
func offer_rewards(rng: RandomNumberGenerator, n: int) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	var locked := UNLOCKABLE.filter(func(m: String) -> bool: return not materials.has(m))
	for i in mini(locked.size(), 3):
		var m: String = locked[i]
		var d := MaterialDB.all()[MaterialDB.id_of(m)]
		pool.append({ "id": "material", "arg": m, "weight": 3.0 - i * 0.6,
				"title": "%s をつかえる" % d["label"], "desc": MATERIAL_HINTS.get(m, "") })
	pool.append({ "id": "ink_max", "weight": 1.2, "title": "インクタンク", "desc": "インクの上限 +30%" })
	pool.append({ "id": "ink_regen", "weight": 1.2, "title": "インクポンプ", "desc": "インクの回復 +35%" })
	pool.append({ "id": "bomb", "weight": 1.0, "title": "ばくだん +1", "desc": "毎ステージのばくだんが増える\n(E で選んでクリック)" })
	pool.append({ "id": "brush", "weight": 0.7, "title": "ふとふでブラシ", "desc": "ブラシの最大サイズ +4" })
	pool.append({ "id": "stun", "weight": 0.8, "title": "おどかし上手", "desc": "くらげがびっくりする時間 +30%" })
	pool.append({ "id": "time", "weight": 0.7, "title": "せっかち時計", "desc": "ステージの時間 -10%" })
	pool.append({ "id": "prep", "weight": 0.5, "title": "下ごしらえ", "desc": "くらげが来る前の準備時間 +3秒" })
	if hearts < max_hearts:
		pool.append({ "id": "heart", "weight": 0.9, "title": "ハート +1", "desc": "通られてもいい回数が増える" })
	if suction_level < 3:
		pool.append({ "id": "suction", "weight": 0.9, "title": "すいこみ" + ("" if suction_level == 0 else " 強化"),
				"desc": "中ボタンでくらげや物を吸い寄せる" if suction_level == 0 else "すいこみが強くなる" })
	if not wind_unlocked:
		pool.append({ "id": "wind", "weight": 0.8, "title": "かぜ", "desc": "W で選んでドラッグ。\nくらげを風で押し戻す" })
	pool.append({ "id": "gravity", "weight": 0.6, "title": "重力スイッチ +1", "desc": "G で重力を上下に反転\n(毎ステージ使える回数)" })

	var out: Array[Dictionary] = []
	while out.size() < n and not pool.is_empty():
		var total := 0.0
		for p in pool:
			total += p["weight"]
		var r := rng.randf() * total
		for i in pool.size():
			r -= pool[i]["weight"]
			if r <= 0.0 or i == pool.size() - 1:
				out.append(pool[i])
				pool.remove_at(i)
				break
	return out


func apply_reward(r: Dictionary) -> void:
	match r["id"]:
		"material":
			materials.append(r["arg"])
		"ink_max":
			ink_max *= 1.3
		"ink_regen":
			ink_regen *= 1.35
		"bomb":
			bombs_per_stage += 1
		"brush":
			brush_max += 4.0
		"stun":
			stun_mult *= 1.3
		"time":
			time_mult *= 0.9
		"prep":
			prep_time += 3.0
		"heart":
			hearts = mini(hearts + 1, max_hearts)
		"suction":
			suction_level += 1
		"wind":
			wind_unlocked = true
		"gravity":
			gravity_charges += 1


static func material_cost(name: String) -> float:
	return MATERIAL_COST.get(name, 1.0)
