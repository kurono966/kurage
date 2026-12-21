class_name FarmHUD
extends CanvasLayer
## くらげ牧場の画面表示。上の帯:[日・くらげの数・天気] [物質と道具] [インク]、
## その下に出来事の予報バナー、ポーズ・おしまいの画面。
## 寸法は基準解像度 1920×1080 のピクセル。操作はシグナルで KurageFarm に伝えるだけ。

signal material_selected(name: String)
signal tool_selected(id: int)
## 速さのボタン(押すたびに ×1 → ×2 → ×3 → ×4 → ×1)
signal speed_cycled
signal resume_requested
signal retry_requested
signal title_requested
signal save_requested(slot: String)
signal load_requested(slot: String)
## 新しい水そうで始める(シード値。-1 ならランダム)
signal new_tank_requested(seed: int)
## ポーズ画面で 天気の きびしさを えらんだ(0 のんびり / 1 ふつう / 2 きびしい)
signal weather_level_chosen(k: int)
## いまの 天気の きびしさ(牧場が 入れる)
var weather_level: Callable

const TankGen := preload("res://scripts/farm/tank_gen.gd")
const CreaturePanel := preload("res://scripts/farm/creature_panel.gd")
const DevPanel := preload("res://scripts/farm/dev_panel.gd")
const JellyList := preload("res://scripts/farm/jelly_list.gd")
const EcoPanel := preload("res://scripts/farm/eco_panel.gd")
const EvoPanel := preload("res://scripts/farm/evo_panel.gd")
const PowerPanel := preload("res://scripts/farm/power_panel.gd")
const ResearchPanel := preload("res://scripts/farm/research_panel.gd")
const MemorialPanel := preload("res://scripts/farm/memorial_panel.gd")
const JournalPanel := preload("res://scripts/farm/journal_panel.gd")
const DiagnosisPanel := preload("res://scripts/farm/diagnosis_panel.gd")
const WeatherScript := preload("res://scripts/farm/weather.gd")
const PANEL_BG := Color(0.04, 0.05, 0.08, 0.82)
const TEXT_DIM := Color(0.66, 0.7, 0.8)
const TEXT := Color(0.92, 0.94, 1.0)
const ACCENT := Color(1.0, 0.62, 0.85)
const WARN := Color(1.0, 0.75, 0.35)
const TOOLS := [["消す", "+0.2 [E]"], ["つかむ", "[F]"], ["しらべる", "[R]"], ["水流", "[C]"], ["うごかす", "円 [V]"], ["なおす", "かべ [B]"]]

var panel: PanelContainer
var _day_label: Label
var _pop_label: Label
## 「しあわせ ○」は 切れないよう 別のラベル(くらげの数の文字が長くなっても いつも見える)
var _happy_label: Label
var _event_label: Label
var _event_bar: ProgressBar
var _ink_bar: ProgressBar
var _cat_count: int = 0
var _ink_label: Label
var _ink_rate: Label
var _mat_info: Dictionary = {}          # 物質の名前 → {name, label, cost, color}
var _mat_cat: Dictionary = {}           # 物質の名前 → 分類の番号
var _cat_buttons: Array[Button] = []
var _cat_drops: Array[PanelContainer] = []
var _cat_choice: Array[String] = []     # 分類ごとの、いま えらんでいる物質
var _cat_labels: Array[String] = []
var _tool_buttons: Array[Button] = []
var _speed_btn: Button
var _banner: Label
var _banner_sub: Label
var _hint: Label
var _wind_label: Label
var _seed_label: Label
var _seed: int = 0
var _overlay: ColorRect
var _dialog: PanelContainer
var _group := ButtonGroup.new()
## 音量スライダーの試し音に使う(KurageFarm が入れる)
var sfx: Sfx
## 選んだ生き物のステータス(creature_panel.gd)
var creature_panel: Control
## 開発者モード(dev_panel.gd。F1)
var dev_panel: PanelContainer
## くらげ一覧(jelly_list.gd。L キー / 「くらげ ○匹」をクリック)
var jelly_list: PanelContainer
## 生態系の表示(eco_panel.gd。右上の帯 / O キー)
var eco_panel: Control
## 進化の表示(evo_panel.gd。G キー)
var evo_panel: Control
## 繁殖の帯(左上、上の帯の下):おとなの ♂♀ の数と、繁殖できない時の 警告・流れつくまでの 残り時間
var breed_strip: PanelContainer
var _breed_label: Label
## 装置のパネル(power_panel.gd。装置を中クリック、蓄電池は左クリックでも)
var power_panel: PanelContainer
## 研究(research_panel.gd)
var research_panel: Control
## 一生の ふりかえり(memorial_panel.gd)
var memorial_panel: Control
## 観察ノート(journal_panel.gd)
var journal_panel: Control
## 水そうの しんだん(diagnosis_panel.gd。I キー・右上の 帯の 先頭)
var diagnosis_panel: Control
## 研究で まだ 使えない 物質・道具:名前 → 解放する 研究の名前(使えるなら "")。KurageFarm が 入れる
var item_lock: Callable = func(_n: String) -> String: return ""
var tool_lock: Callable = func(_id: int) -> String: return ""
var _rows: Dictionary = {}              # 物質の名前 → 枝の ボタン


