class_name KurageGame
extends Node2D
## ゲーム「くらげちゃん通せんぼ」。
## くらげちゃんは入口から出口へふよふよ泳いでいく。物理の物質を置いて時間切れまで通せんぼすればステージクリア。
## クリアするたびにごほうび(新しい物質・道具・強化)を1つえらび、くらげはだんだん強く・多くなる。
## 出口まで通られるとハートが減り、なくなったらおしまい(ローグライト)。

const Shockwave := preload("res://scripts/shockwave.gd")
const BrushCursor := preload("res://scripts/brush_cursor.gd")
const CELL := SimView.CELL_SCALE
const SAVE_PATH := "user://kurage.cfg"

enum Phase { PREP, PLAY, CLEAR, OVER }
enum Tool { MATERIAL, BOMB, WIND }

const MODIFIERS := {
	"wind": "かぜの日:よこ風がふいている",
	"rain": "あめの日:空から水がふってくる",
	"upside": "さかさまの日:重力が上むき",
	"lava": "マグマの日:溶岩だまりが多い",
}

## くらげ・入口・出口のまわりの置けない範囲(セル)
const JELLY_NO_BUILD := 7.0
const ENTRY_NO_BUILD := 20.0
const EXIT_NO_BUILD := 16.0

@onready var display: TextureRect = $Display
@onready var gates: Node2D = $Gates
@onready var jellies_root: Node2D = $Jellies
@onready var popups: Node2D = $Popups
@onready var brush_cursor: Node2D = $BrushCursor
@onready var hud: GameHUD = $HUD

var sim: FallingSandSim
var occ: OccMap
var field: PackedInt32Array = PackedInt32Array()
var entry_cell: Vector2
var exit_cell: Vector2
var run: RunState
var rng := RandomNumberGenerator.new()
var phase: int = Phase.PREP
var modifier: String = ""
var tool: int = Tool.MATERIAL
var material_name: String = "sand"

var ink: float = 0.0
var bombs: int = 0
var gravity_left: int = 0
var prep_left: float = 0.0
var time_left: float = 0.0
var _time_total: float = 1.0
var _elapsed: float = 0.0
var _spawn_queue: Array[Dictionary] = []
var _goals: Array[Vector2i] = []
var _builder: StageBuilder

var _path_task: int = -1
var _path_result: PackedInt32Array = PackedInt32Array()
var _path_timer: float = 0.0

var _painting: bool = false
var _erasing: bool = false
var _sucking: bool = false
var _shape_anchor: Variant = null
var _shape_rect: bool = false
var _shape_erase: bool = false
var _mouse_prev: Vector2 = Vector2.ZERO
var _mouse_vel: Vector2 = Vector2.ZERO
var _forbidden: bool = false

var _counts_last: PackedInt32Array = PackedInt32Array()
var _charge_window: float = 0.0
var _charge_mat: int = -1
var _shake: float = 0.0
var _rain_timer: float = 0.0
var _user_paused: bool = false
var _stage_hearts_lost: int = 0
## 報酬画面に出している候補
var _last_rewards: Array[Dictionary] = []
var _ink_warn: float = 0.0


func _ready() -> void:
	UiStyle.apply(self)
	sim = SimView.create(self, display)
	move_child(sim, 0)
	sim.occupancy_enabled = true
	sim.brush_flags = FallingSandSim.STAMP_KEEP_WALLS
	occ = OccMap.new(sim.occ_size)
	sim.occupancy_updated.connect(func(d: PackedInt32Array) -> void: occ.set_data(d))
	sim.stats_updated.connect(_on_stats)
	rng.randomize()
	_builder = StageBuilder.new(sim, rng)

	hud.material_selected.connect(func(n: String) -> void:
		material_name = n
		_set_tool(Tool.MATERIAL))
	hud.tool_selected.connect(_set_tool)
	hud.reward_chosen.connect(_on_reward)
	hud.resume_requested.connect(func() -> void: _set_paused(false))
	hud.retry_requested.connect(_new_run)
	hud.title_requested.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/title.tscn"))
	_new_run()


