class_name OccMap
extends RefCounted
## FallingSandSim.occupancy_updated の中身(OCC_BLOCK×OCC_BLOCK セルごとの要約)を読むための薄いラッパー。
## ビットの並びは sand_sim.glsl の pass_occ を参照。

const B := FallingSandSim.OCC_BLOCK
## 画面の外は「壊れない壁が詰まっている」ものとして扱う
const OUTSIDE := 16 << 5

var size: Vector2i
var data: PackedInt32Array


func _init(s: Vector2i) -> void:
	size = s
	data.resize(s.x * s.y)


func set_data(d: PackedInt32Array) -> void:
	if d.size() >= size.x * size.y:
		data = d


func raw(b: Vector2i) -> int:
	if b.x < 0 or b.y < 0 or b.x >= size.x or b.y >= size.y:
		return OUTSIDE
	return data[b.y * size.x + b.x]


func block_of(cell: Vector2) -> Vector2i:
	return Vector2i(floori(cell.x / B), floori(cell.y / B))


static func center_of(b: Vector2i) -> Vector2:
	return (Vector2(b) + Vector2(0.5, 0.5)) * B


static func solid(v: int) -> int:
	return v & 31


static func hard(v: int) -> int:
	return (v >> 5) & 31


static func powder(v: int) -> int:
	return (v >> 10) & 31


static func liquid(v: int) -> int:
	return (v >> 15) & 31


## 液体の平均温度(℃)。液体がなければ NAN
static func liquid_temp(v: int) -> float:
	var t8 := (v >> 24) & 255
	return NAN if t8 == 0 else t8 / 255.0 * 140.0 - 20.0


static func hot(v: int) -> bool:
	return (v >> 20) & 1 != 0


static func food(v: int) -> bool:
	return (v >> 22) & 1 == 1


static func elec(v: int) -> bool:
	return (v >> 21) & 1 != 0


## 電気を通す固体(金属)が入っている
static func metal(v: int) -> bool:
	return (v >> 23) & 1 != 0
