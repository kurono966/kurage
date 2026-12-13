class_name CreatureArt
extends RefCounted
## 生き物のドット絵。体は1ドット = シミュレーションの1セルとして格子に書き込まれ、
## まわりの物質と同じライティングで描かれる(sand_sim.glsl の ST_SPRITE)。
##
## 色番号(0..63)= 色(0..15)+ 状態ごとの色替え(0:ふつう 16:凍った 32:こげた 48:しびれた)。
## 色 8・9 のドットは「やわらかい」(触手):物を押しのけず、空いている所にだけ描く。
##
## 見た目は遺伝子からプロシージャルに作る:
##   傘の形(まる・ひらたい・とんがり・フリル。まる は手描きの絵、ほかは形の式から作る)
##   模様(水玉・しま・光る帯)・触手の長さ・まれに 角(一本角・二本角)や 羽(天使・こうもり)

enum Tint { NORMAL = 0, FROZEN = 16, BURNT = 32, SHOCK = 48 }

const C_OUTLINE := 1
const C_BELL := 2
const C_BELL_LIGHT := 3
const C_HIGHLIGHT := 4
const C_EYE := 5
const C_CHEEK := 6
const C_CORE := 7
const C_TENTACLE := 8
const C_TIP := 9
const C_HORN := 10
const C_HORN_TIP := 11
const C_FEATHER := 12
const C_FEATHER_SHADE := 13
const C_MEMBRANE := 14
const C_SHARK := 15               # サメの背中(サメは ほかに凍った時の色も借りる。sharks.gd)

enum Bell { ROUND, FLAT, POINTY, FRILL }
enum Pattern { NONE, SPOTS, STRIPES, RING }
const BELL_NAMES := ["まる", "ひらたい", "とんがり", "フリル"]
const PATTERN_NAMES := ["なし", "水玉", "しま", "光る帯"]
const HORN_NAMES := ["なし", "一本角", "二本角"]
const WING_NAMES := ["なし", "天使の羽", "こうもりの羽"]

## 羽の絵(右側。左は左右反転)。[絵, 体につく行]。F 羽 / S 羽の影 / B 膜 / 1 骨
const WINGS := {
	"angel_up": [["...FF", "..FFS", ".FFS.", "FFS..", "FS..."], 4],
	"angel_down": [["FS...", "FFS..", ".FFS.", "..FFS", "...F."], 0],
	"bat_up": [["....1", "..11B", ".1BBB", "1BB1B", "1B.1."], 3],
	"bat_down": [["1B.1.", "1BB1B", ".1BBB", "..11B", "....1"], 1],
	"angel_up_s": [["..F", ".FS", "FS."], 2],
	"angel_down_s": [["FS.", ".FS", "..F"], 0],
	"bat_up_s": [["..1", ".1B", "1B."], 2],
	"bat_down_s": [["1B.", ".1B", "..1"], 0],
}
const WING_COLORS := { "F": C_FEATHER, "S": C_FEATHER_SHADE, "B": C_MEMBRANE, "1": C_OUTLINE }

## 作った傘の絵の置き場 { 鍵: [行の配列, 傘本体の行数] }
static var _cache: Dictionary = {}

## [色, 発光の強さ]
const BASE := {
	C_OUTLINE: [Color(0.42, 0.14, 0.40), 0.05],
	C_BELL: [Color(0.96, 0.50, 0.78), 0.10],
	C_BELL_LIGHT: [Color(1.00, 0.72, 0.89), 0.15],
	C_HIGHLIGHT: [Color(1.00, 0.97, 1.00), 0.35],
	C_EYE: [Color(0.10, 0.04, 0.12), 0.0],
	C_CHEEK: [Color(1.00, 0.40, 0.52), 0.10],
	C_CORE: [Color(1.00, 0.62, 0.92), 0.55],
	C_TENTACLE: [Color(0.86, 0.45, 0.84), 0.25],
	C_TIP: [Color(1.00, 0.78, 1.00), 0.70],
	C_HORN: [Color(1.00, 0.93, 0.74), 0.10],
	C_HORN_TIP: [Color(1.00, 0.80, 0.34), 0.45],
	C_FEATHER: [Color(1.00, 1.00, 1.00), 0.30],
	C_FEATHER_SHADE: [Color(0.78, 0.84, 1.00), 0.15],
	C_MEMBRANE: [Color(0.50, 0.26, 0.58), 0.08],
	C_SHARK: [Color(0.36, 0.44, 0.58), 0.02],
}

