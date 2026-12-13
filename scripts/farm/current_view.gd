extends Node2D
## 水流を見えるようにする(KurageFarm が使う)。
##   ただよう ちり:水の中に小さな ちり(1セルのドット)を まき、流れに乗せて動かす。流れが速いほど はっきり見える
##   矢印:水流ツールを持っている間は、流れの向きと強さを ドットの矢印で出す

const MOTES := 320
const ARROW_EVERY := 2         # 矢印を出す間隔(水流のマス)

var field: CurrentField
var cell_scale: float = 4.0
var show_arrows: bool = false
var _motes: PackedVector2Array = PackedVector2Array()
var _life: PackedFloat32Array = PackedFloat32Array()
var _rng := RandomNumberGenerator.new()


func setup(f: CurrentField, scale: float) -> void:
	field = f
	cell_scale = scale
	z_index = 5
	_rng.randomize()
	_motes.resize(MOTES)
	_life.resize(MOTES)
	for i in MOTES:
		_life[i] = 0.0


func _process(delta: float) -> void:
	if field == null:
		return
	var dt := minf(delta, 1.0 / 30.0)
	for i in MOTES:
		_life[i] -= dt
		var p := _motes[i]
		if _life[i] <= 0.0 or not _in_water(p):
			if not _respawn(i):
				continue
			p = _motes[i]
		_motes[i] = p + field.sample(p) * dt
	queue_redraw()


func _in_water(p: Vector2) -> bool:
	var x := floori(p.x / CurrentField.CELL)
	var y := floori(p.y / CurrentField.CELL)
	if x < 0 or y < 0 or x >= field.gw or y >= field.gh:
		return false
	return field.kind[y * field.gw + x] == CurrentField.Kind.WATER


func _respawn(i: int) -> bool:
	if field.water.is_empty():
		_life[i] = 0.5
		return false
	var c := field.water[_rng.randi_range(0, field.water.size() - 1)]
	var x := c % field.gw
	var y := c / field.gw
	_motes[i] = Vector2(x + _rng.randf(), y + _rng.randf()) * CurrentField.CELL
	_life[i] = _rng.randf_range(2.0, 5.0)
	return true


func _draw() -> void:
	if field == null:
		return
	var s := cell_scale
	for i in MOTES:
		if _life[i] <= 0.0:
			continue
		var p := _motes[i]
		var sp := field.sample(p).length()
		# 流れが速いほど見える。生まれた直後と消える前は薄く
		var a := clampf(sp / 30.0, 0.0, 0.7) * clampf(_life[i], 0.0, 1.0)
		if a < 0.03:
			continue
		draw_rect(Rect2(p.floor() * s, Vector2(s, s)), Color(0.8, 0.95, 1.2, a))
	if not show_arrows:
		return
	for y in range(0, field.gh, ARROW_EVERY):
		for x in range(0, field.gw, ARROW_EVERY):
			var i := y * field.gw + x
			if field.kind[i] != CurrentField.Kind.WATER:
				continue
			var vv := Vector2(field.v[i * 2], field.v[i * 2 + 1])
			var l := vv.length()
			var c := (Vector2(x, y) + Vector2(0.5, 0.5)) * CurrentField.CELL
			if l < 1.0:
				draw_rect(Rect2(c.floor() * s, Vector2(s, s)), Color(1, 1, 1, 0.12))
				continue
			# 長さは速さしだい(最大 7 セル)。先っぽほど明るい
			var n := clampi(roundi(l / 6.0), 1, 7)
			var d := vv / l
			for k in n + 1:
				var q := (c + d * k).floor()
				draw_rect(Rect2(q * s, Vector2(s, s)), Color(0.75, 0.95, 1.2, 0.18 + 0.5 * float(k) / n))