func _exit_tree() -> void:
	if _path_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_path_task)
		_path_task = -1


# ---------------- 進行 ----------------

func _new_run() -> void:
	_set_paused(false)
	run = RunState.new()
	material_name = run.materials[0]
	_start_stage()


func _start_stage() -> void:
	for j in jellies_root.get_children():
		j.queue_free()
	for p in popups.get_children():
		p.queue_free()
	sim.reset()
	sim.gravity = 0
	sim.wind = Vector2.ZERO
	modifier = ""
	if run.stage >= 3 and rng.randf() < 0.6:
		modifier = MODIFIERS.keys()[rng.randi_range(0, MODIFIERS.size() - 1)]
	var layout := _builder.build_stage(run.stage, modifier)
	entry_cell = layout["entry"]
	exit_cell = layout["exit"]
	match modifier:
		"wind":
			sim.wind = Vector2(0.3 if rng.randf() < 0.5 else -0.3, 0.0)
		"upside":
			sim.gravity = 1

	_goals.clear()
	var eb := occ.block_of(exit_cell)
	eb.x = clampi(eb.x, 1, occ.size.x - 2)
	for dy in range(-3, 4):
		for dx in range(-1, 2):
			_goals.append(Vector2i(clampi(eb.x + dx, 1, occ.size.x - 2), clampi(eb.y + dy, 1, occ.size.y - 2)))
	field = PackedInt32Array()
	_path_timer = 0.3

	ink = run.ink_max
	bombs = run.bombs_per_stage
	gravity_left = run.gravity_charges
	prep_left = run.prep_time
	_time_total = run.stage_time()
	time_left = _time_total
	_elapsed = 0.0
	_stage_hearts_lost = 0
	_spawn_queue = run.roster(rng)
	phase = Phase.PREP

	gates.entry = entry_cell * CELL
	gates.exit = exit_cell * CELL
	gates.entry_radius = ENTRY_NO_BUILD * CELL
	gates.exit_radius = EXIT_NO_BUILD * CELL
	hud.set_materials(run.materials, material_name)
	var who := []
	for s in _spawn_queue:
		who.append(Jelly.KIND_NAMES[s["kind"]])
	hud.show_banner("STAGE %d" % run.stage, ("%s\n" % MODIFIERS[modifier] if modifier != "" else "") + "やってくる:" + "、".join(who), 2.2)


func _spawn_jelly(kind: int) -> void:
	var j := Jelly.new()
	j.cell_scale = CELL
	j.world = self
	j.stun_mult = run.stun_mult
	j.setup(kind, entry_cell + Vector2(rng.randf_range(-3, 3), rng.randf_range(-6, 6)), run.stage)
	j.passed.connect(_on_jelly_passed)
	j.stunned.connect(func(_j: Jelly, _k: String) -> void:
		run.stuns += 1
		run.score += 25)
	jellies_root.add_child(j)


func _active_jellies() -> Array[Jelly]:
	var out: Array[Jelly] = []
	for c in jellies_root.get_children():
		var j := c as Jelly
		if j != null and not j.done and not j.sulking:
			out.append(j)
	return out


func _on_jelly_passed(_j: Jelly) -> void:
	run.hearts -= 1
	_stage_hearts_lost += 1
	_shake = minf(_shake + 0.6, 1.2)
	popup("とおられた…", exit_cell + Vector2(0, -20), Color(1.6, 0.6, 0.7))
	if run.hearts <= 0:
		_game_over()


func _stage_clear() -> void:
	phase = Phase.CLEAR
	for j in _active_jellies():
		j.sulk()
	_spawn_queue.clear()
	var bonus := 100 * run.stage
	run.score += bonus
	var title := "ステージ %d クリア!" % run.stage
	var sub := "くらげちゃんは ふてくされて帰っていった  +%d" % bonus
	if _stage_hearts_lost > 0:
		sub = "ちょっと通られたけど、なんとか耐えた  +%d" % bonus
	await get_tree().create_timer(1.4).timeout
	if phase != Phase.CLEAR or not is_inside_tree():
		return
	_last_rewards = run.offer_rewards(rng, 3)
	hud.show_rewards(title, sub, _last_rewards)


