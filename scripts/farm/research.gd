extends RefCounted
## 研究:はじめは 最低限の物質・道具だけ。研究を すすめると 使える物が ふえていく。
## - 研究力(1 秒あたりの ひらめき)= RATE_BASE + しあわせな くらげ 1 匹ごとに RATE_PER_HAPPY(きもちの インク倍率つき)
## - えらんだ 研究に ひらめきが たまり、ひつような 量に とどくと 完了(解放)。えらんでいない間の ひらめきは「たくわえ」に たまり、
##   次に えらんだ 研究へ すぐ 入る(むだに ならない)
## - 赤ちゃんが うまれる・おとなになる と ひらめきが もらえる(ボーナス)
## - 開発者モード(F1)の間は ぜんぶ 使える。研究の きろくが ない 古いセーブは ぜんぶ 解放済み として 読む

const RATE_BASE := 0.5
const RATE_PER_HAPPY := 0.3
const BONUS_BORN := 15.0
const BONUS_GROW := 5.0

## はじめから 使える 物質と 道具
const START_ITEMS := ["food", "water", "sand", "plant"]
const START_TOOLS := ["erase", "grab", "inspect"]

## 研究の一覧(上から 段階の 順)。needs = 先に 終わっていないと えらべない 研究、items = 解放する 物質・装置、tools = 解放する 道具
const PROJECTS := [
	{ "id": "micro", "name": "微生物の観察", "tier": 1, "cost": 50.0, "needs": [], "items": ["plankton", "daphnia"], "tools": [],
		"desc": "水の中の 小さな いのち。植物プランクトンと 動物プランクトン(くらげの ごはん)を 置けるようになる" },
	{ "id": "stone_wood", "name": "石と木", "tier": 1, "cost": 50.0, "needs": [], "items": ["stone", "wood", "leaf"], "tools": [],
		"desc": "水そうづくりの 基本。石つぶ・木・落ち葉" },
	{ "id": "toys", "name": "あそび道具", "tier": 1, "cost": 70.0, "needs": [], "items": ["toy_ball", "toy_tunnel"], "tools": [],
		"desc": "くらげが あそぶ ボールと わっか" },
	{ "id": "flow", "name": "水の流れ", "tier": 2, "cost": 100.0, "needs": ["stone_wood"], "items": [], "tools": ["current"],
		"desc": "水流ツールで 水を 押して 流れを つくる" },
	{ "id": "cleaners", "name": "そうじ役", "tier": 2, "cost": 120.0, "needs": ["micro"], "items": ["shrimp", "clam"], "tools": [],
		"desc": "底の よごれを 食べる エビと 貝" },
	{ "id": "glass", "name": "ガラスと あみ", "tier": 2, "cost": 120.0, "needs": ["stone_wood"], "items": ["glass", "mesh"], "tools": [],
		"desc": "すきとおる ガラスと、水だけ とおす ふるい" },
	{ "id": "ice", "name": "氷", "tier": 2, "cost": 100.0, "needs": ["stone_wood"], "items": ["ice"], "tools": [],
		"desc": "つめたい 氷(水を 冷やす・とけると 水になる)" },
	{ "id": "fire", "name": "火の あつかい", "tier": 2, "cost": 120.0, "needs": ["stone_wood"], "items": ["fire", "oil", "alcohol"], "tools": [],
		"desc": "火・油・お酒。燃えうつるので 気をつけて" },
	{ "id": "build", "name": "大工事", "tier": 2, "cost": 120.0, "needs": ["stone_wood"], "items": [], "tools": ["move"],
		"desc": "うごかすツールで 物を まとめて 動かす" },
	{ "id": "metal", "name": "金属", "tier": 3, "cost": 180.0, "needs": ["glass", "fire"], "items": ["metal", "bedrock"], "tools": [],
		"desc": "電気を 通す 金属と、こわれない 岩盤" },
	{ "id": "lava", "name": "溶岩", "tier": 3, "cost": 200.0, "needs": ["fire"], "items": ["lava"], "tools": [],
		"desc": "とても 熱い 溶岩(水に ふれると 石になる)" },
	{ "id": "electric", "name": "電気の基礎", "tier": 3, "cost": 220.0, "needs": ["metal"], "items": ["generator", "battery", "relay"], "tools": [],
		"desc": "かみなり発電機・蓄電池・中継地点。⚡ を インクに かえられる" },
	{ "id": "heater", "name": "温度管理", "tier": 4, "cost": 200.0, "needs": ["electric"], "items": ["heater"], "tools": [],
		"desc": "電気で 水を あたためる ヒーター" },
	{ "id": "air", "name": "酸素", "tier": 4, "cost": 200.0, "needs": ["electric"], "items": ["air_pump"], "tools": [],
		"desc": "あわで 酸素を とかす エアポンプ" },
	{ "id": "pump", "name": "水流ポンプ", "tier": 4, "cost": 220.0, "needs": ["electric", "flow"], "items": ["flow_pump"], "tools": [],
		"desc": "電気で 水流を つくりつづける ポンプ" },
	{ "id": "feeder", "name": "自動エサやり", "tier": 4, "cost": 220.0, "needs": ["electric"], "items": ["feeder"], "tools": [],
		"desc": "時間ごとに エサを まく 装置" },
	{ "id": "solar", "name": "太陽の力", "tier": 4, "cost": 260.0, "needs": ["electric", "glass"], "items": ["solar"], "tools": [],
		"desc": "日ざしで ⚡ を つくる ソーラーパネル" },
]
const TOOL_NAMES := { "erase": "消す", "grab": "つかむ", "inspect": "しらべる", "current": "水流ツール", "move": "うごかすツール" }

