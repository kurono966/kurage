extends Node2D
## マウス位置にブラシの範囲を描く。直線・矩形を置いている途中ならその形も描く。

enum Kind { BRUSH, EXPLODE, WIND, SUCTION }

var kind: int = Kind.BRUSH
var radius: float = 15.0
var erase: bool = false
## 直線・矩形のドラッグ中:始点(このノードからの相対位置)。null なら描かない
var anchor: Variant = null
var rect_mode: bool = false
## 風の向き(ピクセル)
var wind_dir: Vector2 = Vector2.ZERO


func _draw() -> void:
	var c := Color(1, 1, 1, 0.28)
	match kind:
		Kind.EXPLODE:
			c = Color(1.0, 0.6, 0.25, 0.55)
		Kind.WIND:
			c = Color(0.55, 0.85, 1.0, 0.45)
		Kind.SUCTION:
			c = Color(0.75, 0.6, 1.0, 0.55)
	if erase:
		c = Color(1.0, 0.45, 0.4, 0.5)

	if anchor != null:
		var a: Vector2 = anchor
		if rect_mode:
			var r := Rect2(a, -a).abs()
			draw_rect(r, Color(c, 0.12), true)
			draw_rect(r, Color(c, 0.7), false, 1.0)
		else:
			draw_line(a, Vector2.ZERO, Color(c, 0.35), radius * 2.0)
			draw_line(a, Vector2.ZERO, Color(c, 0.8), 1.0)
		draw_circle(a, 2.0, Color(c, 0.8))
		draw_circle(Vector2.ZERO, 2.0, Color(c, 0.8))
		return

	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, c, 1.0, true)
	draw_circle(Vector2.ZERO, 1.5, Color(c, 0.6))
	if kind == Kind.EXPLODE:
		draw_arc(Vector2.ZERO, radius * 1.6, 0.0, TAU, 48, Color(c, 0.2), 1.0, true)
	elif kind == Kind.SUCTION:
		for i in 4:
			var ang := Time.get_ticks_msec() * 0.004 + i * TAU / 4.0
			draw_arc(Vector2.ZERO, radius * 0.6, ang, ang + 0.8, 12, Color(c, 0.5), 1.0, true)
	elif kind == Kind.WIND and wind_dir.length() > 1.0:
		var d := wind_dir.normalized() * radius * 0.8
		draw_line(-d, d, Color(c, 0.8), 1.5)
		draw_line(d, d - d.rotated(0.5) * 0.35, Color(c, 0.8), 1.5)
		draw_line(d, d - d.rotated(-0.5) * 0.35, Color(c, 0.8), 1.5)
