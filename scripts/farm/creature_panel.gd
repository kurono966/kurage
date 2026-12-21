extends Control
## 選んだ生き物(くらげ・サメ)のステータス。FarmHud の子として置き、KurageFarm が毎フレーム show_creature / show_shark で中身を渡す。
##   カード(左下):名前・性別・性格・大きさ、いまの様子、元気・おなかのバー、繁殖のようす。「くわしく」「追いかける」「とじる」
##   くわしく(右):体の調子の数字、遺伝子の表(父から・母から・出ている性質)、家系(何代目・パパ・ママ・子どもの数)
##   くわしくの項目の左のチェックを入れると、その項目がカードにも出る(どの生き物を選んでも出る。チェックは覚えておく)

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
var _mood_bar: ProgressBar
var _breed: Label
var _more_btn: Button
var _follow_btn: Button
var _detail_body: VBoxContainer
## 詳細は 長いので、画面に入りきらない分は スクロールする(生態系の帯の下 〜 下のヒントの上)
const DETAIL_TOP := 160.0
const DETAIL_BOTTOM := 1020.0
var _detail_scroll: ScrollContainer
var _detail_title: Label
var _detail_open: bool = false
var _detail_t: float = 0.0
## カードにも出す項目(くわしく でチェックした項目のキー)。user://panel.cfg に覚えておく
var _pins: Array[String] = []
var _pins_label: Label
const PINS_PATH := "user://panel.cfg"
const MOOD_COL := Color(1.0, 0.62, 0.85)
const CARD_BOTTOM := 1020.0
## 遺伝子の行のキーと名前(_gene_rows と同じ並び)
const GENE_KEYS := ["size", "hue", "sat", "trait", "tough", "bell", "pattern", "tent", "horn", "wing", "power",
		"swim", "appetite", "growth", "lifespan", "fertility", "heat", "cold", "starve"]
const Genetics := preload("res://scripts/creatures/genetics.gd")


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
	_pins_label = _label("", 16, Color(0.85, 0.92, 1.0))
	_pins_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pins_label.custom_minimum_size = Vector2(400, 0)
	vb.add_child(_pins_label)
	_load_pins()
	_hp_bar = _add_bar_row(vb, "元気", Color(0.55, 0.95, 0.6))
	_food_bar = _add_bar_row(vb, "おなか", Color(1.0, 0.8, 0.4))
	_mood_bar = _add_bar_row(vb, "きもち", MOOD_COL)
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
	detail.position = Vector2(1920 - 24 - 560, DETAIL_TOP)
	add_child(detail)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	detail.add_child(dv)
	_detail_title = _label("", 24, TEXT)
	dv.add_child(_detail_title)
	_detail_scroll = ScrollContainer.new()
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dv.add_child(_detail_scroll)
	_detail_body = VBoxContainer.new()
	_detail_body.add_theme_constant_override("separation", 6)
	_detail_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_scroll.add_child(_detail_body)
	_detail_body.minimum_size_changed.connect(_fit_detail)
	hide_panel()