func _on_reward(index: int) -> void:
	if index < _last_rewards.size():
		run.apply_reward(_last_rewards[index])
	run.stage += 1
	_start_stage()


func _game_over() -> void:
	phase = Phase.OVER
	var best := load_best()
	var is_best := run.score > best
	if is_best:
		save_best(run.score)
	hud.show_game_over("とうたつ:STAGE %d\nSCORE %d\nびっくりさせた回数 %d" % [run.stage, run.score, run.stuns], is_best)


static func load_best() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return 0
	return int(cfg.get_value("score", "best", 0))


static func save_best(score: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("score", "best", score)
	cfg.save(SAVE_PATH)


# ---------------- くらげから呼ばれる ----------------

## 風・すいこみでくらげにかかる力(セル/秒)
func external_force(j: Jelly) -> Vector2:
	var f := sim.wind * 14.0
	if sim.tool_mode == FallingSandSim.FX_WIND:
		var d := j.cell_pos.distance_to(sim.tool_pos)
		if d < sim.tool_radius + j.radius:
			f += sim.tool_dir * 40.0 * (1.0 - d / (sim.tool_radius + j.radius))
	if _sucking and run.suction_level > 0:
		var to := sim.tool_pos - j.cell_pos
		var range_ := sim.tool_radius * 1.4
		var d := to.length()
		if d < range_ and d > 1.0:
			f += to / d * (14.0 + 10.0 * run.suction_level) * (1.0 - d / range_ * 0.6)
	return f


func on_ram(j: Jelly, front: Vector2) -> void:
	_shake = minf(_shake + 0.12, 1.0)
	if rng.randf() < 0.5:
		popup(["むぎゅっ", "えいっ", "どーん"][rng.randi_range(0, 2)], front, Color(1.2, 1.0, 1.2))


func popup(text: String, cell: Vector2, col: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 30)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0.08, 0.02, 0.1, 0.8))
	popups.add_child(l)
	await get_tree().process_frame
	if not is_instance_valid(l):
		return
	l.position = cell * CELL - l.size / 2.0
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 50.0, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


# ---------------- 毎フレーム ----------------

func _process(delta: float) -> void:
	var cell := _mouse_cell()
	if delta > 0.0:
		_mouse_vel = _mouse_vel.lerp((cell - _mouse_prev) / delta, minf(delta * 12.0, 1.0))
	_mouse_prev = cell
	var running := not _user_paused and phase != Phase.OVER
	sim.paused = not running

	if running:
		_update_phase(delta)
		_update_path(delta)
		_update_modifier(delta)
		ink = minf(ink + run.ink_regen * delta, run.ink_max)
	_charge_window = maxf(_charge_window - delta, 0.0)

	_update_input(delta, cell)
	_update_shake(delta)
	_update_cursor()
	hud.refresh({
		"stage": run.stage, "modifier": MODIFIERS.get(modifier, ""), "score": run.score,
		"hearts": run.hearts, "max_hearts": maxi(3, run.hearts),
		"prep": prep_left if phase == Phase.PREP else 0.0, "prep_total": run.prep_time,
		"time": time_left if phase == Phase.PLAY else 0.0, "time_total": _time_total,
		"ink": ink, "ink_max": run.ink_max, "bombs": bombs, "wind": run.wind_unlocked,
		"suction": run.suction_level, "gravity": gravity_left, "gravity_max": run.gravity_charges,
	})


