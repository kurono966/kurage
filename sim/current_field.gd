class_name CurrentField
extends RefCounted
## 水流(水の流れの速さ)の場。8セル四方を1マスにした粗い格子で、水のあるマスだけを計算する簡単な流体。
##   マスの種類は OccMap(4セル単位の要約)から少しずつ調べ直す:水 / 空気(水面の上) / 固い物(壁・砂など)
##   1ステップ:移流(流れが流れに運ばれる)→ 粘り(となりと なじむ)→ 減衰(だんだん おさまる)
##             → 非圧縮(水は縮まないので、ぶつかった流れは横へ回りこむ。ヤコビ法で圧力を解く)→ 壁に向かう流れを止める
##   速さの単位は セル/秒。シミュレーター(sand_sim.glsl の pass_wind)は この場で水の中の粒・泡・水面を流し、
##   くらげ(Creature.current)は水に対して抵抗を受けるので、流れに乗って運ばれる。
##   流れを起こすもの:くらげの ひと漕ぎ(水を後ろへ押し出す)・泳ぐサメ・水流ツール・水温の差(下の水が上より温かいと上がる=対流)
##   水温もマスごとに持つ(OccMap の液体の平均温度)。温かい水が上にある並び(日ざしで水面が温まった時)は安定で動かない。
##   流れで水が入れかわると(sand_sim.glsl の pass_wind)熱も運ばれるので、かき混ぜると水温がそろう

const CELL := 8                # 1マスのセル数(OccMap の OCC_BLOCK の2倍)
const DAMP_TIME := 6.0         # 流れが 1/e に おさまるまでの時間(秒)
const VISCOSITY := 0.18        # となりのマスと なじむ割合(1ステップあたり)
const MAX_SPEED := 70.0
const JACOBI := 6              # 圧力を解く くり返しの回数
const STEP := 1.0 / 30.0       # 計算の間隔(秒)
const MASK_ROWS := 1           # 1フレームに調べ直す行の数(ひと回り 54 フレーム)
const BUOY := 1.2              # 下の水が上より 1℃ 温かい時に、1秒で上向きに つく速さ(セル/秒)

enum Kind { AIR, WATER, SOLID }

var gw: int
var gh: int
## 流れの速さ(x, y を交互に。シミュレーターへそのまま送る)
var v: PackedFloat32Array
var kind: PackedByteArray
## 水のマスの番号
var water: PackedInt32Array = PackedInt32Array()
## いちばん速い流れ(セル/秒)。小さいときは計算もシミュレーターへの送信も休む
var max_speed: float = 0.0
## マスごとの水温(℃。水でないマスは古い値のまま)
var temp: PackedFloat32Array

var _next_kind: PackedByteArray
var _mask_row: int = 0
var _acc: float = 0.0
var _poked: bool = false
var _p: PackedFloat32Array = PackedFloat32Array()
var _div: PackedFloat32Array = PackedFloat32Array()
## 水のマスごとの となり(右・左・下・上)。水ならマスの番号、空気 -2、固い物・外 -1
var _nb: PackedInt32Array = PackedInt32Array()
## 同じく、圧力の表での番号(水の一覧の番号)
var _pi: PackedInt32Array = PackedInt32Array()


func _init(world: Vector2i) -> void:
	gw = ceili(world.x / float(CELL))
	gh = ceili(world.y / float(CELL))
	v.resize(gw * gh * 2)
	kind.resize(gw * gh)
	_next_kind.resize(gw * gh)
	temp.resize(gw * gh)
	temp.fill(20.0)


func clear() -> void:
	v.fill(0.0)
	max_speed = 0.0
	_poked = false


func is_active() -> bool:
	return max_speed > 0.3 or _poked


# ---------------- マスの種類 ----------------

