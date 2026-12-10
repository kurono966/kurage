class_name KurageFarm
extends Node2D
## くらげ牧場。水そうで くらげちゃんを育てて増やす。
##   - くらげはおなかが空くとエサを食べ、赤ちゃんは育ち、しあわせなおとなは赤ちゃんを産む
##   - しあわせなくらげが多いほどインクが増える。インクで物質(エサ・水・屋根の材料など)を置ける
##   - 毎日、天気や事件(熱波・寒波・かみなり・砂あらし・水もれ・噴火)が予報のあとにやってくる。
##     インクの限られた物質で環境を整えて、くらげを守る
##   - くらげがみんな おほしさまになったら おしまい。何日つづいたか、何匹まで増えたかが記録になる

const Shockwave := preload("res://scripts/shockwave.gd")
const BrushCursor := preload("res://scripts/brush_cursor.gd")
const CELL := SimView.CELL_SCALE
const SAVE_PATH := "user://farm.cfg"
## 世界の広さ(セル)。画面(480×270)より広く、カメラで拡大縮小・移動して見る
const WORLD := Vector2i(768, 432)
## 水そうの大きさ(セル)と、床の下に残す奈落の高さ
const TANK_W := 384.0
const TANK_H := 157.0
const ABYSS_BELOW := 24.0
## カメラ:拡大の上限、ホイール1回の倍率、キーでの移動の速さ(画面ピクセル/秒)、上の帯の高さ
const ZOOM_MAX := 3.0
const ZOOM_STEP := 1.15
const PAN_SPEED := 1100.0
const HUD_HEIGHT := 104.0
## かみなりが固体をえぐる半径(セル)と強さ(木は 255 で砕ける。丈夫さで割る)
const LIGHTNING_RADIUS := 4.5
const LIGHTNING_DEPTH := 10.0
const LIGHTNING_DAMAGE := 600

enum Tool { MATERIAL, ERASE, GRAB }

## [物質名, 1セルあたりのインク]
const MATERIALS := [
	["food", 0.6], ["water", 0.8], ["sand", 0.4], ["wood", 0.8], ["stone", 0.8],
	["ice", 1.5], ["metal", 2.0], ["glass", 2.5], ["lava", 3.0],
]
const ERASE_COST := 0.3
const INK_LOCK_TIME := 1.0     # インクが 0 になったら、この秒数は置くのも消すのもできない
## 置く音の高さ(物質ごと)
const PLACE_PITCH := { "food": 1.3, "water": 0.85, "sand": 1.0, "wood": 0.9, "stone": 0.7,
		"ice": 1.5, "metal": 1.8, "glass": 1.65, "lava": 0.6 }
## ふきだし → 効果音
const EMOTE_SFX := { "もぐもぐ": "eat", "ビリビリ": "zap", "あちち": "ouch", "!!": "ouch", "❄": "freeze",
		"きゅう…": "faint", "むぎゅ": "squish", "…はっ": "ready", "ぷはっ": "ready" }
const INK_MAX := 2500.0
const INK_START := 1200.0
const INK_BASE := 5.0          # 毎秒(くらげがいなくても少しずつ増える)
const INK_PER_HAPPY := 4.0     # しあわせなくらげ1匹につき毎秒

const DAY_LENGTH := 60.0
const EVENT_START := 22.0      # 1日のうち、出来事が始まる時刻
const WARN_TIME := 10.0        # 予報が出てから始まるまで
const FOOD_INTERVAL := 14.0    # 自然に流れてくるエサの間隔(これだけでは足りない)

## 出来事 [名前, 予報の説明, 色, 何日目から]
const EVENTS := {
	"heat": ["あつい日", "水がだんだん温まる。氷で冷やそう", Color(1.6, 0.7, 0.3), 2],
	"cold": ["さむい日", "水面から凍っていく。溶岩で温めよう", Color(0.6, 0.9, 1.6), 2],
	"sand": ["砂あらし", "空から砂と石がふってくる。屋根をつくろう", Color(1.4, 1.1, 0.6), 2],
	"thunder": ["かみなり", "水に落ちるとしびれる。屋根で受けよう(木は燃え、金属は電気を通す)", Color(1.2, 1.3, 2.0), 3],
	"leak": ["水もれ", "水そうに穴があく。ふさごう", Color(0.5, 0.8, 1.6), 3],
	"volcano": ["噴火", "空から溶岩がふってくる。受け止めてそらそう", Color(1.8, 0.5, 0.2), 4],
}