## 詳細の高さ:中身に合わせて、画面に入りきらなければ スクロールにする
func _fit_detail() -> void:
	var title_h := _detail_title.get_combined_minimum_size().y + 8.0 + 32.0
	var room := DETAIL_BOTTOM - DETAIL_TOP - title_h
	var want := _detail_body.get_combined_minimum_size().y
	_detail_scroll.custom_minimum_size.y = minf(want, room)
	_detail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if want > room else ScrollContainer.SCROLL_MODE_DISABLED
	detail.reset_size()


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
	var kind: String = "赤ちゃん(育ち %d%%)" % roundi(c.grow * 100.0) if c.baby else c.size_name()
	if c.polyp:
		kind = "ポリプ(あと %d秒で また くらげに)" % ceili(c.polyp_left())
	_sub.text = "%s・%s   %d代目  %.1f日%s   たくましさ %s" % [Creature.TRAIT_NAMES[c.personality], kind, c.generation, c.age_days(), "(お年より)" if c.is_old() else "", _stars(c.toughness_stars())]
	var look := "傘:%s" % CreatureArt.BELL_NAMES[c.bell]
	if c.pattern != 0:
		look += "  模様:%s" % CreatureArt.PATTERN_NAMES[c.pattern]
	if c.rare_look() != "":
		look += "  ★%s" % c.rare_look()
	if c.trust >= Creature.TRUST_LIKE:
		look += "  ♥ あなたに %s" % c.trust_name()
	elif c.trust <= Creature.TRUST_FEAR:
		look += "  手を こわがっている"
	_sub.text += "\n" + look
	var dl := c.drunk_label()
	_state.text = "%s%s   %d℃   %s" % [STATE_NAMES[c.state], ("  (%s)" % dl) if dl != "" else "", roundi(c.temp), _happy_text(c)]
	if c.polyp:
		_state.text = "ポリプ:底で じっと 育っている(%s)   %d℃" % [c.polyp_why, roundi(c.temp)]
	_hp_bar.value = c.hp
	_food_bar.value = c.food * 100.0
	_mood_bar.value = c.mood
	_mood_bar.tooltip_text = "きもち %d(%s)\n%s" % [roundi(c.mood), Creature.MOOD_NAMES[c.mood_level()], _mood_why(c, 2)]
	_breed.text = _breed_text(c)
	_show_pins(func(key: String) -> String: return _creature_pin(c, key))
	detail.visible = _detail_open
	if _detail_open and _refresh_due():
		_fill_creature_detail(c, day)


func _happy_text(c: Creature) -> String:
	if c.rival != null:
		return "けんか中!(%s と・%s)" % [c.rival.nickname, c.quarrel_why]
	if c.is_happy():
		return "しあわせ ♪"
	# 体は だいじょうぶ なのに しあわせでない時は、こころの せい
	if c.mood < Creature.MOOD_LOW and c.state == Creature.State.SWIM and c.food > 0.3 and c.hp > 60.0:
		return "しあわせではない(しょんぼり)"
	return "しあわせではない"


## きもちの わけ(「+ 仲間が そばにいる  − はらぺこ」のように)
static func _mood_why(c: Creature, n: int = 3) -> String:
	var parts := PackedStringArray()
	for f in c.mood_reasons(n):
		parts.append("%s %s" % ["＋" if float(f[1]) > 0.0 else "−", f[0]])
	return "  ".join(parts) if not parts.is_empty() else "とくに なし"


const MOOD_LIKES := [
	"のんびり:つらい事を あまり 気にしない。きゅうくつ や はやい流れは にがて",
	"げんき:水の流れや だっこ(つかまれる)が すき。ひとりは ちょっと さみしい",
	"くいしんぼう:おなかで きもちが 大きく かわる(いっぱいだと ごきげん、はらぺこで しょんぼり)",
	"こわがり:水草に かくれると 安心。サメ・だっこ・きゅうくつ・夜の ひとりぼっち が にがて",
	"さみしがり:仲間や なかよしが そばにいると とても うれしい。ひとりぼっちが いちばん つらい",
]


func _breed_text(c: Creature) -> String:
	if c.baby:
		return "赤ちゃん:たくさん食べて育つと おとなになる"
	if c.sex == Creature.Sex.MALE:
		if not c.is_happy() or c.food <= 0.6:
			return "こいもよう:しあわせで おなかいっぱいだと ときめきが たまる"
		var pct := roundi(c._breed_t / (Creature.SPAWN_TIME * c.ph_breed) * 100.0)
		if c.love_brake < 0.05:
			return "こいもよう:ときめき %d%% … とまっている。わけ:%s" % [pct, c.love_why]
		if c.love_brake < 0.9:
			return "こいもよう:ときめき %d%% … ゆっくり。わけ:%s" % [pct, c.love_why]
		return "こいもよう:ときめき %d%%(いっぱいになると ハートを飛ばす♡)" % pct
	if c.brooding:
		return "こいもよう:たまごを だいじに抱っこ中(あと %d秒で うまれる)" % ceili(Creature.BROOD_TIME - c._brood_t)
	if c.is_fertile():
		if c.love_brake < 0.5:
			return "こいもよう:ハート受けとりOK♡ … でも 男の子の ときめきが %s。わけ:%s" % ["とまっている" if c.love_brake < 0.05 else "ゆっくり", c.love_why]
		return "こいもよう:ハート受けとりOK♡(男の子のハートにふれると たまごができる)"
	return "こいもよう:元気で おなかが すいていなければ ハートを受けとれる"


