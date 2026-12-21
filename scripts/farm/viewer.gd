extends Node
## 鑑賞モード(H キー):操作の 表示を ぜんぶ 消し、カメラが「いま おもしろい所」を ゆっくり 追いかける。
##   - 見どころ(ショット):1 匹を 追う / 光の そろった 群れ / 水そう ぜんたい / サメ / そうじ役。10〜18 秒ごとに かわる
##   - 出来事(誕生・けんか・ポリプがえり・天気など)が 起きると、そちらへ 切りかえる(いまの ショットより 大事な時)
##   - 下の 黒い帯に ひとこと(字幕)。上下の 黒帯で 映画のように
##   - ホイール・ドラッグ・WASD で 自分で 動かせる(しばらく さわらないと 自動に もどる)。
##     左クリック:その子を 追いつづける / 右クリック:次の 見どころ / H・Esc:もどる

const BAR_H := 70.0               ## 上下の 黒帯の 高さ(画面 1080 の時)
const MANUAL_HOLD := 6.0          ## 自分で 動かしてから 自動に もどるまで(秒)
const CURSOR_HIDE := 2.0          ## マウスを 動かさないと かくす(秒)
const FOLLOW_ZOOM := 2.4
const GROUP_ZOOM := 1.7
const EASE := 0.9                 ## カメラが ねらいに 近づく 速さ(1 秒あたり。小さいほど ゆっくり)
const CAPTION_TIME := 6.0

var farm                          ## KurageFarm
var on: bool = false
var shot: Dictionary = {}         ## { kind, target, pos(セル), zoom, t, len, prio, caption }
var _manual: float = 0.0
var _locked: bool = false         ## 左クリックで えらんだ子を 追いつづける
var _recent: Array = []           ## さいきん 映した くらげ(同じ子ばかり にならないように)
var _last_kind: String = ""
var _drift: float = 0.0
var _mouse_still: float = 0.0
var _last_mouse := Vector2.ZERO
var _layer: CanvasLayer
var _top: ColorRect
var _bottom: ColorRect
var _caption: Label
var _hint: Label
var _cap_t: float = 0.0
var _bars: float = 0.0            ## 黒帯の 出ぐあい 0..1


func _init(f) -> void:
	farm = f


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 20
	_layer.visible = false
	add_child(_layer)
	_top = ColorRect.new()
	_top.color = Color.BLACK
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_top)
	_bottom = ColorRect.new()
	_bottom.color = Color.BLACK
	_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_bottom)
	_caption = Label.new()
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 26)
	_caption.add_theme_color_override("font_color", Color(0.92, 0.94, 1.0))
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.modulate.a = 0.0
	_layer.add_child(_caption)
	_hint = Label.new()
	_hint.text = "鑑賞モード    H / Esc:もどる    左クリック:この子を 追う    右クリック:次の 見どころ    ホイール・ドラッグ:自分で 見る"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 17)
	_hint.add_theme_color_override("font_color", Color(0.66, 0.7, 0.8))
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_hint)


func enter() -> void:
	if on:
		return
	on = true
	_layer.visible = true
	_manual = 0.0
	_locked = false
	_cap_t = 0.0
	_mouse_still = 0.0
	_hint.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(4.0)
	tw.tween_property(_hint, "modulate:a", 0.0, 1.5)
	shot = {}
	_next_shot()


func exit() -> void:
	if not on:
		return
	on = false
	shot = {}
	_layer.visible = false
	_bars = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## 自分で カメラを 動かした
func manual() -> void:
	_manual = MANUAL_HOLD


## 左クリック:この子を 追いつづける(null なら やめて 自動に もどる)
func lock_on(c: Creature) -> void:
	if c == null:
		_locked = false
		_manual = 0.0
		_next_shot()
		return
	_locked = true
	_manual = 0.0
	_set_shot({ "kind": "follow", "target": c, "zoom": FOLLOW_ZOOM, "len": 1e9, "prio": 9 }, _follow_caption(c))


func skip() -> void:
	_locked = false
	_manual = 0.0
	_next_shot()


## 出来事を 知らせる。target は Creature か 場所(セル)。prio が 大きいほど 大事
func notify(target: Variant, caption: String, prio: int, zoom: float = FOLLOW_ZOOM, length: float = 12.0) -> void:
	if not on:
		return
	var cur_prio: int = int(shot.get("prio", 0))
	var cur_t: float = float(shot.get("t", 99.0))
	# 大事な 出来事なら すぐ。同じくらいなら いまの ショットを 少し 見てから
	if prio > cur_prio or (prio == cur_prio and cur_t > 4.0) or shot.is_empty():
		_locked = false
		var s := { "kind": "follow" if target is Creature else "spot", "zoom": zoom, "len": length, "prio": prio }
		if target is Creature:
			s["target"] = target
		else:
			s["pos"] = target
		_set_shot(s, caption)
	else:
		caption_only(caption)