var done: Dictionary = {}         ## 終わった 研究の id → true
var progress: Dictionary = {}     ## 研究の id → たまった ひらめき(とちゅうで かえても のこる)
var current: String = ""          ## いま えらんでいる 研究
var stored: float = 0.0           ## えらんでいない 間に たまった ひらめき
var total: float = 0.0            ## これまでの ひらめきの 合計(表示用)
var dev: bool = false             ## 開発者モード:ぜんぶ 使える
var rate: float = 0.0             ## いまの 研究力(1 秒あたり。表示用)


func reset() -> void:
	done.clear()
	progress.clear()
	current = ""
	stored = 0.0
	total = 0.0


## 古いセーブ用:ぜんぶ 終わった ことにする
func unlock_all() -> void:
	for p in PROJECTS:
		done[p["id"]] = true
	current = ""


static func project(id: String) -> Dictionary:
	for p in PROJECTS:
		if p["id"] == id:
			return p
	return {}


## 物質・装置を 解放する 研究(はじめから 使える・どの研究にも ない 物は {})
static func project_for_item(n: String) -> Dictionary:
	for p in PROJECTS:
		if (p["items"] as Array).has(n):
			return p
	return {}


static func project_for_tool(t: String) -> Dictionary:
	for p in PROJECTS:
		if (p["tools"] as Array).has(t):
			return p
	return {}


func is_done(id: String) -> bool:
	return done.has(id)


func item_unlocked(n: String) -> bool:
	if dev or START_ITEMS.has(n):
		return true
	var p := project_for_item(n)
	return p.is_empty() or done.has(p["id"])


func tool_unlocked(t: String) -> bool:
	if dev or START_TOOLS.has(t):
		return true
	var p := project_for_tool(t)
	return p.is_empty() or done.has(p["id"])


## えらべる(前の研究が ぜんぶ 終わっていて、まだ 終わっていない)
func available(id: String) -> bool:
	if done.has(id):
		return false
	var p := project(id)
	if p.is_empty():
		return false
	for n in p["needs"]:
		if not done.has(n):
			return false
	return true


func choose(id: String) -> bool:
	if not available(id):
		return false
	current = id
	# たくわえを すぐ 入れる
	if stored > 0.0:
		_add(stored)
		stored = 0.0
	return true


func progress_of(id: String) -> float:
	return float(progress.get(id, 0.0))


func ratio_of(id: String) -> float:
	var p := project(id)
	return 1.0 if done.has(id) else (clampf(progress_of(id) / float(p["cost"]), 0.0, 1.0) if not p.is_empty() else 0.0)


## 1 フレームぶん すすめる。happy_weight = しあわせな くらげの 重み(CreatureWorld.happy_weight)。
## 終わった 研究の id を返す(なければ "")
func tick(dt: float, happy_weight: float) -> String:
	rate = RATE_BASE + RATE_PER_HAPPY * happy_weight
	return give(rate * dt)


## ひらめきを 足す(ボーナスにも 使う)。終わった 研究の id を返す
func give(amount: float) -> String:
	if amount <= 0.0:
		return ""
	total += amount
	if current == "" or done.has(current):
		current = ""
		stored += amount
		return ""
	return _add(amount)


func _add(amount: float) -> String:
	var id := current
	var p := project(id)
	var v := progress_of(id) + amount
	if v >= float(p["cost"]):
		done[id] = true
		progress.erase(id)
		current = ""
		# あまりは たくわえへ
		stored += v - float(p["cost"])
		return id
	progress[id] = v
	return ""


## 解放される 物の 名前の 一覧(表示用)
static func unlock_names(p: Dictionary, label_of: Callable) -> String:
	var parts := PackedStringArray()
	for n in p["items"]:
		parts.append(label_of.call(n))
	for t in p["tools"]:
		parts.append(TOOL_NAMES.get(t, t))
	return "・".join(parts)


func done_count() -> int:
	return done.size()


func to_dict() -> Dictionary:
	return { "done": done.keys(), "progress": progress.duplicate(), "current": current, "stored": stored, "total": total }


func from_dict(d: Dictionary) -> void:
	reset()
	for id in d.get("done", []):
		if not project(String(id)).is_empty():
			done[String(id)] = true
	var pr: Dictionary = d.get("progress", {})
	for id in pr:
		if not project(String(id)).is_empty():
			progress[String(id)] = float(pr[id])
	current = String(d.get("current", ""))
	if not available(current):
		current = ""
	stored = float(d.get("stored", 0.0))
	total = float(d.get("total", 0.0))