func _ready() -> void:
	layer = 5
	_overlay = ColorRect.new()
	_overlay.color = Color(0.0, 0.0, 0.03, 0.55)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)


## materials: [{name, label, cost, color}]、categories: [{label, items: [物質の名前]}]
func build(materials: Array, categories: Array) -> void:
	panel = PanelContainer.new()
	# 上の帯:角なしの すりガラス、下に 光る線
	var top_box := StyleBoxFlat.new()
	top_box.bg_color = Color(0.035, 0.05, 0.1, 0.88)
	top_box.set_content_margin_all(12)
	top_box.shadow_color = Color(0, 0, 0.02, 0.45)
	top_box.shadow_size = 14
	top_box.shadow_offset = Vector2(0, 4)
	panel.add_theme_stylebox_override("panel", top_box)
	panel.position = Vector2.ZERO
	panel.custom_minimum_size = Vector2(1920, 0)
	add_child(panel)
	move_child(panel, 0)
	var top_line := UiStyle.shine_line(1920, 2)
	add_child(top_line)
	move_child(top_line, 1)
	panel.resized.connect(func() -> void: top_line.position = Vector2(0, panel.size.y - 1))
	var bar := HBoxContainer.new()
	# 分類が 多い時は すきまも せまく(画面の幅 1920 に おさめる)
	bar.add_theme_constant_override("separation", 16 if categories.size() <= 7 else 11)
	panel.add_child(bar)

	# 左:日・数・天気
	var left := VBoxContainer.new()
	# 区画の幅は固定(くらげの数の文字が長い時は 文字を小さくする。しあわせ は別のラベルで いつも見える)
	left.custom_minimum_size = Vector2(445, 0)
	left.add_theme_constant_override("separation", 2)
	bar.add_child(left)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	left.add_child(row)
	_day_label = _label("1日目", 30, TEXT)
	row.add_child(_day_label)
	_pop_label = _label("", 20, ACCENT)
	_pop_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 文字が長くなっても帯の区切りが動かないよう、はみ出す分は切る(左の区画は 445 で固定)
	_pop_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pop_label.clip_text = true
	# クリックで くらげ一覧を開く
	_pop_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_pop_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_pop_label.tooltip_text = "クリック(L キー)で くらげ一覧"
	_pop_label.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and jelly_list != null:
			jelly_list.toggle())
	row.add_child(_pop_label)
	_pop_label.resized.connect(_fit_pop_label)
	_happy_label = _label("", 20, ACCENT)
	_happy_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_happy_label)
	_event_label = _label("", 18, TEXT_DIM)
	_event_label.clip_text = true
	# マウスを のせると 天気よほうの くわしい 説明
	_event_label.mouse_filter = Control.MOUSE_FILTER_STOP
	left.add_child(_event_label)
	_event_bar = _bar(Color(0.55, 0.85, 1.0), Vector2(340, 8))
	left.add_child(_event_bar)

	bar.add_child(VSeparator.new())

	# 中:物質と道具
	var mats := HBoxContainer.new()
	mats.add_theme_constant_override("separation", 4)
	mats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mats.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(mats)
	for m in materials:
		_mat_info[m["name"]] = m
	# 分類(親)ごとに1つのボタン。押すと 下に中の物質の枝が開く
	_cat_count = categories.size()
	for ci in categories.size():
		var cat: Dictionary = categories[ci]
		var items: Array = cat["items"]
		var b := _swatch_button("", Color.WHITE)
		# 分類が多い時は せまくする(上の帯が 画面の幅 1920 に おさまるように)
		b.custom_minimum_size = Vector2(122 if categories.size() <= 5 else (94 if categories.size() <= 7 else (84 if categories.size() <= 8 else 70)), 64)
		if categories.size() > 5:
			b.add_theme_font_size_override("font_size", 15 if categories.size() <= 7 else 13)
			b.clip_text = true
		b.tooltip_text = "%s  [%d]" % [cat["label"], ci + 1]
		mats.add_child(b)
		_cat_buttons.append(b)
		_cat_choice.append(items[0])
		_cat_labels.append(cat["label"])
		var idx := ci
		b.pressed.connect(func() -> void: _on_category_pressed(idx))
		for n in items:
			_mat_cat[n] = ci
		_refresh_category(ci)
		# 枝(ドロップダウン)
		var drop := PanelContainer.new()
		drop.add_theme_stylebox_override("panel", _box(Color(0.05, 0.06, 0.1, 0.95), 8, 8))
		drop.visible = false
		drop.z_index = 10
		add_child(drop)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 3)
		drop.add_child(vb)
		for k in items.size():
			var n: String = items[k]
			var m: Dictionary = _mat_info[n]
			var branch := "└" if k == items.size() - 1 else "├"
			var row_b := Button.new()
			row_b.text = "%s %s   %s%s" % [branch, m["label"], _cost_text(m["cost"]), m.get("unit", "/1")]
			row_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row_b.focus_mode = Control.FOCUS_NONE
			row_b.custom_minimum_size = Vector2(190, 40)
			row_b.add_theme_font_size_override("font_size", 17)
			row_b.add_theme_stylebox_override("normal", _swatch(m["color"], Color(1, 1, 1, 0.03)))
			row_b.add_theme_stylebox_override("hover", _swatch(m["color"], Color(1, 1, 1, 0.14)))
			row_b.add_theme_stylebox_override("pressed", _swatch(m["color"], Color(m["color"], 0.3)))
			row_b.add_theme_color_override("font_color", TEXT_DIM)
			row_b.add_theme_color_override("font_hover_color", TEXT)
			row_b.pressed.connect(func() -> void:
				_close_drops()
				material_selected.emit(n))
			vb.add_child(row_b)
			_rows[n] = row_b
		_cat_drops.append(drop)
	mats.add_child(VSeparator.new())
	for i in TOOLS.size():
		var b := _swatch_button("%s\n%s" % [TOOLS[i][0], TOOLS[i][1]], Color(0.8, 0.8, 0.9))
		# 分類・ツールが 多い時は せまく(上の帯が 画面の幅 1920 に おさまるように)
		b.custom_minimum_size = Vector2(78 if categories.size() <= 7 else 60, 64)
		if categories.size() > 7:
			b.add_theme_font_size_override("font_size", 13)
		var id := i + 1
		b.pressed.connect(func() -> void: tool_selected.emit(id))
		mats.add_child(b)
		_tool_buttons.append(b)
	mats.add_child(VSeparator.new())
	_speed_btn = _swatch_button("速さ\n×1  [T]", Color(1.0, 0.85, 0.4))
	_speed_btn.toggle_mode = false
	_speed_btn.custom_minimum_size = Vector2(78 if categories.size() <= 7 else 60, 64)
	if categories.size() > 7:
		_speed_btn.add_theme_font_size_override("font_size", 13)
	_speed_btn.tooltip_text = "時間の速さ(×1〜×4)"
	_speed_btn.pressed.connect(func() -> void: speed_cycled.emit())
	mats.add_child(_speed_btn)

	bar.add_child(VSeparator.new())

	# 右:インク
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(256, 0)
	right.add_theme_constant_override("separation", 4)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(right)
	var head := HBoxContainer.new()
	right.add_child(head)
	var t := _label("インク", 20, TEXT_DIM)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	_ink_label = _label("", 20, TEXT)
	_ink_label.custom_minimum_size = Vector2(150, 0)
	_ink_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ink_label.clip_text = true
	head.add_child(_ink_label)
	_ink_bar = _bar(Color(0.95, 0.55, 0.85), Vector2(256, 16))
	right.add_child(_ink_bar)
	_ink_rate = _label("", 15, TEXT_DIM)
	_ink_rate.clip_text = true
	right.add_child(_ink_rate)

	# 予報バナー
	_banner = _label("", 54, TEXT)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.position = Vector2(0, 150)
	_banner.custom_minimum_size = Vector2(1920, 0)
	_banner.add_theme_font_override("font", UiStyle.font(800))
	_banner.add_theme_constant_override("outline_size", 14)
	_banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_banner.modulate.a = 0.0
	add_child(_banner)
	_banner_sub = _label("", 24, TEXT)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.position = Vector2(0, 225)
	_banner_sub.custom_minimum_size = Vector2(1920, 0)
	_banner_sub.add_theme_constant_override("outline_size", 8)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_banner_sub.modulate.a = 0.0
	add_child(_banner_sub)

	_hint = _label("左:置く  右:スポイト(消すツールなら その物質だけ消す)  中:つかむ / 何もない所はドラッグで移動  ホイール:拡大縮小  WASD:移動  Z:視点を戻す  Ctrl+ホイール:太さ  Shift/Ctrl+ドラッグ:直線/矩形  V:うごかす(もう一度で 円/四角/なげなわ)  1〜7:物質  R:しらべる  K:研究  J:観察ノート  I:しんだん  H:鑑賞モード  L:くらげ一覧  O:生態系  G:進化  (装置を中クリック:蓄電池のコマンド・ヒーターのオンオフ・中継地点のつながりなど)  T:速さ  C:水流  M:音  N:光の音  F1:開発者モード  Esc:ポーズ", 15, Color(TEXT_DIM, 0.6))
	# 長いので 折り返す(右下の シード・風の表示に かからない幅)。下の はしに そろえる
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(1920 - 48 - 420, 0)
	_hint.add_theme_font_size_override("font_size", 14)
	_hint.position = Vector2(24, 1030)
	_hint.resized.connect(func() -> void: _hint.position.y = 1076.0 - _hint.size.y)
	add_child(_hint)
	# 風の向きと強さ(右下)
	_wind_label = _label("", 22, Color(0.8, 0.95, 1.1))
	_wind_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wind_label.custom_minimum_size = Vector2(400, 0)
	_wind_label.position = Vector2(1920 - 24 - 400, 1040)
	_wind_label.add_theme_constant_override("outline_size", 6)
	_wind_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	add_child(_wind_label)
	_seed_label = _label("", 16, Color(TEXT_DIM, 0.7))
	_seed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_seed_label.custom_minimum_size = Vector2(400, 0)
	_seed_label.position = Vector2(1920 - 24 - 400, 1014)
	_seed_label.add_theme_constant_override("outline_size", 5)
	_seed_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	add_child(_seed_label)
	creature_panel = CreaturePanel.new()
	add_child(creature_panel)
	dev_panel = DevPanel.new()
	add_child(dev_panel)
	jelly_list = JellyList.new()
	jelly_list.pin_items = creature_panel.creature_pin_items
	jelly_list.pin_count = creature_panel.pin_count
	jelly_list.pin_sorts = creature_panel.pin_sorts
	jelly_list.pin_value = CreaturePanel.pin_sort_value
	add_child(jelly_list)
	eco_panel = EcoPanel.new()
	add_child(eco_panel)
	evo_panel = EvoPanel.new()
	add_child(evo_panel)
	power_panel = PowerPanel.new()
	add_child(power_panel)
	research_panel = ResearchPanel.new()
	add_child(research_panel)
	memorial_panel = MemorialPanel.new()
	add_child(memorial_panel)
	journal_panel = JournalPanel.new()
	add_child(journal_panel)
	diagnosis_panel = DiagnosisPanel.new()
	add_child(diagnosis_panel)
	eco_panel.on_open = diagnosis_panel.close
	jelly_list.memorial_requested.connect(memorial_panel.toggle_list)
	breed_strip = PanelContainer.new()
	breed_strip.add_theme_stylebox_override("panel", _box(Color(0.04, 0.05, 0.08, 0.75), 6, 6))
	breed_strip.position = Vector2(24, 112)
	breed_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_breed_label = _label("", 17, TEXT_DIM)
	breed_strip.add_child(_breed_label)
	add_child(breed_strip)
	move_child(breed_strip, 1)
	move_child(_overlay, get_child_count() - 1)


