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

const C_CRAB := 0                 # カニの甲羅(赤。crabs.gd。こげた色 32 + 0 は暗い赤で かげに使う)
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
## 傘と顔の ドットの作りおき(形・色・生き物番号・表情ごと)
static var _px_cache: Dictionary = {}

## [色, 発光の強さ]
const BASE := {
	C_CRAB: [Color(0.90, 0.30, 0.20), 0.03],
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

## おとなの傘は 大きさ(1〜100)から 形の式で作る(_gen_bell)。幅は左右対称のため奇数(2 セルずつ)、高さは 1 セルずつ変わる。
## 幅・高さ・触手の長さは 変わり目を ずらしてあるので、大きさを上げていくと 少しずつ どれかが のびる
## すぼめた傘は 幅 -2・高さ +1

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
## 体のドットを out に積み、体の原点(傘の左上)を返す。傘と顔は 原点からの ずれで積む(作りおきを そのまま足せる)
static func build(c: Creature, slot: int, out: PackedInt32Array, w: int, h: int) -> Vector2i:
	if c.polyp:
		return _build_polyp(c, slot, out, w, h)
	var closed := c.pulse_t > 0.0
	var wf := Creature.size_width(c.size)
	var bell := bell_rows(c, closed)
	var rows: Array[String] = bell[0]
	var body_h: int = bell[1]
	var bw := rows[0].length()
	var bh := rows.size()
	var tint := c.tint()
	var o := Vector2i(roundi(c.pos.x + c.jitter.x), roundi(c.pos.y + c.jitter.y)) - Vector2i(bw / 2, bh / 2)
	var face := _face(c, bw, body_h + 1)
	var still := c.state == Creature.State.FAINT or c.state == Creature.State.FROZEN
	# 見た目だけの ゆれ:水の中では ふわふわ上下(息づかい)。踊る時は左右にも
	if not still and c.state == Creature.State.SWIM and not c.grabbed:
		var ph := float(c.look_seed % 101) * 0.37
		var sp := 0.9 if c.idle_kind == "doze" else 1.9
		o.y += roundi(sin(c.age * sp + ph) * 0.75)
		if c.idle_kind == "dance":
			o.x += roundi(sin(c.age * 7.0) * 1.3)

	# 傘と顔のドット:形・色・番号・表情が同じあいだは 作りおきを そのまま足す(位置は GPU が原点を足す)
	var fkey := "%s|%d|%d|%s|%d" % [bell[3], tint, slot, c.face(), c.eye_dx()]
	var cached: Variant = _px_cache.get(fkey)
	if cached == null:
		cached = _bell_px(bell[2], face, tint, slot)
		if _px_cache.size() > 3000:
			_px_cache.clear()
		_px_cache[fkey] = cached
	out.append_array(cached)

	# 角:傘のてっぺんから上へ
	if c.horn > 0:
		var top := _row_span(rows[0])
		var cx := bw / 2
		var hc := C_HORN + tint
		var tc := C_HORN_TIP + tint
		if c.horn == 1:
			# 一本角:まっすぐ上へ
			var n := 2 if c.baby else maxi(2, 3 + floori((wf - 13.0) / 4.0))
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
	# 触手の長さは 傘の幅(小数)から。すぼめると 2 のびる
	# (幅・高さの変わり目と ずらして のびる)
	var length: int = maxi(3, roundi((wf - 4.5) / 2.0)) + (2 if closed else 0)
	var xs: Array = []
	if c.baby:
		length = 4 if closed else 3
		xs = [-2, 0, 2]
	if not c.baby or c.bell != Bell.ROUND:
		# 傘の幅に合わせて触手を並べる(2 セルおき)
		xs = []
		var kx := bw / 2 - (2 if c.baby else 3)
		var xi := -kx
		while xi <= kx:
			xs.append(xi)
			xi += 2
	length = maxi(2, roundi(length * c.tent_len))
	# 泳ぎが とくいな子は 触手が 1 セル長く、流れるように なびく
	var sleek := float(c.traits.get("swim", 1.0)) >= Creature.Genetics.LOOK_HI and not c.baby
	if sleek:
		length += 1
	if c.whip_t > 0.0 and not c.baby:
		_whip_tentacles(c, xs, length, bw, bh, o, tint, slot, out, w, h)
		return o
	var drift := c.vel.limit_length(40.0)
	# しぐさで触手の動きが変わる:踊る=大きく速く / うとうと=ゆっくり / のび=まっすぐ長く
	var amp := 0.22
	var spd := 3.0
	match c.idle_kind:
		"dance":
			amp = 0.5
			spd = 7.0
		"doze":
			amp = 0.15
			spd = 1.2
		"stretch":
			amp = 0.05
			length += roundi(2.0 * sin(PI * c.idle_progress()))
	var phase := float(c.look_seed % 97) * 0.13
	# 手をふる:仲間のいる側の いちばん外の触手を 上へ もちあげて ふる
	var wave_i := -1
	if c.idle_kind == "wave" and not still:
		wave_i = 0 if c.idle_side < 0 else xs.size() - 1
		var u := c.idle_progress()
		var lift := clampf(minf(u * 4.0, (1.0 - u) * 4.0), 0.0, 1.0)
		var p := Vector2(bw / 2.0 - 0.5 + float(xs[wave_i]), bh - 1)
		for k in range(1, length + 1):
			var f := float(k) / length
			var a := PI * 0.5 - c.idle_side * (2.7 * lift * sqrt(f) + sin(t * 10.0) * 0.5 * lift * f * f)
			p += Vector2(cos(a), sin(a))
			_put(out, o + Vector2i(roundi(p.x), roundi(p.y)), (C_TIP if k == length else C_TENTACLE) + tint, slot, w, h)
	# 触手は原点からの ずれで積む(GPU が原点を足す。はみ出しは GPU が捨てる)
	var hi := slot << 6
	var c_body := (C_TENTACLE + tint) | hi
	var c_tip := (C_TIP + tint) | hi
	var cx0 := bw / 2.0 - 0.5
	var dk := -drift.x * (0.05 if sleek else 0.03)
	for i in xs.size():
		if i == wave_i:
			continue
		var base := t * spd + i * 1.7 + phase
		var x0: float = cx0 + float(xs[i])
		for k in range(1, length + 1):
			var wave := 0.0 if still else k * (sin(base - k * 0.7) * amp + dk)
			out.append(-2147483648 | ((roundi(x0 + wave) + 512) & 1023) | (((bh - 1 + k + 512) & 1023) << 10))
			out.append(c_tip if k == length else c_body)
	return o


## ポリプ(底に はりつく 小さな つぶ):根もと・くき・芯・触手の かんむり。もうすぐ くらげに もどる時は かんむりが ふくらむ
const POLYP_ART: Array[String] = [
	"T.T.T",
	".tCt.",
	"..B..",
	"..B..",
	".OOO.",
]
const POLYP_COLORS := { "T": C_TIP, "t": C_TENTACLE, "C": C_CORE, "B": C_BELL, "O": C_OUTLINE }


static func _build_polyp(c: Creature, slot: int, out: PackedInt32Array, w: int, h: int) -> Vector2i:
	var tint := c.tint()
	var bw := 5
	var bh := POLYP_ART.size()
	var o := Vector2i(roundi(c.pos.x), roundi(c.pos.y + c.half_size.y)) - Vector2i(bw / 2, bh - 1)
	var sway := roundi(sin(c.age * 1.3 + float(c.look_seed % 31)) * 0.6)
	var ripe := c.polyp_t / Creature.POLYP_TIME
	for y in bh:
		var row := POLYP_ART[y]
		for x in bw:
			var ch := row[x]
			if ch == ".":
				continue
			var dx := sway if y <= 1 else 0
			_put(out, o + Vector2i(x + dx, y), POLYP_COLORS[ch] + tint, slot, w, h)
	# もうすぐ くらげに もどる:かんむりの 上に 小さな 芽(赤ちゃんの 傘)
	if ripe > 0.6:
		var bud := 1 if ripe < 0.85 else 2
		for k in bud:
			_put(out, o + Vector2i(2 + sway, -1 - k), C_BELL_LIGHT + tint, slot, w, h)
		if ripe >= 0.85:
			_put(out, o + Vector2i(1 + sway, -2), C_BELL + tint, slot, w, h)
			_put(out, o + Vector2i(3 + sway, -2), C_BELL + tint, slot, w, h)
	return o


## 傘(作りおき x | y<<8 | 色<<16)に顔を重ねて、原点からの ずれで積んだ ドットの列
static func _bell_px(pix: PackedInt32Array, face: Dictionary, tint: int, slot: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for v in pix:
		var k := Vector2i(v & 255, (v >> 8) & 255)
		if face.has(k):
			continue
		FallingSandSim.encode_rel(out, k, (v >> 16) + tint, slot)
	for k in face:
		var fc: int = face[k]
		if fc != 0:
			FallingSandSim.encode_rel(out, k, fc + tint, slot)
	return out


## 触手ではたくアニメ:ふりかぶる(ねらいと反対へ反る)→ 打ちつける(ねらいの向きへ伸びきる)→ もどる(真下へ)。
## 触手は傘のふちから1セルずつ向きを変えながら伸びる鎖。根もとは下向きのまま、先ほど ねらいの向きへ大きく曲がる
static func _whip_tentacles(c: Creature, xs: Array, length: int, bw: int, bh: int, o: Vector2i, tint: int, slot: int,
		out: PackedInt32Array, w: int, h: int) -> void:
	var ph := 1.0 - c.whip_t / Creature.WHIP_TIME
	var down := PI * 0.5
	var diff := wrapf(c.whip_dir.angle() - down, -PI, PI)
	var swing: float
	var ext: float
	# 0〜0.35 ふりかぶる / 0.35〜0.48 打ちつける / 0.48〜0.66 伸びきって止まる / 0.66〜1 もどる
	if ph < 0.35:
		var u := ph / 0.35
		swing = -0.55 * u * (2.0 - u)
		ext = 1.0 - 0.15 * u
	elif ph < 0.48:
		var u := (ph - 0.35) / 0.13
		swing = lerpf(-0.55, 1.1, u * u)
		ext = lerpf(0.85, 1.4, u)
	elif ph < 0.66:
		swing = 1.1 - (ph - 0.48) * 0.4
		ext = 1.4
	else:
		var u := (ph - 0.66) / 0.34
		swing = lerpf(1.03, 0.0, u * u * (3.0 - 2.0 * u))
		ext = lerpf(1.4, 1.0, u)
	var striking := ph >= 0.42 and ph < 0.66
	var n := int(roundf(length * ext))
	var mid := (xs.size() - 1) * 0.5
	for i in xs.size():
		# 扇のように少しずつ ずらす
		var fan := (i - mid) * 0.07
		var p := Vector2(bw / 2.0 - 0.5 + float(xs[i]), bh - 1)
		for k in range(1, n + 1):
			var f := pow(float(k) / n, 0.6)
			var a := down + (diff * swing + fan) * f + sin(c.age * 9.0 + i + k * 0.5) * 0.06
			p += Vector2(cos(a), sin(a))
			var col := C_TIP if k >= n - (1 if striking else 0) else C_TENTACLE
			_put(out, o + Vector2i(roundi(p.x), roundi(p.y)), col + tint, slot, w, h)


## 行の中で絵のある範囲(左はし, 右はし)
static func _row_span(row: String) -> Vector2i:
	var l := 0
	while l < row.length() - 1 and row[l] == ".":
		l += 1
	var r := row.length() - 1
	while r > 0 and row[r] == ".":
		r -= 1
	return Vector2i(l, r)


## おとなの ひらいた傘の大きさ(幅は奇数, 高さ)
static func bell_dims(c: Creature) -> Vector2i:
	var wf := Creature.size_width(c.size)
	# 高さは 幅が変わる所の ちょうど あいだで 1 ふえる(幅と高さが 交互に のびて、見た目の段が細かくなる)
	# 空腹耐性が高い子は ぽっちゃり(傘が 1 セル高い)
	var plump := 1 if float(c.traits.get("starve", 1.0)) >= Creature.Genetics.LOOK_HI else 0
	return Vector2i(roundi((wf - 1.0) / 2.0) * 2 + 1, floori(Creature.size_height(c.size) + 0.001) + plump)


## 傘の絵 [行の配列, 傘本体の行数(すそ を除く)]。遺伝子(形・模様)ごとに一度だけ作って取っておく
static func bell_rows(c: Creature, closed: bool) -> Array:
	var dims := bell_dims(c)
	var key := "%d|%d|%d|%d|%d|%d|%d" % [dims.x, dims.y, int(closed), int(c.baby), c.bell, c.pattern, c.look_seed if c.pattern == Pattern.SPOTS else 0]
	if _cache.has(key):
		return _cache[key]
	var rows: Array[String] = KURAGE_BABY
	if not c.baby or c.bell != Bell.ROUND:
		var bw := KURAGE_BABY[0].length()
		var bh := KURAGE_BABY.size()
		if not c.baby:
			bw = dims.x - (2 if closed else 0)
			bh = dims.y + (1 if closed else 0)
		match c.bell:
			Bell.FLAT:
				rows = _gen_bell(bw + 2, bh - (1 if c.baby else 2), c.bell)
			Bell.POINTY:
				rows = _gen_bell(bw, bh + 1, c.bell)
			_:
				rows = _gen_bell(bw, bh, c.bell)
	var body_h := rows.size() - (2 if c.bell == Bell.FRILL else 1)
	rows = _apply_pattern(rows, body_h, c.pattern, c.look_seed + dims.x * 7)
	var pix := PackedInt32Array()
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var ch := row.unicode_at(x)
			if ch != 46 and ch != 48:  # '.' と '0' は描かない
				pix.append(x | (y << 8) | ((ch - 48) << 16))
	var res := [rows, body_h, pix, key]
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
	var core := Vector2(cx - 1.5 * w / 15.0, body_h * 0.32)
	# 光る芯は 傘の幅に合わせて大きくなる
	var ck := clampf(w / 15.0, 0.8, 1.4)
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
			elif Vector2(x, y).distance_to(core) < 0.6 * ck and y > 1:
				row += "4"
			elif Vector2(x, y).distance_to(core) < 1.9 * ck and y > 1:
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
	FallingSandSim.encode_pix(out, p, col, slot)


## 表情:顔のドットの上書き {Vector2i: 色}
static func _face(c: Creature, bw: int, bh: int) -> Dictionary:
	var f := {}
	var cx := bw / 2
	var ey := bh - 5
	var exs := [cx - 3, cx + 3]
	if c.baby:
		ey = bh - 4
		exs = [cx - 2, cx + 2]
	var fc := c.face()
	# 目の向き(きょろきょろ・泳ぐ向き)
	if fc == "normal" or fc == "blink" or fc == "happy" or fc == "wink":
		var dx := c.eye_dx()
		exs = [exs[0] + dx, exs[1] + dx]
	var eye := C_EYE
	match fc:
		"doze":
			# うとうと(‿ ‿ ふせた目)
			for ex in exs:
				f[Vector2i(ex - 1, ey)] = eye
				f[Vector2i(ex, ey + 1)] = eye
				f[Vector2i(ex + 1, ey)] = eye
		"yawn":
			# ぎゅっと つぶった目(> <)と、あいた口
			f[Vector2i(exs[0] - 1, ey)] = eye
			f[Vector2i(exs[0], ey + 1)] = eye
			f[Vector2i(exs[1] + 1, ey)] = eye
			f[Vector2i(exs[1], ey + 1)] = eye
		"wink":
			f[Vector2i(exs[0], ey)] = eye
			f[Vector2i(exs[0], ey + 1)] = eye
			f[Vector2i(exs[1] - 1, ey + 1)] = eye
			f[Vector2i(exs[1], ey + 1)] = eye
			f[Vector2i(exs[1] + 1, ey + 1)] = eye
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
	if fc == "yawn":
		f[Vector2i(cx, ey + 3)] = eye
		f[Vector2i(cx - 1, ey + 2)] = eye
		f[Vector2i(cx + 1, ey + 2)] = eye
	if c.face() == "sad" or c.face() == "ouch":
		f[Vector2i(cx - 1, ey + 3)] = eye
		f[Vector2i(cx + 1, ey + 3)] = eye
	return f
