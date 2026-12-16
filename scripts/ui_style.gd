class_name UiStyle
extends RefCounted
## 画面の部品の 見た目を そろえる(深い海の すりガラス)。
## - 大きなパネル:紺色の すりガラス(少し すける)・ほそく光る ふち・やわらかい影・大きめの角丸
## - 小さな部品(札・行・ボタンの下地):もとの色のまま、ふちを うすく・角丸を少し大きく
## - ボタン:ふだんは うすいガラス、マウスを のせると アクセント色に ふわっと光る
## - 文字:Windows の 游ゴシック UI(なければ BIZ UDPゴシック・メイリオ・ふつうの ゴシック)
## 各画面の _box() は ここの box() を使う。apply() を 画面の はじめに呼ぶと、テーマ(ボタン・メニュー・スクロール・ヒント など)と 文字が かわる。

const GLASS := Color(0.05, 0.075, 0.14, 0.86)     # パネルの すりガラス
const GLASS_EDGE := Color(0.62, 0.8, 1.0, 0.2)    # パネルの ふち
const SHADOW := Color(0.0, 0.0, 0.02, 0.5)
const ACCENT := Color(1.0, 0.55, 0.85)            # くらげの ももいろ
const ACCENT2 := Color(0.45, 0.85, 1.0)           # 水の 青
const TEXT := Color(0.93, 0.95, 1.0)
const DIM := Color(0.66, 0.72, 0.84)
const FONT_NAMES := ["Yu Gothic UI", "Yu Gothic", "BIZ UDPGothic", "Meiryo UI", "Meiryo", "Noto Sans CJK JP", "sans-serif"]

static var _fonts: Dictionary = {}
static var _theme: Theme


## 文字(weight:400 ふつう / 500 少し太い / 700 太い)
static func font(weight: int = 500) -> Font:
	if not _fonts.has(weight):
		var f := SystemFont.new()
		f.font_names = PackedStringArray(FONT_NAMES)
		f.font_weight = weight
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		f.hinting = TextServer.HINTING_LIGHT
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		f.oversampling = 1.0
		_fonts[weight] = f
	return _fonts[weight]


## 部品の下地。bg の不透明さで 大きなパネル(0.75 以上)か 小さな部品かを 見分ける
static func box(bg: Color, radius: int, margin: float, edge: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.anti_aliasing = true
	s.set_content_margin_all(margin)
	if bg.a >= 0.75:
		# 大きなパネル:もとの色を少し残した 紺の すりガラス
		var c := bg.lerp(GLASS, 0.7)
		c.a = maxf(bg.a, GLASS.a)
		s.bg_color = c
		s.set_corner_radius_all(maxi(radius, 14))
		s.border_color = GLASS_EDGE if edge.a <= 0.0 else edge
		s.set_border_width_all(1)
		s.shadow_color = SHADOW
		s.shadow_size = 18
		s.shadow_offset = Vector2(0, 6)
	else:
		s.bg_color = bg
		s.set_corner_radius_all(radius + (2 if radius >= 3 else 0))
		s.border_color = Color(0.75, 0.88, 1.0, 0.1) if edge.a <= 0.0 else edge
		s.set_border_width_all(1)
	return s


## ボタンの 4 つの すがた(ふだん・のせる・おす・つかえない)。accent:のせた時の色
static func style_button(b: Button, accent: Color = ACCENT, radius: int = 10, margin: float = 10.0) -> void:
	for k in _button_boxes(accent, radius, margin):
		b.add_theme_stylebox_override(k[0], k[1])
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))


static func _button_boxes(accent: Color, radius: int, margin: float) -> Array:
	var normal := box(Color(0.7, 0.85, 1.0, 0.06), radius, margin)
	var hover := box(Color(accent, 0.2), radius, margin, Color(accent, 0.75))
	hover.shadow_color = Color(accent, 0.28)
	hover.shadow_size = 10
	var pressed := box(Color(accent, 0.36), radius, margin, Color(accent, 0.95))
	var disabled := box(Color(1, 1, 1, 0.03), radius, margin, Color(1, 1, 1, 0.05))
	var focus := StyleBoxEmpty.new()
	return [["normal", normal], ["hover", hover], ["pressed", pressed], ["hover_pressed", pressed], ["disabled", disabled], ["focus", focus]]