func _cost_text(c: float) -> String:
	return ("%.1f" % c).trim_suffix(".0")


# ---------------- 表示の更新 ----------------

## くらげの数の文字が入りきらない時は 文字を小さくする(20 → 12)
## 入らなければ まず 16 まで小さくし、それでも入らなければ ♂♀ の数を はずす(はずした分は マウスを乗せると出る)
var _pop_full: String = ""
var _pop_short: String = ""


func _fit_pop_label() -> void:
	var avail := _pop_label.size.x
	var font := _pop_label.get_theme_font("font")
	var text := _pop_full
	var fs := 20
	if avail > 0.0:
		while fs > 16 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > avail:
			fs -= 1
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > avail:
			text = _pop_short
			fs = 20
			while fs > 14 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > avail:
				fs -= 1
	_pop_label.text = text
	_pop_label.tooltip_text = ("" if text == _pop_full else _pop_full + "\n") + "クリック(L キー)で くらげ一覧"
	_pop_label.add_theme_font_size_override("font_size", fs)


## 速さのボタンの表示(×2 以上は明るく)
func set_speed(k: int) -> void:
	_speed_btn.text = "速さ\n×%d  [T]" % k
	_speed_btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4) if k > 1 else TEXT_DIM)


func set_status(s: Dictionary) -> void:
	_day_label.text = "%d日目" % s["day"]
	var pop := "くらげ %d匹(♂%d ♀%d)" % [s["pop"], s.get("males", 0), s.get("females", 0)]
	if s["babies"] > 0:
		pop += " 赤ちゃん%d" % s["babies"]
	_happy_label.text = "しあわせ %d" % s["happy"]
	var short := "くらげ %d匹" % s["pop"]
	if s["babies"] > 0:
		short += " 赤ちゃん%d" % s["babies"]
	if _pop_full != pop:
		_pop_full = pop
		_pop_short = short
		_fit_pop_label.call_deferred()
	_event_label.text = s["event_text"]
	_event_label.tooltip_text = s.get("event_tip", "")
	_event_label.add_theme_color_override("font_color", WARN if s["event_warn"] else TEXT_DIM)
	_event_bar.value = s["event_progress"] * 100.0
	_ink_bar.value = s["ink"] / s["ink_max"] * 100.0
	var lock: float = s["ink_lock"]
	if lock > 0.0:
		# インク切れ:少しのあいだ置けない
		_ink_label.text = "インク切れ  %.1f" % lock
		_ink_label.add_theme_color_override("font_color", Color(1.6, 0.6, 0.6))
		_ink_bar.self_modulate = Color(0.5, 0.5, 0.55)
	else:
		_ink_label.text = "%d / %d" % [int(s["ink"]), int(s["ink_max"])]
		_ink_label.add_theme_color_override("font_color", TEXT)
		_ink_bar.self_modulate = Color.WHITE
	_ink_rate.text = "+%.0f / 秒(しあわせなくらげが増やす)" % s["ink_rate"]
	_wind_label.text = s.get("wind", "")
	_seed = s.get("seed", 0)
	var th: String = s.get("theme", "")
	_seed_label.text = ("%s ・ 水そうのシード  %d" % [th, _seed]) if th != "" else "水そうのシード  %d" % _seed