func _fill_creature_detail(c: Creature, day: int) -> void:
	_detail_title.text = "%s  %s  のくわしいようす" % [c.nickname, Creature.SEX_MARKS[c.sex]]
	_clear_detail()
	_section("体の調子")
	_pin_line("body", "元気 %d / 100    おなか %d%%    体温 %d℃" % [roundi(c.hp), roundi(c.food * 100.0), roundi(c.temp)])
	_pin_line("water", "うるおい %d%%    水の中 %d%%    たくましさ %.2f(ダメージ ×%.2f)" % [roundi(c.hydration * 100.0), roundi(c.submerged * 100.0), c.toughness, 1.0 / c.toughness])
	if c.state == Creature.State.FAINT:
		_line("つらさ %d%%(100%% で おほしさまになる)" % roundi(c.doom_ratio() * 100.0), Color(1.0, 0.6, 0.5))
	_section("こころ")
	_pin_line("mood", "きもち %d / 100(%s)  →  このままなら %d へ" % [roundi(c.mood), Creature.MOOD_NAMES[c.mood_level()], roundi(clampf(c.mood_target() + c._mood_ev, 0.0, 100.0))], MOOD_COL)
	_line("いま 効いていること:" + _mood_why(c, 4), TEXT, 15)
	_line(MOOD_LIKES[c.personality], DIM, 14)
	if c.rival != null:
		_line("けんか中:%s と(%s)" % [c.rival.nickname, c.quarrel_why], Color(1.0, 0.6, 0.5), 15)
	if not c.grudge.is_empty():
		var gl := PackedStringArray()
		for k in c.grudge:
			gl.append("%s(あと %d秒)" % [k, ceili(float(c.grudge[k]))])
		_line("まだ おこっている:" + "、".join(gl) + "  そばで 会うと また けんか、時間が たつと なかなおり することも", Color(1.0, 0.75, 0.6), 14)
	_line("おこりやすさ ×%.1f(性格・きもち・きゅうくつ・はらぺこ で かわる)" % c.temper(), DIM, 14)
	_line("きもち %d 未満は しょんぼり(しあわせ に なれない・元気の もどり ×0.6)、%d 以上は ごきげん(元気の もどり ×1.25)。恋の早さ ×%.2f  インク ×%.2f" % [
		roundi(Creature.MOOD_LOW), roundi(Creature.MOOD_HIGH), c.mood_love(), c.mood_ink()], DIM, 14)
	_section("光")
	_line("%s色の 光・リズム %s(遺伝 ×%.2f)  いまの 明るさ %d%%" % [c.glow_name(), c.glow_rhythm_name(), c.glow_tempo, roundi(c.glow_level * 100.0)], Color.from_hsv(c.glow_hue, 0.45, 1.0), 15)
	if c.glow_mates.is_empty():
		_line("そばに 仲間が いないので、ひとりで 光っている", DIM, 14)
	else:
		_line("そばの 仲間との 光の そろい %d%%(%d%% 以上で ここちいい。なかよし・家族とは そろいやすく、けんか相手とは ずれる)" % [
			roundi(maxf(c.glow_sync, 0.0) * 100.0), roundi(Creature.GLOW_SYNC_FEEL * 100.0)], DIM, 14)
	_line("光り方に 性格と きもちが 出る:げんきは はやく・のんびりは ゆっくり・こわがりは ちらちら。ごきげんだと あかるく、こわい時は ぴかぴか", DIM, 14)
	_section("あなたの 手")
	var tcol := Color(1.0, 0.65, 0.85) if c.trust >= Creature.TRUST_LIKE else (Color(0.65, 0.75, 1.0) if c.trust <= Creature.TRUST_FEAR else TEXT)
	_line("なつき %d(%s)%s" % [roundi(c.trust), c.trust_name(), "  ♥ とまっている 手に よってくる" if c.trust >= Creature.TRUST_LIKE else ("  手から はなれる" if c.trust <= Creature.TRUST_FEAR else "")], tcol, 15)
	_line("ふえる:手の そばに まいた エサを 食べる・こまっている時に つかんで 水に もどす。へる:用もなく つかむ・長く つかむ・なげる。%d 以上で なつく、%d 以下で こわがる" % [
		roundi(Creature.TRUST_LIKE), roundi(Creature.TRUST_FEAR)], DIM, 14)
	_section("思い出の場所")
	var ms: Array = c.memory_summary()
	if c.polyp:
		_line("ポリプに もどった時に 思い出は ぜんぶ わすれた", DIM, 15)
	elif c.place_mem.is_empty():
		_line("まだ とくべつな 場所は ない", DIM, 15)
	else:
		_line("こわい場所 %d・お気に入り %d" % [ms[0], ms[1]], TEXT, 15)
		if ms[2] != "":
			_line("いちばん こわい:%s" % ms[2], Color(1.0, 0.6, 0.5), 14)
		if ms[3] != "":
			_line("いちばん すき:%s" % ms[3], Color(1.0, 0.85, 0.45), 14)
	_line("地図の 赤い わく = こわい所(さける)、金の わく = 好きな所(ひまな時に 帰る)。少しずつ うすれる。赤ちゃんは ママから 受けつぐ", DIM, 14)
	_section("年齢")
	var life_line := "%.1f 日 / 寿命 およそ %.1f 日" % [c.age_days(), c.life_max / 60.0]
	if c.polyp_n > 0:
		life_line = "%d回目の 一生  " % (c.polyp_n + 1) + life_line
	if c.is_old():
		life_line += "(お年より:元気が もどりにくく、泳ぎが ゆっくり)"
	_pin_line("age", life_line, Color(1.0, 0.8, 0.6) if c.is_old() else TEXT)
	_section("とくい・にがて")
	var hi: Array = c.standout_traits(true)
	var lo: Array = c.standout_traits(false)
	if hi.is_empty() and lo.is_empty():
		_pin_line("standout", "どの形質も ふつう(へいきんてきな子)")
	else:
		var parts := PackedStringArray()
		for e in hi:
			parts.append("◎%s %.2f(%s)" % [Genetics.TRAITS[e[0]]["name"], e[1], Genetics.TRAITS[e[0]]["good"]])
		for e in lo:
			parts.append("△%s %.2f" % [Genetics.TRAITS[e[0]]["name"], e[1]])
		_pin_line("standout", "  ".join(parts))
	_line("いまの能力:泳ぐ力 ×%.2f  おなかの減り ×%.2f  食べた時 ×%.2f  育つ速さ ×%.2f  恋の早さ ×%.2f  ふたご %d%%  平気な水温 %d〜%d℃" % [
		c.ph_speed * (0.8 if c.is_old() else 1.0), c.ph_hunger, c.ph_gain, c.ph_grow, 1.0 / c.ph_breed, roundi(c.ph_twin * 100.0), roundi(c.ph_cold), roundi(c.ph_hot)], DIM, 14)
	if not c.mutations.is_empty():
		var mt := PackedStringArray()
		for m in c.mutations:
			var nm: String = Genetics.TRAITS[m["locus"]]["name"] if Genetics.TRAITS.has(m["locus"]) else {"horn": "角", "wing": "羽", "power": "力"}.get(m["locus"], m["locus"])
			mt.append("%s %.2f→%.2f" % [nm, m["from"], m["to"]] if m["kind"] != "見た目" else nm)
		_line("生まれつきの突然変異:" + "、".join(mt), Color(1.0, 0.9, 0.5), 15)
	_section("遺伝子(父から / 母から → 出ている性質)")
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	_detail_body.add_child(grid)
	for h in ["", "性質", "父から", "母から", "出ている"]:
		grid.add_child(_label(h, 15, DIM))
	for r in _gene_rows(c):
		_gene_row(grid, "gene_" + str(r[0]), r[1], r[2], r[3], r[4])
	_line("大きさ・色・たくましさ・触手は2つの まん中、性格・形・模様は強いほう(強)が出る。角と羽は片方でも持っていれば生える。赤ちゃんには それぞれ どちらか1つが渡る", DIM, 14)
	_line("遊泳〜空腹耐性は 1.00 が ふつう。まん中が出るもの・高いほう(食欲・暑さ・寒さ)や 低いほう(寿命)が出やすいものがある。★は 片方の親の遺伝子が そのまま強く出ている", DIM, 14)
	if c.horn > 0:
		_line("角:サメに かまれても つついて身を守り、食べられにくい", Color(1.0, 0.9, 0.6), 15)
	if c.elem == 1:
		_line("電気クラゲ:近く(%d セル)の蓄電池に ⚡ を ためる(1 秒 %.1f)。しびれない。サメを しびれさせて 身を守り、反撃が強い。おなかが 少し 減りやすい" % [roundi(Creature.ELEC_RANGE), Creature.ELEC_CHARGE], Color(1.2, 1.2, 0.6), 15)
	elif c.elem == 2:
		_line("炎クラゲ:水の中では まわりを %d℃ まで ほんのり温め、水の外では 火を ふく(燃えうつるので注意)。熱と火に強いが 寒さに 少し弱い。サメを やけどさせて 身を守り、反撃が強い" % roundi(Creature.FIRE_WARM_TO), Color(1.4, 0.8, 0.5), 15)
	var fp := c.fight_power()
	if c.baby:
		_pin_line("fight", "反撃の強さ %.2f(赤ちゃんは まだ戦えない)" % fp, DIM, 15)
	elif fp >= c.fight_need():
		_pin_line("fight", "反撃の強さ %.2f:サメから逃げずに触手で はたく(届く距離 %d セル)" % [fp, roundi(c.whip_reach())], Color(1.0, 0.75, 0.6), 15)
	else:
		_pin_line("fight", "反撃の強さ %.2f(%.2f 以上で 触手で反撃する。大きさ・たくましさ・触手の長さで強くなる)" % [fp, c.fight_need()], DIM, 15)
	if c.wing > 0:
		_line("羽:水の外では羽ばたいて ふわりと落ちる", Color(0.85, 0.9, 1.0), 15)
	_section("家系")
	if c.origin == "sea":
		_pin_line("family", "海から流れついた くらげ(%d代目のころ。水そうの なかまの 遺伝子を 受け継いでいる)" % c.generation)
	elif c.father_name == "" and c.mother_name == "":
		_pin_line("family", "はじめから水そうにいた くらげ(1代目)")
	else:
		_pin_line("family", "%d代目    パパ %s    ママ %s" % [c.generation, c.father_name, c.mother_name])
	_pin_line("children", "生まれた日 %s    子ども %d匹" % ["はじめから" if c.born_day <= 0 else "%d日目" % c.born_day, c.children])
	_section("性格のとくちょう")
	_line(_trait_help(c.personality), DIM, 15)


