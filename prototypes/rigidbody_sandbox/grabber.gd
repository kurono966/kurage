class_name Grabber
extends Node2D
## マウスで RigidBody2D をつかんで引っぱる。
## 位置を直接書き換えず「バネ+ダンパー」の力を加えるので、ほかの物体と自然にぶつかる。

## バネの強さ(大きいほどマウスにぴったり付いてくる)
@export var stiffness: float = 400.0
## 減衰(大きいほど揺れが収まりやすい)
@export var damping: float = 35.0
## つかんでいる間の回転の減衰
@export var angular_damping: float = 4.0

var body: RigidBody2D = null
var _local_anchor: Vector2 = Vector2.ZERO


## pos(ワールド座標)にある RigidBody2D を返す。なければ null。
func body_at(pos: Vector2) -> RigidBody2D:
	var params := PhysicsPointQueryParameters2D.new()
	params.position = pos
	params.collide_with_bodies = true
	for hit in get_world_2d().direct_space_state.intersect_point(params, 8):
		if hit.collider is RigidBody2D:
			return hit.collider
	return null


func try_grab(pos: Vector2) -> bool:
	var target := body_at(pos)
	if target == null:
		return false
	release()
	body = target
	_local_anchor = body.to_local(pos)
	body.sleeping = false
	if body is PhysicsProp:
		body.highlighted = true
	return true


func release() -> void:
	if is_instance_valid(body) and body is PhysicsProp:
		body.highlighted = false
	body = null
	queue_redraw()


func is_grabbing() -> bool:
	return is_instance_valid(body)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(body):
		body = null
		return
	var anchor := body.to_global(_local_anchor)
	var offset := anchor - body.global_position
	# つかんだ点の速度 = 重心速度 + 角速度 × 半径
	var point_vel := body.linear_velocity + Vector2(-offset.y, offset.x) * body.angular_velocity
	var target := get_global_mouse_position()
	var force := ((target - anchor) * stiffness - point_vel * damping) * body.mass
	body.apply_force(force, offset)
	body.angular_velocity *= maxf(1.0 - angular_damping * delta, 0.0)


func _process(_delta: float) -> void:
	if is_grabbing():
		queue_redraw()


func _draw() -> void:
	if not is_grabbing():
		return
	var anchor := body.to_global(_local_anchor)
	var mouse := get_global_mouse_position()
	draw_line(anchor, mouse, Color(1, 1, 1, 0.6), 2.0)
	draw_circle(anchor, 4.0, Color.WHITE)
