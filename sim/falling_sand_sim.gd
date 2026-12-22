class_name FallingSandSim
extends Node
## GPU(Compute Shader)で動くセルオートマトン。
## 物理演算は固定ステップ(steps_per_second)で進め、描画は毎フレーム行うので、
## シミュレーション速度と描画速度は独立している。
## 結果は texture(Texture2DRD)に直接書かれ、CPU へのコピーは発生しない。

## texture に最初の絵が描かれた(それまで texture は中身がなく、表示すると Godot の「テクスチャなし」の模様が出る)
signal texture_ready
signal stats_updated(counts: PackedInt32Array)
## occupancy_enabled のとき毎フレーム届く、OCC_BLOCK セルごとの中身の要約(sand_sim.glsl の pass_occ を参照)
signal occupancy_updated(occ: PackedInt32Array)
## 生き物の体のまわりの様子(sand_sim.glsl の pass_probe を参照)
signal probe_updated(data: PackedInt32Array)
## ブラシ(マウス・stamp)で実際に置いた / 消したセルの数。毎フレーム届く(インクの計算用)
signal brush_counted(placed: int, erased: int)
## STAMP_DISSOLVE で 溶かした セルの数(そのフレームの 合計。そうじ役が 実際に こしとった よごれ)
signal dissolved_counted(n: int)
## 生態系:このフレームに 分解された マリンスノー と 増えた 植物プランクトン のセル数(どちらかが 1 以上の時だけ)
signal eco_counted(decomposed: int, grown: int)
## STAMP_TEST で試し置きした stamp が、置けるはずだったセルの数(そのフレームの試し置きの合計)
signal stamp_tested(count: int)
## inspect_cell のセルの中身(物質ID と温度)。毎フレーム届く(1フレーム遅れ)
signal cell_inspected(material: int, temp: float)

const SHADER_PATH := "res://sim/sand_sim.glsl"
const PASS_BRUSH := 0
const PASS_REACT := 1
const PASS_MOVE := 2
const PASS_RENDER := 3
const PASS_FLOW := 4
const PASS_ELEC := 5
const PASS_PARTICLES := 6
const PASS_LIGHT_SEED := 7
const PASS_BLUR_H := 8
const PASS_BLUR_V := 9
const PASS_EXPLODE := 10
const PASS_WIND := 11
const PASS_SUCK := 12
const PASS_OCC := 13
const PASS_PUSH := 14
const PASS_BODY_CLEAR := 15
const PASS_BODY_WRITE := 16
const PASS_PROBE := 17
const PASS_BODY_MARK := 18
const PASS_SUPPORT := 19
const PASS_SUN := 20
## 固体の支え(壊れない壁からの距離)を1フレームに何回ひろげるか
const SUPPORT_PASSES := 24
## 体のドットを body_pixels に積む:位置(x 12bit | y 9bit)と、色番号(6bit)| 生き物番号(6bit)の2つ
static func encode_pix(out: PackedInt32Array, p: Vector2i, col: int, slot: int) -> void:
	# 範囲外は折り返さず捨てる(slot が上限以上だと GPU 側で確保範囲外を指す)
	if slot < 0 or slot >= MAX_BODY_SLOTS or p.x < 0 or p.x > 4095 or p.y < 0 or p.y > 511:
		return
	out.append(p.x | (p.y << 12))
	out.append((col & 63) | (slot << 6))


## 体の原点からの ずれで積む(位置は GPU が creature_info の原点を足す。-512〜511)
static func encode_rel(out: PackedInt32Array, d: Vector2i, col: int, slot: int) -> void:
	if slot < 0 or slot >= MAX_BODY_SLOTS or d.x < -512 or d.x > 511 or d.y < -512 or d.y > 511:
		return
	out.append(-2147483648 | ((d.x + 512) & 1023) | (((d.y + 512) & 1023) << 10))
	out.append((col & 63) | (slot << 6))


## くらげ の数の上限(sand_sim.glsl の CREATURE_SLOTS と同じにする)
const MAX_CREATURES := 100
## 格子に体を書きこめる数(くらげ 100 + サメ 8 + カニ 10 + おもちゃ 12 + そうじ役 16)。MAX_CREATURES 番からは くらげ以外(色を染めない)。
## 生き物番号はセルの寿命の欄(8bit)に 番号+1 で入るので 254 まで
const MAX_BODY_SLOTS := 146
## おもちゃの 体の番号(sand_sim.glsl の TOY_SLOTS_FROM と同じ。おもちゃは エサを 食べない)
const TOY_SLOT_BASE := 118
const MAX_TOYS := 12
## そうじ役(エビ・貝)の 体の番号(sand_sim.glsl の CLEANER_SLOTS_FROM と同じ。エサ と マリンスノーを 食べる)
const CLEANER_SLOT_BASE := 130
const MAX_CLEANERS := 16
## 生き物ごとの情報(creature_info)の数:位置 x,y / 速さ x,y / 温度 / 半分の大きさ x,y / 色 / 体の原点 x,y / (空き 2)
const INFO_STRIDE := 12
## 体のドットの数の上限。1ドット = 2つの整数(位置 / 色と生き物番号。encode_pix)
const MAX_BODY_PIXELS := 65536
const PROBE_FIELDS := 32
const OCC_BLOCK := 4
## stamp の flags
const STAMP_SOLID := 1        # 確率を無視して隙間なく塗る
const STAMP_KEEP_WALLS := 2   # 消すとき壊れない壁は残す
const STAMP_COUNT := 4        # brush_counted で数える(プレイヤーが置いた分だけインクを払うため)
const STAMP_ONLY_MAT := 8     # 消すとき material と同じ物質だけ消す
const STAMP_TEST := 16        # 置かずに、置けるはずのセルの数だけ数える(stamp_tested で届く。STAMP_SOLID と一緒に使う)
const STAMP_DISPLACE := 64    # 液体の中に置く時、液体を上へ おしのける(上書きして 消さない)。おしのけられなければ 置かない
const STAMP_DISSOLVE := 128   # STAMP_ONLY_MAT で消す時、消さずに その物質の low_to にする(マリンスノー → 水)
const STAMP_REPLACE_LOOSE := 256   # 置く時、粉・石つぶ(落ちる つぶ)も 上書きする(水そうの かべを なおす時。つまった がれきの 上にも 置ける)
const FX_NONE := 0
const FX_SUCTION := 1
const FX_WIND := 2
const SHAPE_ROUND := 0
const SHAPE_RECT := 1
const BRUSH_NONE := 0
const BRUSH_PAINT := 1
const BRUSH_ERASE := 2
## 固体に傷をつける(stamp の material が強さ。かみなりなど)
const BRUSH_DAMAGE := 3
## 温める(ヒーター):SHAPE_RECT で使う。material = 1 回に 上げる ℃、radius = 上限の温度(℃)
const BRUSH_HEAT := 4
## y オフセットが毎回交互になる順(落下が毎回途切れない)
const MOVE_OFFSETS: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 1)]
const GROUP := 8
const PUSH_SIZE := 128
## 1粒子あたりの vec4 の数(sand_sim.glsl の PSTRIDE)
const PARTICLE_STRIDE := 4
## ライトマップの縮小率(sand_sim.glsl の pass_light_seed と合わせる)
const LIGHT_DOWNSCALE := 4

