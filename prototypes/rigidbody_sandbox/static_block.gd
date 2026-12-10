@tool
class_name StaticBlock
extends StaticBody2D
## 動かない足場・壁。エディタ上で size を変えると見た目と当たり判定が両方更新される。

@export var size: Vector2 = Vector2(200, 40):
	set(value):
		size = value
		_rebuild()
@export var color: Color = Color(0.35, 0.38, 0.45):
	set(value):
		color = value
		queue_redraw()
@export_range(0.0, 1.0) var friction: float = 0.8:
	set(value):
		friction = value
		_rebuild()
@export_range(0.0, 1.0) var bounce: float = 0.0:
	set(value):
		bounce = value
		_rebuild()

var _shape_node: CollisionShape2D


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _shape_node == null:
		_shape_node = CollisionShape2D.new()
		add_child(_shape_node)
	var rect := RectangleShape2D.new()
	rect.size = size
	_shape_node.shape = rect

	var mat := PhysicsMaterial.new()
	mat.friction = friction
	mat.bounce = bounce
	physics_material_override = mat
	queue_redraw()


func _draw() -> void:
	var r := Rect2(-size / 2.0, size)
	draw_rect(r, color)
	draw_rect(r, color.lightened(0.25), false, 2.0)