## 遺伝子の表の行:[キー, 名前, 父から, 母から, 出ている]
func _gene_rows(c: Creature) -> Array:
	var g := c.genes
	return [
		["size", "大きさ", str(int(g["size"][0])), str(int(g["size"][1])), c.size_name()],
		["hue", "色", _hue_name(float(g["hue"][0])), _hue_name(float(g["hue"][1])), _hue_name(c.hue)],
		["sat", "あざやかさ", "%d%%" % roundi(float(g["sat"][0]) * 100.0), "%d%%" % roundi(float(g["sat"][1]) * 100.0), "%d%%" % roundi(c.sat * 100.0)],
		["trait", "性格", _trait_text(int(g["trait"][0])), _trait_text(int(g["trait"][1])), Creature.TRAIT_NAMES[c.personality]],
		["tough", "耐久力(たくましさ)", "%.2f" % float(g["tough"][0]), "%.2f" % float(g["tough"][1]), "%.2f" % c.toughness],
		["bell", "傘の形", _named(CreatureArt.BELL_NAMES, g["bell"][0], Creature.BELL_DOMINANCE), _named(CreatureArt.BELL_NAMES, g["bell"][1], Creature.BELL_DOMINANCE), CreatureArt.BELL_NAMES[c.bell]],
		["pattern", "模様", _named(CreatureArt.PATTERN_NAMES, g["pattern"][0], Creature.PATTERN_DOMINANCE), _named(CreatureArt.PATTERN_NAMES, g["pattern"][1], Creature.PATTERN_DOMINANCE), CreatureArt.PATTERN_NAMES[c.pattern]],
		["tent", "触手の長さ", "×%.2f" % float(g["tent"][0]), "×%.2f" % float(g["tent"][1]), "×%.2f" % c.tent_len],
		["horn", "角", CreatureArt.HORN_NAMES[int(g["horn"][0])], CreatureArt.HORN_NAMES[int(g["horn"][1])], CreatureArt.HORN_NAMES[c.horn]],
		["wing", "羽", CreatureArt.WING_NAMES[int(g["wing"][0])], CreatureArt.WING_NAMES[int(g["wing"][1])], CreatureArt.WING_NAMES[c.wing]],
		["power", "力(電気・炎)", Creature.POWER_NAMES[int(g["power"][0])], Creature.POWER_NAMES[int(g["power"][1])], Creature.POWER_NAMES[c.elem]],
	] + _trait_rows(c)


