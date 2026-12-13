extends Control
## 選んだ生き物(くらげ・サメ)のステータス。FarmHud の子として置き、KurageFarm が毎フレーム show_creature / show_shark で中身を渡す。
##   カード(左下):名前・性別・性格・大きさ、いまの様子、元気・おなかのバー、繁殖のようす。「くわしく」「追いかける」「とじる」
##   くわしく(右):体の調子の数字、遺伝子の表(父から・母から・出ている性質)、家系(何代目・パパ・ママ・子どもの数)

signal closed
signal follow_toggled(on: bool)

const BG := Color(0.04, 0.05, 0.08, 0.9)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const ACCENT := Color(1.0, 0.62, 0.85)
const STATE_NAMES := ["およいでいる", "陸にいる", "にげている", "うまっている", "しびれている", "こおっている", "きぜつしている", "つかまれている"]
const SHARK_STATES := { "fall": "落ちている", "swim": "およいでいる", "land": "陸で ばたばた" }
## 色の遺伝子(いつもの桃色からの色相のずれ)の呼び名。Creature.HUES と同じ並び
const HUE_NAMES := [[0.0, "ピンク"], [-0.1, "むらさき"], [-0.22, "あおむらさき"], [-0.38, "みずいろ"], [-0.47, "みどり"], [0.09, "あか"], [0.19, "オレンジ"]]

var card: PanelContainer
var detail: PanelContainer
var _title: Label
var _sub: Label
var _state: Label
var _hp_bar: ProgressBar
var _food_bar: ProgressBar
var _breed: Label
var _more_btn: Button
var _follow_btn: Button
var _detail_body: VBoxContainer
var _detail_title: Label
var _detail_open: bool = false
var _detail_t: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(BG, 8, 14))
	card.custom_minimum_size = Vector2(430, 0)
	card.position = Vector2(24, 760)
	add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	card.add_child(vb)
	_title = _label("", 24, TEXT)
	vb.add_child(_title)
	_sub = _label("", 17, DIM)
	vb.add_child(_sub)
	_state = _label("", 17, TEXT)
	vb.add_child(_state)
	_hp_bar = _add_bar_row(vb, "元気", Color(0.55, 0.95, 0.6))
	_food_bar = _add_bar_row(vb, "おなか", Color(1.0, 0.8, 0.4))
	_breed = _label("", 16, ACCENT)
	vb.add_child(_breed)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	_more_btn = _button("くわしく", func() -> void:
		_detail_open = not _detail_open
		_more_btn.text = "とじる(くわしく)" if _detail_open else "くわしく")
	row.add_child(_more_btn)
	_follow_btn = _button("追いかける", func() -> void: follow_toggled.emit(_follow_btn.button_pressed))
	_follow_btn.toggle_mode = true
	row.add_child(_follow_btn)
	row.add_child(_button("×", func() -> void: closed.emit()))

	detail = PanelContainer.new()
	detail.add_theme_stylebox_override("panel", _box(BG, 8, 16))
	detail.custom_minimum_size = Vector2(560, 0)
	detail.position = Vector2(1920 - 24 - 560, 130)
	add_child(detail)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	detail.add_child(dv)
	_detail_title = _label("", 24, TEXT)
	dv.add_child(_detail_title)
	_detail_body = VBoxContainer.new()
	_detail_body.add_theme_constant_override("separation", 6)
	dv.add_child(_detail_body)
	hide_panel()


func hide_panel() -> void:
	card.visible = false
	detail.visible = false
	_detail_open = false
	_more_btn.text = "くわしく"
	_follow_btn.button_pressed = false


func is_point_over(p: Vector2) -> bool:
	return (card.visible and card.get_global_rect().has_point(p)) or (detail.visible and detail.get_global_rect().has_point(p))


# ---------------- くらげ ----------------

