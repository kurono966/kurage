extends RefCounted
## (使う側は preload して TankGen という名前で使う)
## シード値から水そうの中身を作る:水の深さ、砂の地形(起伏・形)、岩(石を底から積んだ こぶ)、石ころ、流木。
## テーマ(岩場・森の池・火山の泉・氷の洞窟・沈没船・白い砂浜)ごとに、岩盤のアーチ・溶岩だまり・沈没船・つらら・エアストーンなどの飾りを置く。
## 岩盤・エアストーン・万年氷は水そうの生成だけで使う物質(消すことはできる)。
## 石は真下にしか落ちないので、底から積んだ こぶは形をたもつ(下を消すと上が落ちてくる)。
## 同じシードなら同じ配置になる(乱数はこの中だけで使い、ゲームの他の乱数とは分ける)。
## 物質や物理はそのまま使い、初めの配置だけを変える。水そうの外わく(壊れない底・金属の左右の壁・大きさ)は KurageFarm が作る。

const SEED_MAX := 999999

## 地形の形
enum Profile { FLAT, BASIN, SLOPE, TWIN }

## 水そうのテーマ(シードで決まる)。テーマごとに地形・飾り・水温が変わる
enum TankTheme { ROCKY, FOREST, VOLCANO, ICE, WRECK, BEACH }
const THEME_NAMES := ["岩場", "森の池", "火山の泉", "氷の洞窟", "沈没船", "白い砂浜"]
## テーマの気温(水温はこれに向かう)
const THEME_AMBIENT := [20.0, 20.0, 23.0, 8.0, 20.0, 22.0]
## テーマごとの数(最小, 最大):岩のこぶ・石ころの群れ・岩盤のアーチ・水草の株・エアストーン
const ROCKS_N := [Vector2i(2, 4), Vector2i(0, 2), Vector2i(1, 3), Vector2i(1, 2), Vector2i(0, 2), Vector2i(0, 1)]
const STONES_N := [Vector2i(4, 8), Vector2i(1, 4), Vector2i(2, 6), Vector2i(2, 5), Vector2i(2, 5), Vector2i(0, 2)]
const ARCH_N := [Vector2i(1, 2), Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 0), Vector2i(0, 0)]
const PLANTS_N := [Vector2i(2, 4), Vector2i(4, 7), Vector2i(1, 2), Vector2i(0, 1), Vector2i(2, 4), Vector2i(3, 6)]
const AIR_N := [Vector2i(1, 2), Vector2i(0, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 1), Vector2i(1, 1)]
## 流木:(出る確率, 最小の本数, 最大の本数)
const DRIFT := [Vector3(0.3, 1, 1), Vector3(1.0, 2, 4), Vector3(0.2, 1, 1), Vector3(0.0, 0, 0), Vector3(0.3, 1, 1), Vector3(0.4, 1, 2)]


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
## 返り値:{ "water_top": 水面の高さ, "ground": 列ごとの地面(砂・岩)の上端 y(x = int(l) + 1 + i),
##   "theme": テーマの番号, "air_stones": エアストーンの位置(石の上の面) }
static func build(sim: FallingSandSim, seed: int, l: float, r: float, top: float, floor_y: float) -> Dictionary:
	var g := RandomNumberGenerator.new()
	g.seed = seed
	var theme := g.randi_range(0, TankTheme.size() - 1)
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
	match theme:
		TankTheme.BEACH:
			# 浅くて明るい:砂が厚く、ゆるい坂
			water_top = top + g.randf_range(26.0, 38.0)
			depth = g.randf_range(14.0, 22.0)
			amp = g.randf_range(2.0, 6.0)
			profile = Profile.SLOPE
		TankTheme.ICE:
			water_top = top + g.randf_range(16.0, 26.0)
		TankTheme.VOLCANO:
			depth = g.randf_range(5.0, 11.0)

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
	# 森の池:砂の上に泥の層
	var mud := PackedFloat32Array()
	if theme == TankTheme.FOREST:
		mud.resize(n)
		for i in n:
			mud[i] = sand[i] + 2.5 + 1.5 * jag.get_noise_1d(i * 3 + 500)

	# 岩:砂から突き出す石の こぶ。ぎざぎざの山形で、少しかたむくこともある。底から積むので崩れない
	var rock := PackedFloat32Array()
	rock.resize(n)
	var rocks_n: Vector2i = ROCKS_N[theme]
	for k in g.randi_range(rocks_n.x, rocks_n.y):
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
		ground[i] = floor_y - maxf(maxf(sand[i], rock[i]), mud[i] if theme == TankTheme.FOREST else 0.0)

	# 置く:水 → 岩盤 → 砂 → 泥 → 石ころ → 岩 → 流木 → テーマの飾り → 水草 → エアストーン
	# (置くブラシは空いた所と液体にしか置けないので、先に置いた物は後から置いた物に上書きされない)
	var P := FallingSandSim.BRUSH_PAINT
	var R := FallingSandSim.SHAPE_RECT
	var O := FallingSandSim.SHAPE_ROUND
	sim.stamp(P, R, Vector2(x0, water_top), Vector2(x1, floor_y), 1, MaterialDB.id_of("water"))
	# 岩盤のアーチと岩棚(砂より先に置くので、足もとは砂にうまる)
	var arch_n: Vector2i = ARCH_N[theme]
	for k in g.randi_range(arch_n.x, arch_n.y):
		_arch(sim, g, x0, n, ground, water_top)
	if theme == TankTheme.ROCKY or (theme == TankTheme.ICE and g.randf() < 0.5):
		_shelf(sim, g, x0, n, ground, water_top)
	_stamp_columns(sim, sand, x0, floor_y, MaterialDB.id_of("sand"))
	if theme == TankTheme.FOREST:
		_stamp_columns(sim, mud, x0, floor_y, MaterialDB.id_of("mud"))
	var stone := MaterialDB.id_of("stone")
	var stones_n: Vector2i = STONES_N[theme]
	var stone_x: Array[int] = []   # 石ころを置いた列(エアストーンを避けさせる)
	for k in g.randi_range(stones_n.x, stones_n.y):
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
			stone_x.append(ii)
			sim.stamp(P, O, p, p, rad, stone)
	_stamp_columns(sim, rock, x0, floor_y, stone)
	var air_vent: Array[Vector2] = []
	var wood := MaterialDB.id_of("wood")
	var drift: Vector3 = DRIFT[theme]
	if g.randf() < drift.x:
		# 流木:砂の上に横たわる木の棒(少しかたむく)。両はしの低いほうの地面に乗せる
		# 森の池は太くて長い倒木に枝つき
		var big := theme == TankTheme.FOREST
		for k in g.randi_range(int(drift.y), int(drift.z)):
			var length := g.randi_range(22, 44) if big else g.randi_range(10, 26)
			var i := g.randi_range(2, n - length - 3)
			var rad := g.randf_range(1.6, 2.4) if big else 1.2
			var ya := ground[i] - rad - 1.0
			var yb := ground[i + length] - rad - 1.0
			var a := Vector2(x0 + i, ya)
			var b := Vector2(x0 + i + length, yb)
			sim.stamp(P, O, a, b, rad, wood)
			if big:
				for j in g.randi_range(1, 3):
					var f := a.lerp(b, g.randf_range(0.2, 0.8))
					sim.stamp(P, O, f, f + Vector2(g.randf_range(-6.0, 6.0), -g.randf_range(5.0, 12.0)), 0.8, wood)
	match theme:
		TankTheme.VOLCANO:
			for k in g.randi_range(1, 2):
				var i := g.randi_range(14, n - 15)
				air_vent.append(_vent(sim, g, x0 + i, ground[i], floor_y))
		TankTheme.WRECK:
			_wreck(sim, g, x0, n, ground, water_top)
		TankTheme.ICE:
			_ice(sim, g, x0, x1, n, ground, water_top)
	# 水草の株:砂の上に小さな芽を置く(水の中で だんだん上へ育つ)
	var plant := MaterialDB.id_of("plant")
	var plants_n: Vector2i = PLANTS_N[theme]
	for k in g.randi_range(plants_n.x, plants_n.y):
		var i := g.randi_range(6, n - 7)
		for j in g.randi_range(2, 5):
			var ii := clampi(i + g.randi_range(-8, 8), 2, n - 3)
			var y := ground[ii] - 1.0
			if y > water_top + 12.0:
				sim.stamp(P, R, Vector2(x0 + ii, y - 1.0), Vector2(x0 + ii, y), 0.0, plant)
	# エアストーン:地面の上に小さな石。泡の柱を立てる(水流は KurageFarm が起こす)
	var air: Array[Vector2] = []
	var air_stone := MaterialDB.id_of("air_stone")
	# 火山の泉:ガラスの窓の上にエアストーン(温泉の泡)
	for p in air_vent:
		sim.stamp(P, R, p + Vector2(-1, 0), p + Vector2(1, 1), 0.0, air_stone)
		air.append(p)
	var air_n: Vector2i = AIR_N[theme]
	for k in g.randi_range(air_n.x, air_n.y):
		# 水が深い所を選ぶ(何回か試す)
		# 石ころ・岩の上は避ける(石が先に置かれていると置けない)
		var i := -1
		for tries in 12:
			var j := g.randi_range(10, n - 11)
			if rock[j] > sand[j] or stone_x.any(func(sx: int) -> bool: return absi(sx - j) < 8):
				continue
			if i < 0 or ground[j] > ground[i]:
				i = j
		if i < 0:
			continue
		var y := ground[i]
		if y < water_top + 16.0:
			continue
		sim.stamp(P, R, Vector2(x0 + i - 1, y - 2.0), Vector2(x0 + i + 1, y - 1.0), 0.0, air_stone)
		air.append(Vector2(x0 + i, y - 2.0))
	# 森の池:水面に落ち葉が浮かんでいる
	if theme == TankTheme.FOREST:
		var leaf := MaterialDB.id_of("leaf")
		for k in g.randi_range(2, 5):
			var i := g.randi_range(4, n - 24)
			var w := g.randi_range(6, 20)
			sim.stamp(P, R, Vector2(x0 + i, water_top - 2.0), Vector2(x0 + i + w, water_top - 1.0), 0.0, leaf)
	return { "water_top": water_top, "ground": ground, "x0": x0, "theme": theme, "air_stones": air }