@onready var display: TextureRect = $Display
@onready var popups: Node2D = $Popups
@onready var brush_cursor: Node2D = $BrushCursor
@onready var hud: FarmHUD = $HUD

var sim: FallingSandSim
var creatures: CreatureWorld
var rng := RandomNumberGenerator.new()
var tool: int = Tool.MATERIAL
var material_name: String = "food"
var ink: float = INK_START

var day: int = 1
var day_t: float = 0.0
var event_id: String = ""        # 今日の出来事(予報が出てから終わるまで)
var event_active: bool = false
var event_left: float = 0.0
var event_len: float = 1.0
var over: bool = false

# 水そうの形(セル)
var tank_l: float
var tank_r: float
var tank_top: float
var water_top: float
var floor_y: float

var max_pop: int = 0
var born_count: int = 0

var _fx: Node2D
var _strikes: Array[Dictionary] = []   # かみなりの予告 {x, t}
var _event_timer: float = 0.0
var _volcano_x: float = 0.0
var _food_t: float = 3.0
var _last_event: String = ""
var _paused: bool = false
var _painting: bool = false
var _erasing: bool = false
var _shape_anchor: Variant = null
var _shape_rect: bool = false
var _shape_erase: bool = false
var _paint_cost: float = 0.0
var _ink_warn: float = 0.0
var _shake: float = 0.0
var _ambient_target: float = 20.0
var _ink_lock: float = 0.0
var sfx: Sfx
var cam: Camera2D
var _pan_anchor: Variant = null   # 中ボタンでつかんだ世界の位置


func _ready() -> void:
	rng.randomize()
	sfx = Sfx.new()
	add_child(sfx)
	sim = SimView.create(self, display, WORLD)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	move_child(sim, 0)
	sim.brush_material = MaterialDB.id_of(material_name)
	sim.brush_radius = 3.0
	sim.brush_counted.connect(_on_brush_counted)
	sim.void_edges = true

	creatures = CreatureWorld.new()
	creatures.lifecycle = true
	add_child(creatures)
	creatures.setup(sim, CELL)
	creatures.born.connect(func(c: Creature) -> void:
		born_count += 1
		sfx.play("born", 1.0, 0.0, 0.3)
		popup("赤ちゃん!", c.pos, Color(1.5, 0.9, 1.3)))
	creatures.grew.connect(func(c: Creature) -> void:
		sfx.play("grow", 1.0, 0.0, 0.3)
		popup("おとなに なった", c.pos, Color(1.2, 1.2, 1.5)))
	creatures.emoted.connect(func(c: Creature, text: String) -> void:
		if EMOTE_SFX.has(text):
			# 赤ちゃんは少し高い声
			sfx.play(EMOTE_SFX[text], (1.25 if c.baby else 1.0) * randf_range(0.95, 1.05), -2.0, 0.15))
	creatures.died.connect(_on_died)

	var readout := TempReadout.new()
	add_child(readout)
	readout.setup(sim, func(screen: Vector2) -> bool: return over or hud.is_point_over_ui(screen))

	_fx = Node2D.new()
	_fx.z_index = 7
	_fx.draw.connect(_draw_fx)
	add_child(_fx)

	var mats := []
	for m in MATERIALS:
		var d: Dictionary = MaterialDB.all()[MaterialDB.id_of(m[0])]
		mats.append({ "name": m[0], "label": d["label"], "cost": m[1], "color": d["color_a"] })
	hud.build(mats)
	hud.material_selected.connect(func(n: String) -> void:
		sfx.play("click")
		material_name = n
		_set_tool(Tool.MATERIAL))
	hud.tool_selected.connect(func(id: int) -> void:
		sfx.play("click")
		_set_tool(id))
	hud.resume_requested.connect(func() -> void:
		sfx.play("click")
		_set_paused(false))
	hud.retry_requested.connect(func() -> void:
		sfx.play("click")
		_new_game())
	hud.title_requested.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/title.tscn"))
	_new_game()