## 全体の テーマ:文字・ボタン・メニュー・ヒント・スクロール・入力・バー・チェック
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 18
	for k in _button_boxes(ACCENT, 10, 10):
		t.set_stylebox(k[0], "Button", k[1])
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_disabled_color", "Button", Color(DIM, 0.45))
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "PanelContainer", box(GLASS, 14, 12))
	t.set_stylebox("panel", "PopupMenu", box(GLASS, 12, 8))
	t.set_stylebox("hover", "PopupMenu", box(Color(ACCENT, 0.22), 8, 4, Color(ACCENT, 0.6)))
	t.set_color("font_hover_color", "PopupMenu", Color(1, 1, 1))
	t.set_color("font_separator_color", "PopupMenu", DIM)
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_stylebox("panel", "TooltipPanel", box(GLASS, 10, 10))
	t.set_color("font_color", "TooltipLabel", TEXT)
	# スクロール:ほそい 丸い つまみ
	for sb in ["VScrollBar", "HScrollBar"]:
		var g := box(Color(0.75, 0.88, 1.0, 0.22), 6, 0)
		g.set_border_width_all(0)
		var gh := box(Color(ACCENT, 0.55), 6, 0)
		gh.set_border_width_all(0)
		var track := StyleBoxFlat.new()
		track.bg_color = Color(1, 1, 1, 0.03)
		track.set_corner_radius_all(6)
		track.set_content_margin_all(3)
		t.set_stylebox("grabber", sb, g)
		t.set_stylebox("grabber_highlight", sb, gh)
		t.set_stylebox("grabber_pressed", sb, gh)
		t.set_stylebox("scroll", sb, track)
	# 入力
	t.set_stylebox("normal", "LineEdit", box(Color(1, 1, 1, 0.07), 8, 10))
	t.set_stylebox("focus", "LineEdit", box(Color(ACCENT, 0.12), 8, 10, Color(ACCENT, 0.7)))
	# バー:丸い ピル
	var bar_bg := box(Color(1, 1, 1, 0.07), 6, 0)
	bar_bg.set_border_width_all(0)
	var bar_fill := box(ACCENT, 6, 0)
	bar_fill.set_border_width_all(0)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)
	_theme = t
	return t


const _GRAD_SHADER := """
shader_type canvas_item;
uniform vec4 c1 : source_color = vec4(1.0, 0.5, 0.85, 1.0);
uniform vec4 c2 : source_color = vec4(0.45, 0.85, 1.0, 1.0);
uniform vec2 span = vec2(1000.0, 100.0);
uniform float shine = 1.0;
varying vec2 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	// 明るい文字(本体)だけ 色を変える。暗い ふちどり は そのまま
	if (max(COLOR.r, max(COLOR.g, COLOR.b)) > 0.6) {
		vec2 q = lp / span;
		float t = clamp(q.x * 0.85 + q.y * 0.35 + 0.08 * sin(TIME * 0.8 + q.y * 3.0), 0.0, 1.0);
		vec3 c = mix(c1.rgb, c2.rgb, smoothstep(0.0, 1.0, t));
		// ななめに 光の帯が ゆっくり 通りすぎる
		float band = q.x - q.y * 0.3 - fract(TIME * 0.12) * 2.2 + 0.6;
		c += shine * vec3(0.55) * exp(-band * band * 180.0);
		COLOR.rgb = c * COLOR.a / max(COLOR.a, 0.001);
	}
}
"""
static var _grad_shader: Shader


## 文字を 色1 → 色2 の グラデーションに(光の帯が ときどき通る)。文字の色は白にしておく
static func gradient_text(l: Label, c1: Color = ACCENT, c2: Color = ACCENT2, shine: float = 1.0) -> void:
	if _grad_shader == null:
		_grad_shader = Shader.new()
		_grad_shader.code = _GRAD_SHADER
	var m := ShaderMaterial.new()
	m.shader = _grad_shader
	m.set_shader_parameter("c1", c1)
	m.set_shader_parameter("c2", c2)
	m.set_shader_parameter("shine", shine)
	l.material = m
	l.add_theme_color_override("font_color", Color(1, 1, 1))
	var fit := func() -> void: m.set_shader_parameter("span", Vector2(maxf(l.size.x, 1.0), maxf(l.size.y, 1.0)))
	l.resized.connect(fit)
	fit.call()


## ぼんやり光る 丸(タイトルの うしろ など)
static func glow(size: Vector2, col: Color) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, col)
	g.set_color(1, Color(col, 0.0))
	g.add_point(0.45, Color(col, col.a * 0.45))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 256
	tex.height = 128
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.size = size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## 横に光る 細い線(ももいろ → 水色 → ももいろ)
static func shine_line(width: float, height: float = 2.0) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, Color(ACCENT, 0.0))
	g.set_color(1, Color(ACCENT, 0.0))
	g.add_point(0.25, Color(ACCENT, 0.85))
	g.add_point(0.5, Color(ACCENT2, 0.9))
	g.add_point(0.75, Color(ACCENT, 0.85))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.width = 512
	tex.height = 1
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.size = Vector2(width, height)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## 画面の はじめに呼ぶ(窓の テーマ と 絵に使う 文字 を かえる)
static func apply(node: Node) -> void:
	ThemeDB.fallback_font = font(500)
	var w := node.get_window()
	if w != null:
		w.theme = theme()