## 量で表す形質の行(★ = 片方の親の遺伝子が 強く出ている)
func _trait_rows(c: Creature) -> Array:
	var out := []
	for l in Genetics.ORDER:
		if l == "tough":
			continue
		var pr: Array = c.genes[l]
		var v: float = c.traits[l]
		var strong := "★" if Genetics.is_strong(c.look_seed, l) else ""
		out.append([l, Genetics.TRAITS[l]["name"], "%.2f" % float(pr[0]), "%.2f" % float(pr[1]), "%.2f %s%s" % [v, Genetics.grade(v), strong]])
	return out


## カードに出す1行(キーごと)。出すものがなければ ""。short:一覧用の 短い形(遺伝子の 父母の値を はぶく)
func _creature_pin(c: Creature, key: String, short: bool = false) -> String:
	if key.begins_with("gene_"):
		for r in _gene_rows(c):
			if "gene_" + str(r[0]) == key:
				if short:
					return "%s %s" % [r[1], r[4]]
				return "%s %s(父 %s / 母 %s)" % [r[1], r[4], r[2], r[3]]
		return ""
	match key:
		"body":
			return "体温 %d℃" % roundi(c.temp)
		"mood":
			return "きもち %d(%s)" % [roundi(c.mood), Creature.MOOD_NAMES[c.mood_level()]]
		"water":
			return "うるおい %d%%  水の中 %d%%  ダメージ ×%.2f" % [roundi(c.hydration * 100.0), roundi(c.submerged * 100.0), 1.0 / c.toughness]
		"fight":
			var fp := c.fight_power()
			if not c.baby and fp >= c.fight_need():
				return "反撃 %.2f(触手で はたく・届く %d セル)" % [fp, roundi(c.whip_reach())]
			return "反撃 %.2f(%.2f 以上で 反撃)" % [fp, c.fight_need()]
		"family":
			if c.origin == "sea":
				return "海から流れついた子"
			return "1代目(はじめから)" if c.father_name == "" and c.mother_name == "" else "%d代目  パパ %s  ママ %s" % [c.generation, c.father_name, c.mother_name]
		"children":
			return "子ども %d匹" % c.children
		"age":
			return "年齢 %.1f / %.1f 日%s" % [c.age_days(), c.life_max / 60.0, "(お年より)" if c.is_old() else ""]
		"standout":
			var parts := PackedStringArray()
			for e in c.standout_traits(true):
				parts.append("◎" + Genetics.TRAITS[e[0]]["short"])
			for e in c.standout_traits(false):
				parts.append("△" + Genetics.TRAITS[e[0]]["short"])
			return "とくい・にがて " + (" ".join(parts) if parts.size() > 0 else "なし")
	return ""