## OccMap から MASK_ROWS 行ずつ調べ直す。ひと回りしたら水のマスの一覧を作り直す
func update_mask(occ: OccMap) -> void:
	if occ == null or occ.data.is_empty():
		return
	var step := CELL / FallingSandSim.OCC_BLOCK
	var data := occ.data
	var ow := occ.size.x
	var oh := occ.size.y
	var cells := step * step * 16
	for r in MASK_ROWS:
		var y := _mask_row
		for x in gw:
			var liq := 0
			var hard := 0
			var tsum := 0.0
			for by in step:
				var oy := y * step + by
				if oy >= oh:
					hard += 16 * step
					continue
				var row := oy * ow
				for bx in step:
					var ox := x * step + bx
					if ox >= ow:
						hard += 16
						continue
					var o := data[row + ox]
					var lq := (o >> 15) & 31
					liq += lq
					var t8 := (o >> 24) & 255
					if lq > 0 and t8 > 0:
						tsum += (t8 / 255.0 * 140.0 - 20.0) * lq
					hard += (o & 31) + ((o >> 5) & 31) + ((o >> 10) & 31)
			var k := Kind.AIR
			if liq * 8 >= cells * 3:
				k = Kind.WATER
			elif hard * 2 >= cells:
				k = Kind.SOLID
			_next_kind[y * gw + x] = k
			if liq > 0 and tsum != 0.0:
				temp[y * gw + x] = tsum / liq
		_mask_row += 1
		if _mask_row >= gh:
			_mask_row = 0
			_commit_mask()


## マスの種類を入れかえ、水のマスの一覧と となりの表を作る。
## となり(右・左・下・上)は 水なら番号、空気(水面)は -2、固い物・外は -1
func _commit_mask() -> void:
	kind = _next_kind.duplicate()
	var list := PackedInt32Array()
	for i in kind.size():
		if kind[i] == Kind.WATER:
			list.append(i)
		else:
			v[i * 2] = 0.0
			v[i * 2 + 1] = 0.0
	water = list
	if water.is_empty():
		max_speed = 0.0
		_poked = false
	_nb.resize(list.size() * 4)
	for wi in list.size():
		var i := list[wi]
		var x := i % gw
		var y := i / gw
		_nb[wi * 4] = _nb_code(i + 1, x + 1 < gw)
		_nb[wi * 4 + 1] = _nb_code(i - 1, x > 0)
		_nb[wi * 4 + 2] = _nb_code(i + gw, y + 1 < gh)
		_nb[wi * 4 + 3] = _nb_code(i - gw, y > 0)
	# 圧力の表での番号(水の一覧の番号。空気 -2、固い物 -1)
	var index := {}
	for wi in list.size():
		index[list[wi]] = wi
	_pi.resize(list.size() * 4)
	for k in _nb.size():
		var j := _nb[k]
		_pi[k] = index[j] if j >= 0 else j
	_p.resize(list.size())
	_div.resize(list.size())


func _nb_code(j: int, inside: bool) -> int:
	if not inside:
		return -1
	match kind[j]:
		Kind.WATER:
			return j
		Kind.AIR:
			return -2
	return -1


# ---------------- 流れを起こす・読む ----------------

## 位置 p(セル)の水温。水のマスでなければ NAN
func temp_at(p: Vector2) -> float:
	var x := clampi(int(p.x / CELL), 0, gw - 1)
	var y := clampi(int(p.y / CELL), 0, gh - 1)
	var i := y * gw + x
	if kind[i] == Kind.WATER:
		return temp[i]
	# 水面にまたがるマスは空気あつかいなので、すぐ下が水ならその水温
	if y + 1 < gh and kind[i + gw] == Kind.WATER:
		return temp[i + gw]
	return NAN


## 位置 p(セル)の流れ(なめらかに補間)
func sample(p: Vector2) -> Vector2:
	var q := p / CELL - Vector2(0.5, 0.5)
	var x0 := floori(q.x)
	var y0 := floori(q.y)
	var fx := q.x - x0
	var fy := q.y - y0
	var out := Vector2.ZERO
	for j in 2:
		for i in 2:
			var x := clampi(x0 + i, 0, gw - 1)
			var y := clampi(y0 + j, 0, gh - 1)
			var w := (fx if i == 1 else 1.0 - fx) * (fy if j == 1 else 1.0 - fy)
			var k := (y * gw + x) * 2
			out += Vector2(v[k], v[k + 1]) * w
	return out


