extends Node
## 光の音:くらげが 光る たびに、その子の 光の色で きまる 高さの 小さな 音が 鳴る。
## 音階は ペンタトニック(どの 音が 重なっても にごらない)。光の リズムが 仲間と そろうと、音も そろって 和音になる。
## 画面に 見えている子だけが 鳴る。あかちゃんは 1 オクターブ 高く、大きい子と ポリプは 低く。夜は 少し 大きく。
## 音は 起動時に コードで 作る(Sfx と 同じ)。「Glow」バスに 残響を かけて、水の中の ひびきに する。
## 音量は ポーズ画面の スライダー、N キーで 消す / 戻す。どちらも user://settings.cfg に 保存する。

const RATE := 22050
const VOICES := 14
const BUS := "Glow"
const SETTINGS_PATH := "user://settings.cfg"
const DEFAULT_VOLUME := 0.35
## 元の音の 高さ(Hz)。これを pitch_scale で 上げ下げする
const BASE_HZ := 523.25
## 光の色(12 色)ごとの 音の高さ(半音)。色の順に ペンタトニックを のぼる
const SCALE := [-12, -10, -8, -5, -3, 0, 2, 4, 7, 9, 12, 14]
## いちどに 鳴らせる 音の数(WINDOW 秒あたり)。たくさん 光っても うるさくならない
const WINDOW := 0.12
const MAX_IN_WINDOW := 4
## 1 秒あたりの 音の数の 上限
const MAX_PER_SEC := 9.0

static var _tone: AudioStreamWAV
static var _volume: float = DEFAULT_VOLUME
static var _muted: bool = false
static var _settings_loaded: bool = false

var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
## くらげごとの 前の フレームの 光の 位相
var _prev: Dictionary = {}
var _win_t: float = 0.0
var _win_n: int = 0
## 鳴らせる 音の 残り(1 秒に MAX_PER_SEC ずつ たまる)
var _budget: float = MAX_PER_SEC
## テスト・表示用:これまでに 鳴らした 音の数と、最後に 鳴らした 音 [半音, 音量 dB, いっしょに 鳴った数]
var played: int = 0
var last_note: Array = []


func _ready() -> void:
	_load_settings()
	_ensure_bus()
	if _tone == null:
		_tone = _build_tone()
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		p.stream = _tone
		add_child(p)
		_players.append(p)


## 毎フレーム。view:画面に 見えている 範囲(セル)、night:夜の暗さ 0..1、viewing:鑑賞モード中
func update(dt: float, list: Array, view: Rect2, night: float, viewing: bool) -> void:
	_budget = minf(_budget + MAX_PER_SEC * dt, MAX_PER_SEC)
	_win_t -= dt
	if _win_t <= 0.0:
		_win_t = WINDOW
		_win_n = 0
	var seen := {}
	var peaks: Array = []
	var visible_n := 0
	var pad := view.grow(12.0)
	for c in list:
		if not is_instance_valid(c) or c.dead:
			continue
		var id: int = c.get_instance_id()
		seen[id] = true
		var ph: float = c.glow_phase
		var before: float = _prev.get(id, ph)
		_prev[id] = ph
		if not pad.has_point(c.pos):
			continue
		visible_n += 1
		# 光が いちばん 強くなる 所(sin が 1 = 位相 PI/2)を 通りすぎたら 鳴らす
		var step := fposmod(ph - before, TAU)
		if step <= 0.0 or step > PI or fposmod(ph - PI * 0.5, TAU) >= step:
			continue
		# 鳴らない 時:気を失っている・こおっている・こわがって 点滅している・水の外・つかまれている
		if c.state == Creature.State.FAINT or c.state == Creature.State.FROZEN or c.grabbed:
			continue
		if c.submerged < 0.5 or c.glow_hz() > 2.0:
			continue
		peaks.append(c)
	for id in _prev.keys():
		if not seen.has(id):
			_prev.erase(id)
	if peaks.is_empty():
		return
	# 明るい子から 先に
	peaks.sort_custom(func(a, b) -> bool: return a.glow_level > b.glow_level)
	var together := peaks.size()
	for c in peaks:
		if _win_n >= MAX_IN_WINDOW or _budget < 1.0:
			break
		_win_n += 1
		_budget -= 1.0
		_play(c, view, visible_n, together, night, viewing)