## シードから決まるテーマ(build と同じ乱数の最初の値)
static func theme_of(seed: int) -> int:
	var g := RandomNumberGenerator.new()
	g.seed = seed
	return g.randi_range(0, TankTheme.size() - 1)


## 岩盤のアーチ:地面から地面へ かかる半円(ぎざぎざの太さ)。下をくらげが くぐれる
static func _arch(sim: FallingSandSim, g: RandomNumberGenerator, x0: int, n: int, ground: PackedFloat32Array, water_top: float) -> void:
	var span := g.randi_range(30, 62)
	var i := g.randi_range(4, n - span - 5)
	var base_y := maxf(ground[i], ground[i + span]) + 3.0
	var hgt := minf(g.randf_range(20.0, 40.0), base_y - water_top - 10.0)
	if hgt < 9.0:
		return
	var bedrock := MaterialDB.id_of("bedrock")
	var thick := g.randf_range(2.6, 4.0)
	var cx := x0 + i + span * 0.5
	var prev := Vector2(cx + span * 0.5, base_y)
	var segs := 20
	for k in range(1, segs + 1):
		var th := PI * k / segs
		var p := Vector2(cx + span * 0.5 * cos(th), base_y - hgt * sin(th))
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, prev, p, thick + g.randf_range(-0.4, 0.8), bedrock)
		prev = p


