class_name Sfx
extends Node
## 効果音。音のファイルは使わず、起動時にコードで波形を作る(サイン波・三角波・矩形波・ノイズの組み合わせ)。
## 使い方:シーンに add_child して play("名前")。同じ音が短い間に何度も鳴らないよう、音ごとに間隔をあける。
## M キーで全体の音を消す / 戻す(AudioServer の Master をミュート)。

const RATE := 22050
const VOICES := 12

enum W { SINE, TRI, SQUARE, NOISE }

## 作った音(シーンをまたいで使い回す)
static var _cache: Dictionary = {}

var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _last: Dictionary = {}


func _ready() -> void:
	if _cache.is_empty():
		_build_all()
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.volume_db = -4.0
		add_child(p)
		_players.append(p)


## name: 音の名前, pitch: 高さ(1 = そのまま), vol_db: 音量の増減, gap: 同じ音を次に鳴らせるまでの秒数
func play(name: String, pitch: float = 1.0, vol_db: float = 0.0, gap: float = 0.05) -> void:
	if not _cache.has(name):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(name, -10.0)) < gap:
		return
	_last[name] = now
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _cache[name]
	p.pitch_scale = pitch
	p.volume_db = -4.0 + vol_db
	p.play()


static func toggle_mute() -> bool:
	var bus := AudioServer.get_bus_index("Master")
	var m := not AudioServer.is_bus_mute(bus)
	AudioServer.set_bus_mute(bus, m)
	return m


# ---------------- 音づくり ----------------

static func _build_all() -> void:
	var b: PackedFloat32Array

	# 物質を置く:短い「ぽっ」
	b = _buf(0.07)
	_note(b, 0.0, 0.06, 900, 520, W.SINE, 0.35)
	_noise(b, 0.0, 0.03, 0.08, 0.5, 0.2)
	_store("place", b)

	# 消す:「しゅっ」
	b = _buf(0.1)
	_noise(b, 0.0, 0.09, 0.28, 0.35, 0.08)
	_store("erase", b)

	# インクがたりない:低いブブッ
	b = _buf(0.24)
	_note(b, 0.0, 0.09, 170, 150, W.SQUARE, 0.2)
	_note(b, 0.12, 0.1, 150, 130, W.SQUARE, 0.2)
	_store("noink", b)

	# インクが また使えるようになった
	b = _buf(0.12)
	_note(b, 0.0, 0.05, 660, 660, W.TRI, 0.22)
	_note(b, 0.05, 0.07, 990, 990, W.TRI, 0.22)
	_store("ready", b)

	# ボタン
	b = _buf(0.04)
	_note(b, 0.0, 0.035, 1300, 1000, W.SINE, 0.25)
	_store("click", b)

	# 食べる:「ぱくっ ぱくっ」
	b = _buf(0.14)
	_note(b, 0.0, 0.045, 520, 820, W.SINE, 0.3)
	_note(b, 0.065, 0.07, 620, 980, W.SINE, 0.3)
	_store("eat", b)

	# 赤ちゃん:上がっていく和音
	b = _buf(0.6)
	var arp := [523.3, 659.3, 784.0, 1046.5]
	for i in arp.size():
		_note(b, i * 0.08, 0.3 if i == 3 else 0.12, arp[i], arp[i], W.TRI, 0.22)
	_store("born", b)

	# おとなになった:きらっと上がる
	b = _buf(0.6)
	_note(b, 0.0, 0.35, 420, 1250, W.SINE, 0.22)
	_note(b, 0.28, 0.3, 1568, 1568, W.TRI, 0.18)
	_note(b, 0.36, 0.22, 2093, 2093, W.SINE, 0.1)
	_store("grow", b)

	# おほしさまに なった:ゆっくり下がる
	b = _buf(0.9)
	var down := [784.0, 659.3, 523.3, 392.0]
	for i in down.size():
		_note(b, i * 0.15, 0.35, down[i], down[i], W.TRI, 0.2)
	_store("died", b)

	# しびれる:ビリビリ
	b = _buf(0.3)
	_note(b, 0.0, 0.28, 130, 90, W.SQUARE, 0.13)
	_noise(b, 0.0, 0.28, 0.14, 0.9, 0.6)
	_store("zap", b)

	# あちち・びっくり
	b = _buf(0.14)
	_note(b, 0.0, 0.12, 760, 360, W.SQUARE, 0.13)
	_store("ouch", b)

	# こおった:キラキラ
	b = _buf(0.3)
	var ice := [2093.0, 2637.0, 3136.0]
	for i in ice.size():
		_note(b, i * 0.05, 0.12, ice[i], ice[i], W.SINE, 0.12)
	_store("freeze", b)

	# 気絶:ひゅるる
	b = _buf(0.55)
	_note(b, 0.0, 0.5, 620, 190, W.TRI, 0.24)
	_store("faint", b)

	# 埋まる・ぶつかる:どすっ
	b = _buf(0.15)
	_note(b, 0.0, 0.13, 150, 65, W.SINE, 0.4)
	_noise(b, 0.0, 0.05, 0.12, 0.15, 0.05)
	_store("squish", b)

	# つかむ / 離す
	b = _buf(0.1)
	_note(b, 0.0, 0.08, 300, 620, W.SINE, 0.28)
	_store("grab", b)
	b = _buf(0.18)
	_note(b, 0.0, 0.15, 520, 240, W.SINE, 0.22)
	_noise(b, 0.0, 0.14, 0.12, 0.15, 0.6)
	_store("throw", b)

	# 予報:ピンポン
	b = _buf(0.5)
	_note(b, 0.0, 0.2, 880, 880, W.TRI, 0.28)
	_note(b, 0.22, 0.28, 659.3, 659.3, W.TRI, 0.28)
	_store("warn", b)

	# 出来事が始まる:低い警報
	b = _buf(0.7)
	_note(b, 0.0, 0.3, 233, 220, W.SQUARE, 0.12)
	_note(b, 0.32, 0.36, 233, 196, W.SQUARE, 0.12)
	_note(b, 0.0, 0.68, 110, 98, W.TRI, 0.25)
	_store("event", b)

	# 出来事がおさまった
	b = _buf(0.4)
	_note(b, 0.0, 0.14, 523.3, 523.3, W.TRI, 0.2)
	_note(b, 0.11, 0.26, 784.0, 784.0, W.TRI, 0.2)
	_store("calm", b)

	# かみなり:バリッ → ゴロゴロ
	b = _buf(1.5)
	_noise(b, 0.0, 0.08, 0.7, 0.95, 0.8)
	_noise(b, 0.03, 1.4, 0.55, 0.25, 0.015)
	_note(b, 0.0, 1.3, 55, 34, W.SINE, 0.4)
	_store("thunder", b)

	# 新しい日
	b = _buf(0.6)
	_note(b, 0.0, 0.18, 784.0, 784.0, W.TRI, 0.2)
	_note(b, 0.13, 0.42, 1046.5, 1046.5, W.TRI, 0.2)
	_store("day", b)

	# おしまい
	b = _buf(1.5)
	var sad := [523.3, 493.9, 440.0, 392.0]
	for i in sad.size():
		_note(b, i * 0.26, 0.7 if i == 3 else 0.3, sad[i], sad[i], W.TRI, 0.22)
	_store("over", b)


