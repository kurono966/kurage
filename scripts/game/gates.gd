extends Node2D
## 入口と出口の目印、置けない範囲の表示。座標は画面のピクセル。

var entry: Vector2 = Vector2(-999, -999)
var exit: Vector2 = Vector2(-999, -999)
var entry_radius: float = 0.0
var exit_radius: float = 0.0
## くらげのまわりの置けない範囲: [[中心, 半径], ...]
var zones: Array = []
var show_zones: bool = false


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var font := ThemeDB.fallback_font

	# 出口:くらげが目指す場所。あたたかい色で脈打つ
	for i in 4:
		var r := 22.0 + i * 12.0 + fmod(t * 20.0 + i * 12.0, 12.0)
		var a := 0.55 - i * 0.12
		draw_arc(exit, r, 0, TAU, 48, Color(1.6, 1.1, 0.5, a), 2.0, true)
	draw_circle(exit, 14.0, Color(1.8, 1.3, 0.6, 0.5))
	_label(font, exit + Vector2(0, -78), "でぐち", Color(1.3, 1.0, 0.6, 0.9))

	# 入口:青いうず
	for i in 3:
		var ang := t * 2.0 + i * TAU / 3.0
		draw_arc(entry, 30.0, ang, ang + 1.6, 16, Color(0.6, 1.0, 1.6, 0.6), 3.0, true)
	_label(font, entry + Vector2(0, -60), "いりぐち", Color(0.7, 0.95, 1.3, 0.8))

	if show_zones:
		_dashed(entry, entry_radius, Color(1.0, 0.4, 0.4, 0.35))
		_dashed(exit, exit_radius, Color(1.0, 0.4, 0.4, 0.35))
		for z in zones:
			_dashed(z[0], z[1], Color(1.0, 0.4, 0.4, 0.25))


func _label(font: Font, p: Vector2, text: String, col: Color) -> void:
	var size := 22
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string_outline(font, p - Vector2(w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.6))
	draw_string(font, p - Vector2(w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _dashed(c: Vector2, r: float, col: Color) -> void:
	var n := maxi(int(r / 6.0), 12)
	for i in n:
		if i % 2 == 0:
			var a0 := i * TAU / n
			draw_arc(c, r, a0, a0 + TAU / n, 4, col, 1.5, true)