# ---------------- 進行 ----------------

func _new_game() -> void:
	_set_paused(false)
	hud.close_dialog()
	over = false
	day = 1
	day_t = 0.0
	ink = INK_START
	_ink_lock = 0.0
	event_id = ""
	event_active = false
	_strikes.clear()
	max_pop = 0
	born_count = 0
	_ambient_target = 20.0
	sim.ambient_temp = 20.0
	sim.wind = Vector2.ZERO
	sim.gravity = 0
	sim.reset()
	creatures.clear()
	_build_tank()
	reset_view()
	for i in 3:
		var c := creatures.spawn(Vector2(lerpf(tank_l + 40, tank_r - 40, i / 2.0), lerpf(water_top, floor_y, 0.45)))
		c.food = 0.6
	material_name = "food"
	_set_tool(Tool.MATERIAL)
	hud.select_material(material_name)
	hud.banner("1日目", "エサをあげて、くらげを増やそう。しあわせなくらげはインクをくれる", Color(1.05, 0.62, 0.92), 4.0)


## 水そう:壊れない壁の器、底に砂、水。上は空いていて、天気や事件は空からやってくる
func _build_tank() -> void:
	var w := float(sim.width)
	var h := float(sim.height)
	var wall := MaterialDB.id_of("wall")
	var R := FallingSandSim.SHAPE_RECT
	var P := FallingSandSim.BRUSH_PAINT
	# 世界のまん中、下の端から少し浮かせて置く。まわりと下は奈落(世界の端に来た物は消える)
	var base := h - ABYSS_BELOW
	tank_l = roundf((w - TANK_W) / 2.0)
	tank_r = tank_l + TANK_W
	tank_top = base - TANK_H
	floor_y = base - 4.0
	water_top = tank_top + 14.0
	sim.stamp(P, R, Vector2(tank_l - 3, base - 3), Vector2(tank_r + 3, base), 1, wall)
	sim.stamp(P, R, Vector2(tank_l - 3, tank_top), Vector2(tank_l, base), 1, wall)
	sim.stamp(P, R, Vector2(tank_r, tank_top), Vector2(tank_r + 3, base), 1, wall)
	sim.stamp(P, R, Vector2(tank_l + 1, water_top), Vector2(tank_r - 1, floor_y), 1, MaterialDB.id_of("water"))
	sim.stamp(P, R, Vector2(tank_l + 1, floor_y - 7), Vector2(tank_r - 1, floor_y), 1, MaterialDB.id_of("sand"))


func _process(delta: float) -> void:
	_update_camera(delta)
	var cell := _mouse_cell()
	_update_input(delta, cell)
	creatures.set_grab_target(cell)
	creatures.hovered = creatures.creature_at(cell, 4.0) if tool == Tool.GRAB else null
	var dt := 0.0 if (_paused or over) else delta
	# おしまいの後も水そうは動かしておく(操作だけ止める)
	sim.paused = _paused
	if dt > 0.0:
		_check_fallen()
		_update_day(dt)
		_update_ink(dt)
		_update_food(dt)
		if _ink_lock > 0.0:
			_ink_lock -= dt
			if _ink_lock <= 0.0:
				_ink_lock = 0.0
				sfx.play("ready")
	sim.ambient_temp = move_toward(sim.ambient_temp, _ambient_target, 12.0 * delta)
	_update_shake(delta)
	_update_cursor()
	_update_hud()
	_fx.queue_redraw()


func _update_day(dt: float) -> void:
	day_t += dt
	var pop := creatures.creatures.size()
	max_pop = maxi(max_pop, pop)
	if pop == 0 and not over:
		_game_over()
		return

	# 予報 → 出来事 → 終わり
	if day >= 2 and event_id == "" and day_t >= EVENT_START - WARN_TIME and day_t < EVENT_START:
		event_id = _pick_event()
		var e: Array = EVENTS[event_id]
		hud.banner("予報:もうすぐ %s" % e[0], e[1], e[2], 3.0)
		sfx.play("warn")
	if event_id != "" and not event_active and day_t >= EVENT_START and event_left <= 0.0:
		_start_event()
	if event_active:
		event_left -= dt
		_tick_event(dt)
		if event_left <= 0.0:
			_end_event()

	if day_t >= DAY_LENGTH:
		day_t = 0.0
		day += 1
		event_id = ""
		event_left = 0.0
		hud.banner("%d日目" % day, "くらげ %d匹" % pop, Color(1.05, 0.62, 0.92), 2.0)
		sfx.play("day")