## くらげちゃん:ひらいた傘(15×10)と、すぼめた傘(13×11)。'.' は透明
const KURAGE_OPEN: Array[String] = [
	"....1111111....",
	"..11233322211..",
	".1233777322221.",
	".1237477722221.",
	"123377772222221",
	"122222222222221",
	"122222222222221",
	"122222222222221",
	"112222222222211",
	".1.1.1.1.1.1.1.",
]
const KURAGE_CLOSED: Array[String] = [
	"...1111111...",
	"..123332211..",
	".12377732221.",
	".12374773221.",
	"1233777222221",
	"1222222222221",
	"1222222222221",
	"1222222222221",
	"1222222222221",
	"1122222222211",
	"1.1.1.1.1.1.1",
]


## 小さめのおとな:ひらいた傘(13×9)と、すぼめた傘(11×10)
const KURAGE_S_OPEN: Array[String] = [
	"...1111111...",
	".11233322211.",
	"1233777322221",
	"1237477722221",
	"1222222222221",
	"1222222222221",
	"1222222222221",
	"1122222222211",
	".1.1.1.1.1.1.",
]
const KURAGE_S_CLOSED: Array[String] = [
	"..1111111..",
	".123332211.",
	"12377732221",
	"12374773221",
	"12222222221",
	"12222222221",
	"12222222221",
	"12222222221",
	"11222222211",
	"1.1.1.1.1.1",
]

## 大きめのおとな:ひらいた傘(17×11)と、すぼめた傘(15×12)
const KURAGE_L_OPEN: Array[String] = [
	".....1111111.....",
	"..1123333222211..",
	".112337773222221.",
	".123377477722221.",
	"12233777722222221",
	"12222222222222221",
	"12222222222222221",
	"12222222222222221",
	"12222222222222221",
	"11222222222222211",
	".1.1.1.1.1.1.1.1.",
]
const KURAGE_L_CLOSED: Array[String] = [
	"....1111111....",
	"..11233322211..",
	".1233777322221.",
	".1237477722221.",
	"123377772222221",
	"122222222222221",
	"122222222222221",
	"122222222222221",
	"122222222222221",
	"122222222222221",
	"112222222222211",
	"1.1.1.1.1.1.1.1",
]

## 大きさごとの [ひらいた絵, すぼめた絵, 触手の位置(ひらく), 触手の位置(すぼめる), 触手の長さ(ひらく), 触手の長さ(すぼめる)]
const SIZES := [
	[KURAGE_S_OPEN, KURAGE_S_CLOSED, [-4, -1, 1, 4], [-3, -1, 1, 3], 4, 6],
	[KURAGE_OPEN, KURAGE_CLOSED, [-4, -2, 0, 2, 4], [-3, -1, 1, 3], 5, 7],
	[KURAGE_L_OPEN, KURAGE_L_CLOSED, [-6, -4, -2, 0, 2, 4, 6], [-5, -3, -1, 1, 3, 5], 6, 8],
]

## 赤ちゃん(9×7)
const KURAGE_BABY: Array[String] = [
	"..11111..",
	".1233321.",
	"123777221",
	"122222221",
	"122222221",
	"112222211",
	".1.1.1.1.",
]


static func palette_floats() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(64 * 4)
	for tint in [Tint.NORMAL, Tint.FROZEN, Tint.BURNT, Tint.SHOCK]:
		for c in BASE:
			var col: Color = BASE[c][0]
			var em: float = BASE[c][1]
			match tint:
				Tint.FROZEN:
					col = col.lerp(Color(0.62, 0.86, 1.0), 0.7) if c != C_EYE else Color(0.1, 0.2, 0.4)
					em *= 0.3
				Tint.BURNT:
					col = Color(col.r * 0.45 + 0.08, col.g * 0.32 + 0.04, col.b * 0.3 + 0.03)
					em = 0.0
				Tint.SHOCK:
					col = Color(0.75, 0.9, 1.0) if c != C_EYE and c != C_OUTLINE else Color(1.0, 1.0, 0.6)
					em = 1.2
			var i: int = (tint + c) * 4
			out[i] = col.r
			out[i + 1] = col.g
			out[i + 2] = col.b
			out[i + 3] = em
	return out


