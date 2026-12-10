class_name TempReadout
extends Node2D
## マウスの下のセルの物質と温度を、カーソルの横に小さく表示する。
## シミュレーターの inspect_cell でそのセルを毎フレーム読み出してもらう(1フレーム遅れで届く)。
## 使い方:add_child してから setup(sim, UI の上かどうかを返す Callable(画面の座標を受け取る))
## 文字は画面に重ねる層に置くので、カメラで拡大縮小しても大きさは変わらない

const OFFSET := Vector2(26, 18)

var sim: FallingSandSim
var _blocked: Callable
var _label: Label
var _mat: int = -1
var _temp: float = 20.0
var _shown: float = 20.0
var _fresh: bool = false


func setup(s: FallingSandSim, blocked: Callable) -> void:
	sim = s
	_blocked = blocked
	sim.cell_inspected.connect(_on_inspected)


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_constant_override("outline_size", 7)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.visible = false
	layer.add_child(_label)


func _process(delta: float) -> void:
	if sim == null:
		return
	# 世界の座標(セルを調べる)と、画面の座標(文字を置く・UI の上か調べる)
	var cell := Vector2i((get_global_mouse_position() / SimView.CELL_SCALE).floor())
	var mouse := _label.get_global_mouse_position()
	var inside := cell.x >= 0 and cell.y >= 0 and cell.x < sim.width and cell.y < sim.height
	var blocked: bool = _blocked.is_valid() and _blocked.call(mouse)
	if not inside or blocked:
		sim.inspect_cell = Vector2i(-1, -1)
		_label.visible = false
		_fresh = false
		return
	sim.inspect_cell = cell
	if not _fresh:
		return
	# 動いている粒で数字がちらつかないよう、同じ物質の間はなめらかに追いかける
	_shown = lerpf(_shown, _temp, minf(delta * 12.0, 1.0))
	_label.text = "%s  %d℃" % [_name_of(_mat), roundi(_shown)]
	_label.add_theme_color_override("font_color", color_of(_shown))
	_label.position = mouse + OFFSET
	# 画面の端では反対側に出す
	var size := _label.get_combined_minimum_size()
	if _label.position.x + size.x > 1910.0:
		_label.position.x = mouse.x - OFFSET.x - size.x
	if _label.position.y + size.y > 1070.0:
		_label.position.y = mouse.y - OFFSET.y - size.y
	_label.visible = true


func _on_inspected(mat: int, temp: float) -> void:
	if mat != _mat or not _fresh:
		_shown = temp
	_mat = mat
	_temp = temp
	_fresh = true


static func _name_of(mat: int) -> String:
	if mat == 0:
		return "空気"
	if mat == MaterialDB.id_of("body"):
		return "くらげ"
	var all := MaterialDB.all()
	if mat < all.size():
		var l: String = all[mat]["label"]
		return l if l != "" else String(all[mat]["name"])
	return "?"


## 温度の色:冷たいと青、ふつうは白、熱いと黄 → 橙 → 赤(とても熱いと光る)
static func color_of(t: float) -> Color:
	if t < 0.0:
		return Color(0.55, 0.8, 1.4).lerp(Color(0.85, 0.92, 1.1), clampf((t + 40.0) / 40.0, 0.0, 1.0))
	if t < 35.0:
		return Color(0.92, 0.95, 1.0)
	if t < 100.0:
		return Color(1.3, 1.15, 0.5).lerp(Color(1.5, 0.7, 0.3), (t - 35.0) / 65.0)
	return Color(1.5, 0.7, 0.3).lerp(Color(2.2, 0.45, 0.3), clampf((t - 100.0) / 900.0, 0.0, 1.0))
