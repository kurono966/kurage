extends RefCounted
## 観察ノート:水そうの できごとを 日ごとに 書きとめる(古い順。いっぱいに なったら 古い物から 消す)。
## 種類:find(発見)・research(研究)・life(いのち:誕生・死・ポリプ・けんか など)・event(天気などの 出来事)

const MAX := 400
const KINDS := ["find", "research", "life", "event"]
const KIND_NAMES := { "find": "発見", "research": "研究", "life": "いのち", "event": "出来事" }
const KIND_COLORS := {
	"find": Color(1.0, 0.85, 0.5),
	"research": Color(0.55, 0.95, 0.6),
	"life": Color(1.0, 0.72, 0.86),
	"event": Color(0.6, 0.85, 1.0),
}

var entries: Array = []           ## [日, 種類, 文]
var unread: int = 0               ## まだ ノートを 開いて 見ていない 数

signal added(entry: Array)


func reset() -> void:
	entries.clear()
	unread = 0


func add(day: int, kind: String, text: String) -> void:
	var e := [day, kind, text]
	entries.append(e)
	if entries.size() > MAX:
		entries.pop_front()
	unread += 1
	added.emit(e)


## kind が "" なら ぜんぶ
func count(kind: String = "") -> int:
	if kind == "":
		return entries.size()
	var n := 0
	for e in entries:
		if e[1] == kind:
			n += 1
	return n


func to_array() -> Array:
	return entries.duplicate(true)


func from_array(a: Array) -> void:
	reset()
	for e in a:
		if e is Array and (e as Array).size() >= 3 and KINDS.has(String(e[1])):
			entries.append([int(e[0]), String(e[1]), String(e[2])])
