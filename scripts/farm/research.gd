extends RefCounted
## 研究:はじめは 最低限の物質・道具だけ。研究を すすめると 使える物が ふえていく。
## - 研究力(1 秒あたりの ひらめき)= RATE_BASE + しあわせな くらげ 1 匹ごとに RATE_PER_HAPPY(きもちの インク倍率つき)
## - えらんだ 研究に ひらめきが たまり、ひつような 量に とどくと 完了(解放)。えらんでいない間の ひらめきは「たくわえ」に たまり、
##   次に えらんだ 研究へ すぐ 入る(むだに ならない)
## - 赤ちゃんが うまれる・おとなになる と ひらめきが もらえる(ボーナス)
## - 開発者モード(F1)の間は ぜんぶ 使える。研究の きろくが ない 古いセーブは ぜんぶ 解放済み として 読む
## - 発見:水そうを 観察して はじめて 見つけた こと(しらべるツールで 見た 物・はじめての できごと)。
##   見つけると ひらめきが もらえ、関係する 研究が 先に すすむ(boost。発見だけでは 完了しない)。
##   かくれた 研究(find)は、その 発見を するまで あらわれない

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
	{ "id": "tend", "name": "水そうの 手入れ", "tier": 1, "cost": 60.0, "needs": [], "items": [], "tools": ["repair"],
		"desc": "なおすツール(B)で、こわれた 水そうの かべを もとの 形に もどす(がれきや 砂が つまっていても よい)" },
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
	# かくれた 研究:発見(find)で あらわれる。物の かわりに 研究の 力が つよくなる(perk)
	{ "id": "light_lang", "name": "光の ことば", "tier": 3, "cost": 150.0, "needs": [], "items": [], "tools": [], "find": "chorus", "perk": "rate",
		"desc": "くらげの 光の リズムを 読みとく。しあわせな くらげ から もらう ひらめきが 1.3 倍に なる" },
	{ "id": "life_cycle", "name": "いのちの めぐり", "tier": 3, "cost": 150.0, "needs": [], "items": [], "tools": [], "find": "rebirth", "perk": "life",
		"desc": "うまれる・そだつ・うまれなおす しくみを 知る。赤ちゃんが うまれた・おとなに なった 時の ひらめきが 2 倍に なる" },
]
## かくれた 研究の 力
const PERK_RATE := 1.3
const PERK_LIFE := 2.0
## 発見で 研究が 先に すすむのは ここまで(のこりは 研究で)
const BOOST_CAP := 0.9

