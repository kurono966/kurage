class_name Sfx
extends Node
## 効果音。音のファイルは使わず、起動時にコードで波形を作る(サイン波・三角波・矩形波・ノイズの組み合わせ)。
## 使い方:シーンに add_child して play("名前")。同じ音が短い間に何度も鳴らないよう、音ごとに間隔をあける。
## M キーで全体の音を消す / 戻す(AudioServer の Master をミュート)。
## 音量はタイトル画面・ポーズ画面のスライダーで変えられ、user://settings.cfg に保存される。
## 効果音は「Sfx」バスで 鳴らし、音量は そのバスに かける(光の音など ほかの音の 音量と 別に 決められる)。

const RATE := 22050
const VOICES := 12
const SETTINGS_PATH := "user://settings.cfg"
const BUS := "Sfx"
## はじめての起動時の音量(元の音が大きめなので半分から)
const DEFAULT_VOLUME := 0.5

enum W { SINE, TRI, SQUARE, NOISE }

## 作った音(シーンをまたいで使い回す)
static var _cache: Dictionary = {}
static var _volume: float = DEFAULT_VOLUME
static var _settings_loaded: bool = false

var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _last: Dictionary = {}


func _ready() -> void:
	_load_settings()
	if _cache.is_empty():
		_build_all()
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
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


## 効果音の音量(0〜1)。Sfx バスの音量として使い、user://settings.cfg に保存する。
static func get_volume() -> float:
	_load_settings()
	return _volume


static func set_volume(v: float) -> void:
	_load_settings()
	_volume = clampf(v, 0.0, 1.0)
	_apply_volume()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("audio", "sfx_volume", _volume)
	cfg.save(SETTINGS_PATH)


static func _load_settings() -> void:
	if _settings_loaded:
		return
	_settings_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_volume = clampf(float(cfg.get_value("audio", "sfx_volume", DEFAULT_VOLUME)), 0.0, 1.0)
	_apply_volume()


static func _apply_volume() -> void:
	var bus := AudioServer.get_bus_index(BUS)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, BUS)
		AudioServer.set_bus_send(bus, "Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(_volume) if _volume > 0.001 else -80.0)


## 「効果音 [スライダー] 50%」の行を作る。sfx を渡すと、つまみを離したときに試し音を鳴らす。
static func volume_slider(sfx: Sfx = null, font_size: int = 20, width: float = 320.0) -> HBoxContainer:
	var release := Callable()
	if sfx != null:
		release = func() -> void:
			if is_instance_valid(sfx):
				sfx.play("click", 1.0, 0.0, 0.0)
	return slider_row("効果音の音量", get_volume(), func(v: float) -> void: set_volume(v), release, font_size, width)


## 「名前 [スライダー] 50%」の行。value は 0〜1。on_change(0〜1) は 動かすたび、on_release は つまみを 離した時
static func slider_row(title: String, value: float, on_change: Callable, on_release: Callable = Callable(),
		font_size: int = 20, width: float = 320.0) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_l := Label.new()
	name_l.text = title
	name_l.add_theme_font_size_override("font_size", font_size)
	name_l.add_theme_color_override("font_color", Color(0.85, 0.87, 0.95))
	row.add_child(name_l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 100.0
	s.step = 5.0
	s.value = round(value * 100.0)
	s.custom_minimum_size = Vector2(width, 28)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.18)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = Color(1.0, 0.62, 0.85, 0.85)
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	row.add_child(s)
	var val_l := Label.new()
	val_l.text = "%d%%" % int(s.value)
	val_l.custom_minimum_size = Vector2(font_size * 3.2, 0)
	val_l.add_theme_font_size_override("font_size", font_size)
	val_l.add_theme_color_override("font_color", Color(0.85, 0.87, 0.95))
	row.add_child(val_l)
	s.value_changed.connect(func(v: float) -> void:
		val_l.text = "%d%%" % int(v)
		on_change.call(v / 100.0))
	if on_release.is_valid():
		s.drag_ended.connect(func(_changed: bool) -> void: on_release.call())
	return row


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

	# 触手ではたく:ピシッ(高い音がすぐ下がる+短い ざっ)
	b = _buf(0.12)
	_noise(b, 0.0, 0.05, 0.4, 0.9, 0.3)
	_note(b, 0.0, 0.08, 2200, 600, W.TRI, 0.28)
	_store("whip", b)

	# サメを撃退:のぼっていく ファンファーレ
	b = _buf(0.5)
	_note(b, 0.0, 0.1, 523, 523, W.SQUARE, 0.16)
	_note(b, 0.1, 0.1, 659, 659, W.SQUARE, 0.16)
	_note(b, 0.2, 0.1, 784, 784, W.SQUARE, 0.16)
	_note(b, 0.3, 0.2, 1047, 1047, W.SQUARE, 0.18)
	_store("rout", b)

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

	# 爆弾:ドカン(はじける音 + 低いどーん)
	b = _buf(1.0)
	_noise(b, 0.0, 0.12, 0.9, 0.9, 0.3)
	_noise(b, 0.02, 0.9, 0.6, 0.12, 0.01)
	_note(b, 0.0, 0.7, 90, 30, W.SINE, 0.55)
	_store("boom", b)

	# 強い風:ひゅうう(こもったノイズが ふくらんで しぼむ)
	b = _buf(1.6)
	for i in 6:
		_noise(b, i * 0.12, 1.6 - i * 0.12, 0.09, 0.05 + i * 0.015, 0.02)
	_note(b, 0.1, 1.3, 420, 300, W.SINE, 0.03)
	_store("gust", b)

	# 地震:ゴゴゴ(低いうなり + こもったノイズ)
	b = _buf(1.3)
	_note(b, 0.0, 1.25, 42, 36, W.TRI, 0.45)
	_note(b, 0.0, 1.25, 63, 50, W.SINE, 0.25)
	_noise(b, 0.0, 1.25, 0.45, 0.03, 0.01)
	_store("quake", b)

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