func _pick_event() -> String:
	var pool := []
	for id in EVENTS:
		if day >= EVENTS[id][3] and id != _last_event:
			pool.append(id)
	var id: String = pool[rng.randi_range(0, pool.size() - 1)]
	_last_event = id
	return id


## 日がたつほど長く・強くなる
func _strength() -> float:
	return 1.0 + (day - 2) * 0.15


func _start_event() -> void:
	event_active = true
	event_len = minf(14.0 + day * 1.5, 30.0)
	event_left = event_len
	_event_timer = 0.0
	var e: Array = EVENTS[event_id]
	hud.banner(e[0] + "!", e[1], e[2], 2.0)
	sfx.play("event")
	match event_id:
		"heat":
			_ambient_target = minf(75.0 + day * 5.0, 130.0)
		"cold":
			_ambient_target = maxf(-25.0 - day * 3.0, -60.0)
		"leak":
			# 左右どちらかの壁の、水面より下に穴をあける
			var left := rng.randf() < 0.5
			var x := tank_l - 3.0 if left else tank_r
			var y := rng.randf_range(water_top + 15.0, floor_y - 14.0)
			var size := 3.0 + minf(day * 0.4, 4.0)
			sim.stamp(FallingSandSim.BRUSH_ERASE, FallingSandSim.SHAPE_RECT, Vector2(x - 1, y), Vector2(x + 4, y + size), 1, 0,
					FallingSandSim.STAMP_SOLID)
			popup("穴があいた!", Vector2(x + 1.5, y - 4), Color(0.6, 0.9, 1.8))
		"volcano":
			_volcano_x = rng.randf_range(tank_l + 30, tank_r - 30)


func _tick_event(dt: float) -> void:
	_event_timer -= dt
	var s := _strength()
	match event_id:
		"sand":
			if _event_timer <= 0.0:
				_event_timer = 0.12 / s
				var x := rng.randf_range(tank_l - 10, tank_r + 10)
				var m := "stone" if rng.randf() < 0.25 else "sand"
				sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(x, sky_y()), Vector2(x, sky_y()),
						rng.randf_range(1.5, 3.0), MaterialDB.id_of(m), FallingSandSim.STAMP_SOLID)
		"thunder":
			if _event_timer <= 0.0:
				_event_timer = maxf(2.6 / s, 1.0)
				_strikes.append({ "x": rng.randf_range(tank_l + 5, tank_r - 5), "t": 0.9 })
		"volcano":
			if _event_timer <= 0.0:
				_event_timer = 0.25 / s
				_volcano_x = clampf(_volcano_x + rng.randf_range(-6.0, 6.0), tank_l + 10, tank_r - 10)
				var vx := _volcano_x + rng.randf_range(-12.0, 12.0)
				sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(vx, sky_y()), Vector2(vx, sky_y()),
						rng.randf_range(1.5, 2.5), MaterialDB.id_of("lava"), FallingSandSim.STAMP_SOLID)
	# かみなり:予告の線が出てから落ちる
	for st in _strikes.duplicate():
		st["t"] -= dt
		if st["t"] <= 0.0:
			_strikes.erase(st)
			_strike(st["x"])