## 生き物 c のドットを out に積む(sand_sim の BodyPixels の形)
static func build(c: Creature, slot: int, out: PackedInt32Array, w: int, h: int) -> void:
	var closed := c.pulse_t > 0.0
	var sz: Array = SIZES[clampi(c.size_class, 0, SIZES.size() - 1)]
	var bell := bell_rows(c, closed)
	var rows: Array[String] = bell[0]
	var body_h: int = bell[1]
	var bw := rows[0].length()
	var bh := rows.size()
	var tint := c.tint()
	var o := Vector2i(roundi(c.pos.x + c.jitter.x), roundi(c.pos.y + c.jitter.y)) - Vector2i(bw / 2, bh / 2)
	var face := _face(c, bw, body_h + 1)
	var still := c.state == Creature.State.FAINT or c.state == Creature.State.FROZEN

	for y in bh:
		var row := rows[y]
		for x in bw:
			var ch := row.unicode_at(x)
			var col := 0
			if ch != 46:  # '.'
				col = ch - 48
			var key := Vector2i(x, y)
			if face.has(key):
				col = face[key]
			if col == 0:
				continue
			_put(out, o + key, col + tint, slot, w, h)

	# 角:傘のてっぺんから上へ
	if c.horn > 0:
		var top := _row_span(rows[0])
		var cx := bw / 2
		var hc := C_HORN + tint
		var tc := C_HORN_TIP + tint
		if c.horn == 1:
			# 一本角:まっすぐ上へ
			var n := 2 if c.baby else (3 + c.size_class / 2)
			for k in range(1, n + 1):
				_put(out, o + Vector2i(cx, -k), tc if k == n else hc, slot, w, h)
		else:
			# 二本角:てっぺんの両はしから外へ反る
			for side in [-1, 1]:
				var bx: int = (top.x + 1) if side < 0 else (top.y - 1)
				_put(out, o + Vector2i(bx, -1), hc, slot, w, h)
				if c.baby:
					_put(out, o + Vector2i(bx + side, -2), tc, slot, w, h)
				else:
					_put(out, o + Vector2i(bx + side, -2), hc, slot, w, h)
					_put(out, o + Vector2i(bx + side, -3), tc, slot, w, h)

	# 羽:傘の横から。泳ぐとき(傘をすぼめる時)に打ち下ろし、水の外では ぱたぱた羽ばたく
	if c.wing > 0:
		var flap := closed
		if c.submerged < 0.3 and not still:
			flap = sin(c.age * 14.0) > 0.0
		var kind := ("angel" if c.wing == 1 else "bat") + ("_down" if flap else "_up") + ("_s" if c.baby else "")
		var art: Array = WINGS[kind][0]
		var anchor: int = WINGS[kind][1]
		var ay := roundi(body_h * 0.4)
		var span := _row_span(rows[ay])
		for side in [-1, 1]:
			var ax: int = (span.x - 1) if side < 0 else (span.y + 1)
			for yy in art.size():
				var row: String = art[yy]
				for xx in row.length():
					var ch := row[xx]
					if ch == ".":
						continue
					_put(out, o + Vector2i(ax + side * xx, ay + yy - anchor), WING_COLORS[ch] + tint, slot, w, h)

	# 触手:傘のふちから下へ、ゆらゆら。すぼめた時は長く伸びる。長さは遺伝子しだい
	var t := c.age
	var length: int = sz[5] if closed else sz[4]
	var xs: Array = sz[3] if closed else sz[2]
	if c.baby:
		length = 4 if closed else 3
		xs = [-2, 0, 2]
	if c.bell != Bell.ROUND:
		# 形の式で作った傘は、幅に合わせて触手を並べる
		xs = []
		var kx := bw / 2 - (2 if c.baby else 3)
		var xi := -kx
		while xi <= kx:
			xs.append(xi)
			xi += 2
	length = maxi(2, roundi(length * c.tent_len))
	var drift := c.vel.limit_length(40.0)
	for i in xs.size():
		for k in range(1, length + 1):
			var wave := sin(t * 3.0 + i * 1.7 - k * 0.7) * k * 0.22 - drift.x * k * 0.03
			if still:
				wave = 0.0
			var px := roundi(bw / 2.0 - 0.5 + xs[i] + wave)
			var py := bh - 1 + k
			var col := C_TIP if k == length else C_TENTACLE
			_put(out, o + Vector2i(px, py), col + tint, slot, w, h)