## ショットは かえずに 字幕だけ(朝・夜・研究 など)
func caption_only(text: String) -> void:
	if not on or text == "":
		return
	_show_caption(text)


func update(delta: float) -> void:
	if not on:
		return
	_layout(delta)
	# 字幕
	if _cap_t > 0.0:
		_cap_t -= delta
		_caption.modulate.a = minf(_caption.modulate.a + delta * 2.0, 1.0) if _cap_t > 1.0 else maxf(_cap_t, 0.0)
	# マウスを 動かさなければ かくす
	var mp: Vector2 = farm.get_viewport().get_mouse_position()
	if mp.distance_to(_last_mouse) > 2.0:
		_mouse_still = 0.0
		_last_mouse = mp
	else:
		_mouse_still += delta
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if _mouse_still > CURSOR_HIDE else Input.MOUSE_MODE_VISIBLE
	if _manual > 0.0:
		_manual -= delta
		return
	if shot.is_empty():
		_next_shot()
	shot["t"] = float(shot.get("t", 0.0)) + delta
	_drift += delta
	var tgt: Variant = shot.get("target")
	# 追っている子が いなくなった(食べられた・死んだ)
	if tgt is Creature and (not farm.creatures.creatures.has(tgt) or (tgt as Creature).dead):
		_locked = false
		_next_shot()
		return
	if tgt is Dictionary and not (farm.sharks.sharks.has(tgt) or farm.cleaners.cleaners.has(tgt)):
		_next_shot()
		return
	if float(shot["t"]) > float(shot["len"]) and not _locked:
		_next_shot()
		return
	var p: Vector2 = _shot_pos()
	var z: float = float(shot["zoom"])
	# 水そう ぜんたいの時は ゆっくり 寄ったり 引いたり(止まって 見えないように)
	if shot["kind"] == "wide":
		var inz := 0.5 + 0.5 * sin(_drift * 0.25)
		z *= 1.0 + 0.05 * inz
		p.x += sin(_drift * 0.17) * 10.0 * inz
	elif shot["kind"] == "group":
		p += Vector2(sin(_drift * 0.3), cos(_drift * 0.23)) * 3.0
	z = clampf(z, farm.zoom_min(), farm.ZOOM_MAX)
	var k := 1.0 - exp(-EASE * delta)
	var cam: Camera2D = farm.cam
	# 拡大は 対数で なめらかに
	var nz := exp(lerpf(log(cam.zoom.x), log(z), k))
	cam.zoom = Vector2(nz, nz)
	# 下の 黒帯の ぶん、少し 上を 中心に(字幕と かさならない)
	var want: Vector2 = p * farm.CELL
	cam.position = cam.position.lerp(want, k * 1.4)
	farm._clamp_camera()


func _shot_pos() -> Vector2:
	var tgt: Variant = shot.get("target")
	if tgt is Creature:
		return (tgt as Creature).pos
	if tgt is Dictionary:
		return (tgt as Dictionary)["pos"]
	if shot.has("group"):
		# 群れの まん中(動きに ついていく)
		var sum := Vector2.ZERO
		var n := 0
		for c in shot["group"]:
			if farm.creatures.creatures.has(c) and not c.dead:
				sum += c.pos
				n += 1
		if n > 0:
			shot["pos"] = sum / n
	return shot.get("pos", _tank_center())


## 水そう ぜんたい:水面の 少し上から 底までが、上下の 黒帯の 間に ちょうど 入る 位置と 大きさ
func _tank_center() -> Vector2:
	return Vector2((farm.tank_l + farm.tank_r) * 0.5, (float(farm.tank_top) - 6.0 + farm.floor_y + 4.0) * 0.5)


func _wide_zoom() -> float:
	var view: Vector2 = farm.get_viewport_rect().size
	var w: float = (farm.tank_r - farm.tank_l + 30.0) * farm.CELL
	var h: float = (farm.floor_y + 4.0 - (float(farm.tank_top) - 6.0)) * farm.CELL
	return minf(view.x / w, (view.y - BAR_H * 2.0 * view.y / 1080.0) / h)


func _set_shot(s: Dictionary, caption: String) -> void:
	s["t"] = 0.0
	shot = s
	_last_kind = s["kind"]
	var tgt: Variant = s.get("target")
	if tgt is Creature:
		_recent.push_front(tgt)
		if _recent.size() > 4:
			_recent.pop_back()
	_show_caption(caption)


func _show_caption(text: String) -> void:
	if text == "":
		return
	_caption.text = text
	_cap_t = CAPTION_TIME
	_caption.modulate.a = 0.0