@export var width: int = 427
@export var height: int = 240
## 1ステップあたりの移動パス数(多いほど速く流れる)
@export var move_iterations: int = 8
## 移動パス1回ごとに追加する「液体の横移動だけ」のパス数(多いほど水面が早く平らになる)
@export var flow_passes: int = 3
## 1ステップあたりの電気の伝播パス数(多いほど電気が速く走る)
@export var elec_passes: int = 4
## ライトマップのぼかし回数(多いほど光が遠くまで届く)
@export var light_blur_rounds: int = 2
## 同時に存在できる自由粒子の数(古いものから上書き)
@export var particle_count: int = 32768
@export var steps_per_second: float = 60.0
@export var max_steps_per_frame: int = 4

var ambient_temp: float = 20.0
var paused: bool = false
var speed: float = 1.0
## 0:下 1:上 2:右 3:左
var gravity: int = 0

# ブラシ(セル座標)。生成はシミュレーション1ステップごとに1回なので、
# 生成量は FPS に依存しない。前回適用した位置から線でつなぐので速いドラッグでも途切れない。
var brush_pos: Vector2 = Vector2.ZERO
var brush_radius: float = 5.0
var brush_material: int = 2
var brush_mode: int = BRUSH_NONE
## マウスのブラシに付ける stamp の flags(ゲームでは STAMP_KEEP_WALLS で壁を消せなくする)
var brush_flags: int = 0
## 床さがし(セル単位):request_floor でたのんだ四角の中で、いちばん高い「床になるセル」の行。1フレーム遅れで届く
var _floor_reqs: Dictionary = {}    # key → Rect2i(このフレームに読む。メインスレッドだけが触る)
var _floor_res: Dictionary = {}     # key → 行(なければ -1。メインスレッドだけが触る)
var _floor_gen: Dictionary = {}     # key → 依頼の世代(古い結果で新しい結果を上書きしないため)
var _floor_done_gen: Dictionary = {}
## 世界全体のフラグ(ブラシ以外のパスの brush_flags に入る)。WORLD_* の組み合わせ
var world_flags: int = 0
## 水草のそばの水が ときどきプランクトンになる(牧場が数の上限を見て切りかえる)
const WORLD_PLANT_PLANKTON := 32

## 画面全体の風(x:横, y:縦。1 で最大)
var wind: Vector2 = Vector2.ZERO
## 水そうごとゆすられたときに液体が受ける横向きの力(重力に対する比。+ で右へ押される。地震で使う)
var slosh: float = 0.0
## マウスで操作する風・吸引(FX_NONE / FX_SUCTION / FX_WIND)
var tool_mode: int = FX_NONE
var tool_pos: Vector2 = Vector2.ZERO
var tool_radius: float = 30.0
## FX_WIND では向き×強さ、FX_SUCTION では x が強さ
var tool_dir: Vector2 = Vector2.ZERO
## 画面の端を奈落にする:端の1セルに来た物は毎フレーム消える(壊れない壁は残す)。牧場が使う
var void_edges: bool = false
## 調べるセル(マウスの下の温度表示など)。(-1, -1) なら調べない
var inspect_cell: Vector2i = Vector2i(-1, -1)
## ゲーム用:中身の要約を毎フレーム読み出す
var occupancy_enabled: bool = false
## 生き物の体を書き込む(CreatureWorld が使う)
var bodies_enabled: bool = false
## 体のドット(x | y<<12 | 色番号<<21 | 生き物番号<<27)。格子は 4096×512 まで
var body_pixels: PackedInt32Array = PackedInt32Array()
## 水流の場(CurrentField.v。CurrentField.CELL セル四方ごとの流れの速さ x, y。セル/秒)。
## current_active のとき、水の中の粒・泡・水面を流す(sand_sim.glsl の pass_wind)
var current: PackedFloat32Array = PackedFloat32Array()
var current_active: bool = false
var _current_was_on: bool = false
var _cur_buf: RID
## 日ざし(sand_sim.glsl の Sun):先頭 48 バイトに強さ・空・深さの光、そのあと列ごとの光の届き方
var _sun_buf: RID
var _sun_sent: float = -1.0
## 日ざしの強さ:水面が1ステップに温まる度数(0 = なし。あつい日に 0.05〜0.1 くらい)
var sun_power: float = 0.0
## 朝・昼・夕方・夜(描画だけ):夜の暗さ 0..1 と 朝焼け・夕焼け 0..1。牧場が 毎フレーム 入れる
var night: float = 0.0
var dusk: float = 0.0
var _sky_sent := Vector2(-1.0, -1.0)
## 深さの光(描画だけ。牧場が 入れる):強さ 0..1(0 = なし)、水面と 底の 行、水そうの 左右の 列
var deep: float = 0.0
var deep_surf: float = 0.0
var deep_bottom: float = 0.0
var deep_left: float = 0.0
var deep_right: float = 0.0
## 水の にごり(描画だけ。牧場が 入れる):murk よごれ 0..1、bloom 植物プランクトンの ふえすぎ 0..1
var murk: float = 0.0
var bloom: float = 0.0
var _deep_sent := PackedFloat32Array()
## 画面で 点滅させる 物質の番号(0 = なし)
var highlight_mat: int = 0
var _hl_sent: int = -1
## 生き物ごとに 8 float:中心 xy, 速度 xy, 体温, 横半径, 縦半径, 0
var creature_info: PackedFloat32Array = PackedFloat32Array()
var occ_size: Vector2i