## 岩棚:地面から立つ岩盤の柱と、その上から横へ張り出す棚。棚の下は日かげの隠れ家
static func _shelf(sim: FallingSandSim, g: RandomNumberGenerator, x0: int, n: int, ground: PackedFloat32Array, water_top: float) -> void:
	var i := g.randi_range(12, n - 13)
	var gy := ground[i] + 3.0
	var hgt := minf(g.randf_range(20.0, 34.0), gy - water_top - 10.0)
	if hgt < 9.0:
		return
	var bedrock := MaterialDB.id_of("bedrock")
	var dir := 1.0 if i < n * 0.5 else -1.0
	var top_p := Vector2(x0 + i, gy - hgt)
	var end_p := top_p + Vector2(dir * g.randf_range(20.0, 34.0), g.randf_range(-3.0, 3.0))
	var O := FallingSandSim.SHAPE_ROUND
	sim.stamp(FallingSandSim.BRUSH_PAINT, O, Vector2(x0 + i, gy), top_p, g.randf_range(3.5, 5.0), bedrock)
	sim.stamp(FallingSandSim.BRUSH_PAINT, O, top_p, end_p, g.randf_range(2.2, 3.2), bedrock)


## 火山の泉:底の岩盤の中に地熱の岩(いつも熱い)。上はガラスの窓で、ガラスごしに水を温める(温かい水が昇って対流が起きる)
## 返り値:窓の上(エアストーンを置く所)
static func _vent(sim: FallingSandSim, g: RandomNumberGenerator, cx: float, gy: float, floor_y: float) -> Vector2:
	var P := FallingSandSim.BRUSH_PAINT
	var E := FallingSandSim.BRUSH_ERASE
	var O := FallingSandSim.SHAPE_ROUND
	var R := FallingSandSim.SHAPE_RECT
	var S := FallingSandSim.STAMP_SOLID
	var cy := minf(gy + 2.0, floor_y - 5.0)
	var bedrock := MaterialDB.id_of("bedrock")
	var c := Vector2(cx, cy)
	sim.stamp(E, O, c, c, 12.0, 0, S | FallingSandSim.STAMP_KEEP_WALLS)
	sim.stamp(P, O, c, c, 11.0, bedrock)
	# 中をくりぬいて地熱の岩を入れる
	var w := g.randf_range(6.0, 8.0)
	var a := Vector2(cx - w, cy - 3.0)
	var b := Vector2(cx + w, cy + 3.0)
	sim.stamp(E, R, a, b, 0.0, bedrock, S | FallingSandSim.STAMP_ONLY_MAT)
	sim.stamp(P, R, a, b, 0.0, MaterialDB.id_of("hot_rock"))
	# 上にガラスの窓
	var wa := Vector2(cx - w + 1.0, cy - 12.0)
	var wb := Vector2(cx + w - 1.0, cy - 4.0)
	sim.stamp(E, R, wa, wb, 0.0, bedrock, S | FallingSandSim.STAMP_ONLY_MAT)
	sim.stamp(P, R, Vector2(wa.x, cy - 5.0), wb, 0.0, MaterialDB.id_of("glass"))
	# まわりの空いた所に水をもどす
	sim.stamp(P, O, c, c, 13.0, MaterialDB.id_of("water"))
	return Vector2(cx, cy - 7.0)