func _update_phase(delta: float) -> void:
	match phase:
		Phase.PREP:
			prep_left -= delta
			if prep_left <= 0.0:
				phase = Phase.PLAY
				hud.show_banner("きたよ!", "", 0.6)
		Phase.PLAY:
			time_left -= delta
			_elapsed += delta
			while not _spawn_queue.is_empty() and _spawn_queue[0]["delay"] <= _elapsed:
				_spawn_jelly(_spawn_queue.pop_front()["kind"])
			if time_left <= 0.0:
				_stage_clear()
			elif _spawn_queue.is_empty() and _active_jellies().is_empty() and run.hearts > 0:
				# 全員に通られた:ごほうびなしで次へ
				phase = Phase.CLEAR
				hud.show_banner("通られちゃった…", "つぎのステージへ", 1.2)
				await get_tree().create_timer(2.2).timeout
				if is_inside_tree() and phase == Phase.CLEAR:
					run.stage += 1
					_start_stage()


func _update_path(delta: float) -> void:
	_path_timer -= delta
	if _path_task >= 0:
		if WorkerThreadPool.is_task_completed(_path_task):
			WorkerThreadPool.wait_for_task_completion(_path_task)
			_path_task = -1
			field = _path_result
		return
	if _path_timer > 0.0:
		return
	_path_timer = 0.3
	var data := occ.data.duplicate()
	var size := occ.size
	var goals := _goals.duplicate()
	_path_task = WorkerThreadPool.add_task(func() -> void:
		_path_result = PathField.compute(data, size, goals))


func _update_modifier(delta: float) -> void:
	if modifier != "rain":
		return
	_rain_timer -= delta
	if _rain_timer <= 0.0:
		_rain_timer = 0.12
		var x := rng.randf_range(10, sim.width - 10)
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(x, 6), Vector2(x, 6), 1.5, MaterialDB.id_of("water"), 0)


# ---------------- 入力 ----------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		if key == KEY_ESCAPE:
			if phase == Phase.OVER or (hud.dialog_open() and not _user_paused):
				return
			_set_paused(not _user_paused)
			return
		if _user_paused or phase == Phase.OVER:
			return
		match key:
			KEY_SPACE:
				_set_paused(true)
			KEY_Q:
				_set_tool(Tool.MATERIAL)
			KEY_E:
				_set_tool(Tool.BOMB)
			KEY_W:
				if run.wind_unlocked:
					_set_tool(Tool.WIND)
			KEY_G:
				if gravity_left > 0:
					gravity_left -= 1
					sim.gravity = 1 if sim.gravity == 0 else 0
					popup("じゅうりょく反転!", _mouse_cell(), Color(1.0, 1.3, 1.6))
			_:
				if key >= KEY_1 and key <= KEY_9:
					var n := key - KEY_1
					if n < run.materials.size():
						material_name = run.materials[n]
						hud.select_material(material_name)
						_set_tool(Tool.MATERIAL)
		return

	if not event is InputEventMouseButton:
		return
	var mb := event as InputEventMouseButton
	if _user_paused or phase == Phase.OVER:
		return
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			_on_button(mb, false)
		MOUSE_BUTTON_RIGHT:
			_on_button(mb, true)
		MOUSE_BUTTON_MIDDLE:
			_sucking = mb.pressed and run.suction_level > 0
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				sim.brush_radius = clampf(sim.brush_radius + 1.0, 2.0, run.brush_max)
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				sim.brush_radius = clampf(sim.brush_radius - 1.0, 2.0, run.brush_max)


func _on_button(mb: InputEventMouseButton, erase: bool) -> void:
	var shape_ok := erase or tool == Tool.MATERIAL
	if mb.pressed and shape_ok and (mb.shift_pressed or mb.ctrl_pressed):
		_shape_anchor = _mouse_cell()
		_shape_rect = mb.ctrl_pressed
		_shape_erase = erase
		return
	if not mb.pressed and _shape_anchor != null and _shape_erase == erase:
		_commit_shape()
		return
	if erase:
		_erasing = mb.pressed
	else:
		_painting = mb.pressed
		if mb.pressed and tool == Tool.BOMB:
			_bomb(_mouse_cell())