func show_creature(c: Creature, day: int) -> void:
	card.visible = true
	_title.text = "%s  %s" % [c.nickname, Creature.SEX_MARKS[c.sex]]
	_title.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0) if c.sex == Creature.Sex.MALE else Color(1.0, 0.65, 0.85))
	var kind: String = "赤ちゃん(育ち %d%%)" % roundi(c.grow * 100.0) if c.baby else Creature.SIZE_NAMES[c.size_class]
	_sub.text = "%s・%s   たくましさ %s" % [Creature.TRAIT_NAMES[c.personality], kind, _stars(c.toughness_stars())]
	var look := "傘:%s" % CreatureArt.BELL_NAMES[c.bell]
	if c.pattern != 0:
		look += "  模様:%s" % CreatureArt.PATTERN_NAMES[c.pattern]
	if c.rare_look() != "":
		look += "  ★%s" % c.rare_look()
	_sub.text += "\n" + look
	var dl := c.drunk_label()
	_state.text = "%s%s   %d℃   %s" % [STATE_NAMES[c.state], ("  (%s)" % dl) if dl != "" else "", roundi(c.temp), "しあわせ ♪" if c.is_happy() else "しあわせではない"]
	_hp_bar.value = c.hp
	_food_bar.value = c.food * 100.0
	_breed.text = _breed_text(c)
	detail.visible = _detail_open
	if _detail_open and _refresh_due():
		_fill_creature_detail(c, day)


func _breed_text(c: Creature) -> String:
	if c.baby:
		return "赤ちゃん:たくさん食べて育つと おとなになる"
	if c.sex == Creature.Sex.MALE:
		if not c.is_happy() or c.food <= 0.6:
			return "こいもよう:しあわせで おなかいっぱいだと ときめきが たまる"
		return "こいもよう:ときめき %d%%(いっぱいになると ハートを飛ばす♡)" % roundi(c._breed_t / Creature.SPAWN_TIME * 100.0)
	if c.brooding:
		return "こいもよう:たまごを だいじに抱っこ中(あと %d秒で うまれる)" % ceili(Creature.BROOD_TIME - c._brood_t)
	if c.is_fertile():
		return "こいもよう:ハート受けとりOK♡(男の子のハートにふれると たまごができる)"
	return "こいもよう:元気で おなかが すいていなければ ハートを受けとれる"