static func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))
	return b


## 音符を1つ足す。f0 → f1 へなめらかに高さが変わる。始まりは短く立ち上がり、だんだん消える
static func _note(b: PackedFloat32Array, start: float, dur: float, f0: float, f1: float, wave: int, vol: float) -> void:
	var s0 := int(start * RATE)
	var n := int(dur * RATE)
	var phase := 0.0
	var att := maxi(int(0.004 * RATE), 1)
	for i in n:
		var k := s0 + i
		if k >= b.size():
			break
		var x := float(i) / n
		var f := f0 * pow(f1 / f0, x)
		phase = fmod(phase + f / RATE, 1.0)
		var v: float
		match wave:
			W.SINE:
				v = sin(phase * TAU)
			W.TRI:
				v = 1.0 - 4.0 * absf(phase - 0.5)
			W.SQUARE:
				v = 1.0 if phase < 0.5 else -1.0
			_:
				v = randf_range(-1.0, 1.0)
		var env := minf(float(i) / att, 1.0) * pow(1.0 - x, 2.0)
		b[k] += v * env * vol


## ノイズを足す。lp0 → lp1 はこもり具合(1 = シャリシャリ、0 に近いほどこもる)
static func _noise(b: PackedFloat32Array, start: float, dur: float, vol: float, lp0: float, lp1: float) -> void:
	var s0 := int(start * RATE)
	var n := int(dur * RATE)
	var y := 0.0
	for i in n:
		var k := s0 + i
		if k >= b.size():
			break
		var x := float(i) / n
		var a := lerpf(lp0, lp1, x)
		y += (randf_range(-1.0, 1.0) - y) * a
		var env := minf(i / 40.0, 1.0) * pow(1.0 - x, 2.0)
		b[k] += y * env * vol * (1.0 + (1.0 - a) * 1.5)


## 音の大きさをそろえて保存する。何度も鳴る音(置く・消す・ボタン)は小さめ
const SOFT := ["place", "erase", "click", "eat"]


static func _store(name: String, b: PackedFloat32Array) -> void:
	var peak := 0.0001
	for v in b:
		peak = maxf(peak, absf(v))
	var gain := (0.35 if name in SOFT else 0.6) / peak
	var data := PackedByteArray()
	data.resize(b.size() * 2)
	for i in b.size():
		data.encode_s16(i * 2, int(clampf(b[i] * gain, -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	_cache[name] = s