## 水のマスだけから 読む流れ(くらげ用)。くらげの体は 粗い地図では 固い物に見えるので、体のある所の マスは 流れが 0 のまま。
## まわりの 水のマスの 流れを 距離で 重みづけして 平均する(体の まわりを 流れる水に 運ばれる)
func sample_water(p: Vector2) -> Vector2:
	var q := p / CELL
	var cx := floori(q.x)
	var cy := floori(q.y)
	var out := Vector2.ZERO
	var tw := 0.0
	for y in range(cy - 2, cy + 3):
		if y < 0 or y >= gh:
			continue
		for x in range(cx - 2, cx + 3):
			if x < 0 or x >= gw:
				continue
			var i := y * gw + x
			if kind[i] != Kind.WATER:
				continue
			var d := (Vector2(x + 0.5, y + 0.5) - q).length()
			if d > 2.6:
				continue
			var w := 1.0 / (0.6 + d * d)
			out += Vector2(v[i * 2], v[i * 2 + 1]) * w
			tw += w
	return out / tw if tw > 0.0 else Vector2.ZERO


## 位置 p のまわり(半径 r セル)の流れに dv を足す(中心ほど強い)
func add_velocity(p: Vector2, dv: Vector2, r: float) -> void:
	_apply(p, r, func(k: int, w: float) -> void:
		v[k] += dv.x * w
		v[k + 1] += dv.y * w)


## 位置 p のまわりの流れを target に近づける(rate = 0..1 の近づき具合)
func drive_toward(p: Vector2, target: Vector2, r: float, rate: float) -> void:
	_apply(p, r, func(k: int, w: float) -> void:
		var a := clampf(rate * w, 0.0, 1.0)
		v[k] = lerpf(v[k], target.x, a)
		v[k + 1] = lerpf(v[k + 1], target.y, a))