var _stamps: Array[Dictionary] = []
## セーブ用:セルを まるごと読む たのみ(読めたら Callable に data を渡す)と、ロードで 書きこむ セル
var _cell_reqs: Array[Callable] = []
var _pending_cells: PackedByteArray = PackedByteArray()
## セルの 一部の 書きかえ(write_cells)。[はじめの セルの番号, 8 バイト × n] の ならび
var _pending_writes: Array = []
var _explosions: Array[Dictionary] = []
var _pushes: Array[Dictionary] = []

var texture: Texture2DRD = Texture2DRD.new()
var steps_last_second: int = 0

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _cells: Array[RID] = [RID(), RID()]
var _sets: Array[RID] = [RID(), RID()]
var _mat_buf: RID
var _stat_buf: RID
var _part_buf: RID
var _part_ctl: RID
var _out_tex: RID
var _light_a: RID
var _light_b: RID
var _trail: RID
var _overlay: RID
var _occ_buf: RID
var _body_buf: RID
var _cr_buf: RID
var _probe_buf: RID
var _blog_buf: RID
var _sup_buf: RID
var _body_mat: int = 0
var _light_size: Vector2i
var _cur: int = 0
var _gpu_ready: bool = false
var _frame: int = 0
var _time: float = 0.0
var _acc: float = 0.0
var _pending_reset: bool = false
var _pending_steps: int = 0
var _step_counter: int = 0
var _step_timer: float = 0.0
var _stroke_from: Vector2 = Vector2.ZERO
var _stroke_active: bool = false


func _ready() -> void:
	_light_size = Vector2i(ceili(width / float(LIGHT_DOWNSCALE)), ceili(height / float(LIGHT_DOWNSCALE)))
	occ_size = Vector2i(ceili(width / float(OCC_BLOCK)), ceili(height / float(OCC_BLOCK)))
	RenderingServer.call_on_render_thread(_rt_init)


func _exit_tree() -> void:
	texture.texture_rd_rid = RID()
	_gpu_ready = false
	# このノードはすぐ消えるので、解放は静的関数に RID を渡して行う
	var rids: Array[RID] = [_sets[0], _sets[1], _out_tex, _trail, _overlay, _light_a, _light_b, _part_buf, _part_ctl,
			_stat_buf, _mat_buf, _occ_buf, _body_buf, _cr_buf, _probe_buf, _blog_buf, _sup_buf, _cur_buf, _sun_buf, _cells[0], _cells[1], _pipeline, _shader]
	if _rd != null:
		RenderingServer.call_on_render_thread(FallingSandSim._rt_free.bind(_rd, rids))


func reset() -> void:
	_pending_reset = true


## いまの世界の セル(width × height × 8 バイト)を 読む。読めたら cb(data) を メインのスレッドで呼ぶ(1〜2 フレーム後)
func request_cells(cb: Callable) -> void:
	_cell_reqs.append(cb)


## セルを まるごと 書きかえる(セーブの ロード)。次のフレームで 書きこみ、粒子・あと・支えは 消す。
## そのフレームに たまっていた スタンプ(置く・消す)は すてる(ロードの前に 置いた物で 上書きしないように)
func load_cells(data: PackedByteArray) -> bool:
	if data.size() != width * height * 8:
		return false
	# 壊れたセーブの物質番号が GPU 側の範囲外アクセスにならないよう、知らない物質は空気にする
	var a := data.to_int32_array()
	var n := MaterialDB.all().size()
	for i in range(0, a.size(), 2):
		if (a[i] & 0xFF) >= n:
			a[i] = a[i] & ~0xFF
	_pending_cells = a.to_byte_array()
	return true


## セルを 一部だけ 書きかえる(うごかすツール)。runs = [[はじめの セルの番号(y × width + x), PackedByteArray(8 バイト × n)], ...]。
## 次のフレームで 両方の バッファに 書く。はみだす物・知らない物質は すてる
func write_cells(runs: Array) -> void:
	var total := width * height
	var n := MaterialDB.all().size()
	for r in runs:
		var at: int = r[0]
		var b: PackedByteArray = r[1]
		if at < 0 or b.size() % 8 != 0 or at + b.size() / 8 > total:
			continue
		var ok := true
		for i in range(0, b.size(), 8):
			if b[i] >= n:
				ok = false
				break
		if ok:
			_pending_writes.append([at, b])