func select_material(n: String) -> void:
	if not _mat_cat.has(n):
		return
	var ci: int = _mat_cat[n]
	_cat_choice[ci] = n
	_refresh_category(ci)
	_cat_buttons[ci].button_pressed = true


## 分類 ci で いま えらんでいる物質(数字キー用)
func category_choice(ci: int) -> String:
	return _cat_choice[ci]


## 分類のボタン:分類名と、えらんでいる物質(色は その物質)
## 上の帯の ボタンは せまいので、長い名前は みじかく(えらぶ 一覧では もとの 名前)
const SHORT_LABELS := { "solar": "ソーラー", "feeder": "エサやり", "flow_pump": "水流", "air_pump": "エアポンプ" }


func _refresh_category(ci: int) -> void:
	var b := _cat_buttons[ci]
	var m: Dictionary = _mat_info[_cat_choice[ci]]
	var more := " ▾" if _mat_cat.values().count(ci) > 1 else ""
	b.text = "%s%s\n%s %s%s" % [_cat_labels[ci], more, SHORT_LABELS.get(_cat_choice[ci], m["label"]), _cost_text(m["cost"]), m.get("unit", "/1")]
	var col: Color = m["color"]
	# 中の物が ぜんぶ 研究で まだ 使えない:かぎ と うすい色
	if category_locked(ci):
		b.text = "%s%s\n🔒 研究" % [_cat_labels[ci], more]
		col = Color(0.4, 0.42, 0.5)
	b.add_theme_stylebox_override("normal", _swatch(col, Color(1, 1, 1, 0.05)))
	b.add_theme_stylebox_override("hover", _swatch(col, Color(1, 1, 1, 0.12)))
	var on := _swatch(col, Color(col, 0.32))
	on.shadow_color = Color(col, 0.35)
	on.shadow_size = 8
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# 分類が 8 つ以上だと ボタンが せまいので 文字も 小さく。長い名前(水流ポンプ 180 など)は ボタンに 入るまで 小さく
	_fit_font(b, 15 if _cat_count <= 7 else 13)