func _play(c: Creature, view: Rect2, visible_n: int, together: int, night: float, viewing: bool) -> void:
	var semi: int = SCALE[int(fposmod(c.glow_hue * 12.0 + 0.5, 12.0))]
	if c.polyp:
		semi -= 12
	elif c.baby:
		semi += 12
	elif c.size >= 75:
		semi -= 12
	# 大きさ:明るいほど 大きく、画面の 中ほどほど 大きく。見えている 子が 多いほど 1 匹ずつは 小さく
	var amp := clampf(c.glow_level, 0.25, 1.4) / 1.1
	var half := view.size * 0.5
	if half.x > 0.0 and half.y > 0.0:
		var d := (c.pos - view.get_center()) / half
		amp *= 1.0 - 0.45 * clampf(d.length(), 0.0, 1.0)
	amp /= sqrt(maxf(float(visible_n) / 4.0, 1.0))
	amp /= sqrt(float(maxi(together, 1)))
	amp *= 0.75 + 0.4 * night
	if viewing:
		amp *= 1.25
	if c.polyp:
		amp *= 0.6
	var db := linear_to_db(maxf(amp, 0.01)) - 3.0
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.pitch_scale = pow(2.0, semi / 12.0) * randf_range(0.997, 1.003)
	p.volume_db = db
	p.play()
	played += 1
	last_note = [semi, db, together]


# ---------------- 音量・バス ----------------

static func get_volume() -> float:
	_load_settings()
	return _volume


static func set_volume(v: float) -> void:
	_load_settings()
	_volume = clampf(v, 0.0, 1.0)
	_apply()
	_save()


static func is_muted() -> bool:
	_load_settings()
	return _muted


## N キー:光の音を 消す / 戻す。消えたら true
static func toggle_mute() -> bool:
	_load_settings()
	_muted = not _muted
	_apply()
	_save()
	return _muted


static func _load_settings() -> void:
	if _settings_loaded:
		return
	_settings_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_volume = clampf(float(cfg.get_value("audio", "glow_volume", DEFAULT_VOLUME)), 0.0, 1.0)
		_muted = bool(cfg.get_value("audio", "glow_muted", false))


static func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("audio", "glow_volume", _volume)
	cfg.set_value("audio", "glow_muted", _muted)
	cfg.save(SETTINGS_PATH)


## 「Glow」バス:Master へ 送る。残響で 水の中の ひびき、高い音を 少し けずって やわらかく
static func _ensure_bus() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, "Master")
		var rv := AudioEffectReverb.new()
		rv.room_size = 0.75
		rv.damping = 0.55
		rv.wet = 0.32
		rv.dry = 0.85
		rv.spread = 0.6
		AudioServer.add_bus_effect(i, rv)
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 4200.0
		AudioServer.add_bus_effect(i, lp)
	_apply()


static func _apply() -> void:
	var i := AudioServer.get_bus_index(BUS)
	if i < 0:
		return
	AudioServer.set_bus_volume_db(i, linear_to_db(_volume) if _volume > 0.001 else -80.0)
	AudioServer.set_bus_mute(i, _muted)


## 「光の音の音量 [スライダー] 60%」の行
static func volume_slider(font_size: int = 20, width: float = 300.0) -> HBoxContainer:
	return Sfx.slider_row("光の音の音量", get_volume(), func(v: float) -> void: set_volume(v), Callable(), font_size, width)


# ---------------- 音づくり ----------------

## やわらかい 鐘の音:基音+うすい 倍音(すぐ 消える)+ほんの少し ずらした 音で ゆらぎ
static func _build_tone() -> AudioStreamWAV:
	var sec := 2.6
	var n := int(sec * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	var peak := 0.0001
	for i in n:
		var t := float(i) / RATE
		var env := (1.0 - exp(-t / 0.006)) * exp(-t / 0.75)
		var w := TAU * BASE_HZ * t
		var v := sin(w) + 0.45 * sin(w * 1.004) \
				+ 0.28 * sin(w * 2.0) * exp(-t / 0.35) \
				+ 0.10 * sin(w * 3.01) * exp(-t / 0.15)
		b[i] = v * env
		peak = maxf(peak, absf(b[i]))
	var data := PackedByteArray()
	data.resize(n * 2)
	var gain := 0.5 / peak
	for i in n:
		data.encode_s16(i * 2, int(clampf(b[i] * gain, -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s