func _shark_pin(s: Dictionary, key: String) -> String:
	match key:
		"shark_hp":
			return "体力 %d / 100%s" % [roundi(s.get("hp", 100.0)), "  (しびれている)" if s.get("stun_t", 0.0) > 0.0 else ""]
		"shark_full":
			return "満腹 あと %d秒" % ceili(s["full_t"]) if s["full_t"] > 0.0 else "おなかが すいている"
	return ""


## マウスを乗せた くらげ の上に出す行(チェックした項目)
func creature_pin_lines(c: Creature) -> PackedStringArray:
	var out: PackedStringArray = []
	for k in _pins:
		var v := _creature_pin(c, k)
		if v != "":
			out.append(v)
	return out


## くらげ一覧の 各行に出す [キー, 短い文] の並び(チェックした項目)
func creature_pin_items(c: Creature) -> Array:
	var out: Array = []
	for k in _pins:
		var v := _creature_pin(c, k, true)
		if v != "":
			out.append([k, v])
	return out


## 一覧の並びかえに使える チェック項目:[キー, 並びの名前] の並び(サメの項目は のぞく)
func pin_sorts() -> Array:
	var out: Array = []
	for k in _pins:
		var nm := _pin_sort_name(k)
		if nm != "":
			out.append([k, nm])
	return out


