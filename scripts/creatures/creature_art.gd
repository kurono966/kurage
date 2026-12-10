class_name CreatureArt
extends RefCounted
## 生き物のドット絵。体は1ドット = シミュレーションの1セルとして格子に書き込まれ、
## まわりの物質と同じライティングで描かれる(sand_sim.glsl の ST_SPRITE)。
##
## 色番号(0..63)= 色(0..15)+ 状態ごとの色替え(0:ふつう 16:凍った 32:こげた 48:しびれた)。
## 色の下 4bit が 8 以上のドットは「やわらかい」(触手):物を押しのけず、空いている所にだけ描く。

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
	var rows: Array[String] = KURAGE_CLOSED if closed else KURAGE_OPEN
	if c.baby:
		rows = KURAGE_BABY
	var bw := rows[0].length()
	var bh := rows.size()
	var tint := c.tint()
	var o := Vector2i(roundi(c.pos.x + c.jitter.x), roundi(c.pos.y + c.jitter.y)) - Vector2i(bw / 2, bh / 2)
	var face := _face(c, bw, bh)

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

	# 触手:傘のふちから下へ、ゆらゆら。すぼめた時は長く伸びる
	var t := c.age
	var length := 7 if closed else 5
	var xs := [-4, -2, 0, 2, 4] if not closed else [-3, -1, 1, 3]
	if c.baby:
		length = 4 if closed else 3
		xs = [-2, 0, 2]
	var drift := c.vel.limit_length(40.0)
	for i in xs.size():
		for k in range(1, length + 1):
			var wave := sin(t * 3.0 + i * 1.7 - k * 0.7) * k * 0.22 - drift.x * k * 0.03
			if c.state == Creature.State.FAINT or c.state == Creature.State.FROZEN:
				wave = 0.0
			var px := roundi(bw / 2.0 - 0.5 + xs[i] + wave)
			var py := bh - 1 + k
			var col := C_TIP if k == length else C_TENTACLE
			_put(out, o + Vector2i(px, py), col + tint, slot, w, h)


static func _put(out: PackedInt32Array, p: Vector2i, col: int, slot: int, w: int, h: int) -> void:
	if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
		return
	out.append(p.x | (p.y << 10) | (col << 20) | (slot << 26))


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
		_:
			for ex in exs:
				f[Vector2i(ex, ey)] = eye
				f[Vector2i(ex, ey + 1)] = eye
	# ほっぺと口
	if c.face() != "faint":
		f[Vector2i(exs[0] - 1, ey + 2)] = C_CHEEK
		f[Vector2i(exs[1] + 1, ey + 2)] = C_CHEEK
	f[Vector2i(cx, ey + 2)] = eye
	if c.face() == "sad" or c.face() == "ouch":
		f[Vector2i(cx - 1, ey + 3)] = eye
		f[Vector2i(cx + 1, ey + 3)] = eye
	return f