## かみなり:上から見て最初に当たる物(液体・固体・粉)に電気を流す
func _strike(x: float) -> void:
	var occ := creatures.occ
	var hit := Vector2(x, floor_y)
	if occ != null:
		var bx := occ.block_of(Vector2(x, 0)).x
		for by in range(int(sky_y() / FallingSandSim.OCC_BLOCK), occ.size.y):
			var v := occ.raw(Vector2i(bx, by))
			if OccMap.liquid(v) + OccMap.solid(v) + OccMap.hard(v) + OccMap.powder(v) >= 6:
				hit = Vector2(x, by * FallingSandSim.OCC_BLOCK)
				break
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, hit, hit, 3.0, MaterialDB.id_of("spark"), FallingSandSim.STAMP_SOLID)
	# 落ちた所の固体(屋根など)はえぐれる。当たった所(4セル単位の粗い位置)から下へ突き抜ける線にそって傷をつける。
	# 強さは木なら 線の上で一気に砕ける くらい
	sim.stamp(FallingSandSim.BRUSH_DAMAGE, FallingSandSim.SHAPE_ROUND, hit, hit + Vector2(0, LIGHTNING_DEPTH),
			LIGHTNING_RADIUS, LIGHTNING_DAMAGE, 0)
	var wave := Shockwave.new()
	wave.radius = 40.0
	wave.position = hit * CELL
	add_child(wave)
	_shake = minf(_shake + 0.5, 1.0)
	sfx.play("thunder", randf_range(0.85, 1.1), 0.0, 0.2)
	_flash.append({ "x": x, "y": hit.y, "t": 0.25 })


var _flash: Array[Dictionary] = []


func _end_event() -> void:
	event_active = false
	_ambient_target = 20.0
	_strikes.clear()
	hud.banner("%s が おさまった" % EVENTS[event_id][0], "", Color(0.8, 1.2, 0.9), 1.5)
	sfx.play("calm")


func _update_food(dt: float) -> void:
	_food_t -= dt
	if _food_t > 0.0:
		return
	_food_t = FOOD_INTERVAL
	var p := Vector2(rng.randf_range(tank_l + 10, tank_r - 10), water_top + rng.randf_range(2, 8))
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, 1.6, MaterialDB.id_of("food"), FallingSandSim.STAMP_SOLID)


## 画面の左右・下の端まで来たくらげは奈落に落ちて いなくなる(水そうの中では端に届かない)。
## つかんでいる間は落ちない
func _check_fallen() -> void:
	var w := float(sim.width)
	var h := float(sim.height)
	for c: Creature in creatures.creatures.duplicate():
		if c.grabbed:
			continue
		var hs: Vector2 = c.half_size
		# CreatureWorld は体が画面からはみ出さないよう位置を止めるので、止まる所まで来たら落ちたとみなす
		if c.pos.y >= h - hs.y - 1.5 or c.pos.x <= hs.x + 1.5 or c.pos.x >= w - hs.x - 1.5:
			creatures.remove(c)
			popup("奈落に落ちてしまった…", Vector2(clampf(c.pos.x, 20.0, w - 20.0), h - 12.0), Color(0.8, 0.8, 1.3))
			sfx.play("faint", 0.8, 0.0, 0.2)


func _on_died(c: Creature) -> void:
	popup("おほしさまに なった…", c.pos, Color(1.3, 1.2, 0.6))
	sfx.play("died", 1.0, 0.0, 0.3)
	var wave := Shockwave.new()
	wave.radius = 30.0
	wave.position = c.pos * CELL
	add_child(wave)


func _game_over() -> void:
	over = true
	_painting = false
	_erasing = false
	creatures.release()
	sfx.play("over")
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	var best_days: int = cfg.get_value("farm", "days", 0)
	var best_pop: int = cfg.get_value("farm", "pop", 0)
	var record := day > best_days or max_pop > best_pop
	best_days = maxi(best_days, day)
	best_pop = maxi(best_pop, max_pop)
	cfg.set_value("farm", "days", best_days)
	cfg.set_value("farm", "pop", best_pop)
	cfg.save(SAVE_PATH)
	hud.show_over(day, max_pop, born_count, best_days, best_pop, record)


static func load_best() -> Vector2i:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	return Vector2i(cfg.get_value("farm", "days", 0), cfg.get_value("farm", "pop", 0))


# ---------------- インク ----------------

func ink_rate() -> float:
	return INK_BASE + INK_PER_HAPPY * creatures.happy_count()


func _update_ink(dt: float) -> void:
	ink = minf(ink + ink_rate() * dt, INK_MAX)