func _fill_creature_detail(c: Creature, day: int) -> void:
	_detail_title.text = "%s  %s  のくわしいようす" % [c.nickname, Creature.SEX_MARKS[c.sex]]
	_clear_detail()
	_section("体の調子")
	_line("元気 %d / 100    おなか %d%%    体温 %d℃" % [roundi(c.hp), roundi(c.food * 100.0), roundi(c.temp)])
	_line("うるおい %d%%    水の中 %d%%    たくましさ %.2f(ダメージ ×%.2f)" % [roundi(c.hydration * 100.0), roundi(c.submerged * 100.0), c.toughness, 1.0 / c.toughness])
	if c.state == Creature.State.FAINT:
		_line("つらさ %d%%(100%% で おほしさまになる)" % roundi(c.doom_ratio() * 100.0), Color(1.0, 0.6, 0.5))
	_section("遺伝子(父から / 母から → 出ている性質)")
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	_detail_body.add_child(grid)
	for h in ["性質", "父から", "母から", "出ている"]:
		grid.add_child(_label(h, 15, DIM))
	var g := c.genes
	_gene_row(grid, "大きさ", Creature.SIZE_NAMES[int(g["size"][0])], Creature.SIZE_NAMES[int(g["size"][1])], Creature.SIZE_NAMES[c.size_class])
	_gene_row(grid, "色", _hue_name(float(g["hue"][0])), _hue_name(float(g["hue"][1])), _hue_name(c.hue))
	_gene_row(grid, "あざやかさ", "%d%%" % roundi(float(g["sat"][0]) * 100.0), "%d%%" % roundi(float(g["sat"][1]) * 100.0), "%d%%" % roundi(c.sat * 100.0))
	var t0 := int(g["trait"][0])
	var t1 := int(g["trait"][1])
	_gene_row(grid, "性格", _trait_text(t0), _trait_text(t1), Creature.TRAIT_NAMES[c.personality])
	_gene_row(grid, "たくましさ", "%.2f" % float(g["tough"][0]), "%.2f" % float(g["tough"][1]), "%.2f" % c.toughness)
	_gene_row(grid, "傘の形", _named(CreatureArt.BELL_NAMES, g["bell"][0], Creature.BELL_DOMINANCE), _named(CreatureArt.BELL_NAMES, g["bell"][1], Creature.BELL_DOMINANCE), CreatureArt.BELL_NAMES[c.bell])
	_gene_row(grid, "模様", _named(CreatureArt.PATTERN_NAMES, g["pattern"][0], Creature.PATTERN_DOMINANCE), _named(CreatureArt.PATTERN_NAMES, g["pattern"][1], Creature.PATTERN_DOMINANCE), CreatureArt.PATTERN_NAMES[c.pattern])
	_gene_row(grid, "触手の長さ", "×%.2f" % float(g["tent"][0]), "×%.2f" % float(g["tent"][1]), "×%.2f" % c.tent_len)
	_gene_row(grid, "角", CreatureArt.HORN_NAMES[int(g["horn"][0])], CreatureArt.HORN_NAMES[int(g["horn"][1])], CreatureArt.HORN_NAMES[c.horn])
	_gene_row(grid, "羽", CreatureArt.WING_NAMES[int(g["wing"][0])], CreatureArt.WING_NAMES[int(g["wing"][1])], CreatureArt.WING_NAMES[c.wing])
	_line("大きさ・色・たくましさ・触手は2つの まん中、性格・形・模様は強いほう(強)が出る。角と羽は片方でも持っていれば生える。赤ちゃんには それぞれ どちらか1つが渡る", DIM, 14)
	if c.horn > 0:
		_line("角:サメに かまれても つついて身を守り、食べられにくい", Color(1.0, 0.9, 0.6), 15)
	if c.wing > 0:
		_line("羽:水の外では羽ばたいて ふわりと落ちる", Color(0.85, 0.9, 1.0), 15)
	_section("家系")
	if c.father_name == "" and c.mother_name == "":
		_line("はじめから水そうにいた くらげ(1代目)")
	else:
		_line("%d代目    パパ %s    ママ %s" % [c.generation, c.father_name, c.mother_name])
	_line("生まれた日 %s    子ども %d匹" % ["はじめから" if c.born_day <= 0 else "%d日目" % c.born_day, c.children])
	_section("性格のとくちょう")
	_line(_trait_help(c.personality), DIM, 15)


func _gene_row(grid: GridContainer, name: String, a: String, b: String, shown: String) -> void:
	grid.add_child(_label(name, 16, DIM))
	grid.add_child(_label(a, 16, Color(0.7, 0.85, 1.0)))
	grid.add_child(_label(b, 16, Color(1.0, 0.75, 0.9)))
	grid.add_child(_label(shown, 16, TEXT))


func _named(names: Array, v: Variant, dominance: Array) -> String:
	var i := int(v)
	return "%s%s" % [names[i], "(強)" if dominance[i] >= 2 else ""]


func _trait_text(t: int) -> String:
	return "%s%s" % [Creature.TRAIT_NAMES[t], "(強)" if Creature.TRAIT_DOMINANCE[t] >= 2 else ""]


func _trait_help(t: int) -> String:
	match t:
		Creature.Trait.CALM:
			return "のんびり:ゆっくり泳ぎ、おなかが すきにくい"
		Creature.Trait.LIVELY:
			return "げんき:よく泳ぎまわり、おなかが すきやすい"
		Creature.Trait.GLUTTON:
			return "くいしんぼう:早めにエサを探しにいき、1口で たくさん食べる"
		Creature.Trait.TIMID:
			return "こわがり:熱いものやサメから早めに、速く逃げる"
		_:
			return "さみしがり:仲間(とくに おとなの異性)のそばへ寄っていく"


