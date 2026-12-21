extends Control
## 水そうの しんだん の 画面(I キー、または 右上の 生態系の 帯の 先頭を クリック)。
## diagnosis.gd が 見つけた 困りごとを、あぶない 順に「わけ」と「手当て」つきで ならべる。
## 場所の ある 物は「見る」で カメラを そこへ。研究で まだ つかえない 手当ては うすく、どの 研究で つかえるか 出す

const BG := Color(0.04, 0.05, 0.08, 0.94)
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.66, 0.7, 0.8)
const GOOD := Color(0.55, 0.95, 0.6)
const DANGER_COL := Color(1.0, 0.5, 0.42)
const CAUTION_COL := Color(1.0, 0.82, 0.4)
const WIDTH := 640.0
const MAX_ITEMS := 5

signal look_requested(cell: Vector2)

var diag                     # diagnosis.gd
var research                 # research.gd
var _panel: PanelContainer
var _box: VBoxContainer
var _sig: String = ""
var _refresh_t: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiStyle.box(BG, 10, 16))
	_panel.custom_minimum_size = Vector2(WIDTH, 0)
	_panel.position = Vector2(1920 - 24 - WIDTH, 160)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = false
	add_child(_panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 4)
	_panel.add_child(_box)


func is_open() -> bool:
	return _panel.visible


func toggle() -> void:
	_panel.visible = not _panel.visible
	_sig = ""
	_refresh_t = 0.0


func close() -> void:
	_panel.visible = false


func is_point_over(p: Vector2) -> bool:
	return _panel.visible and _panel.get_global_rect().has_point(p)


func _process(delta: float) -> void:
	if not _panel.visible or diag == null:
		return
	_refresh_t -= delta
	if _refresh_t > 0.0:
		return
	_refresh_t = 0.5
	var sig := str(diag.issues.map(func(i: Dictionary) -> String: return "%s%d%s%s" % [i["id"], i["level"], i["value"], i["why"]]))
	if sig == _sig:
		return
	_sig = sig
	_rebuild()


func _rebuild() -> void:
	for ch in _box.get_children():
		ch.queue_free()
	var head := HBoxContainer.new()
	_box.add_child(head)
	var t := _label("水そうの しんだん", 24, TEXT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var close_btn := Button.new()
	close_btn.text = "とじる [I]"
	close_btn.flat = true
	close_btn.pressed.connect(close)
	head.add_child(close_btn)
	var list: Array = diag.issues
	if list.is_empty():
		_box.add_child(_label("● いまは 順調。困った ことが おきると ここに わけと 手当てが 出る", 17, GOOD, true))
		_panel.reset_size.call_deferred()
		return
	_box.add_child(_label("あぶない 順。右上の 帯の 先頭にも いちばん 気になる ことが 出る", 14, DIM, true))
	for k in mini(list.size(), MAX_ITEMS):
		_add_issue(list[k])
	if list.size() > MAX_ITEMS:
		_box.add_child(_label("ほかに %d こ" % (list.size() - MAX_ITEMS), 14, DIM))
	_panel.reset_size.call_deferred()


func _add_issue(i: Dictionary) -> void:
	_box.add_child(HSeparator.new())
	var danger := int(i["level"]) >= 2
	var col := DANGER_COL if danger else CAUTION_COL
	var row := HBoxContainer.new()
	_box.add_child(row)
	var title := "⚠ %s%s" % [i["title"], ("  " + String(i["value"])) if String(i["value"]) != "" else ""]
	var tl := _label(title, 19, col)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tl)
	row.add_child(_label("あぶない" if danger else "気をつけて", 14, col))
	if i["at"] != null:
		var b := Button.new()
		b.text = "見る"
		b.tooltip_text = "その 場所へ カメラを うごかす"
		var at: Vector2 = i["at"]
		b.pressed.connect(func() -> void: look_requested.emit(at))
		row.add_child(b)
	for w in i["why"]:
		_box.add_child(_label("わけ:" + String(w), 15, TEXT, true))
	for fx in i["fix"]:
		var text := "・" + String(fx[0])
		var item := String(fx[1])
		var ok := true
		# "tool:なまえ" は 道具(なおすツールなど)
		var is_tool := item.begins_with("tool:")
		if item != "" and research != null and not (research.tool_unlocked(item.substr(5)) if is_tool else research.item_unlocked(item)):
			ok = false
			var p: Dictionary = research.project_for_tool(item.substr(5)) if is_tool else research.project_for_item(item)
			text += "(研究「%s」で つかえる)" % p.get("name", "?")
		_box.add_child(_label(text, 15, Color(0.75, 0.95, 0.8) if ok else DIM, true))


func _label(text: String, size: int, col: Color, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(WIDTH - 32.0, 0)
	return l
