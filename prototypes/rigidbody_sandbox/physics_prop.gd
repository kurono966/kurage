class_name PhysicsProp
extends RigidBody2D
## 物理演算で動くオブジェクト。形・サイズ・密度などをパラメータで決め、
## 当たり判定と描画をコードで生成する(画像素材なしで動く)。

enum ShapeType { BOX, CIRCLE }

## 画面外にこの距離以上落ちたら自動で消える
const KILL_Y := 3000.0

@export var shape_type: ShapeType = ShapeType.BOX
## BOX は幅×高さ、CIRCLE は size.x を直径として使う
@export var size: Vector2 = Vector2(48, 48)
@export var color: Color = Color(0.9, 0.6, 0.3)
## 面積あたりの重さ(質量 = density × 面積 / 1000)
@export var density: float = 1.0
@export_range(0.0, 1.0) var friction: float = 0.6
@export_range(0.0, 1.0) var bounce: float = 0.1

## つかまれている間は true(見た目のハイライト用)
var highlighted: bool = false:
	set(value):
		highlighted = value
		queue_redraw()


static func create(type: ShapeType, pos: Vector2, prop_size: Vector2, prop_color: Color) -> PhysicsProp:
	var prop := PhysicsProp.new()
	prop.shape_type = type
	prop.size = prop_size
	prop.color = prop_color
	prop.position = pos
	return prop


func _ready() -> void:
	var col := CollisionShape2D.new()
	var area: float
	match shape_type:
		ShapeType.BOX:
			var rect := RectangleShape2D.new()
			rect.size = size
			col.shape = rect
			area = size.x * size.y
		ShapeType.CIRCLE:
			var circle := CircleShape2D.new()
			circle.radius = size.x / 2.0
			col.shape = circle
			area = PI * pow(size.x / 2.0, 2)
	add_child(col)

	mass = maxf(density * area / 1000.0, 0.05)

	var mat := PhysicsMaterial.new()
	mat.friction = friction
	mat.bounce = bounce
	physics_material_override = mat

	continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	queue_redraw()


func _physics_process(_delta: float) -> void:
	if global_position.y > KILL_Y:
		queue_free()


func _draw() -> void:
	var fill := color.lightened(0.3) if highlighted else color
	var edge := color.darkened(0.4)
	match shape_type:
		ShapeType.BOX:
			var r := Rect2(-size / 2.0, size)
			draw_rect(r, fill)
			draw_rect(r, edge, false, 2.0)
		ShapeType.CIRCLE:
			var radius := size.x / 2.0
			draw_circle(Vector2.ZERO, radius, fill)
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, edge, 2.0)
			# 回転が見えるように半径の線を描く
			draw_line(Vector2.ZERO, Vector2(radius, 0), edge, 2.0)
