extends Node2D
## 爆発の衝撃波:一瞬の閃光と、広がって消える光の輪。
## 色は 1 を超える HDR なので Glow がかかる。加算合成で描く。

const DURATION := 0.5
const FLASH_TIME := 0.12

var radius: float = 60.0
var _t: float = 0.0


func _ready() -> void:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = mat
	z_index = 5


func _process(delta: float) -> void:
	_t += delta
	if _t >= DURATION:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var u := _t / DURATION
	var ease_out := 1.0 - pow(1.0 - u, 3.0)
	var r := radius * (0.25 + 1.6 * ease_out)
	var fade := 1.0 - u
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 96, Color(1.6, 1.3, 1.0, fade * 0.9), maxf(1.0, 10.0 * fade), true)
	draw_arc(Vector2.ZERO, r * 0.82, 0.0, TAU, 96, Color(1.0, 0.55, 0.25, fade * 0.35), maxf(1.0, 18.0 * fade), true)
	if _t < FLASH_TIME:
		var f := 1.0 - _t / FLASH_TIME
		draw_circle(Vector2.ZERO, radius * 0.9, Color(2.2, 1.6, 0.9, f * 0.55))