## ボタンの 文字が 入りきるまで 小さくする(11 まで)
func _fit_font(b: Button, fs: int) -> void:
	var fnt: Font = b.get_theme_font("font")
	var sb: StyleBox = b.get_theme_stylebox("normal")
	var room: float = maxf(b.custom_minimum_size.x, b.size.x) - sb.get_margin(SIDE_LEFT) - sb.get_margin(SIDE_RIGHT)
	if fnt != null and room > 0.0:
		for line in b.text.split("\n"):
			while fs > 11 and fnt.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
				fs -= 1
	b.add_theme_font_size_override("font_size", fs)


## 分類の中が ぜんぶ 研究で まだ 使えない
func category_locked(ci: int) -> bool:
	for n in _mat_cat:
		if _mat_cat[n] == ci and item_lock.call(n) == "":
			return false
	return true


## 研究で 使える物が かわった:枝の 行・分類の ボタン・道具の ボタンを かきなおす
func refresh_locks() -> void:
	for n in _rows:
		var b: Button = _rows[n]
		var m: Dictionary = _mat_info[n]
		var lock: String = item_lock.call(n)
		var branch := b.text.substr(0, 1)
		b.text = "%s %s   %s%s" % [branch, m["label"], _cost_text(m["cost"]), m.get("unit", "/1")] if lock == "" \
				else "%s 🔒 %s   (研究:%s)" % [branch, m["label"], lock]
		b.disabled = lock != ""
		b.tooltip_text = "" if lock == "" else "研究「%s」で 使えるようになる [K]" % lock
	for ci in _cat_buttons.size():
		# えらんでいる物が まだ 使えなければ、使える物に かえる
		if item_lock.call(_cat_choice[ci]) != "":
			for n in _mat_cat:
				if _mat_cat[n] == ci and item_lock.call(n) == "":
					_cat_choice[ci] = n
					break
		_refresh_category(ci)
	for i in _tool_buttons.size():
		var lock: String = tool_lock.call(i + 1)
		_tool_buttons[i].disabled = lock != ""
		_tool_buttons[i].text = "%s\n%s" % [TOOLS[i][0], TOOLS[i][1] if lock == "" else "🔒 研究"]
		if _cat_count > 7:
			_fit_font(_tool_buttons[i], 13)
		_tool_buttons[i].tooltip_text = "" if lock == "" else "研究「%s」で 使えるようになる [K]" % lock