## 沈没船:かたむいた木の船体(中は空洞で、横に穴)、折れたマスト、そばに金属のいかり と 宝箱
static func _wreck(sim: FallingSandSim, g: RandomNumberGenerator, x0: int, n: int, ground: PackedFloat32Array, water_top: float) -> void:
	var P := FallingSandSim.BRUSH_PAINT
	var O := FallingSandSim.SHAPE_ROUND
	var R := FallingSandSim.SHAPE_RECT
	var wood := MaterialDB.id_of("wood")
	var metal := MaterialDB.id_of("metal")
	var length := g.randi_range(60, 84)
	var i := g.randi_range(8, n - length - 8)
	var ya := ground[i + 3] + 1.0
	var yb := ground[i + length - 3] + 1.0
	var hgt := minf(g.randf_range(16.0, 22.0), minf(ya, yb) - water_top - 8.0)
	if hgt < 6.0:
		return
	var A := Vector2(x0 + i + 3, ya)                 # 船尾の底
	var B := Vector2(x0 + i + length - 3, yb)        # 船首の底
	var up := Vector2(0, -hgt)
	var bow := B + up + Vector2(9, 0)
	var stern := A + up + Vector2(-4, 0)
	sim.stamp(P, O, A, B, 1.8, wood)                          # 底
	sim.stamp(P, O, B, bow, 1.6, wood)                        # 船首(外へ反る)
	sim.stamp(P, O, A, A.lerp(stern, 0.45), 1.6, wood)        # 船尾(上が折れて穴)
	sim.stamp(P, O, bow, bow.lerp(stern, 0.4), 1.3, wood)     # 甲板の残り
	# 肋骨(船体の骨組み)が少し
	for k in g.randi_range(2, 4):
		var t := g.randf_range(0.2, 0.8)
		var f := A.lerp(B, t)
		sim.stamp(P, O, f, f + up * g.randf_range(0.3, 0.7), 0.8, wood)
	# 折れたマスト
	var m0 := A.lerp(B, 0.5)
	var mtop := m0 + Vector2(g.randf_range(-6.0, 6.0), -minf(hgt * 1.7, m0.y - water_top - 4.0))
	sim.stamp(P, O, m0, mtop, 1.4, wood)
	# いかり:船のそばの地面に
	var j := clampi(i + (length + g.randi_range(8, 20) if g.randf() < 0.5 else -g.randi_range(8, 16)), 6, n - 7)
	var ay := ground[j] - 1.0
	var ax := float(x0 + j)
	sim.stamp(P, O, Vector2(ax, ay - 12.0), Vector2(ax, ay), 0.9, metal)
	sim.stamp(P, O, Vector2(ax - 5.0, ay - 4.0), Vector2(ax, ay), 0.9, metal)
	sim.stamp(P, O, Vector2(ax + 5.0, ay - 4.0), Vector2(ax, ay), 0.9, metal)
	sim.stamp(P, O, Vector2(ax - 3.0, ay - 10.0), Vector2(ax + 3.0, ay - 10.0), 0.8, metal)
	# 宝箱:船の中に
	var tx := A.lerp(B, g.randf_range(0.2, 0.35)).x
	var ty := lerpf(ya, yb, 0.25) - 2.5
	sim.stamp(P, R, Vector2(tx - 3, ty - 4), Vector2(tx + 3, ty), 0.0, wood)
	sim.stamp(P, R, Vector2(tx - 3, ty - 3), Vector2(tx + 3, ty - 3), 0.0, metal)
	sim.stamp(P, R, Vector2(tx, ty - 2), Vector2(tx, ty - 2), 0.0, MaterialDB.id_of("food"))