## 実際に置いた / 消したセルの数だけ払う(GPU が数えて毎フレーム届く)
func _on_brush_counted(placed: int, erased: int) -> void:
	var before := ink
	ink = maxf(ink - placed * _paint_cost - erased * ERASE_COST, 0.0)
	if placed > 0:
		sfx.play("place", PLACE_PITCH.get(material_name, 1.0) * randf_range(0.93, 1.07), -3.0, 0.07)
	if erased > 0:
		sfx.play("erase", randf_range(0.9, 1.1), -3.0, 0.08)
	# 使い切ったら少しのあいだ置くのも消すのもできない(インクが少し戻ってもすぐにはできない)
	if before > 0.0 and ink <= 0.0:
		_ink_lock = INK_LOCK_TIME
		_painting = false
		_erasing = false
		hud.flash_ink()
		sfx.play("noink")
		popup("インク切れ!", _mouse_cell(), Color(1.6, 0.6, 0.6))


## 置く・消すができるか(インクがあって、インク切れの待ち時間でもない)
func can_use_ink() -> bool:
	return ink > 0.0 and _ink_lock <= 0.0


func _cost_of(n: String) -> float:
	for m in MATERIALS:
		if m[0] == n:
			return m[1]
	return 1.0


# ---------------- 入力 ----------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		match key:
			KEY_ESCAPE:
				if not over:
					_set_paused(not _paused)
			KEY_F3:
				creatures.debug_visible = not creatures.debug_visible
			KEY_M:
				var muted := Sfx.toggle_mute()
				popup("音:オフ" if muted else "音:オン", _mouse_cell(), Color(1.2, 1.2, 1.4))
			KEY_F11:
				var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
			KEY_Q:
				_set_tool(Tool.MATERIAL)
			KEY_E:
				_set_tool(Tool.ERASE)
			KEY_F:
				_set_tool(Tool.GRAB)
			KEY_Z:
				reset_view()
			_:
				if key >= KEY_1 and key <= KEY_9 and key - KEY_1 < MATERIALS.size():
					material_name = MATERIALS[key - KEY_1][0]
					hud.select_material(material_name)
					_set_tool(Tool.MATERIAL)
		return
	# 拡大縮小・移動はポーズ中やおしまいの後もできる(Ctrl+ホイールはブラシの太さ)
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var up := e.button_index == MOUSE_BUTTON_WHEEL_UP
			if e.ctrl_pressed:
				if not (_paused or over):
					sim.brush_radius = clampf(sim.brush_radius + (1.0 if up else -1.0), 1.0, 14.0)
			else:
				zoom_at(cam.zoom.x * (ZOOM_STEP if up else 1.0 / ZOOM_STEP), get_global_mouse_position())
			return
		if e.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_anchor = get_global_mouse_position() if e.pressed else null
			return
	if _paused or over or not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if tool == Tool.GRAB:
				if mb.pressed:
					var c := creatures.creature_at(_mouse_cell(), 4.0)
					if c != null:
						sfx.play("grab")
					creatures.grab(c)
				else:
					if creatures.is_grabbing():
						sfx.play("throw")
					creatures.release()
				return
			_on_button(mb, tool == Tool.ERASE)
		MOUSE_BUTTON_RIGHT:
			_on_button(mb, true)


func _on_button(mb: InputEventMouseButton, erase: bool) -> void:
	if mb.pressed and (mb.shift_pressed or mb.ctrl_pressed):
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


func _commit_shape() -> void:
	var from: Vector2 = _shape_anchor
	_shape_anchor = null
	if not can_use_ink():
		_no_ink(_mouse_cell())
		return
	var shape := FallingSandSim.SHAPE_RECT if _shape_rect else FallingSandSim.SHAPE_ROUND
	var flags := FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_KEEP_WALLS | FallingSandSim.STAMP_COUNT
	if _shape_erase:
		sim.stamp(FallingSandSim.BRUSH_ERASE, shape, from, _mouse_cell(), sim.brush_radius, 0, flags)
	else:
		_paint_cost = _cost_of(material_name)
		sim.stamp(FallingSandSim.BRUSH_PAINT, shape, from, _mouse_cell(), sim.brush_radius, MaterialDB.id_of(material_name), flags)


