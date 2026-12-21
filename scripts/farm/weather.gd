extends RefCounted
## 天気の めぐり。おだやかな 時期と あれる 時期が 数日ごとに 入れかわり、出来事(EVENTS)は その中で きまる。
##   - おだやかな 時期:出来事は めったに ない(あっても 軽い物だけ:EVENTS の さいしょの日が 2 の物)
##   - あれる 時期:ほとんど 毎日 出来事が ある(重い物も)
##   - きょう から 2日先まで 予報する(左上に 出る)。1日目は いつも おだやか
##   - きびしさ(のんびり / ふつう / きびしい)で 時期の 長さと おきやすさが かわる。ポーズ画面で えらぶ

const LEVEL_NAMES := ["のんびり", "ふつう", "きびしい"]
const LEVEL_HINTS := [
	"出来事は たまに。あれる 時期は みじかく、おだやかな 日が 長く つづく",
	"おだやかな 時期と あれる 時期が かわりばんこ",
	"ほとんど 毎日 なにかが おきる(前の 遊び方)",
]
## 時期の 長さ(日)[みじかい, ながい]
const CALM_LEN := [[3, 5], [2, 4], [1, 1]]
const ROUGH_LEN := [[1, 2], [2, 3], [4, 6]]
## 1日に 出来事が おきる 確率(おだやかな 時期 / あれる 時期)
const CALM_P := [0.0, 0.15, 0.7]
const ROUGH_P := [0.6, 0.85, 1.0]
## 予報する 日数(きょう + 2日先)
const AHEAD := 3

var level: int = 1
## 予定:[[日, 出来事の id(""= おだやか), あれる 時期か]](きょう から 日の 順)
var days: Array = []
var _rough: bool = false     ## さいごに 予定した 日の 時期
var _left: int = 0           ## その 時期の のこり 日数(さいごに 予定した 日の 次から)
var _last: String = ""       ## さいごに 予定した 出来事
var _recent: Array = []      ## さいごに 予定した 出来事 2 つ(同じ物は つづけて 来ない。サメの あとに また サメ、に ならない)


func reset(lv: int) -> void:
	level = clampi(lv, 0, 2)
	days.clear()
	_rough = false
	_left = 0
	_last = ""
	_recent.clear()


## きょう から AHEAD 日ぶんの 予定を そろえる(すぎた 日は すてる)
func plan(today: int, events: Dictionary, rng: RandomNumberGenerator) -> void:
	while not days.is_empty() and int(days[0][0]) < today:
		days.pop_front()
	var next := today if days.is_empty() else int(days[-1][0]) + 1
	while days.size() < AHEAD:
		days.append(_plan_day(next, events, rng))
		next += 1


func _plan_day(d: int, events: Dictionary, rng: RandomNumberGenerator) -> Array:
	if d <= 1:
		# 1日目は おだやか(そこから おだやかな 時期が はじまる)
		_rough = false
		_left = _span(false, rng) - 1
		return [d, "", false]
	if _left <= 0:
		_rough = not _rough
		_left = _span(_rough, rng)
	_left -= 1
	var p: float = ROUGH_P[level] if _rough else CALM_P[level]
	var id := ""
	if rng.randf() < p:
		id = _pick(d, events, not _rough and level < 2, rng)
	if id != "":
		_last = id
		_recent.append(id)
		while _recent.size() > 2:
			_recent.pop_front()
	return [d, id, _rough]


func _span(rough: bool, rng: RandomNumberGenerator) -> int:
	var r: Array = ROUGH_LEN[level] if rough else CALM_LEN[level]
	return rng.randi_range(int(r[0]), int(r[1]))


## 出来事を えらぶ。mild なら 軽い物(さいしょの日が 2 の物)だけ
func _pick(d: int, events: Dictionary, mild: bool, rng: RandomNumberGenerator) -> String:
	var pool := []
	for id in events:
		var first := int(events[id][3])
		if d >= first and id != _last and not _recent.has(id) and (not mild or first <= 2):
			pool.append(id)
	if pool.is_empty():
		return ""
	return pool[rng.randi_range(0, pool.size() - 1)]


## その日の 予定 [出来事, あれる 時期か](予定に ない日は おだやか)
func on(d: int) -> Array:
	for e in days:
		if int(e[0]) == d:
			return [e[1], e[2]]
	return ["", false]


func event_on(d: int) -> String:
	return String(on(d)[0])


## きびしさを かえる。きょうと あしたは 予報どおり(もう 知らせた)、その先を たて直す
func set_level(lv: int, today: int, events: Dictionary, rng: RandomNumberGenerator) -> void:
	level = clampi(lv, 0, 2)
	var keep := today + 1
	while not days.is_empty() and int(days[-1][0]) > keep:
		days.pop_back()
	if not days.is_empty():
		_rough = bool(days[-1][2])
		_last = String(days[-1][1]) if String(days[-1][1]) != "" else _last
		var ids := []
		for e in days:
			if String(e[1]) != "":
				ids.append(String(e[1]))
		if not ids.is_empty():
			_recent = ids.slice(-2)
	_left = mini(_left, _span(_rough, rng))
	plan(today, events, rng)


## いまの 時期の 名前と、あと 何日 つづくか(予定の 中で 数える)
func spell_text(today: int) -> String:
	var r: bool = bool(on(today)[1])
	var n := 0
	for e in days:
		if int(e[0]) >= today and bool(e[2]) == r:
			n += 1
		elif int(e[0]) >= today:
			break
	var name := "あれる 時期" if r else "おだやかな 時期"
	if n >= days.size():
		return "%s(しばらく つづきそう)" % name
	return "%s(あと %d日)" % [name, n]


func to_dict() -> Dictionary:
	return { "level": level, "days": days.duplicate(true), "rough": _rough, "left": _left, "last": _last, "recent": _recent.duplicate() }


func from_dict(d: Dictionary, default_level: int) -> void:
	reset(int(d.get("level", default_level)))
	days = (d.get("days", []) as Array).duplicate(true)
	_rough = bool(d.get("rough", false))
	_left = int(d.get("left", 0))
	_last = String(d.get("last", ""))
	_recent = (d.get("recent", [_last] if _last != "" else []) as Array).duplicate()
	if days.is_empty() and not d.has("rough"):
		# 天気の きろくが ない 古いセーブ:おだやかな 時期から はじめる
		_rough = true
		_left = 0