func _hue_name(h: float) -> String:
	var best := ""
	var best_d := INF
	for e in HUE_NAMES:
		var d := absf(h - float(e[0]))
		if d < best_d:
			best_d = d
			best = e[1]
	return best


# ---------------- サメ ----------------

func show_shark(s: Dictionary) -> void:
	card.visible = true
	_title.text = "サメ"
	_title.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	_sub.text = "にわかサメで空から降ってきた。くらげを食べる"
	_state.text = "つかまれている" if s["grabbed"] else SHARK_STATES.get(s["state"], "")
	var land_left: float = maxf(6.0 - float(s["out_t"]), 0.0)
	_hp_bar.value = 100.0 if s["state"] == "swim" else land_left / 6.0 * 100.0
	_food_bar.value = minf(float(s["full_t"]) / 14.0, 1.0) * 100.0
	var sd: float = s.get("drunk", 0.0)
	if sd >= 1.0:
		_state.text += "  (よっぱらって ねている)"
	elif sd >= 0.5:
		_state.text += "  (よっぱらい)"
	if s["life"] >= 0.0:
		_breed.text = "もうすぐ 空へ帰る"
	elif sd >= 0.5:
		_breed.text = "よっぱらっていて くらげを追わない(さめるまで %d秒くらい)" % ceili((sd - 0.5) / 0.02)
	elif s["full_t"] > 0.0:
		_breed.text = "満腹(あと %d秒は くらげを追わない)" % ceili(s["full_t"])
	else:
		_breed.text = "おなかが すいている:近くの くらげを追いかける"
	detail.visible = _detail_open
	if _detail_open and _refresh_due():
		_detail_title.text = "サメ のくわしいようす"
		_clear_detail()
		_section("とくちょう")
		_line("水の中で近くの くらげを追いかけて食べる。追いついても食べそこねることがあり、5秒追って食べられないと あきらめて休む", DIM, 15)
		_line("水の外では 6秒ほどで 空へ帰る。溶岩などの熱い所や、電気の流れる水では やっつけられる", DIM, 15)
		_section("いまのようす")
		_line("%s    満腹 %d秒" % [_state.text, ceili(s["full_t"])])
		if s["state"] == "land":
			_line("陸にいる時間 %.1f秒 / 6秒" % float(s["out_t"]))


# ---------------- 部品 ----------------

## くわしい表示は 0.25 秒ごとに作り直す(開いた直後はすぐ)
func _refresh_due() -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if detail.get_child_count() > 0 and _detail_body.get_child_count() > 0 and now - _detail_t < 0.25:
		return false
	_detail_t = now
	return true


func _clear_detail() -> void:
	for ch in _detail_body.get_children():
		_detail_body.remove_child(ch)
		ch.queue_free()

func _section(text: String) -> void:
	_detail_body.add_child(_label(text, 18, ACCENT))


func _line(text: String, col: Color = TEXT, size: int = 16) -> void:
	var l := _label(text, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(528, 0)
	_detail_body.add_child(l)


func _stars(n: int) -> String:
	return "★".repeat(n) + "☆".repeat(5 - n)


func _add_bar_row(vb: VBoxContainer, name: String, col: Color) -> ProgressBar:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	var l := _label(name, 16, DIM)
	l.custom_minimum_size = Vector2(60, 0)
	row.add_child(l)
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(330, 12)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.show_percentage = false
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = col
	fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	row.add_child(b)
	return b


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.08), 6, 8))
	b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.16), 6, 8))
	b.add_theme_stylebox_override("pressed", _box(Color(1.0, 0.62, 0.85, 0.35), 6, 8))
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", TEXT)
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
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	s.border_color = Color(1, 1, 1, 0.1)
	s.set_border_width_all(1)
	return s
