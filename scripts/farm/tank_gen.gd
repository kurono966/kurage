extends RefCounted
## (使う側は preload して TankGen という名前で使う)
## シード値から水そうの中身を作る:水の深さ、砂の地形(起伏・形)、岩(石を底から積んだ こぶ)、石ころ、流木。
## 使う物質はプレイヤーが置ける(消せる)物だけ:水・砂・石・木材。プレイヤーが作ろうと思えば同じ物を作れる。
## 石は真下にしか落ちないので、底から積んだ こぶは形をたもつ(下を消すと上が落ちてくる)。
## 同じシードなら同じ配置になる(乱数はこの中だけで使い、ゲームの他の乱数とは分ける)。
## 物質や物理はそのまま使い、初めの配置だけを変える。水そうの外わく(壊れない底・金属の左右の壁・大きさ)は KurageFarm が作る。

const SEED_MAX := 999999

## 地形の形
enum Profile { FLAT, BASIN, SLOPE, TWIN }


## 新しいシードを選ぶ(ゲームの乱数から)
static func random_seed(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(0, SEED_MAX)


## 入力された文字をシードにする。数字ならその数、それ以外の文字なら文字から決まる数。空なら -1
static func parse_seed(text: String) -> int:
	var t := text.strip_edges()
	if t == "":
		return -1
	if t.is_valid_int():
		return absi(t.to_int()) % (SEED_MAX + 1)
	return absi(hash(t)) % (SEED_MAX + 1)


## 水そうの中身を sim に置く。l / r は水そうの内側の左右の壁の位置、top は壁の上端、floor_y は底(セル)。
## 返り値:{ "water_top": 水面の高さ, "ground": 列ごとの地面(砂・岩)の上端 y(x = int(l) + 1 + i) }
static func build(sim: FallingSandSim, seed: int, l: float, r: float, top: float, floor_y: float) -> Dictionary:
	var g := RandomNumberGenerator.new()
	g.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = g.randi()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = g.randf_range(0.006, 0.018)
	noise.fractal_octaves = 3
	var jag := FastNoiseLite.new()
	jag.seed = g.randi()
	jag.frequency = 0.15

	var x0 := int(l) + 1
	var x1 := int(r) - 1
	var n := x1 - x0 + 1
	# 水の深さ(水面の高さ)、砂の平均の厚さ、起伏の大きさ、地形の形
	var water_top := top + g.randf_range(10.0, 32.0)
	var depth := g.randf_range(5.0, 20.0)
	var amp := g.randf_range(3.0, 16.0)
	var profile := g.randi_range(0, Profile.size() - 1)
	var flip := g.randf() < 0.5

	# 砂の厚さ(列ごと)
	var sand := PackedFloat32Array()
	sand.resize(n)
	for i in n:
		var u := float(i) / (n - 1)
		if flip:
			u = 1.0 - u
		var shape := 0.0
		match profile:
			Profile.BASIN:
				shape = pow(absf(u - 0.5) * 2.0, 2.0) * 16.0 - 5.0       # まん中が深い
			Profile.SLOPE:
				shape = lerpf(-4.0, 16.0, u)                             # 片側が浅い
			Profile.TWIN:
				shape = (0.5 + 0.5 * cos(u * TAU * 2.0)) * 12.0 - 4.0    # くぼみが2つ
		sand[i] = clampf(depth + shape + noise.get_noise_1d(i) * amp * 1.6, 3.0, 48.0)

	# 岩:砂から突き出す石の こぶ(1〜4 個)。ぎざぎざの山形で、少しかたむくこともある。底から積むので崩れない
	var rock := PackedFloat32Array()
	rock.resize(n)
	for k in g.randi_range(1, 4):
		var cx := g.randi_range(8, n - 9)
		var w := g.randf_range(6.0, 28.0)
		var hgt := g.randf_range(4.0, 30.0)
		var lean := g.randf_range(-0.4, 0.4)
		for i in range(maxi(cx - int(w * 1.5), 0), mini(cx + int(w * 1.5) + 1, n)):
			var d := (i - cx) / (w * (1.0 + lean * signf(i - cx)))
			var kk := 1.0 - d * d
			if kk <= 0.0:
				continue
			var h := sand[cx] - 2.0 + hgt * sqrt(kk) * (0.85 + 0.3 * jag.get_noise_1d(i + k * 97))
			rock[i] = maxf(rock[i], h)

	var ground := PackedFloat32Array()
	ground.resize(n)
	for i in n:
		ground[i] = floor_y - maxf(sand[i], rock[i])

	# 置く:水 → 砂 → 石ころ → 岩 → 流木(後から置いた物が上書きする)
	var P := FallingSandSim.BRUSH_PAINT
	var R := FallingSandSim.SHAPE_RECT
	var O := FallingSandSim.SHAPE_ROUND
	sim.stamp(P, R, Vector2(x0, water_top), Vector2(x1, floor_y), 1, MaterialDB.id_of("water"))
	_stamp_columns(sim, sand, x0, floor_y, MaterialDB.id_of("sand"))
	var stone := MaterialDB.id_of("stone")
	for k in g.randi_range(2, 7):
		# 石ころの群れ:石は砂より重く沈むので、底から砂の上に頭を出す大きさで置く(砂の薄い所を選ぶ)
		var i := g.randi_range(4, n - 5)
		for tries in 6:
			var j := g.randi_range(4, n - 5)
			if sand[j] < sand[i]:
				i = j
		for j in g.randi_range(1, 4):
			var ii := clampi(i + g.randi_range(-10, 10), 2, n - 3)
			var rad := sand[ii] * 0.5 + g.randf_range(1.0, 3.0)
			var p := Vector2(x0 + ii, floor_y - rad + 0.5)
			sim.stamp(P, O, p, p, rad, stone)
	_stamp_columns(sim, rock, x0, floor_y, stone)
	if g.randf() < 0.4:
		# 流木:砂の上に横たわる木の棒(少しかたむく)。両はしの低いほうの地面に乗せる
		var wood := MaterialDB.id_of("wood")
		for k in g.randi_range(1, 2):
			var length := g.randi_range(10, 26)
			var i := g.randi_range(2, n - length - 3)
			var ya := ground[i] - 1.5
			var yb := ground[i + length] - 1.5
			sim.stamp(P, O, Vector2(x0 + i, ya), Vector2(x0 + i + length, yb), 1.0, wood)
	return { "water_top": water_top, "ground": ground, "x0": x0 }


## 列ごとの高さ(底からの厚さ)を、同じ高さが続く所はまとめて四角で置く(stamp 1回 = GPU の処理1回なので数を減らす)
static func _stamp_columns(sim: FallingSandSim, heights: PackedFloat32Array, x0: int, floor_y: float, mat: int) -> void:
	var start := 0
	var cur := roundi(heights[0])
	for i in range(1, heights.size() + 1):
		var h := roundi(heights[i]) if i < heights.size() else -1
		if h == cur:
			continue
		if cur > 0:
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT,
					Vector2(x0 + start, floor_y - cur), Vector2(x0 + i - 1, floor_y), 1, mat)
		start = i
		cur = h


## くらげを置く場所:水そうを count 等分した各区間で、いちばん水が深い列の、水面と地面のまん中
static func spawn_points(t: Dictionary, count: int) -> Array[Vector2]:
	var ground: PackedFloat32Array = t["ground"]
	var water_top: float = t["water_top"]
	var x0: int = t["x0"]
	var n := ground.size()
	var out: Array[Vector2] = []
	for k in count:
		var a := int(n * (k + 0.2) / count)
		var b := int(n * (k + 0.8) / count)
		var best := a
		for i in range(a, b):
			if ground[i] > ground[best]:
				best = i
		out.append(Vector2(x0 + best, lerpf(water_top + 6.0, ground[best] - 6.0, 0.5)))
	return out