## 発見の一覧。how:inspect = しらべるツールで mats の 物質を クリック(min_temp 以上の 時だけ)、
## event = ゲームの できごと(farm.gd が discover を よぶ)。hint は まだ 見つけていない 時に 出す
const DISCOVERIES := [
	{ "id": "jelly", "name": "くらげの きもち", "how": "event", "bonus": 5.0, "boost": {},
		"hint": "しらべるツール(R)で くらげを クリックしてみよう",
		"text": "くらげには 一匹ずつ 名前と 性格と きもちが ある" },
	{ "id": "tiny_life", "name": "小さな いのち", "how": "inspect", "mats": ["plankton", "daphnia"], "bonus": 10.0, "boost": { "micro": 30.0 },
		"hint": "しらべるツールで 水の中に ただよう 小さな つぶを クリックしてみよう",
		"text": "水の中の つぶつぶは 生きていた。光で ふえる 植物プランクトンと、それを 食べる 動物プランクトン" },
	{ "id": "weed", "name": "水草の いき", "how": "inspect", "mats": ["plant"], "bonus": 10.0, "boost": { "stone_wood": 25.0, "air": 40.0 },
		"hint": "しらべるツールで 水草を クリックしてみよう",
		"text": "水草は 昼の 光で 酸素を 出す。夜は ひと休み" },
	{ "id": "snow", "name": "マリンスノー", "how": "inspect", "mats": ["marine_snow"], "bonus": 10.0, "boost": { "cleaners": 50.0 },
		"hint": "底に ふりつもる 白っぽい つぶを しらべてみよう",
		"text": "底に ふる 白い つぶは 食べのこしや ふんの かたまり。だれかが そうじ してくれたら…" },
	{ "id": "mud", "name": "どろ", "how": "inspect", "mats": ["mud", "wet_leaf"], "bonus": 10.0, "boost": { "build": 30.0 },
		"hint": "水に しずんだ 落ち葉が どうなるか しらべてみよう",
		"text": "ぬれた 落ち葉は 砂と まざって どろに なる。底の 土は 少しずつ かわっていく" },
	{ "id": "steam", "name": "湯気", "how": "inspect", "mats": ["steam"], "bonus": 15.0, "boost": { "heater": 50.0 },
		"hint": "あつい 水から 立ちのぼる もやを しらべてみよう",
		"text": "水は あつくなると 湯気に なって 空へ にげていく。水の あたたかさは 大事" },
	{ "id": "ash", "name": "灰", "how": "inspect", "mats": ["ash"], "bonus": 15.0, "boost": { "glass": 40.0 },
		"hint": "何かが 燃えた あとに のこる 物を しらべてみよう",
		"text": "燃えた 木は 灰に なる。灰と 砂を うんと 熱くすると…すきとおった 何かに?" },
	{ "id": "cooled_lava", "name": "冷えた 溶岩", "how": "inspect", "mats": ["stone"], "min_temp": 150.0, "bonus": 20.0, "boost": { "metal": 60.0 },
		"hint": "溶岩が 水に ふれた あとの、まだ 熱い 石を しらべてみよう",
		"text": "溶岩は 水に 冷やされて 石に なる。熱い 岩の 中には 金属の もとも ねむっている" },
	{ "id": "shark", "name": "大きな 影", "how": "event", "bonus": 20.0, "boost": { "glass": 30.0, "build": 30.0 },
		"hint": "サメが やってきたら、しらべるツールで 見てみよう",
		"text": "サメは 水そうの 外から やってくる。かべや ガラスで まもれる かも" },
	{ "id": "first_baby", "name": "いのちの つながり", "how": "event", "bonus": 20.0, "boost": { "toys": 30.0 },
		"hint": "しあわせな くらげの 男の子と 女の子が なかよく なると…",
		"text": "赤ちゃんが うまれた。パパと ママの 色・光・性格を 少しずつ 受けつぐ" },
	{ "id": "make_up", "name": "なかなおり", "how": "event", "bonus": 15.0, "boost": { "toys": 30.0 },
		"hint": "けんかした くらげを 見まもっていよう",
		"text": "けんかしても、時間が たつと なかなおり できる。あそび道具が あると 気が まぎれる かも" },
	{ "id": "chorus", "name": "光の 合唱", "how": "event", "bonus": 30.0, "boost": { "electric": 50.0 },
		"hint": "くらげが そばに いると 光の リズムが だんだん そろっていく(なかよし・家族ほど はやい)。ぴったり そろうのを 見とどけよう",
		"text": "そばに いる くらげの 光が ぴったり そろった。光で 何かを 伝えあっている?(かくれた 研究が あらわれた)" },
	{ "id": "storm", "name": "あらしを こえて", "how": "event", "bonus": 25.0, "boost": { "build": 40.0, "flow": 30.0 },
		"hint": "天気などの 出来事を、みんなで のりこえよう",
		"text": "水そうの 外の 天気は 中にも ひびく。そなえが あれば こわくない" },
	{ "id": "crack", "name": "かべの ひび", "how": "event", "bonus": 10.0, "boost": { "tend": 40.0 },
		"hint": "水もれや 地震で 水そうの かべに 穴が あくと…",
		"text": "水そうの かべも こわれる。穴が あくと、その 上の かべは ささえを なくして くずれ落ちる" },
	{ "id": "night_watch", "name": "夜の 水そう", "how": "event", "bonus": 15.0, "boost": {},
		"hint": "夜に 鑑賞モード(H)で しばらく 水そうを ながめてみよう",
		"text": "夜の 水そうを てらすのは くらげの 光だけ。光の 音が 水の中に ひびく" },
	{ "id": "rare", "name": "めずらしい すがた", "how": "event", "bonus": 30.0, "boost": {},
		"hint": "ごく まれに、角や 羽の ある 赤ちゃんが うまれる",
		"text": "めずらしい すがたの 赤ちゃんが うまれた。この 子の 子どもにも 受けつがれる かも" },
	{ "id": "polyp", "name": "ポリプ", "how": "event", "bonus": 25.0, "boost": {},
		"hint": "つらい ことが つづいた くらげは…",
		"text": "くらげは 死ぬ かわりに、小さな ポリプに もどる ことが ある" },
	{ "id": "rebirth", "name": "うまれなおし", "how": "event", "bonus": 40.0, "boost": {},
		"hint": "ポリプを 見まもっていると…",
		"text": "ポリプから ふたたび くらげが うまれた。くらげは 何度でも 一生を やりなおせる(かくれた 研究が あらわれた)" },
	{ "id": "hand", "name": "手の ぬくもり", "how": "event", "bonus": 25.0, "boost": { "toys": 30.0, "feeder": 40.0 },
		"hint": "とまっている 手の そばに エサを まいたり、こまっている 子を つかんで 水に もどしたり していると…",
		"text": "くらげが あなたの 手に なついた。とまっている 手に よってきて、そばに いると ごきげん。らんぼうに すると きらわれる" },
	{ "id": "third_gen", "name": "三代目", "how": "event", "bonus": 40.0, "boost": {},
		"hint": "赤ちゃんの 赤ちゃんの 赤ちゃん…",
		"text": "3 代目の くらげが うまれた。家族の 色や 光が 受けつがれていく" },
]
const TOOL_NAMES := { "erase": "消す", "grab": "つかむ", "inspect": "しらべる", "current": "水流ツール", "move": "うごかすツール", "repair": "なおすツール" }