func _update_input(delta: float, cell: Vector2) -> void:
	var allow := not _paused and not over
	_painting = _painting and allow and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	_erasing = _erasing and allow and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or
			(tool == Tool.ERASE and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)))
	if _shape_anchor != null:
		var btn := MOUSE_BUTTON_RIGHT if _shape_erase and tool != Tool.ERASE else MOUSE_BUTTON_LEFT
		if not Input.is_mouse_button_pressed(btn) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_commit_shape()
	var mode := FallingSandSim.BRUSH_NONE
	var want := _erasing or (_painting and tool == Tool.MATERIAL)
	if want and can_use_ink():
		if _erasing:
			mode = FallingSandSim.BRUSH_ERASE
			_paint_cost = 0.0
		else:
			mode = FallingSandSim.BRUSH_PAINT
			_paint_cost = _cost_of(material_name)
	elif want:
			_ink_warn -= delta
			if _ink_warn <= 0.0:
				_ink_warn = 0.6
				_no_ink(cell)
	sim.brush_flags = FallingSandSim.STAMP_KEEP_WALLS | FallingSandSim.STAMP_COUNT
	sim.brush_material = MaterialDB.id_of(material_name)
	sim.brush_pos = cell
	sim.brush_mode = mode


func _no_ink(cell: Vector2) -> void:
	hud.flash_ink()
	sfx.play("noink", 1.0, -2.0, 0.3)
	if _ink_lock > 0.0:
		popup("インク切れ  あと %.1f 秒" % _ink_lock, cell, Color(1.6, 0.6, 0.6))
	else:
		popup("インクがたりない", cell, Color(1.6, 0.6, 0.6))


func _set_tool(t: int) -> void:
	tool = t
	if t == Tool.MATERIAL:
		hud.select_material(material_name)
	else:
		hud.select_tool(t)
	if t != Tool.GRAB:
		creatures.release()


func _set_paused(p: bool) -> void:
	if p != _paused:
		sfx.play("click")
	_paused = p
	if p:
		hud.show_pause()
	else:
		hud.close_dialog()


# ---------------- カメラ ----------------

## 最初の見え方:水そう全体がちょうど画面に入る(拡大 1 倍 = 1セル 4 ピクセル)
func reset_view() -> void:
	cam.zoom = Vector2.ONE
	var view := get_viewport_rect().size
	cam.position = Vector2((tank_l + tank_r) * 0.5 * CELL, (floor_y + 10.0) * CELL - view.y * 0.5)
	_clamp_camera()


func zoom_min() -> float:
	var view := get_viewport_rect().size
	return maxf(view.x / (sim.width * CELL), view.y / (sim.height * CELL))


## マウスの下の場所が動かないように拡大縮小する
func zoom_at(z: float, pivot: Vector2) -> void:
	z = clampf(z, zoom_min(), ZOOM_MAX)
	var old := cam.zoom.x
	# 画面の中心から見たマウスの位置(画面ピクセル)は変わらないので、世界の位置を合わせ直す
	var off := (pivot - cam.position) * old
	cam.zoom = Vector2(z, z)
	cam.position = pivot - off / z
	_clamp_camera()


func _update_camera(delta: float) -> void:
	if _pan_anchor != null:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			# つかんだ所がマウスについてくるように動かす
			cam.position += (_pan_anchor as Vector2) - get_global_mouse_position()
		else:
			_pan_anchor = null
	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir != Vector2.ZERO:
		cam.position += dir.normalized() * PAN_SPEED / cam.zoom.x * delta
	_clamp_camera()


## 世界の外が見えないようにする(上だけは帯の下に隠れる分まで行ける)
func _clamp_camera() -> void:
	var half := get_viewport_rect().size * 0.5 / cam.zoom.x
	var world := Vector2(sim.width, sim.height) * CELL
	var lo := Vector2(half.x, half.y - HUD_HEIGHT / cam.zoom.x)
	var hi := world - half
	cam.position.x = clampf(cam.position.x, lo.x, hi.x) if lo.x <= hi.x else world.x * 0.5
	cam.position.y = clampf(cam.position.y, lo.y, hi.y) if lo.y <= hi.y else world.y * 0.5


func _mouse_cell() -> Vector2:
	return get_global_mouse_position() / CELL