func _commit_shape() -> void:
	var from: Vector2 = _shape_anchor
	_shape_anchor = null
	var to := _mouse_cell()
	var r := sim.brush_radius
	if _shape_erase:
		sim.stamp(FallingSandSim.BRUSH_ERASE, FallingSandSim.SHAPE_RECT if _shape_rect else FallingSandSim.SHAPE_ROUND,
				from, to, r, 0, FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_KEEP_WALLS)
		return
	var shape := { "rect": _shape_rect, "a": from, "b": to, "r": r }
	if _shape_hits_forbidden(shape):
		popup("ここには置けないよ", to, Color(1.6, 0.6, 0.6))
		return
	var area := absf((to.x - from.x + 1) * (to.y - from.y + 1)) if _shape_rect else from.distance_to(to) * r * 2.0 + PI * r * r
	var cost := area * RunState.material_cost(material_name)
	if RunState.TIME_COST_MATERIALS.has(material_name):
		cost *= 0.5
	if cost > ink:
		popup("インクがたりない", to, Color(1.6, 0.6, 0.6))
		hud.flash_ink()
		return
	var mat := MaterialDB.id_of(material_name)
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT if _shape_rect else FallingSandSim.SHAPE_ROUND, from, to, r, mat)
	if RunState.TIME_COST_MATERIALS.has(material_name):
		ink -= cost
	else:
		_charge_mat = mat
		_charge_window = 0.6


func _bomb(cell: Vector2) -> void:
	if bombs <= 0:
		hud.flash_ink()
		return
	bombs -= 1
	var r := 10.0
	sim.explode(cell, r, 190.0)
	for j in _active_jellies():
		j.blast(cell, r, 130.0)
	var wave := Shockwave.new()
	wave.radius = r * 1.6 * CELL
	wave.position = cell * CELL
	add_child(wave)
	_shake = minf(_shake + 0.7, 1.2)


func _update_input(delta: float, cell: Vector2) -> void:
	var allow := not _user_paused and phase != Phase.OVER and not hud.dialog_open()
	_painting = _painting and allow and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	_erasing = _erasing and allow and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	_sucking = _sucking and allow and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if _shape_anchor != null and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT if _shape_erase else MOUSE_BUTTON_LEFT):
		_commit_shape()

	var r := sim.brush_radius
	_forbidden = _point_forbidden(cell, r)
	var mode := FallingSandSim.BRUSH_NONE
	if _erasing:
		mode = FallingSandSim.BRUSH_ERASE
	elif _painting and tool == Tool.MATERIAL and not _forbidden:
		if ink > 0.0:
			mode = FallingSandSim.BRUSH_PAINT
			var mat := MaterialDB.id_of(material_name)
			if RunState.TIME_COST_MATERIALS.has(material_name):
				ink -= RunState.material_cost(material_name) * PI * r * r * 1.2 * delta
			else:
				_charge_mat = mat
				_charge_window = 0.6
		elif _ink_warn <= 0.0:
			_ink_warn = 0.5
			hud.flash_ink()
	_ink_warn = maxf(_ink_warn - delta, 0.0)
	sim.brush_material = MaterialDB.id_of(material_name)
	sim.brush_pos = cell
	sim.brush_mode = mode

	sim.tool_pos = cell
	sim.tool_radius = r * 2.0 + 10.0
	sim.tool_mode = FallingSandSim.FX_NONE
	if _sucking and ink > 0.0:
		sim.tool_mode = FallingSandSim.FX_SUCTION
		sim.tool_dir = Vector2(0.6 + 0.3 * run.suction_level, 0.0)
		ink -= 90.0 * delta
	elif _painting and tool == Tool.WIND and ink > 0.0:
		sim.tool_mode = FallingSandSim.FX_WIND
		var v := _mouse_vel / 60.0
		sim.tool_dir = v.limit_length(1.0) if v.length() > 0.05 else sim.tool_dir * 0.9
		ink -= 60.0 * delta


## 置けない範囲(くらげ・入口・出口のそば)に円がかかるか
func _point_forbidden(c: Vector2, r: float) -> bool:
	if c.distance_to(entry_cell) < ENTRY_NO_BUILD + r or c.distance_to(exit_cell) < EXIT_NO_BUILD + r:
		return true
	for j in _active_jellies():
		if c.distance_to(j.cell_pos) < j.radius + JELLY_NO_BUILD + r:
			return true
	return false