## 直線・矩形などを一度だけ置く(確率を無視して隙間なく塗る)
func stamp(mode: int, shape: int, from: Vector2, to: Vector2, radius: float, material: int, flags: int = STAMP_SOLID) -> void:
	# 置く物質(と「同じ物質だけ消す」の対象)は実在する番号だけ受ける。
	# BRUSH_DAMAGE / BRUSH_HEAT では material は強さ・温度なので対象外
	if (mode == BRUSH_PAINT or (mode == BRUSH_ERASE and (flags & STAMP_ONLY_MAT) != 0)) \
			and (material < 0 or material >= MaterialDB.all().size()):
		return
	_stamps.append({ "mode": mode, "shape": shape, "pos": to, "prev": from, "radius": radius, "mat": material, "flags": flags })


## 円の中の粉・液体を外向きに押しのける(くらげの体など。毎フレーム呼ぶ)
## strength は飛ばす速さ(セル/秒)、rate は1フレームで動かす割合
func push(pos: Vector2, radius: float, strength: float, rate: float = 0.5) -> void:
	_pushes.append({ "pos": pos, "radius": radius, "strength": strength, "rate": rate })


## 爆発を起こす(セル座標、半径はセル数、strength は飛ばす速さ セル/秒)
func explode(pos: Vector2, radius: float, strength: float) -> void:
	_explosions.append({ "pos": pos, "radius": radius, "strength": strength })


## 一時停止中に1ステップだけ進める
func step_once() -> void:
	_pending_steps += 1


func _process(delta: float) -> void:
	if not _gpu_ready:
		return
	if not texture.texture_rd_rid.is_valid():
		texture.texture_rd_rid = _out_tex

	_time += delta
	_frame += 1
	var steps := _pending_steps
	_pending_steps = 0
	if not paused:
		_acc += delta * speed * steps_per_second
		var n := mini(int(_acc), max_steps_per_frame)
		_acc = minf(_acc - n, 1.0)  # 処理落ち時に溜め込まない
		steps += n

	_step_counter += steps
	_step_timer += delta
	if _step_timer >= 1.0:
		steps_last_second = _step_counter
		_step_counter = 0
		_step_timer -= 1.0

	if brush_mode == BRUSH_NONE:
		_stroke_active = false
	elif not _stroke_active:
		_stroke_active = true
		_stroke_from = brush_pos
	# 生成はステップがあるとき(一時停止中は毎フレーム)、消去は毎フレーム
	var apply_brush := brush_mode == BRUSH_ERASE or (brush_mode == BRUSH_PAINT and (steps > 0 or paused))
	if void_edges and steps > 0:
		var w1 := float(width - 1)
		var h1 := float(height - 1)
		var f := STAMP_SOLID | STAMP_KEEP_WALLS
		for e in [[Vector2(0, 0), Vector2(w1, 0)], [Vector2(0, h1), Vector2(w1, h1)],
				[Vector2(0, 0), Vector2(0, h1)], [Vector2(w1, 0), Vector2(w1, h1)]]:
			_stamps.append({ "mode": BRUSH_ERASE, "shape": SHAPE_RECT, "pos": e[1], "prev": e[0], "radius": 1.0, "mat": 0, "flags": f })
	var stamps := _stamps
	_stamps = []
	var load_data := _pending_cells
	_pending_cells = PackedByteArray()
	if load_data.size() > 0:
		stamps = []
		apply_brush = false
		_explosions = []
		_pushes = []
	var cell_reqs := _cell_reqs
	_cell_reqs = []
	var writes := _pending_writes
	_pending_writes = []
	# レンダースレッドへ渡す物はここで写し取る(共有状態を直接触らせない)
	var floor_reqs := _floor_reqs.duplicate()
	_floor_reqs.clear()
	var floor_gens := _floor_gen.duplicate()
	var do_reset := _pending_reset
	_pending_reset = false
	var safe_brush_mat := brush_material
	if (brush_mode == BRUSH_PAINT or (brush_mode == BRUSH_ERASE and (brush_flags & STAMP_ONLY_MAT) != 0)) \
			and (safe_brush_mat < 0 or safe_brush_mat >= MaterialDB.all().size()):
		safe_brush_mat = 0
	if apply_brush:
		stamps.push_front({ "mode": brush_mode, "shape": SHAPE_ROUND, "pos": brush_pos, "prev": _stroke_from,
				"radius": brush_radius, "mat": safe_brush_mat, "flags": brush_flags })
	var params := {
		"steps": steps, "stamps": stamps, "explosions": _explosions, "pushes": _pushes if not paused else [],
		"occ": occupancy_enabled,
		"bodies": bodies_enabled,
		"body_count": mini(body_pixels.size() / 2, MAX_BODY_PIXELS) if bodies_enabled else 0,
		"body_data": body_pixels.duplicate() if bodies_enabled else PackedInt32Array(),
		"cr_data": creature_info.duplicate() if bodies_enabled else PackedFloat32Array(),
		# 水流:動いている間は毎フレーム送る。止まったら一度だけ 0 を送る
		"current": current.duplicate() if current_active and current.size() == _current_size() * 2 else PackedFloat32Array(),
		"current_on": current_active,
		"current_clear": _current_was_on and not current_active,
		"sun": sun_power,
		"ambient": ambient_temp, "particle_count": particle_count,
		"move_iterations": move_iterations, "flow_passes": flow_passes,
		"elec_passes": elec_passes, "light_blur_rounds": light_blur_rounds,
		"reset": do_reset, "floor_reqs": floor_reqs, "floor_gens": floor_gens,
		"mode": BRUSH_NONE, "mat": safe_brush_mat, "shape": SHAPE_ROUND, "flags": world_flags,
		"radius": brush_radius, "pos": brush_pos, "prev": _stroke_from,
		"fx_mode": tool_mode if not paused or tool_mode == FX_NONE else FX_NONE,
		"fx_pos": tool_pos, "fx_radius": tool_radius, "fx_dir": tool_dir, "wind": wind,
		# 重力の向き(下位 8bit)と液体のゆれ(上位、×1000)を1つの int にまとめて渡す
		"gravity": gravity | (clampi(roundi(slosh * 1000.0), -4000, 4000) << 8), "frame": _frame, "time": _time,
		# 粒子は一時停止中は止め、スロー再生では遅くする
		"dt": 0.0 if paused else minf(delta, 1.0 / 30.0) * speed,
		"stats": _frame % 20 == 0,
		"load_cells": load_data,
		"writes": writes,
		"cell_reqs": cell_reqs,
		"mat_updates": _mat_updates,
		"inspect": inspect_cell if inspect_cell.x >= 0 and inspect_cell.y >= 0 \
				and inspect_cell.x < width and inspect_cell.y < height else Vector2i(-1, -1),
	}
	_current_was_on = current_active
	_mat_updates = []
	_explosions = []
	_pushes = []
	if apply_brush:
		_stroke_from = brush_pos
	RenderingServer.call_on_render_thread(_rt_frame.bind(params))
	_keep_gpu_moving(delta)
	if not _shown:
		_shown = true
		texture_ready.emit()