## 次の 見どころを えらぶ(重みつきの くじ)
func _next_shot() -> void:
	var jellies: Array = farm.creatures.creatures.filter(func(c: Creature) -> bool: return not c.dead)
	var cands: Array = []   # [重み, ショット, 字幕]
	# 水そう ぜんたい(つづけては 出さない。出来事の 間は 多め)
	if _last_kind != "wide" or jellies.is_empty():
		var w := 3.0 if farm.event_active else 1.2
		cands.append([w, { "kind": "wide", "zoom": _wide_zoom(), "len": 9.0, "prio": 0, "pos": _tank_center() }, _wide_caption()])
	# 1 匹を 追う:赤ちゃん・何か 言っている子・けんか中は 見どころ。さいきん 映した子は ひかえめ。
	# くらげ ぜんぶで 重み 3(数が 多くても 少なくても 同じくらいの 割合で 出る)
	var follows: Array = []
	var sum_w := 0.0
	for c in jellies:
		var w := 1.0
		if c.baby:
			w += 1.0
		if c.polyp:
			w *= 0.5
		if c.rival != null:
			w += 3.0
		if c.emote != "":
			w += 1.0
		if c.is_happy():
			w += 0.5
		if _recent.has(c):
			w *= 0.15
		follows.append([w, c])
		sum_w += w
	for f in follows:
		var c: Creature = f[1]
		cands.append([3.0 * float(f[0]) / sum_w,
				{ "kind": "follow", "target": c, "zoom": FOLLOW_ZOOM, "len": randf_range(11.0, 17.0), "prio": 0 }, _follow_caption(c)])
	# 群れ:いちばん 仲間が 近くに 多い子の まわり。光が そろっていれば 大きく
	var best: Creature = null
	var best_n := 0
	for c in jellies:
		var n := 0
		for o in jellies:
			if o != c and c.pos.distance_to(o.pos) < 28.0:
				n += 1
		if n > best_n:
			best_n = n
			best = c
	if best != null and best_n >= 2:
		var group: Array = jellies.filter(func(o: Creature) -> bool: return best.pos.distance_to(o.pos) < 28.0)
		var sync := 0.0
		for o in group:
			sync += o.glow_sync
		sync /= group.size()
		var cap := "%s たちの 光が そろっている" % best.nickname if sync > 0.5 else "%s の まわりに %d匹" % [best.nickname, group.size()]
		cands.append([1.0 + best_n * 0.3 + maxf(sync, 0.0) * 2.0, { "kind": "group", "group": group, "zoom": GROUP_ZOOM, "len": 12.0, "prio": 0, "pos": best.pos }, cap])
	# サメ・そうじ役
	for s in farm.sharks.sharks:
		cands.append([2.0, { "kind": "follow", "target": s, "zoom": 1.6, "len": 10.0, "prio": 1 }, "サメが 来ている"])
	if farm.cleaners.count() > 0 and randf() < 0.5:
		var cl: Dictionary = farm.cleaners.cleaners.pick_random()
		cands.append([0.5, { "kind": "follow", "target": cl, "zoom": 2.8, "len": 9.0, "prio": 0 },
				"エビが 底を そうじしている" if cl.get("kind", "") == "shrimp" else "貝が 水を こしている"])
	var total := 0.0
	for c in cands:
		total += float(c[0])
	if total <= 0.0:
		_set_shot({ "kind": "wide", "zoom": _wide_zoom(), "len": 9.0, "prio": 0, "pos": _tank_center() }, "")
		return
	var r := randf() * total
	for c in cands:
		r -= float(c[0])
		if r <= 0.0:
			_set_shot(c[1], c[2])
			return
	_set_shot(cands[-1][1], cands[-1][2])


## 1 匹の 字幕:名前・性格・いちばんの きもちの わけ
func _follow_caption(c: Creature) -> String:
	var t := "%s(%s)" % [c.nickname, Creature.TRAIT_NAMES[c.personality]]
	if c.polyp:
		return t + "  ポリプに なって 底で ねむっている"
	if c.rival != null:
		return t + "  %s と けんか中" % c.rival.nickname
	var why: Array = c.mood_reasons(1)
	if not why.is_empty():
		t += "  " + ("%s" if float(why[0][1]) > 0.0 else "…%s") % why[0][0]
	elif c.baby:
		t += "  まだ 赤ちゃん"
	return t


func _wide_caption() -> String:
	var n: int = farm.creatures.creatures.size()
	var t: String = "%d日目  %s  くらげ %d匹" % [farm.day, farm.theme_name, n]
	if farm.event_active:
		t = "%s の さなか" % farm.EVENTS[farm.event_id][0]
	return t


## 黒帯と 字幕の 位置(画面の 大きさに 合わせる)
func _layout(delta: float) -> void:
	_bars = minf(_bars + delta * 1.5, 1.0)
	var vs: Vector2 = farm.get_viewport().get_visible_rect().size
	var h := BAR_H * vs.y / 1080.0 * _ease(_bars)
	_top.position = Vector2.ZERO
	_top.size = Vector2(vs.x, h)
	_bottom.position = Vector2(0, vs.y - h)
	_bottom.size = Vector2(vs.x, h)
	_caption.position = _bottom.position
	_caption.size = _bottom.size
	_hint.position = _top.position
	_hint.size = _top.size


func _ease(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)