## 行の中で絵のある範囲(左はし, 右はし)
static func _row_span(row: String) -> Vector2i:
	var l := 0
	while l < row.length() - 1 and row[l] == ".":
		l += 1
	var r := row.length() - 1
	while r > 0 and row[r] == ".":
		r -= 1
	return Vector2i(l, r)


## 傘の絵 [行の配列, 傘本体の行数(すそ を除く)]。遺伝子(形・模様)ごとに一度だけ作って取っておく
static func bell_rows(c: Creature, closed: bool) -> Array:
	var size := clampi(c.size_class, 0, SIZES.size() - 1)
	var key := "%d|%d|%d|%d|%d|%d" % [size, int(closed), int(c.baby), c.bell, c.pattern, c.look_seed if c.pattern == Pattern.SPOTS else 0]
	if _cache.has(key):
		return _cache[key]
	var base: Array[String] = KURAGE_BABY if c.baby else (SIZES[size][1] if closed else SIZES[size][0])
	var rows: Array[String] = base
	if c.bell != Bell.ROUND:
		var bw := base[0].length()
		var bh := base.size()
		match c.bell:
			Bell.FLAT:
				rows = _gen_bell(bw + 2, bh - (1 if c.baby else 2), c.bell)
			Bell.POINTY:
				rows = _gen_bell(bw, bh + 1, c.bell)
			_:
				rows = _gen_bell(bw, bh, c.bell)
	var body_h := rows.size() - (2 if c.bell == Bell.FRILL else 1)
	rows = _apply_pattern(rows, body_h, c.pattern, c.look_seed + size * 7)
	var res := [rows, body_h]
	_cache[key] = res
	return res


## 形の式から傘の絵を作る(w は奇数)。f(t) = 上から t(0..1)の所の、半分の幅の割合
static func _gen_bell(w: int, h: int, shape: int) -> Array[String]:
	var cx := w / 2
	var body_h := h - 1
	var hw: Array[int] = []
	for y in body_h:
		var t := float(y) / float(maxi(body_h - 1, 1))
		var f: float
		match shape:
			Bell.FLAT:
				f = 0.62 + 0.38 * sqrt(1.0 - pow(1.0 - minf(t / 0.35, 1.0), 2.0))
			Bell.POINTY:
				f = 0.1 + 0.9 * pow(minf(t / 0.8, 1.0), 0.85)
			_:
				f = 0.45 + 0.55 * sqrt(1.0 - pow(1.0 - minf(t / 0.5, 1.0), 2.0))
		hw.append(clampi(roundi(f * cx), 1, cx))
	var core := Vector2(cx - 1.5, body_h * 0.32)
	var out: Array[String] = []
	for y in body_h:
		var row := ""
		for x in w:
			var d := absi(x - cx)
			if d > hw[y]:
				row += "."
				continue
			var above_out := y == 0 or d > hw[y - 1]
			var edge := d == hw[y] or above_out or (y == body_h - 1 and d >= hw[y] - 1)
			if edge:
				row += "1"
			elif Vector2(x, y).distance_to(core) < 0.6 and y > 1:
				row += "4"
			elif Vector2(x, y).distance_to(core) < 1.9 and y > 1:
				row += "7"
			elif y < body_h * 0.5 and x <= cx and (y == 1 or d >= hw[y] - 1 or absi(x - cx) > hw[y - 1] - 1):
				row += "3"
			else:
				row += "2"
		out.append(row)
	# すそ:ふつうは点々、フリルは ひらひらの2段
	var last := hw[body_h - 1]
	var rim := ""
	var rim2 := ""
	for x in w:
		var d := absi(x - cx)
		if shape == Bell.FRILL:
			rim += ("1" if x % 2 == 1 else "3") if d <= last else "."
			rim2 += "1" if d <= last - 1 and x % 2 == 0 else "."
		else:
			rim += "1" if d <= last - 1 and x % 2 == 1 else "."
	out.append(rim)
	if shape == Bell.FRILL:
		out.append(rim2)
	return out