var _shown: bool = false
var _last_drawn: int = -1


## 最小化中は Godot が 描画を やめることが ある。描画が 止まると GPU への 命令が たまるだけで、
## 占有・probe などの 結果が 何秒も 届かず、いきものが 古い 情報の まま 動いてしまう。
## 前の フレームが 描かれていなければ、画面には 出さずに GPU だけ 進める
func _keep_gpu_moving(delta: float) -> void:
	var drawn := Engine.get_frames_drawn()
	if drawn == _last_drawn:
		RenderingServer.force_draw(false, delta)
	_last_drawn = drawn


# ---------------- render thread ----------------

func _rt_init() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		push_error("FallingSandSim: RenderingDevice が使えません。レンダラーを Forward+ にしてください。")
		return
	var shader_file: RDShaderFile = load(SHADER_PATH)
	var spirv := shader_file.get_spirv()
	if spirv.compile_error_compute != "":
		push_error("FallingSandSim: シェーダーのコンパイルに失敗しました\n" + spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)

	var init := _initial_cells(ambient_temp)
	for k in 2:
		_cells[k] = _rd.storage_buffer_create(init.size(), init)

	var mat_bytes := MaterialDB.pack_gpu().to_byte_array()
	_mat_buf = _rd.storage_buffer_create(mat_bytes.size(), mat_bytes)
	_stat_buf = _zero_buffer(MaterialDB.MAX_MATERIALS * 4)
	_part_buf = _zero_buffer(particle_count * PARTICLE_STRIDE * 16)
	_part_ctl = _zero_buffer(16)

	_out_tex = _create_image(Vector2i(width, height), true)
	_trail = _create_image(Vector2i(width, height), false)
	_overlay = _create_image(Vector2i(width, height), false)
	_light_a = _create_image(_light_size, false)
	_light_b = _create_image(_light_size, false)
	_occ_buf = _zero_buffer(occ_size.x * occ_size.y * 4)
	_body_buf = _zero_buffer(MAX_BODY_PIXELS * 8)
	_cr_buf = _zero_buffer(MAX_BODY_SLOTS * INFO_STRIDE * 4)
	_probe_buf = _zero_buffer(MAX_BODY_SLOTS * PROBE_FIELDS * 4)
	_blog_buf = _zero_buffer(32)
	_sup_buf = _rd.storage_buffer_create(width * height * 4, _support_init())
	_cur_buf = _zero_buffer(_current_size() * 8)
	_sun_buf = _zero_buffer(48 + width * 4)
	_body_mat = MaterialDB.id_of("body")

	# _sets[k]: binding0 = _cells[k](現在), binding1 = _cells[1-k](次)
	for k in 2:
		_sets[k] = _rd.uniform_set_create([
			_buffer_uniform(0, _cells[k]),
			_buffer_uniform(1, _cells[1 - k]),
			_image_uniform(2, _out_tex),
			_buffer_uniform(3, _mat_buf),
			_buffer_uniform(4, _stat_buf),
			_buffer_uniform(5, _part_buf),
			_buffer_uniform(6, _part_ctl),
			_image_uniform(7, _light_a),
			_image_uniform(8, _light_b),
			_image_uniform(9, _trail),
			_image_uniform(10, _overlay),
			_buffer_uniform(11, _occ_buf),
			_buffer_uniform(12, _body_buf),
			_buffer_uniform(13, _cr_buf),
			_buffer_uniform(14, _probe_buf),
			_buffer_uniform(15, _blog_buf),
			_buffer_uniform(16, _sup_buf),
			_buffer_uniform(17, _cur_buf),
			_buffer_uniform(18, _sun_buf),
		], _shader, 0)
	_gpu_ready = true