var done: Dictionary = {}         ## 終わった 研究の id → true
var progress: Dictionary = {}     ## 研究の id → たまった ひらめき(とちゅうで かえても のこる)
var current: String = ""          ## いま えらんでいる 研究
var stored: float = 0.0           ## えらんでいない 間に たまった ひらめき
var total: float = 0.0            ## これまでの ひらめきの 合計(表示用)
var dev: bool = false             ## 開発者モード:ぜんぶ 使える
var rate: float = 0.0             ## いまの 研究力(1 秒あたり。表示用)
var found: Dictionary = {}        ## 発見の id → 見つけた 日


func reset() -> void:
	found.clear()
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
	return p.get("find", "") == "" or found.has(p["find"])


## かくれた 研究で まだ あらわれていない
func hidden(id: String) -> bool:
	var p := project(id)
	return not p.is_empty() and p.get("find", "") != "" and not found.has(p["find"]) and not done.has(id)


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
	rate = RATE_BASE + RATE_PER_HAPPY * happy_weight * (PERK_RATE if done.has("light_lang") else 1.0)
	return give(rate * dt)


## 赤ちゃん・おとなに なった 時の ボーナス(いのちの めぐり で 2 倍)
func born_bonus() -> float:
	return BONUS_BORN * (PERK_LIFE if done.has("life_cycle") else 1.0)


func grow_bonus() -> float:
	return BONUS_GROW * (PERK_LIFE if done.has("life_cycle") else 1.0)


# ---------------- 発見 ----------------

static func discovery(id: String) -> Dictionary:
	for d in DISCOVERIES:
		if d["id"] == id:
			return d
	return {}


func is_found(id: String) -> bool:
	return found.has(id)


## しらべるツールで 物質 mat_name(温度 temp)を 見た:当てはまる まだの 発見の id(なければ "")
func inspect_match(mat_name: String, temp: float) -> String:
	for d in DISCOVERIES:
		if d["how"] != "inspect" or found.has(d["id"]):
			continue
		if (d["mats"] as Array).has(mat_name) and temp >= float(d.get("min_temp", -1000.0)):
			return d["id"]
	return ""


## 発見する。はじめての 時だけ { "d": 発見, "finished": 完了した 研究の id, "boosted": [研究の 名前] } を返す(2 回目からは {})
func discover(id: String, day: int) -> Dictionary:
	if found.has(id):
		return {}
	var d := discovery(id)
	if d.is_empty():
		return {}
	found[id] = day
	var boosted := PackedStringArray()
	var boost: Dictionary = d["boost"]
	for pid in boost:
		var p := project(pid)
		if p.is_empty() or done.has(pid):
			continue
		var cap := float(p["cost"]) * BOOST_CAP
		var before := progress_of(pid)
		if before >= cap:
			continue
		progress[pid] = minf(before + float(boost[pid]), cap)
		boosted.append(p["name"])
	var fin := give(float(d["bonus"]))
	return { "d": d, "finished": fin, "boosted": boosted }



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
	return { "done": done.keys(), "progress": progress.duplicate(), "current": current, "stored": stored, "total": total, "found": found.duplicate() }


func from_dict(d: Dictionary) -> void:
	reset()
	var fd: Dictionary = d.get("found", {})
	for id in fd:
		if not discovery(String(id)).is_empty():
			found[String(id)] = int(fd[id])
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