static func _pin_sort_name(key: String) -> String:
	if key.begins_with("gene_"):
		var l := key.substr(5)
		if Genetics.TRAITS.has(l):
			return Genetics.TRAITS[l]["name"]
		match l:
			"size": return "大きさ"
			"hue": return "色"
			"sat": return "あざやかさ"
			"trait": return "性格"
			"tough": return "耐久力"
			"bell": return "傘の形"
			"pattern": return "模様"
			"tent": return "触手の長さ"
			"horn": return "角"
			"power": return "力"
			"wing": return "羽"
		return ""
	match key:
		"body": return "体温"
		"mood": return "きもち"
		"water": return "うるおい"
		"fight": return "反撃の強さ"
		"family": return "世代"
		"children": return "子どもの数"
		"age": return "年齢"
		"standout": return "とくい(◎ - △)"
	return ""


## 並びかえに使う 値(大きいほど 上。数で くらべる)
static func pin_sort_value(c: Creature, key: String) -> float:
	if key.begins_with("gene_"):
		var l := key.substr(5)
		if c.traits.has(l):
			return float(c.traits[l])
		match l:
			"size": return float(c.size)
			"hue": return c.hue
			"sat": return c.sat
			"trait": return float(c.personality)
			"tough": return c.toughness
			"bell": return float(c.bell)
			"pattern": return float(c.pattern)
			"tent": return c.tent_len
			"horn": return float(c.horn)
			"power": return float(c.elem)
			"wing": return float(c.wing)
		return 0.0
	match key:
		"body": return c.temp
		"mood": return c.mood
		"water": return c.hydration
		"fight": return c.fight_power()
		"family": return float(c.generation)
		"children": return float(c.children)
		"age": return c.age_days()
		"standout": return float(c.standout_traits(true).size() - c.standout_traits(false).size())
	return 0.0


func pin_count() -> int:
	return _pins.size()