## 分類のボタンを押した:その分類の物質を使い、中が2つ以上なら枝を開く(もう一度押すと閉じる)
## 中が ぜんぶ まだ 使えない時は、枝だけ 開く(どの研究で 使えるようになるか 見える)
func _on_category_pressed(ci: int) -> void:
	var was_open := _cat_drops[ci].visible
	_close_drops()
	if not category_locked(ci):
		material_selected.emit(_cat_choice[ci])
	if (_mat_cat.values().count(ci) > 1 or category_locked(ci)) and not was_open:
		var b := _cat_buttons[ci]
		var d := _cat_drops[ci]
		d.visible = true
		# いちばん手前に(予報のバナーなどより上)
		move_child(d, get_child_count() - 1)
		d.reset_size()
		d.position = b.get_global_rect().position + Vector2(0, b.size.y + 6)


func _close_drops() -> void:
	for d in _cat_drops:
		d.visible = false


## 枝の外をクリックしたら閉じる
func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and (event as InputEventMouseButton).pressed):
		return
	var p: Vector2 = (event as InputEventMouseButton).position
	for i in _cat_drops.size():
		if _cat_drops[i].visible and not _cat_drops[i].get_global_rect().has_point(p) \
				and not _cat_buttons[i].get_global_rect().has_point(p):
			_cat_drops[i].visible = false


## ツールの ボタンの 2 行目を かえる(うごかすツールの 形など)
func set_tool_sub(id: int, sub: String) -> void:
	if id >= 1 and id <= _tool_buttons.size():
		_tool_buttons[id - 1].text = "%s\n%s" % [TOOLS[id - 1][0], sub]
		if _cat_count > 7:
			_fit_font(_tool_buttons[id - 1], 13)


func select_tool(id: int) -> void:
	if id >= 1 and id <= _tool_buttons.size():
		_tool_buttons[id - 1].button_pressed = true


func flash_ink() -> void:
	var tw := create_tween()
	_ink_bar.modulate = Color(2.0, 0.6, 0.6)
	tw.tween_property(_ink_bar, "modulate", Color.WHITE, 0.4)


## 繁殖の帯の文字。warn:繁殖できない(おだやかな だいだい色)
## warn:おとなが いない(だいだい)/ love:ときめきの ブレーキが きいている(うすい ピンク)
func set_breed(text: String, warn: bool, love: bool = false) -> void:
	if _breed_label == null:
		return
	if _breed_label.text != text:
		_breed_label.text = text
		# 文字の大きさが決まってから 帯を ちぢめる・のばす
		breed_strip.reset_size.call_deferred()
	_breed_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.45) if warn else (Color(1.0, 0.68, 0.85) if love else TEXT_DIM))


## 小さな おしらせ(上の帯の下、まん中に ふわっと出て 消える。朝・夕方・夜 など)
var _toast: PanelContainer


func toast(text: String, col: Color) -> void:
	# 前の おしらせが 出ていたら 消して 入れかえる(かさならないように)
	if is_instance_valid(_toast):
		_toast.queue_free()
	var p := PanelContainer.new()
	_toast = p
	var st := UiStyle.box(Color(0.05, 0.07, 0.13, 0.7), 18, 10, Color(col, 0.55))
	st.content_margin_left = 22
	st.content_margin_right = 22
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", st)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _label(text, 22, col)
	p.add_child(l)
	add_child(p)
	p.modulate.a = 0.0
	# 大きさが きまってから まん中へ
	p.reset_size()
	var place := func() -> void: p.position = Vector2((1920.0 - p.size.x) / 2.0, 104.0)
	place.call()
	p.resized.connect(place)
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.35)
	tw.tween_interval(2.4)
	tw.tween_property(p, "modulate:a", 0.0, 0.8)
	tw.tween_callback(p.queue_free)