func _rt_frame(params: Dictionary) -> void:
	if not _gpu_ready:
		return
	if params["reset"]:
		var init := _initial_cells(params["ambient"])
		for k in 2:
			_rd.buffer_update(_cells[k], 0, init.size(), init)
		_rd.buffer_clear(_part_buf, 0, params["particle_count"] * PARTICLE_STRIDE * 16)
		var si := _support_init()
		_rd.buffer_update(_sup_buf, 0, si.size(), si)
		_rd.texture_clear(_trail, Color(0, 0, 0, 0), 0, 1, 0, 1)
	var ld: PackedByteArray = params["load_cells"]
	if ld.size() == width * height * 8:
		for k in 2:
			_rd.buffer_update(_cells[k], 0, ld.size(), ld)
		_rd.buffer_clear(_part_buf, 0, params["particle_count"] * PARTICLE_STRIDE * 16)
		var si2 := _support_init()
		_rd.buffer_update(_sup_buf, 0, si2.size(), si2)
		_rd.texture_clear(_trail, Color(0, 0, 0, 0), 0, 1, 0, 1)
	for w in params["writes"]:
		var wb: PackedByteArray = w[1]
		for k in 2:
			_rd.buffer_update(_cells[k], int(w[0]) * 8, wb.size(), wb)

	var cur: PackedFloat32Array = params["current"]
	if cur.size() > 0:
		var cb := cur.to_byte_array()
		_rd.buffer_update(_cur_buf, 0, cb.size(), cb)
	elif params["current_clear"]:
		_rd.buffer_clear(_cur_buf, 0, _current_size() * 8)
	var sun: float = params["sun"]
	var sky := Vector2(night, dusk)
	var dp := PackedFloat32Array([deep, deep_surf, deep_bottom, deep_left, deep_right, snappedf(murk, 0.01), snappedf(bloom, 0.01), 0.0])
	if sun != _sun_sent or absf(sky.x - _sky_sent.x) > 0.002 or absf(sky.y - _sky_sent.y) > 0.002 or highlight_mat != _hl_sent \
			or dp != _deep_sent:
		_sun_sent = sun
		_sky_sent = sky
		_hl_sent = highlight_mat
		_deep_sent = dp
		var head := PackedFloat32Array([sun, sky.x, sky.y, float(highlight_mat)])
		head.append_array(dp)
		var sb := head.to_byte_array()
		_rd.buffer_update(_sun_buf, 0, sb.size(), sb)
	_rd.buffer_clear(_stat_buf, 0, MaterialDB.MAX_MATERIALS * 4)
	# 物質の値の書きかえ(生態系が 確率を変える。set_material_value)
	for u in params["mat_updates"]:
		_rd.buffer_update(_mat_buf, u[0], 4, PackedFloat32Array([u[1]]).to_byte_array())
	_rd.buffer_clear(_blog_buf, 0, 32)
	var bodies: bool = params["bodies"]
	var body_count: int = params["body_count"]
	if bodies:
		_rd.buffer_clear(_probe_buf, 0, MAX_BODY_SLOTS * PROBE_FIELDS * 4)
		if body_count > 0:
			var bd: PackedByteArray = (params["body_data"] as PackedInt32Array).slice(0, body_count * 2).to_byte_array()
			_rd.buffer_update(_body_buf, 0, body_count * 8, bd)
		# 前フレームの生き物情報が空きスロットに残らないよう、毎回消してから書く
		_rd.buffer_clear(_cr_buf, 0, MAX_BODY_SLOTS * INFO_STRIDE * 4)
		var cd: PackedByteArray = (params["cr_data"] as PackedFloat32Array).to_byte_array()
		if cd.size() > 0:
			_rd.buffer_update(_cr_buf, 0, mini(cd.size(), MAX_BODY_SLOTS * INFO_STRIDE * 4), cd)

	var gx := ceili(width / float(GROUP))
	var gy := ceili(height / float(GROUP))
	var bx := ceili((width / 2 + 1) / float(GROUP))
	var by := ceili((height / 2 + 1) / float(GROUP))
	var lx := ceili(_light_size.x / float(GROUP))
	var ly := ceili(_light_size.y / float(GROUP))
	var frame: int = params["frame"]

	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipeline)

	_rd.compute_list_bind_uniform_set(cl, _sets[_cur], 0)
	# 生き物の体:前の体を消して、新しい位置に書く(押しのけた粉・液体は後ろへ回る)
	if bodies:
		_dispatch(cl, PASS_BODY_CLEAR, Vector2i.ZERO, frame, params, gx, gy)
		if body_count > 0:
			_dispatch(cl, PASS_BODY_MARK, Vector2i.ZERO, frame, params, ceili(body_count / 64.0), 1)
			_dispatch(cl, PASS_BODY_WRITE, Vector2i.ZERO, frame, params, ceili(body_count / 64.0), 1)
	for st: Dictionary in params["stamps"]:
		var bp := params.duplicate()
		bp.merge(st, true)
		_dispatch(cl, PASS_BRUSH, Vector2i.ZERO, frame, bp, gx, gy)
	for ex: Dictionary in params["explosions"]:
		var ep := params.duplicate()
		ep["fx_pos"] = ex["pos"]
		ep["fx_radius"] = ex["radius"]
		ep["fx_dir"] = Vector2(ex["strength"], 0.0)
		_dispatch(cl, PASS_EXPLODE, Vector2i.ZERO, frame, ep, gx, gy)
	for pu: Dictionary in params["pushes"]:
		var pp := params.duplicate()
		pp["fx_pos"] = pu["pos"]
		pp["fx_radius"] = pu["radius"]
		pp["fx_dir"] = Vector2(pu["strength"], pu["rate"])
		_dispatch(cl, PASS_PUSH, Vector2i.ZERO, frame, pp, gx, gy)
	var wind_active: bool = params["fx_mode"] != FX_NONE or (params["wind"] as Vector2).length() > 0.01 \
			or params["current_on"]

	var steps: int = params["steps"]
	# 日ざし:列ごとに光の届き方を調べる(1フレームに1回。深さの光も 列ごとの 水面を 使う)
	if sun > 0.0 or deep > 0.0:
		_dispatch(cl, PASS_SUN, Vector2i.ZERO, frame, params, ceili(width / float(GROUP)), 1)
	for s in steps:
		var f: int = frame * 8 + s
		_rd.compute_list_bind_uniform_set(cl, _sets[_cur], 0)
		if params["fx_mode"] == FX_SUCTION:
			_dispatch(cl, PASS_SUCK, Vector2i.ZERO, f, params, gx, gy)
		_dispatch(cl, PASS_REACT, Vector2i.ZERO, f, params, gx, gy)
		for it in params["move_iterations"]:
			var off := MOVE_OFFSETS[it % 4]
			_dispatch(cl, PASS_MOVE, off, f * 64 + it * 8, params, bx, by)
			if wind_active:
				_dispatch(cl, PASS_WIND, MOVE_OFFSETS[(it + 1) % 4], f * 64 + it * 8 + 7, params, bx, by)
			for fp in params["flow_passes"]:
				_dispatch(cl, PASS_FLOW, Vector2i((off.x + fp + 1) % 2, off.y), f * 64 + it * 8 + fp + 1, params, bx, by)
		for e in params["elec_passes"]:
			_dispatch(cl, PASS_ELEC, Vector2i.ZERO, f * 16 + e, params, gx, gy)
		_cur = 1 - _cur

	# ここから先は最新の状態(_cells[_cur] = _sets[1 - _cur] の binding1)を読む
	_rd.compute_list_bind_uniform_set(cl, _sets[1 - _cur], 0)
	# 固体の支え:壊れない壁からの距離をひろげ、つながりが切れた所は崩す(最後の回だけ崩す)
	if steps > 0:
		for k in SUPPORT_PASSES:
			_dispatch(cl, PASS_SUPPORT, Vector2i(1 if k == SUPPORT_PASSES - 1 else 0, 0), frame * 32 + k, params, gx, gy)
	if bodies and body_count > 0:
		_dispatch(cl, PASS_PROBE, Vector2i.ZERO, frame, params, ceili(body_count / 64.0), 1)
	_dispatch(cl, PASS_PARTICLES, Vector2i.ZERO, frame, params, ceili(params["particle_count"] / 64.0), 1)
	_dispatch(cl, PASS_LIGHT_SEED, Vector2i.ZERO, frame, params, lx, ly)
	for r in params["light_blur_rounds"]:
		_dispatch(cl, PASS_BLUR_H, Vector2i.ZERO, frame, params, lx, ly)
		_dispatch(cl, PASS_BLUR_V, Vector2i.ZERO, frame, params, lx, ly)
	_dispatch(cl, PASS_RENDER, Vector2i.ZERO, frame, params, gx, gy)
	if params["occ"]:
		_dispatch(cl, PASS_OCC, Vector2i.ZERO, frame, params, ceili(occ_size.x / float(GROUP)), ceili(occ_size.y / float(GROUP)))
	_rd.compute_list_end()

	if params["occ"]:
		_rd.buffer_get_data_async(_occ_buf, _on_occ_read)
	_rd.buffer_get_data_async(_blog_buf, _on_blog_read)
	if bodies:
		_rd.buffer_get_data_async(_probe_buf, _on_probe_read)
	var ins: Vector2i = params["inspect"]
	if ins.x >= 0:
		# 最新の状態は _cells[_cur]。1セル(8バイト)だけ読む
		_rd.buffer_get_data_async(_cells[_cur], _on_inspect_read, (ins.y * width + ins.x) * 8, 8)

	if params["stats"]:
		_rd.buffer_get_data_async(_stat_buf, _on_stats_read)
	for cb in params["cell_reqs"]:
		_rd.buffer_get_data_async(_cells[_cur], _on_cells_read.bind(cb))

	# 床さがし:四角の行ごとに、その幅だけ読む(依頼はメインスレッドで写し取った分)
	var floor_reqs: Dictionary = params["floor_reqs"]
	var floor_gens: Dictionary = params["floor_gens"]
	for key in floor_reqs:
		var gen: int = floor_gens.get(key, 0)
		var r: Rect2i = (floor_reqs[key] as Rect2i).intersection(Rect2i(0, 0, width, height))
		if r.size.x <= 0 or r.size.y <= 0:
			_set_floor_res.call_deferred(key, -1, gen)
			continue
		var acc := { "rows": {}, "left": r.size.y, "rect": r, "key": key, "gen": gen }
		for y in range(r.position.y, r.end.y):
			# ラムダではなく このノードのメソッドを bind して渡す(ノードが消えた後に届いても呼ばれない)
			_rd.buffer_get_data_async(_cells[_cur], _on_floor_row.bind(acc, y),
					(y * width + r.position.x) * 8, r.size.x * 8)


