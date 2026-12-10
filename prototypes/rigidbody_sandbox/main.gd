extends Node2D
## ゲーム全体の管理:入力、オブジェクト生成、HUD。

const BOX_SIZE_RANGE := Vector2(30, 80)
const BALL_SIZE_RANGE := Vector2(24, 70)

@onready var props: Node2D = $Props
@onready var grabber: Grabber = $Grabber
@onready var hud_label: Label = $HUD/Label

var current_shape: PhysicsProp.ShapeType = PhysicsProp.ShapeType.BOX
var slow_motion: bool = false
var physics_paused: bool = false


func _ready() -> void:
	_setup_input_actions()
	Engine.time_scale = 1.0
	PhysicsServer2D.set_active(true)
	_spawn_initial_stack()


# ---------- 入力 ----------

func _setup_input_actions() -> void:
	# プロジェクト設定 > インプットマップ に移してもOK
	_add_key_action("select_box", KEY_1)
	_add_key_action("select_ball", KEY_2)
	_add_key_action("reset", KEY_R)
	_add_key_action("toggle_pause", KEY_P)
	_add_key_action("toggle_slow", KEY_T)
	_add_key_action("clear_all", KEY_C)


func _add_key_action(action: StringName, key: Key) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var pos := get_global_mouse_position()
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				# 物体の上ならつかむ、何もなければ生成
				if not grabber.try_grab(pos):
					spawn_prop(current_shape, pos)
			else:
				grabber.release()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var target := grabber.body_at(pos)
			if target:
				if target == grabber.body:
					grabber.release()
				target.queue_free()
		return

	if event.is_action_pressed("select_box"):
		current_shape = PhysicsProp.ShapeType.BOX
	elif event.is_action_pressed("select_ball"):
		current_shape = PhysicsProp.ShapeType.CIRCLE
	elif event.is_action_pressed("reset"):
		get_tree().reload_current_scene()
	elif event.is_action_pressed("toggle_pause"):
		physics_paused = not physics_paused
		PhysicsServer2D.set_active(not physics_paused)
	elif event.is_action_pressed("toggle_slow"):
		slow_motion = not slow_motion
		Engine.time_scale = 0.25 if slow_motion else 1.0
	elif event.is_action_pressed("clear_all"):
		grabber.release()
		for child in props.get_children():
			child.queue_free()


# ---------- 生成 ----------

func spawn_prop(type: PhysicsProp.ShapeType, pos: Vector2) -> PhysicsProp:
	var size: Vector2
	if type == PhysicsProp.ShapeType.BOX:
		size = Vector2(randf_range(BOX_SIZE_RANGE.x, BOX_SIZE_RANGE.y), randf_range(BOX_SIZE_RANGE.x, BOX_SIZE_RANGE.y))
	else:
		var d := randf_range(BALL_SIZE_RANGE.x, BALL_SIZE_RANGE.y)
		size = Vector2(d, d)
	var color := Color.from_hsv(randf(), 0.55, 0.95)
	var prop := PhysicsProp.create(type, pos, size, color)
	if type == PhysicsProp.ShapeType.CIRCLE:
		prop.bounce = 0.4
	props.add_child(prop)
	return prop


func _spawn_initial_stack() -> void:
	# 地面の上にピラミッド状に箱を積む
	var block := 44.0
	var base_y := 680.0 - block / 2.0
	var center_x := 800.0
	var rows := 6
	for row: int in rows:
		var count := rows - row
		for i: int in count:
			var x := center_x + (i - (count - 1) / 2.0) * block
			var y := base_y - row * block
			var prop := PhysicsProp.create(PhysicsProp.ShapeType.BOX, Vector2(x, y), Vector2(block - 2, block - 2), Color.from_hsv(0.08 + row * 0.03, 0.6, 0.95))
			props.add_child(prop)


# ---------- HUD ----------

func _process(_delta: float) -> void:
	var shape_name := "箱" if current_shape == PhysicsProp.ShapeType.BOX else "ボール"
	var status := ""
	if physics_paused:
		status += "  [一時停止]"
	if slow_motion:
		status += "  [スロー]"
	hud_label.text = "生成: %s   物体数: %d   FPS: %d%s\n左クリック: 生成/つかむ  右クリック: 削除  1/2: 形切替  P: 一時停止  T: スロー  C: 全消去  R: リセット" % [
		shape_name, props.get_child_count(), Engine.get_frames_per_second(), status
	]