func banner(text: String, sub: String, col: Color, hold: float = 2.5) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", col)
	# ふちどりは 文字の色を ぐっと暗くした色(にじんで光って見える)
	_banner.add_theme_color_override("font_outline_color", Color(col.r * 0.18, col.g * 0.12, col.b * 0.22, 0.92))
	_banner_sub.text = sub
	for l in [_banner, _banner_sub]:
		var tw := create_tween()
		tw.tween_property(l, "modulate:a", 1.0, 0.25)
		tw.tween_interval(hold)
		tw.tween_property(l, "modulate:a", 0.0, 0.6)


## いまマウスが帯やダイアログの上にあるか(カメラで動く世界の座標ではなく、画面の座標で調べる)
func mouse_over_ui() -> bool:
	if panel == null:
		return false
	return is_point_over_ui(panel.get_global_mouse_position())


## p は画面の座標(基準解像度 1920×1080)
func is_point_over_ui(p: Vector2) -> bool:
	# 鑑賞モード(表示を ぜんぶ かくしている)
	if not visible:
		return false
	if _overlay.visible:
		return true
	if creature_panel != null and creature_panel.is_point_over(p):
		return true
	if dev_panel != null and dev_panel.is_point_over(p):
		return true
	if jelly_list != null and jelly_list.is_point_over(p):
		return true
	if eco_panel != null and eco_panel.is_point_over(p):
		return true
	if evo_panel != null and evo_panel.is_point_over(p):
		return true
	if power_panel != null and power_panel.is_point_over(p):
		return true
	if research_panel != null and research_panel.is_point_over(p):
		return true
	if memorial_panel != null and memorial_panel.is_point_over(p):
		return true
	if journal_panel != null and journal_panel.is_point_over(p):
		return true
	if diagnosis_panel != null and diagnosis_panel.is_point_over(p):
		return true
	for d in _cat_drops:
		if d.visible and d.get_global_rect().has_point(p):
			return true
	return panel != null and panel.get_global_rect().has_point(p)


# ---------------- ポーズ・おしまい ----------------

func dialog_open() -> bool:
	return _dialog != null


func close_dialog() -> void:
	if _dialog != null:
		_dialog.queue_free()
		_dialog = null
	_overlay.visible = false


func show_pause() -> void:
	var vb := _open_dialog("ポーズ")
	vb.add_child(_label("Esc で つづける", 18, TEXT_DIM))
	_dialog_button(vb, "つづける", func() -> void: resume_requested.emit())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	var sv := VBoxContainer.new()
	sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sv)
	_dialog_button(sv, "セーブ", func() -> void: show_slots(true))
	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lv)
	_dialog_button(lv, "ロード", func() -> void: show_slots(false))
	_dialog_button(vb, "おなじ水そうで はじめから", func() -> void: retry_requested.emit())
	_add_seed_controls(vb)
	_add_weather_controls(vb)
	_dialog_button(vb, "タイトルへ", func() -> void: title_requested.emit())
	vb.add_child(Sfx.volume_slider(sfx, 20, 300))
	vb.add_child(preload("res://scripts/farm/glow_music.gd").volume_slider(20, 300))


## セーブ・ロードの スロットを えらぶ(save:true ならセーブ。オートセーブには 書けない)
func show_slots(save: bool) -> void:
	var FarmSave := preload("res://scripts/farm/farm_save.gd")
	var vb := _open_dialog("セーブ" if save else "ロード")
	vb.add_child(_label("セーブする スロットを えらぶ(上書きされる)" if save else "つづきから あそぶ セーブを えらぶ", 18, TEXT_DIM))
	for slot in FarmSave.SLOTS:
		if save and slot == "auto":
			continue
		var has: bool = FarmSave.exists(slot)
		var text: String = FarmSave.describe(slot)
		var s: String = slot
		if save:
			_dialog_button(vb, text, func() -> void:
				save_requested.emit(s)
				show_pause())
		else:
			_dialog_button(vb, text, func() -> void: load_requested.emit(s))
			if not has:
				(vb.get_child(vb.get_child_count() - 1) as Button).disabled = true
	if not save:
		vb.add_child(_label("オートセーブ:日が かわるたび・タイトルへ もどる時に 書く", 16, TEXT_DIM))
	_dialog_button(vb, "もどる", show_pause)