## 氷の洞窟:壁から張り出す岩盤の天井と、そこから下がる つらら(万年氷)。底にも氷のかたまり
static func _ice(sim: FallingSandSim, g: RandomNumberGenerator, x0: int, x1: int, n: int, ground: PackedFloat32Array, water_top: float) -> void:
	var P := FallingSandSim.BRUSH_PAINT
	var O := FallingSandSim.SHAPE_ROUND
	var bedrock := MaterialDB.id_of("bedrock")
	var ice := MaterialDB.id_of("glacier_ice")
	for side in [0, 1]:
		if side == 1 and g.randf() < 0.3:
			continue
		var slab := g.randf_range(30.0, 60.0)
		var wx := float(x0) if side == 0 else float(x1)
		var dir := 1.0 if side == 0 else -1.0
		var y0 := water_top + g.randf_range(-2.0, 3.0)
		var tip := Vector2(wx + dir * slab, y0 + g.randf_range(1.0, 5.0))
		sim.stamp(P, O, Vector2(wx, y0), tip, g.randf_range(3.5, 5.0), bedrock)
		sim.stamp(P, O, Vector2(wx, y0 - 4.0), Vector2(wx + dir * slab * 0.5, y0 - 2.0), 4.0, bedrock)
		# つらら
		var k := 3.0
		while k < slab - 2.0:
			var p := Vector2(wx + dir * k, lerpf(y0, tip.y, k / slab) + 2.0)
			var l := g.randf_range(5.0, 20.0)
			sim.stamp(P, O, p, p + Vector2(0, l * 0.5), 2.0, ice)
			sim.stamp(P, O, p, p + Vector2(0, l), 1.0, ice)
			k += g.randf_range(3.0, 8.0)
	for k in g.randi_range(2, 4):
		var i := g.randi_range(6, n - 7)
		var rad := g.randf_range(2.0, 4.5)
		var p := Vector2(x0 + i, ground[i] - rad * 0.5)
		sim.stamp(P, O, p, p, rad, ice)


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
