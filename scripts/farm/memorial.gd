extends RefCounted
## 一生の ふりかえり(墓碑)。くらげが 死んだ時・ポリプに もどった時に、その一生を 1 枚の 記録に まとめて とっておく。
## 記録は Creature.life_snapshot() に「おわった日・さいご」を足したもの。セーブに のこる(MAX まで。古いものから消す)

const MAX := 150
const TRAIT_LINES := [
	"のんびり ただようのが すきな 子でした",
	"いつも 元気に 泳ぎまわる 子でした",
	"おいしい ものに 目がない 子でした",
	"こわがりで、水草の かげが すきな 子でした",
	"仲間と いっしょが いちばん すきな 子でした",
]
const TRAIT_NAMES := ["のんびり", "げんき", "くいしんぼう", "こわがり", "さみしがり"]

var records: Array = []      ## 新しいものが 先


func reset() -> void:
	records.clear()


## snap = Creature.life_snapshot()、how = さいごの ようす、kind = "died" / "polyp"
func add(snap: Dictionary, end_day: int, how: String, kind: String) -> Dictionary:
	var r := snap.duplicate(true)
	r["end_day"] = end_day
	r["how"] = how
	r["kind"] = kind
	records.push_front(r)
	if records.size() > MAX:
		records.resize(MAX)
	return r


func to_dict() -> Array:
	return records.duplicate(true)


func from_array(a: Array) -> void:
	records = a.duplicate(true)


## 名前の 行:「ころん ♀  のんびり・ふつう  3代目(2回目の 一生)」
static func title(r: Dictionary) -> String:
	var t := "%s %s" % [r.get("name", "?"), ["♂", "♀"][int(r.get("sex", 0))]]
	t += "   %s・%s   %d代目" % [TRAIT_NAMES[int(r.get("trait", 0))], r.get("size", ""), int(r.get("gen", 1))]
	if int(r.get("life", 1)) > 1:
		t += "(%d回目の 一生)" % int(r["life"])
	return t


## 日付の 行
static func dates(r: Dictionary) -> String:
	var a := int(r.get("start_day", 1))
	var b := int(r.get("end_day", a))
	var age := float(r.get("age", 0.0))
	var t := "%d日目 〜 %d日目" % [a, b] if b > a else "%d日目" % a
	return t + "(%s)" % ("%.1f日 生きた" % age if age >= 0.1 else "うまれて すぐ")


## ひとことの 墓碑銘(性格 + いちばん 目立つ こと)
static func epitaph(r: Dictionary) -> String:
	var line: String = TRAIT_LINES[int(r.get("trait", 0))]
	var friends: Array = r.get("friends", [])
	var kids := int(r.get("kids", 0))
	var extra := ""
	if float(r.get("trust_peak", 0.0)) >= 40.0:
		extra = "あなたの 手が だいすきだった"
	elif kids >= 3:
		extra = "たくさんの 子どもに かこまれた"
	elif not friends.is_empty():
		extra = "%s と いつも いっしょだった" % friends[0]
	elif String(r.get("like", "")) != "":
		extra = "%s が お気に入りだった" % _place_text(String(r["like"]))
	elif bool(r.get("baby", false)):
		extra = "おとなに なる前に いってしまった"
	return "%s。%s" % [line, extra] if extra != "" else line + "。"


## くわしい 行(家族・なかよし・子ども・光・すきな場所・こわい場所・さいご)
static func details(r: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var fa := String(r.get("father", ""))
	var mo := String(r.get("mother", ""))
	if fa != "" or mo != "":
		out.append("パパ %s・ママ %s" % [fa if fa != "" else "?", mo if mo != "" else "?"])
	elif String(r.get("origin", "")) == "sea":
		out.append("海から ながれついた")
	else:
		out.append("はじめから 水そうに いた")
	var friends: Array = r.get("friends", [])
	out.append("なかよし:%s" % "・".join(friends) if not friends.is_empty() else "なかよし:とくに いなかった")
	var kids := int(r.get("kids", 0))
	if kids > 0:
		out.append("子ども %d匹" % kids)
	out.append("光:%s色・%s" % [r.get("glow", "?"), r.get("rhythm", "")])
	if String(r.get("rare", "")) != "":
		out.append("めずらしい すがた:%s" % r["rare"])
	if String(r.get("like", "")) != "":
		out.append("すきだった 場所:%s" % _place_text(String(r["like"])))
	if String(r.get("fear", "")) != "":
		out.append("こわかった 場所:%s" % _place_text(String(r["fear"])))
	if float(r.get("trust_peak", 0.0)) >= 40.0:
		out.append("あなたの 手:なついていた")
	elif float(r.get("trust", 0.0)) <= -30.0:
		out.append("あなたの 手:こわがっていた")
	out.append("さいご:%s" % r.get("how", ""))
	return out


## できごと(新しい 6 つまで)
static func story_lines(r: Dictionary, n: int = 6) -> PackedStringArray:
	var out := PackedStringArray()
	var st: Array = r.get("story", [])
	var from := maxi(st.size() - n, 0)
	if from > 0 and not st.is_empty():
		# さいしょ(うまれた)は いつも 出す
		out.append("%d日目  %s" % [int(st[0][0]), st[0][1]])
		if from > 1:
			out.append("   …")
		from = maxi(from, 1)
	for i in range(from, st.size()):
		out.append("%d日目  %s" % [int(st[i][0]), st[i][1]])
	return out


## 一覧の 1 行
static func list_line(r: Dictionary) -> String:
	var kind := "ポリプに もどった" if r.get("kind", "") == "polyp" else String(r.get("how", ""))
	return "%s %s  %d代目%s   %s   %s" % [r.get("name", "?"), ["♂", "♀"][int(r.get("sex", 0))], int(r.get("gen", 1)),
			"(%d回目)" % int(r["life"]) if int(r.get("life", 1)) > 1 else "", dates(r), kind]


## 思い出の わけ →「ごはんが あった ところ」「水草の かくれが」「サメに おいかけられた ところ」
static func _place_text(why: String) -> String:
	if why.ends_with("かくれが"):
		return why
	return why + " ところ"