## 物質の値を あとから書きかえる(field = MaterialDB の F_* の番号 0〜10、comp = 0..3 の x y z w)。次のフレームから効く
func set_material_value(material: int, field: int, comp: int, value: float) -> void:
	if material < 0 or material >= MaterialDB.MAX_MATERIALS or field < 0 or field >= MaterialDB.STRIDE \
			or comp < 0 or comp > 3:
		return
	_mat_updates.append([((material * MaterialDB.STRIDE + field) * 4 + comp) * 4, value])


var _mat_updates: Array = []


## 床さがしをたのむ(key ごとに1つ。毎フレームたのみ直す)。結果は次のフレームから floor_of(key)
func request_floor(key: int, r: Rect2i) -> void:
	_floor_reqs[key] = r
	_floor_gen[key] = int(_floor_gen.get(key, 0)) + 1


## たのんだ四角の中で いちばん高い「床になるセル」の行(セル座標)。床がなければ -1、まだ届いていなければ -2
func floor_of(key: int) -> int:
	return _floor_res.get(key, -2)


func forget_floor(key: int) -> void:
	_floor_reqs.erase(key)
	_floor_res.erase(key)
	# 世代は残す(忘れる前に出した依頼の古い結果を、あとから受け取らないため)
	_floor_done_gen[key] = int(_floor_gen.get(key, 0))


## 床さがしの結果をメインスレッドで受け取る。古い世代の結果では上書きしない
func _set_floor_res(key: int, row: int, gen: int) -> void:
	if gen <= int(_floor_done_gen.get(key, 0)):
		return
	_floor_done_gen[key] = gen
	_floor_res[key] = row