func _shape_hits_forbidden(shape: Dictionary) -> bool:
	var a: Vector2 = shape["a"]
	var b: Vector2 = shape["b"]
	var r: float = shape["r"]
	var dist := func(p: Vector2) -> float:
		if shape["rect"]:
			var rc := Rect2(a, b - a).abs().grow(0.5)
			return p.distance_to(p.clamp(rc.position, rc.end))
		return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) - r
	if dist.call(entry_cell) < ENTRY_NO_BUILD or dist.call(exit_cell) < EXIT_NO_BUILD:
		return true
	for j in _active_jellies():
		if dist.call(j.cell_pos) < j.radius + JELLY_NO_BUILD:
			return true
	return false


## 置いた物質の量は、シミュレーターの物質ごとのセル数の増え方で数える
func _on_stats(counts: PackedInt32Array) -> void:
	if _charge_mat >= 0 and _charge_mat < counts.size() and _counts_last.size() == counts.size():
		var added := counts[_charge_mat] - _counts_last[_charge_mat]
		if added > 0 and (_charge_window > 0.0 or _painting):
			var n: String = MaterialDB.all()[_charge_mat]["name"]
			ink = maxf(ink - added * RunState.material_cost(n), 0.0)
	_counts_last = counts
	if _charge_window <= 0.0 and not _painting:
		_charge_mat = -1


func _set_tool(t: int) -> void:
	tool = t
	hud.select_tool(t)


func _set_paused(p: bool) -> void:
	_user_paused = p
	if p:
		hud.show_pause()
	elif hud.dialog_open() and phase != Phase.CLEAR and phase != Phase.OVER:
		hud.close_dialog()


func _mouse_cell() -> Vector2:
	return get_global_mouse_position() / CELL


func _update_shake(delta: float) -> void:
	_shake = maxf(_shake - delta * 2.5, 0.0)
	var mat := display.material as ShaderMaterial
	if mat == null:
		return
	var off := Vector2.ZERO
	if _shake > 0.0:
		var a := _shake * _shake * 0.01
		off = Vector2(randf_range(-a, a), randf_range(-a, a) * 1.6)
	mat.set_shader_parameter("shake", off)


func _update_cursor() -> void:
	var mouse := get_global_mouse_position()
	var cur := brush_cursor as BrushCursor
	cur.visible = not hud.is_point_over_ui(mouse)
	cur.position = mouse
	cur.erase = _erasing or (tool == Tool.MATERIAL and _forbidden) or (_shape_anchor != null and _shape_erase)
	cur.anchor = null
	cur.wind_dir = Vector2.ZERO
	if _sucking:
		cur.kind = BrushCursor.Kind.SUCTION
		cur.radius = sim.tool_radius * CELL
	elif tool == Tool.BOMB:
		cur.kind = BrushCursor.Kind.EXPLODE
		cur.radius = 10.0 * CELL
	elif tool == Tool.WIND:
		cur.kind = BrushCursor.Kind.WIND
		cur.radius = sim.tool_radius * CELL
		if _painting:
			cur.wind_dir = sim.tool_dir * 40.0
	else:
		cur.kind = BrushCursor.Kind.BRUSH
		cur.radius = sim.brush_radius * CELL
	if _shape_anchor != null:
		var a: Vector2 = _shape_anchor
		cur.anchor = (a + Vector2(0.5, 0.5)) * CELL - mouse
		cur.rect_mode = _shape_rect
		cur.radius = sim.brush_radius * CELL
	cur.queue_redraw()

	# 置けない範囲は、物質を置こうとしているときだけ見せる
	gates.show_zones = tool == Tool.MATERIAL and (_painting or _shape_anchor != null or _forbidden)
	var zones := []
	for j in _active_jellies():
		zones.append([j.cell_pos * CELL, (j.radius + JELLY_NO_BUILD) * CELL])
	gates.zones = zones
