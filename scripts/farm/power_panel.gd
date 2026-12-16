extends PanelContainer
## 装置の パネル(装置を 中クリック。蓄電池は 左クリックでも)。
## - 蓄電池:ためた ⚡ と、⚡ を インクに変える コマンド
## - 発電機:つながっている蓄電池・発電した回数
## - ヒーター:オン・オフ、強さ(弱・中・強)、設定水温(− / +)、いまの水温と 電気

signal command(amount: float)   # インクに変える ⚡ の量(-1 = ぜんぶ)
signal heater_action(action: String)   # "toggle" / "level" / "up" / "down"

const BG := Color(0.04, 0.05, 0.08, 0.94)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const VOLT := Color(0.55, 1.0, 0.7)
const COMMANDS := [[50.0, "⚡50 → インク +50"], [200.0, "⚡200 → インク +200"], [-1.0, "ぜんぶ インクに変える"]]

var _title: Label
var _charge: Label
var _bar: ProgressBar
var _total: Label
var _note: Label
var _buttons: Array[Button] = []
## ヒーターの 操作
var _heat_box: VBoxContainer
var _power_btn: Button
var _level_btn: Button
var _target_label: Label
var _target_row: HBoxContainer
var _dir_btn: Button
var _bat_box: Control


func _ready() -> void:
	add_theme_stylebox_override("panel", _box(BG, 8, 14))
	custom_minimum_size = Vector2(360, 0)
	position = Vector2(1520, 300)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	_title = _label("蓄電池", 22, TEXT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	head.add_child(_button("×", func() -> void: visible = false))
	_charge = _label("", 18, VOLT)
	_charge.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_charge.custom_minimum_size = Vector2(330, 0)
	vb.add_child(_charge)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(0, 12)
	_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = VOLT
	fg.set_corner_radius_all(4)
	_bar.add_theme_stylebox_override("background", bg)
	_bar.add_theme_stylebox_override("fill", fg)
	vb.add_child(_bar)
	_total = _label("", 15, DIM)
	_total.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_total.custom_minimum_size = Vector2(330, 0)
	vb.add_child(_total)
	var bat_box := VBoxContainer.new()
	bat_box.add_theme_constant_override("separation", 8)
	vb.add_child(bat_box)
	_bat_box = bat_box
	for c in COMMANDS:
		var amount: float = c[0]
		var b := _button(c[1], func() -> void: command.emit(amount))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		bat_box.add_child(b)
		_buttons.append(b)
	# ヒーター:[オン/オフ] [強さ] / 設定水温 [−] 26℃ [+]
	_heat_box = VBoxContainer.new()
	_heat_box.add_theme_constant_override("separation", 8)
	vb.add_child(_heat_box)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	_heat_box.add_child(row1)
	_power_btn = _button("", func() -> void: heater_action.emit("toggle"))
	_power_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(_power_btn)
	_level_btn = _button("", func() -> void: heater_action.emit("level"))
	_level_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(_level_btn)
	# 水流ポンプの 向き
	_dir_btn = _button("", func() -> void: heater_action.emit("dir"))
	_heat_box.add_child(_dir_btn)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	_heat_box.add_child(row2)
	_target_row = row2
	row2.add_child(_label("設定水温", 17, DIM))
	row2.add_child(_button("−", func() -> void: heater_action.emit("down")))
	_target_label = _label("", 20, TEXT)
	_target_label.custom_minimum_size = Vector2(64, 0)
	_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row2.add_child(_target_label)
	row2.add_child(_button("+", func() -> void: heater_action.emit("up")))
	_note = _label("", 14, DIM)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(330, 0)
	vb.add_child(_note)
	visible = false


func _mode(kind: String) -> void:
	if not has_meta("kind") or get_meta("kind") != kind:
		set_meta("kind", kind)
		reset_size.call_deferred()
	_bat_box.visible = kind == "bat"
	_heat_box.visible = kind == "heat" or kind == "pump" or kind == "feed" or kind == "flow"
	_target_row.visible = kind == "heat"
	_dir_btn.visible = kind == "flow"
	_bar.visible = kind != "gen" and kind != "relay" and kind != "feed"
	_title.text = { "bat": "蓄電池", "gen": "発電機", "heat": "ヒーター", "relay": "中継地点", "sun": "ソーラーパネル", "pump": "エアポンプ", "feed": "自動エサやり器", "flow": "水流ポンプ" }[kind]


## 発電機:近くの蓄電池の数・その ⚡・発電した回数
func show_generator(bats: int, charge: float, cap: float, strikes: int) -> void:
	_mode("gen")
	_charge.text = "発電した回数 %d 回" % strikes
	_total.text = "つながっている蓄電池 %d こ    ⚡ %d / %d" % [bats, roundi(charge), roundi(cap)]
	_note.text = "かみなりが 避雷針に落ちると ⚡120 を 近く(60 セル以内)の蓄電池に ためる。" + \
			("蓄電池を 近くに 置こう" if bats == 0 else "避雷針や発電機が 水にふれていると 電気がもれる")


## ソーラーパネル:日ざし(0..1)・天気・いまの ⚡/秒・状態・つながっている蓄電池・ためた ⚡ の合計
func show_solar(light: float, weather: String, rate: float, state: String, bats: int, charge: float, cap: float, made: float) -> void:
	_mode("sun")
	_charge.text = "日当たり %d%%   天気:%s   いま ⚡%.2f / 秒(%s)" % [roundi(light * 100.0), weather, rate, state]
	_bar.max_value = 1.0
	_bar.value = light
	_total.text = "つながっている蓄電池 %d こ  ⚡ %d / %d    これまでに ためた ⚡%d" % [bats, roundi(charge), roundi(cap), roundi(made)]
	_note.text = ("日なたで 晴れていれば 1 秒に ⚡%.1f を 近く(60 セル以内か 中継地点ごし)の蓄電池に ためる。" % 0.8) + \
			"上に 屋根や砂が あると 日かげで 止まる(ガラスも さえぎる)。水の中は 深いほど 弱い。大雨・砂あらし・けむりの日は 弱く、あつい日は 1.5 倍"


## 自動エサやり器:on, 間かくの名前, 状態の文, 1 回の インク, くらげの おなかの へいきん, まいた回数
func show_feeder(on: bool, level_name: String, state: String, ink: float, avg_food: float, drops: int) -> void:
	_mode("feed")
	_charge.text = "いま:%s" % state
	_total.text = "くらげの おなか へいきん %d%%    1 回に インク %d    これまでに %d 回" % [roundi(avg_food * 100.0), roundi(ink), drops]
	_power_btn.text = "● オン" if on else "○ オフ"
	_level_btn.text = "間かく:%s" % level_name
	_note.text = "決まった間かくで 下に エサを ぱらぱら まく(左右 %d セルずつ)。くらげの おなかの へいきんが %d%% 以上の時は まかない(食べのこしは マリンスノーになって 酸素を へらすので)。水面の 上に 置こう。電気は いらない" % [roundi(28.0), roundi(80.0)]


## エアポンプ:on, 強さの名前, 状態の文, 水の酸素(0..1), つながっている蓄電池の ⚡, 使う ⚡/秒
func show_pump(on: bool, level_name: String, state: String, oxygen: float, charge: float, use: float) -> void:
	_mode("pump")
	_charge.text = "水の酸素 %d%%   いま:%s" % [roundi(oxygen * 100.0), state]
	_bar.max_value = 1.0
	_bar.value = oxygen
	_total.text = "つながっている蓄電池の ⚡ %d    使う電気 ⚡%.2f / 秒(泡を 出している時)" % [roundi(charge), use]
	_power_btn.text = "● オン" if on else "○ オフ"
	_level_btn.text = "強さ:%s" % level_name
	_note.text = "水の中に 置くと 泡で 水面から 酸素が とけこみやすくなる(弱:エアストーン 2 つぶん・強:5 つぶん)。酸素が 90% を こえると 休む。" + \
			("" if charge >= 1.0 else " つながっている蓄電池に ⚡ が ない。60 セル以内に 蓄電池を 置くか、中継地点で つなごう")


## 水流ポンプ:on, 強さの名前, 向きの名前, 状態の文, つながっている蓄電池の ⚡, 使う ⚡/秒, 水の速さ
func show_flow(on: bool, level_name: String, dir_name: String, state: String, charge: float, use: float, _speed: float) -> void:
	_mode("flow")
	_charge.text = "いま:%s" % state
	_bar.max_value = 1000.0
	_bar.value = minf(charge, 1000.0)
	_total.text = "つながっている蓄電池の ⚡ %d    使う電気 ⚡%.1f / 秒(動いている時)" % [roundi(charge), use]
	_power_btn.text = "● オン" if on else "○ オフ"
	_level_btn.text = "強さ:%s" % level_name
	_dir_btn.text = "向き:%s(おすと かわる)" % dir_name
	_note.text = "水の中に 置くと、えらんだ 向きへ 水を 押し出して 水流を つくる。くらげ・ボール・マリンスノー・泡が 流れに 運ばれ、水温も まざる。" + \
			"首ふりは 左右へ ゆっくり 向きを かえる。強い流れは くらげが 落ちつかない" + \
			("" if charge >= 1.0 else "。つながっている蓄電池に ⚡ が ない。60 セル以内に 蓄電池を 置くか、中継地点で つなごう")


## 中継地点:あみの中の 装置の数(n: {gen, bat, heat, relay})と 蓄電池の ⚡ の合計
func show_relay(n: Dictionary, charge: float) -> void:
	_mode("relay")
	_charge.text = "つながり:発電機 %d・ソーラー %d・蓄電池 %d・ヒーター %d・ポンプ %d・中継 %d" % [n["gen"], n.get("sun", 0), n["bat"], n["heat"], n.get("pump", 0) + n.get("flow", 0), n["relay"]]
	_total.text = "あみの中の 蓄電池の ⚡ %d" % roundi(charge)
	_note.text = "まわり 80 セル以内の 装置や 中継地点と つながる。中継地点を ならべると 遠くの 発電機・蓄電池・ヒーターを 同じ 電気の あみに できる"


## ヒーター:on, level(名前), target, water_t, state(文), 使える ⚡, 使う ⚡/秒
func show_heater(on: bool, level_name: String, target: float, water_t: float, state: String, charge: float, use: float) -> void:
	_mode("heat")
	_charge.text = "まわりの水温 %s  いま:%s" % ["--" if is_nan(water_t) else "%.1f℃" % water_t, state]
	_bar.max_value = 1000.0
	_bar.value = minf(charge, 1000.0)
	_total.text = "つながっている蓄電池の ⚡ %d    使う電気 ⚡%.1f / 秒(温めている時)" % [roundi(charge), use]
	_power_btn.text = "● オン" if on else "○ オフ"
	_level_btn.text = "強さ:%s" % level_name
	_target_label.text = "%d℃" % roundi(target)
	_note.text = "まわりの水が 設定水温に なると 休む(電気を使わない)。つながっている蓄電池(60 セル以内か 中継地点ごし)の電気で動く" if charge >= 1.0 \
			else "つながっている蓄電池に ⚡ が ない。蓄電池を 60 セル以内に置くか、中継地点で つなごう"


## 中身を書きかえる。charge/cap:この蓄電池、total/total_cap:ぜんぶの蓄電池、gens:この蓄電池に 電気が届く 発電機の数、ink_room:インクの空き
func show_state(charge: float, cap: float, total: float, total_cap: float, gens: int, ink_room: float) -> void:
	_mode("bat")
	_charge.text = "⚡ %d / %d" % [roundi(charge), roundi(cap)]
	_bar.max_value = cap
	_bar.value = charge
	_total.text = "蓄電池ぜんぶで ⚡ %d / %d    つながっている発電機 %d台" % [roundi(total), roundi(total_cap), gens]
	for k in COMMANDS.size():
		var need: float = COMMANDS[k][0]
		_buttons[k].disabled = charge < 1.0 or ink_room < 1.0 or (need > 0.0 and charge < need)
	if gens == 0:
		_note.text = "近く(60 セル以内)に 発電機(避雷針つき)を置くか、中継地点で つなぐと、かみなりの電気を ここに ためられる"
	elif ink_room < 1.0:
		_note.text = "インクが いっぱい"
	else:
		_note.text = "かみなり 1 回で ⚡%d(近くの蓄電池で 分ける)。避雷針や発電機が 水にふれていると 電気がもれる" % 120


func is_point_over(p: Vector2) -> bool:
	return visible and get_global_rect().has_point(p)


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 17)
	UiStyle.style_button(b, Color(0.55, 1.0, 0.75), 8, 8)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_disabled_color", Color(DIM, 0.5))
	b.pressed.connect(cb)
	return b


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _box(bg: Color, radius: int, margin: float) -> StyleBoxFlat:
	return UiStyle.box(bg, radius, margin)