func _on_floor_row(data: PackedByteArray, acc: Dictionary, y: int) -> void:
	if not is_inside_tree():
		return
	(acc["rows"] as Dictionary)[y] = data
	acc["left"] = int(acc["left"]) - 1
	if acc["left"] > 0:
		return
	var r: Rect2i = acc["rect"]
	var lut := MaterialDB.floor_lut()
	var best := -1
	for yy in range(r.position.y, r.end.y):
		var d: PackedByteArray = acc["rows"][yy]
		for x in r.size.x:
			if x * 8 + 4 <= d.size() and lut[d.decode_u32(x * 8) & 0xFF] == 1:
				best = yy
				break
		if best >= 0:
			break
	_set_floor_res.call_deferred(acc["key"], best, acc["gen"])


## 支えの初期値:全部「支えなし」(浮いている物は崩れない)
func _support_init() -> PackedByteArray:
	var a := PackedInt32Array()
	a.resize(width * height)
	a.fill(0xFFFF)
	return a.to_byte_array()


func _dispatch(cl: int, pass_id: int, offset: Vector2i, frame: int, params: Dictionary, x: int, y: int) -> void:
	var b := PackedByteArray()
	b.resize(PUSH_SIZE)
	b.encode_s32(0, width)
	b.encode_s32(4, height)
	b.encode_s32(8, pass_id)
	b.encode_s32(12, frame)
	b.encode_s32(16, offset.x)
	b.encode_s32(20, offset.y)
	b.encode_s32(24, params["gravity"])
	b.encode_s32(28, params["mat"])
	var pos: Vector2 = params["pos"]
	var prev: Vector2 = params["prev"]
	b.encode_float(32, pos.x)
	b.encode_float(36, pos.y)
	b.encode_float(40, prev.x)
	b.encode_float(44, prev.y)
	b.encode_float(48, params["radius"])
	b.encode_s32(52, params["mode"])
	b.encode_float(56, params["time"])
	b.encode_float(60, params["ambient"])
	b.encode_float(64, params["dt"])
	b.encode_s32(68, params["particle_count"])
	b.encode_s32(72, _light_size.x)
	b.encode_s32(76, _light_size.y)
	var fx_pos: Vector2 = params["fx_pos"]
	var wind_v: Vector2 = params["wind"]
	var fx_dir: Vector2 = params["fx_dir"]
	b.encode_float(80, fx_pos.x)
	b.encode_float(84, fx_pos.y)
	b.encode_float(88, params["fx_radius"])
	b.encode_s32(92, params["fx_mode"])
	b.encode_float(96, wind_v.x)
	b.encode_float(100, wind_v.y)
	b.encode_float(104, fx_dir.x)
	b.encode_float(108, fx_dir.y)
	b.encode_s32(112, params["shape"])
	b.encode_s32(116, params["flags"])
	b.encode_s32(120, params.get("body_count", 0))
	b.encode_s32(124, _body_mat)
	_rd.compute_list_set_push_constant(cl, b, b.size())
	_rd.compute_list_dispatch(cl, x, y, 1)
	_rd.compute_list_add_barrier(cl)


func _on_cells_read(data: PackedByteArray, cb: Callable) -> void:
	if is_inside_tree() and cb.is_valid():
		cb.call_deferred(data)


func _on_stats_read(data: PackedByteArray) -> void:
	if is_inside_tree():
		stats_updated.emit.call_deferred(data.to_int32_array())


func _on_probe_read(data: PackedByteArray) -> void:
	if is_inside_tree():
		probe_updated.emit.call_deferred(data.to_int32_array())


func _on_blog_read(data: PackedByteArray) -> void:
	if not is_inside_tree():
		return
	var placed := data.decode_u32(0)
	var erased := data.decode_u32(4)
	if placed > 0 or erased > 0:
		brush_counted.emit.call_deferred(placed, erased)
	if data.decode_u32(12) != 0:
		stamp_tested.emit.call_deferred(data.decode_u32(8))
	if data.size() >= 28 and data.decode_u32(24) > 0:
		dissolved_counted.emit.call_deferred(data.decode_u32(24))
	if data.size() >= 24:
		var dec := data.decode_u32(16)
		var gro := data.decode_u32(20)
		if dec > 0 or gro > 0:
			eco_counted.emit.call_deferred(dec, gro)


func _on_inspect_read(data: PackedByteArray) -> void:
	if is_inside_tree() and data.size() >= 8:
		cell_inspected.emit.call_deferred(data.decode_u32(0) & 0xFF, data.decode_float(4))


func _on_occ_read(data: PackedByteArray) -> void:
	if is_inside_tree():
		occupancy_updated.emit.call_deferred(data.to_int32_array())


## 水流の場のマスの数(CurrentField と同じ割り方)
func _current_size() -> int:
	return ceili(width / 8.0) * ceili(height / 8.0)


func _initial_cells(temp: float) -> PackedByteArray:
	var temp_bits := PackedFloat32Array([temp]).to_byte_array().decode_s32(0)
	var arr := PackedInt32Array()
	arr.resize(width * height * 2)
	for i in width * height:
		arr[i * 2 + 1] = temp_bits
	return arr.to_byte_array()


func _zero_buffer(bytes: int) -> RID:
	var data := PackedByteArray()
	data.resize(bytes)
	return _rd.storage_buffer_create(bytes, data)


func _create_image(size: Vector2i, sampled: bool) -> RID:
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	fmt.width = size.x
	fmt.height = size.y
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	if sampled:
		fmt.usage_bits |= RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var tex := _rd.texture_create(fmt, RDTextureView.new(), [])
	_rd.texture_clear(tex, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return tex


func _buffer_uniform(binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = binding
	u.add_id(rid)
	return u


func _image_uniform(binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = binding
	u.add_id(rid)
	return u


static func _rt_free(rd: RenderingDevice, rids: Array[RID]) -> void:
	for rid in rids:
		if rid.is_valid():
			rd.free_rid(rid)