func show_over(days: int, max_pop: int, born: int, best_days: int, best_pop: int, record: bool, dev: bool = false) -> void:
	var vb := _open_dialog("くらげ牧場 おしまい")
	vb.add_child(_label("みんな おほしさまに なってしまった…", 20, TEXT_DIM))
	vb.add_child(_label("%d日 つづいた   いちばん多いとき %d匹   うまれた赤ちゃん %d匹" % [days, max_pop, born], 22, TEXT))
	if dev:
		vb.add_child(_label("開発者モードを使ったので、記録は残していません", 18, WARN))
	if record:
		vb.add_child(_label("記録こうしん!", 26, Color(1.4, 1.15, 0.6)))
	vb.add_child(_label("これまでの記録:%d日 / %d匹" % [best_days, best_pop], 18, TEXT_DIM))
	_dialog_button(vb, "もういちど(おなじ水そう)", func() -> void: retry_requested.emit())
	_add_seed_controls(vb)
	_dialog_button(vb, "タイトルへ", func() -> void: title_requested.emit())


## シード値:いまの値の表示、ランダムな新しい水そう、入力したシードで始める
func _add_seed_controls(vb: VBoxContainer) -> void:
	_dialog_button(vb, "新しい水そう(ランダム)", func() -> void: new_tank_requested.emit(-1))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	var cap := _label("シード", 20, TEXT_DIM)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cap)
	var edit := LineEdit.new()
	edit.text = str(_seed)
	edit.placeholder_text = "数字(文字でもよい)"
	edit.max_length = 16
	edit.custom_minimum_size = Vector2(0, 48)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", 22)
	edit.select_all_on_focus = true
	edit.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.1), 8, 10))
	edit.add_theme_stylebox_override("focus", _box(Color(1, 0.62, 0.85, 0.18), 8, 10))
	row.add_child(edit)
	var go := func() -> void:
		var s := TankGen.parse_seed(edit.text)
		if s >= 0:
			new_tank_requested.emit(s)
	edit.text_submitted.connect(func(_t: String) -> void: go.call())
	var b := Button.new()
	b.text = "このシードで はじめる"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 48)
	b.add_theme_font_size_override("font_size", 20)
	UiStyle.style_button(b, UiStyle.ACCENT, 12, 10)
	b.pressed.connect(go)
	row.add_child(b)


func _open_dialog(title: String) -> VBoxContainer:
	close_dialog()
	_overlay.visible = true
	_dialog = PanelContainer.new()
	_dialog.add_theme_stylebox_override("panel", _box(Color(0.06, 0.07, 0.11, 0.96), 14, 28))
	add_child(_dialog)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.custom_minimum_size = Vector2(620, 0)
	_dialog.add_child(vb)
	var t := _label(title, 36, ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	_dialog.resized.connect(func() -> void:
		if _dialog != null:
			_dialog.position = (Vector2(1920, 1080) - _dialog.size) / 2.0)
	return vb


## 天気の きびしさ(のんびり / ふつう / きびしい)。えらぶと これからの 天気が たて直される
func _add_weather_controls(vb: VBoxContainer) -> void:
	var cur: int = weather_level.call() if weather_level.is_valid() else 1
	vb.add_child(_label("天気の きびしさ:%s" % WeatherScript.LEVEL_HINTS[cur], 16, TEXT_DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	for k in 3:
		var b := Button.new()
		b.text = WeatherScript.LEVEL_NAMES[k]
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 44)
		b.add_theme_font_size_override("font_size", 19)
		UiStyle.style_button(b, UiStyle.ACCENT if k == cur else Color(0.45, 0.5, 0.6), 10, 8)
		if k == cur:
			b.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
		var lv := k
		b.pressed.connect(func() -> void:
			weather_level_chosen.emit(lv)
			show_pause())
		row.add_child(b)


func _dialog_button(vb: VBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_size_override("font_size", 22)
	UiStyle.style_button(b, UiStyle.ACCENT, 12, 10)
	b.pressed.connect(cb)
	vb.add_child(b)


# ---------------- 部品 ----------------

func _swatch_button(text: String, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(64, 64)
	# 文字の長さでボタンの幅が変わらないように(はみ出す分は切る)
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_stylebox_override("normal", _swatch(col, Color(1, 1, 1, 0.05)))
	b.add_theme_stylebox_override("hover", _swatch(col, Color(1, 1, 1, 0.12)))
	var on := _swatch(col, Color(col, 0.32))
	on.shadow_color = Color(col, 0.35)
	on.shadow_size = 8
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", TEXT_DIM)
	b.add_theme_color_override("font_pressed_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	return b


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _bar(col: Color, size: Vector2) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = size
	b.show_percentage = false
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(6)
	bg.anti_aliasing = true
	var fg := StyleBoxFlat.new()
	fg.bg_color = col
	fg.set_corner_radius_all(6)
	fg.anti_aliasing = true
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	return b


func _box(bg: Color, radius: int, margin: float) -> StyleBoxFlat:
	return UiStyle.box(bg, radius, margin)


func _swatch(swatch: Color, bg: Color) -> StyleBoxFlat:
	var s := _box(bg, 8, 6)
	s.border_color = swatch
	s.set_border_width_all(0)
	s.border_width_left = 6
	s.content_margin_left = 12
	return s