func shark_pin_lines(s: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for k in _pins:
		var v := _shark_pin(s, k)
		if v != "":
			out.append(v)
	return out


## チェックした項目を カードに並べる(この生き物に出せる項目だけ)
func _show_pins(value_of: Callable) -> void:
	var lines: PackedStringArray = []
	for k in _pins:
		var v: String = value_of.call(k)
		if v != "":
			lines.append("・" + v)
	var text := "\n".join(lines)
	if text != _pins_label.text or _pins_label.visible == lines.is_empty():
		_pins_label.text = text
		_pins_label.visible = not lines.is_empty()
		card.reset_size()
	# カードは下の端(y = CARD_BOTTOM)に そろえて、項目が増えると上へ のびる
	card.position.y = CARD_BOTTOM - card.get_combined_minimum_size().y


## チェックの小さなボックス。押した瞬間に切りかわる(くわしい表示は 0.25 秒ごとに作り直すので、離した時だと取りこぼす)
func _pin_check(key: String) -> CheckBox:
	var cb := CheckBox.new()
	cb.focus_mode = Control.FOCUS_NONE
	cb.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	cb.button_pressed = _pins.has(key)
	cb.tooltip_text = "チェックすると カードにも出る"
	cb.add_theme_icon_override("unchecked", _check_icon(false))
	cb.add_theme_icon_override("checked", _check_icon(true))
	cb.add_theme_icon_override("unchecked_disabled", _check_icon(false))
	cb.add_theme_icon_override("checked_disabled", _check_icon(true))
	cb.toggled.connect(func(on: bool) -> void:
		if on and not _pins.has(key):
			_pins.append(key)
		elif not on:
			_pins.erase(key)
		_save_pins())
	return cb


## チェックの絵(暗い背景でも見えるように自分で描く):外わく、チェックありは桃色で中にレ点
static var _icons: Dictionary = {}
static func _check_icon(on: bool) -> Texture2D:
	if _icons.has(on):
		return _icons[on]
	var n := 18
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var edge := ACCENT if on else Color(0.75, 0.8, 0.9, 0.85)
	for i in range(1, n - 1):
		for t in 2:
			img.set_pixel(i, 1 + t, edge)
			img.set_pixel(i, n - 2 - t, edge)
			img.set_pixel(1 + t, i, edge)
			img.set_pixel(n - 2 - t, i, edge)
	if on:
		for y in range(3, n - 3):
			for x in range(3, n - 3):
				img.set_pixel(x, y, Color(ACCENT, 0.35))
		# レ点
		var pts := [Vector2(4.5, 9.0), Vector2(7.5, 12.5), Vector2(13.5, 5.0)]
		for k in 2:
			var a: Vector2 = pts[k]
			var b: Vector2 = pts[k + 1]
			for j in 24:
				var q := a.lerp(b, j / 23.0)
				for d: Vector2 in [Vector2.ZERO, Vector2(0, 1), Vector2(1, 0)]:
					var pp: Vector2 = (q + d).floor()
					if pp.x >= 0 and pp.y >= 0 and pp.x < n and pp.y < n:
						img.set_pixelv(Vector2i(pp), Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	_icons[on] = tex
	return tex


func _load_pins() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PINS_PATH) == OK:
		var a: Array = cfg.get_value("card", "pins", [])
		_pins.clear()
		for k in a:
			_pins.append(str(k))


func _save_pins() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PINS_PATH)
	cfg.set_value("card", "pins", Array(_pins))
	cfg.save(PINS_PATH)


func _gene_row(grid: GridContainer, key: String, name: String, a: String, b: String, shown: String) -> void:
	grid.add_child(_pin_check(key))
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
	var shp: float = s.get("hp", 100.0)
	_hp_bar.value = shp if s["state"] == "swim" else minf(land_left / 6.0 * 100.0, shp)
	if s.get("dead", false):
		_state.text = "死骸(あと %d秒で 分解されて エサになる)" % ceili(maxf(float(s.get("dead_t", 0.0)), 0.0))
	elif s.get("leaving", false):
		_state.text = "空へ帰っていく"
	elif s.get("routed", false):
		_state.text = "撃退された(逃げていく)"
	elif s.get("stun_t", 0.0) > 0.0:
		_state.text += "  (しびれている)"
	_food_bar.value = minf(float(s["full_t"]) / 14.0, 1.0) * 100.0
	var sd: float = s.get("drunk", 0.0)
	if sd >= 1.0:
		_state.text += "  (よっぱらって ねている)"
	elif sd >= 0.5:
		_state.text += "  (よっぱらい)"
	_show_pins(func(key: String) -> String: return _shark_pin(s, key))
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
		_line("強い くらげ は触手で はたいて反撃する。当たると体力が減って しびれ、体力がなくなると逃げていく(撃退)。体力は少しずつ戻る", DIM, 15)
		_section("いまのようす")
		_line(_state.text)
		_pin_line("shark_hp", "体力 %d / 100" % roundi(s.get("hp", 100.0)))
		_pin_line("shark_full", "満腹 %d秒" % ceili(s["full_t"]))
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


## チェックつきの行(チェックすると カードにも出る)
func _pin_line(key: String, text: String, col: Color = TEXT, size: int = 16) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.add_child(_pin_check(key))
	var l := _label(text, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(490, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	_detail_body.add_child(row)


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
	UiStyle.style_button(b, UiStyle.ACCENT, 8, 8)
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
	return UiStyle.box(bg, radius, margin)