# ---------------- 表示 ----------------

func _update_hud() -> void:
	var babies := 0
	for c in creatures.creatures:
		if c.baby:
			babies += 1
	var text := ""
	var warn := false
	var prog := 0.0
	if day == 1:
		text = "きょうは おだやかな日"
		prog = day_t / DAY_LENGTH
	elif event_active:
		text = "%s! のこり %d秒" % [EVENTS[event_id][0], ceili(event_left)]
		warn = true
		prog = event_left / event_len
	elif event_id != "":
		text = "もうすぐ %s(あと %d秒)" % [EVENTS[event_id][0], ceili(EVENT_START - day_t)]
		warn = true
		prog = (day_t - (EVENT_START - WARN_TIME)) / WARN_TIME
	else:
		text = "つぎの日まで %d秒" % ceili(DAY_LENGTH - day_t)
		prog = day_t / DAY_LENGTH
	hud.set_status({ "day": day, "pop": creatures.creatures.size(), "babies": babies, "happy": creatures.happy_count(),
			"ink": ink, "ink_max": INK_MAX, "ink_rate": ink_rate(), "ink_lock": _ink_lock,
			"event_text": text, "event_warn": warn, "event_progress": clampf(prog, 0.0, 1.0) })


## 空から物がふってくる高さ:世界のいちばん上(画面の外の上から来る)。
## どんなに高い所に屋根を作っても、その上から降ってくる。いちばん上の1行は奈落なので、その1つ下
func sky_y() -> float:
	return 2.0


## かみなりの予告線、落ちた瞬間の光、気絶したくらげの「あぶない」表示
func _draw_fx() -> void:
	for st in _strikes:
		var x: float = st["x"] * CELL
		var a := 0.35 + 0.35 * sin(st["t"] * 30.0)
		var y := sky_y() * CELL
		while y < floor_y * CELL:
			_fx.draw_rect(Rect2(x - CELL * 0.5, y, CELL, CELL * 2), Color(1.2, 1.3, 2.0, a))
			y += CELL * 5
	for f in _flash.duplicate():
		f["t"] -= get_process_delta_time()
		if f["t"] <= 0.0:
			_flash.erase(f)
			continue
		var x: float = f["x"] * CELL
		var pts := PackedVector2Array()
		var yy := sky_y() * CELL
		var xx := x
		while yy < f["y"] * CELL:
			pts.append(Vector2(xx, yy))
			yy += 24.0
			xx = x + rng.randf_range(-14, 14)
		pts.append(Vector2(x, f["y"] * CELL))
		_fx.draw_polyline(pts, Color(2.5, 2.6, 3.5, f["t"] * 4.0), 4.0)
	for c in creatures.creatures:
		if c.state == Creature.State.FAINT and c.doom_ratio() > 0.0:
			var p := (c.pos + Vector2(-6, -c.half_size.y - 3)) * CELL
			_fx.draw_rect(Rect2(p, Vector2(12 * CELL, CELL)), Color(0, 0, 0, 0.6))
			_fx.draw_rect(Rect2(p, Vector2(12 * CELL * c.doom_ratio(), CELL)), Color(1.6, 0.3, 0.3))


func popup(text: String, cell: Vector2, col: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.position = cell * CELL - Vector2(60, 70)
	popups.add_child(l)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 50.0, 1.6)
	tw.tween_property(l, "modulate:a", 0.0, 1.6).set_delay(0.6)
	tw.chain().tween_callback(l.queue_free)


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
	cur.visible = not hud.mouse_over_ui() and not over
	cur.position = mouse
	cur.kind = BrushCursor.Kind.BRUSH
	cur.erase = _erasing or tool == Tool.ERASE or (_shape_anchor != null and _shape_erase)
	cur.radius = (1.5 if tool == Tool.GRAB else sim.brush_radius) * CELL
	cur.wind_dir = Vector2.ZERO
	cur.anchor = null
	if _shape_anchor != null:
		var a: Vector2 = _shape_anchor
		cur.anchor = (a + Vector2(0.5, 0.5)) * CELL - mouse
		cur.rect_mode = _shape_rect
	cur.queue_redraw()