## 傘の ふつうの所(2)に模様を重ねる
static func _apply_pattern(rows: Array[String], body_h: int, pattern: int, seed: int) -> Array[String]:
	if pattern == Pattern.NONE:
		return rows
	var out: Array[String] = []
	var w := rows[0].length()
	var cx := w / 2
	var spots := {}
	if pattern == Pattern.SPOTS:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		for i in maxi(2, w / 4):
			var p := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(maxi(1, body_h / 3), body_h - 2))
			for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if w < 12 and d != Vector2i.ZERO:
					continue
				spots[p + d] = true
	var ring_y := roundi(body_h * 0.42)
	for y in rows.size():
		var row: String = rows[y]
		if y >= body_h:
			out.append(row)
			continue
		var nr := ""
		for x in w:
			var ch := row[x]
			if ch == "2":
				match pattern:
					Pattern.SPOTS:
						if spots.has(Vector2i(x, y)):
							ch = "3"
					Pattern.STRIPES:
						if (x - cx) % 3 == 0 and y >= body_h * 0.3:
							ch = "3"
					Pattern.RING:
						if y == ring_y:
							ch = "7"
			nr += ch
		out.append(nr)
	return out


static func _put(out: PackedInt32Array, p: Vector2i, col: int, slot: int, w: int, h: int) -> void:
	if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
		return
	# x 12bit | y 9bit | 色番号 6bit | 生き物番号 5bit(32bit。PackedInt32Array では負の数になることもあるが、ビットはそのまま)
	out.append(p.x | (p.y << 12) | (col << 21) | (slot << 27))


## 表情:顔のドットの上書き {Vector2i: 色}
static func _face(c: Creature, bw: int, bh: int) -> Dictionary:
	var f := {}
	var cx := bw / 2
	var ey := bh - 5
	var exs := [cx - 3, cx + 3]
	if c.baby:
		ey = bh - 4
		exs = [cx - 2, cx + 2]
	var eye := C_EYE
	match c.face():
		"blink":
			for ex in exs:
				f[Vector2i(ex, ey + 1)] = eye
		"happy":
			for ex in exs:
				f[Vector2i(ex - 1, ey + 1)] = eye
				f[Vector2i(ex, ey)] = eye
				f[Vector2i(ex + 1, ey + 1)] = eye
		"ouch":
			# >  <
			f[Vector2i(exs[0] - 1, ey - 1)] = eye
			f[Vector2i(exs[0], ey)] = eye
			f[Vector2i(exs[0] - 1, ey + 1)] = eye
			f[Vector2i(exs[1] + 1, ey - 1)] = eye
			f[Vector2i(exs[1], ey)] = eye
			f[Vector2i(exs[1] + 1, ey + 1)] = eye
		"faint":
			for ex in exs:
				for d in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(0, 0), Vector2i(-1, 1), Vector2i(1, 1)]:
					f[Vector2i(ex, ey) + d] = eye
		"sad":
			for ex in exs:
				f[Vector2i(ex, ey + 1)] = eye
				f[Vector2i(ex + (1 if ex < cx else -1), ey)] = eye
		"drunk":
			# とろんとした目(ー ー)
			for ex in exs:
				f[Vector2i(ex - 1, ey + 1)] = eye
				f[Vector2i(ex, ey + 1)] = eye
				f[Vector2i(ex + 1, ey + 1)] = eye
		_:
			for ex in exs:
				f[Vector2i(ex, ey)] = eye
				f[Vector2i(ex, ey + 1)] = eye
	# ほっぺと口
	if c.face() != "faint":
		f[Vector2i(exs[0] - 1, ey + 2)] = C_CHEEK
		f[Vector2i(exs[1] + 1, ey + 2)] = C_CHEEK
	# 酔うと ほっぺが まっか(広がる)
	if c.face() == "drunk":
		for d in [Vector2i(-2, 2), Vector2i(-1, 3), Vector2i(0, 2)]:
			f[Vector2i(exs[0] + d.x, ey + d.y)] = C_CHEEK
			f[Vector2i(exs[1] - d.x, ey + d.y)] = C_CHEEK
	f[Vector2i(cx, ey + 2)] = eye
	if c.face() == "sad" or c.face() == "ouch":
		f[Vector2i(cx - 1, ey + 3)] = eye
		f[Vector2i(cx + 1, ey + 3)] = eye
	return f