func _apply(p: Vector2, r: float, f: Callable) -> void:
	var rr := maxf(r, CELL * 0.75)
	var x0 := maxi(floori((p.x - rr) / CELL), 0)
	var x1 := mini(floori((p.x + rr) / CELL), gw - 1)
	var y0 := maxi(floori((p.y - rr) / CELL), 0)
	var y1 := mini(floori((p.y + rr) / CELL), gh - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if kind[y * gw + x] != Kind.WATER:
				continue
			var c := Vector2((x + 0.5) * CELL, (y + 0.5) * CELL)
			var d := c.distance_to(p)
			if d > rr + CELL * 0.5:
				continue
			f.call((y * gw + x) * 2, clampf(1.0 - d / (rr + CELL * 0.5), 0.0, 1.0))
	_poked = true


# ---------------- 計算 ----------------

func step(dt: float) -> void:
	_acc += dt
	if _acc < STEP:
		return
	var h := minf(_acc, STEP * 3.0)
	_acc = 0.0
	if water.is_empty():
		max_speed = 0.0
		_poked = false
		return
	# 対流:下の水が上の水より温かいと、下は上がり上は下がる
	for wi in water.size():
		var u := _nb[wi * 4 + 3]
		if u < 0:
			continue
		var i := water[wi]
		var d := temp[i] - temp[u]
		if d > 0.5:
			var f := BUOY * minf(d, 40.0) * h
			v[i * 2 + 1] -= f
			v[u * 2 + 1] += f * 0.5
			_poked = true
	if not is_active():
		return
	_poked = false
	var src := v.duplicate()
	var damp := exp(-h / DAMP_TIME)
	var inv := h / CELL
	var nw := water.size()
	# 移流(流れを さかのぼった所の流れを持ってくる)・粘り・減衰
	for wi in nw:
		var i := water[wi]
		var k := i * 2
		var vx := src[k]
		var vy := src[k + 1]
		# さかのぼった所(マス単位)をなめらかに読む
		var qx := float(i % gw) - vx * inv
		var qy := float(i / gw) - vy * inv
		var x0 := floori(qx)
		var y0 := floori(qy)
		var fx := qx - x0
		var fy := qy - y0
		var xa := clampi(x0, 0, gw - 1)
		var xb := clampi(x0 + 1, 0, gw - 1)
		var ya := clampi(y0, 0, gh - 1) * gw
		var yb := clampi(y0 + 1, 0, gh - 1) * gw
		var k00 := (ya + xa) * 2
		var k10 := (ya + xb) * 2
		var k01 := (yb + xa) * 2
		var k11 := (yb + xb) * 2
		var ax := (src[k00] * (1.0 - fx) + src[k10] * fx) * (1.0 - fy) + (src[k01] * (1.0 - fx) + src[k11] * fx) * fy
		var ay := (src[k00 + 1] * (1.0 - fx) + src[k10 + 1] * fx) * (1.0 - fy) + (src[k01 + 1] * (1.0 - fx) + src[k11 + 1] * fx) * fy
		# となりの水と なじむ
		var sx := 0.0
		var sy := 0.0
		var cnt := 0
		for e in 4:
			var j := _nb[wi * 4 + e]
			if j >= 0:
				sx += src[j * 2]
				sy += src[j * 2 + 1]
				cnt += 1
		if cnt > 0:
			ax = lerpf(ax, sx / cnt, VISCOSITY)
			ay = lerpf(ay, sy / cnt, VISCOSITY)
		v[k] = ax * damp
		v[k + 1] = ay * damp
	_project()
	# 壁に向かう流れは止める・速すぎる流れはおさえる
	var mx := 0.0
	for wi in nw:
		var k := water[wi] * 2
		var b := wi * 4
		var vx := v[k]
		var vy := v[k + 1]
		if (vx > 0.0 and _nb[b] == -1) or (vx < 0.0 and _nb[b + 1] == -1):
			vx = 0.0
		if (vy > 0.0 and _nb[b + 2] == -1) or (vy < 0.0 and _nb[b + 3] == -1):
			vy = 0.0
		var l := sqrt(vx * vx + vy * vy)
		if l > MAX_SPEED:
			vx *= MAX_SPEED / l
			vy *= MAX_SPEED / l
			l = MAX_SPEED
		v[k] = vx
		v[k + 1] = vy
		mx = maxf(mx, l)
	max_speed = mx


## 水は縮まない:流れの湧き出し(発散)を圧力で打ち消す。空気のマス(水面)は圧力 0、固い物のマスは流れを通さない
func _project() -> void:
	var nw := water.size()
	for wi in nw:
		var i := water[wi]
		var b := wi * 4
		var r := _nb[b]
		var l := _nb[b + 1]
		var d := _nb[b + 2]
		var u := _nb[b + 3]
		var vr := 0.0 if r == -1 else (v[r * 2] if r >= 0 else v[i * 2])
		var vl := 0.0 if l == -1 else (v[l * 2] if l >= 0 else v[i * 2])
		var vd := 0.0 if d == -1 else (v[d * 2 + 1] if d >= 0 else v[i * 2 + 1])
		var vu := 0.0 if u == -1 else (v[u * 2 + 1] if u >= 0 else v[i * 2 + 1])
		_div[wi] = 0.5 * ((vr - vl) + (vd - vu))
		_p[wi] = 0.0
	for it in JACOBI:
		for wi in nw:
			var s := 0.0
			var n := 0
			for e in 4:
				var j := _pi[wi * 4 + e]
				if j == -1:
					continue
				n += 1
				if j >= 0:
					s += _p[j]
			if n > 0:
				_p[wi] = (s - _div[wi]) / n
	for wi in nw:
		var i := water[wi]
		var b := wi * 4
		var pc := _p[wi]
		var pr := _press(_pi[b], pc)
		var pl := _press(_pi[b + 1], pc)
		var pd := _press(_pi[b + 2], pc)
		var pu := _press(_pi[b + 3], pc)
		v[i * 2] -= 0.5 * (pr - pl)
		v[i * 2 + 1] -= 0.5 * (pd - pu)


func _press(j: int, pc: float) -> float:
	if j == -1:
		return pc
	return _p[j] if j >= 0 else 0.0
