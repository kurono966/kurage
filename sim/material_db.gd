class_name MaterialDB
extends RefCounted
## 物質の定義データ。物質を増やすときは DEFINITIONS に1件追加するだけでよい。
## 名前で他の物質を参照でき(high_to: "steam" など)、GPU に送るときに ID に変換される。
##
## behavior:
##   "empty"  … 空気
##   "static" … 動かない固体(壁・木・金属など)
##   "powder" … 粉体。落下して斜めに崩れ、山になる(砂・灰)
##   "liquid" … 液体。落下して横に広がる(水・油・溶岩)
##   "gas"    … 気体。上昇して漂う(煙・蒸気・火)
##   "heavy"  … 重い固体。まっすぐ落ちて積み重なる(石)
##
## style(描画の質感): flat / bevel / liquid / metal / fire / lava / gas / glass / crystal / spark

const MAX_MATERIALS := 64
## GPU 上の1物質あたりの vec4 の数(sand_sim.glsl の STRIDE と一致させる)
const STRIDE := 11

const BEHAVIORS := { "empty": 0, "static": 1, "powder": 2, "liquid": 3, "gas": 4, "heavy": 5 }
const STYLES := { "flat": 0, "bevel": 1, "liquid": 2, "metal": 3, "fire": 4, "lava": 5, "gas": 6, "glass": 7, "crystal": 8, "spark": 9, "sprite": 10 }

## 省略したキーはこの値になる
const DEFAULTS := {
	"label": "",
	"color_a": Color(1, 0, 1),
	"color_b": Color(1, 0, 1),
	"opacity": 1.0,           # gas / glass の不透明度
	"emission": Color(0, 0, 0),  # HDR 加算発光(1 を超えると Glow がかかる)
	"behavior": "static",
	"style": "bevel",
	"density": 10.0,          # 空気 = 0。大きいほど下に沈む。気体は負
	"dispersion": 0.0,        # 液体・気体:横に流れる確率 / 粉体:斜めに崩れる確率
	"move_prob": 1.0,         # 落下(気体は上昇)する確率。小さいほど粘る
	"conductivity": 0.2,      # 熱の伝わりやすさ 0..1
	"capacity": 1.0,          # 熱容量。大きいほど温度が変わりにくい
	"spawn_temp": 20.0,       # 生成時の温度
	"self_heat": 0.0,         # 0 以外なら常にこの温度以上を保つ(火)
	"high_temp": 0.0, "high_to": "", "high_prob": 0.05,   # この温度を超えたら変化
	"low_temp": 0.0, "low_to": "", "low_prob": 0.05,      # この温度を下回ったら変化
	"extinguishes": false,    # 隣接する火を消す
	"ignite_temp": 0.0, "burn_prob": 0.0,                 # 発火温度と1ステップあたりの燃焼確率
	"burn_residue": "", "residue_prob": 0.0,              # 燃えたあとに残るもの
	"flame": "fire",          # 燃えるときに出る炎
	"life_min": 0.0, "life_max": 0.0,                     # 寿命(ステップ数、0 = 無限)
	"life_to": "", "life_to_prob": 1.0,                   # 寿命が尽きたら変化
	"spawn_prob": 1.0,        # ブラシで1ステップに置かれる確率(粉体は散らすと自然)
	"conductive": false,      # 電気を通す
	"charger": false,         # 触れた導体に電気を流す(電気)
	"shatter_temp": 0.0,      # 0 以外ならこの温度で砕けて破片を飛ばす(結晶)
	"blast_resist": false,    # 爆発で壊れない(熱だけ受ける)
	"edible": false,          # いきものが食べるエサ(体に重なると食べられる)
	"indestructible": false,  # ゲームで、くらげの体当たりでも壊れない(ステージの壁)
	# 固体の傷:電気・高温・爆発・かみなりで傷がたまり(寿命の欄を使う)、255 で break_to に砕ける。
	# 0 なら傷つかない。大きいほど丈夫。壊れない壁につながった固体は、つながりが切れると崩れ落ちる
	"toughness": 0.0, "break_to": "",
	"palette": false,         # UI に表示するか
}

const DEFINITIONS: Array[Dictionary] = [
	{ "name": "empty", "label": "空気", "behavior": "empty", "style": "flat", "density": 0.0,
		"conductivity": 0.06, "capacity": 1.0 },
	{ "name": "wall", "label": "壁", "palette": true, "blast_resist": true, "indestructible": true,
		"color_a": Color(0.20, 0.22, 0.29), "color_b": Color(0.25, 0.27, 0.35),
		"conductivity": 0.15, "capacity": 4.0 },
	{ "name": "sand", "label": "砂", "palette": true, "behavior": "powder",
		"color_a": Color(0.93, 0.76, 0.45), "color_b": Color(0.80, 0.60, 0.32),
		"density": 1.6, "dispersion": 0.9, "move_prob": 0.65, "conductivity": 0.25,
		"high_temp": 1000.0, "high_to": "glass", "high_prob": 0.02, "spawn_prob": 0.12 },
	{ "name": "water", "label": "水", "palette": true, "behavior": "liquid", "style": "liquid", "conductive": true,
		"color_a": Color(0.16, 0.42, 0.85), "color_b": Color(0.12, 0.50, 0.90),
		"density": 1.0, "dispersion": 1.0, "move_prob": 0.8, "conductivity": 0.45, "capacity": 1.5,
		"high_temp": 100.0, "high_to": "steam", "high_prob": 0.08,
		"low_temp": -2.0, "low_to": "ice", "low_prob": 0.01,
		"extinguishes": true, "spawn_prob": 0.15 },
	{ "name": "stone", "label": "石", "palette": true, "behavior": "heavy",
		"color_a": Color(0.45, 0.45, 0.48), "color_b": Color(0.35, 0.34, 0.37),
		"density": 2.6, "move_prob": 0.7, "conductivity": 0.3, "capacity": 2.0,
		"high_temp": 1500.0, "high_to": "lava", "high_prob": 0.005, "spawn_prob": 0.08 },
	{ "name": "oil", "label": "油", "palette": true, "behavior": "liquid", "style": "liquid",
		"color_a": Color(0.38, 0.27, 0.12), "color_b": Color(0.48, 0.36, 0.14),
		"density": 0.8, "dispersion": 0.8, "move_prob": 0.75, "conductivity": 0.2,
		"ignite_temp": 180.0, "burn_prob": 0.25, "burn_residue": "smoke", "residue_prob": 0.15,
		"spawn_prob": 0.15 },
	{ "name": "wood", "label": "木材", "palette": true, "toughness": 1.0, "break_to": "wood_chips",
		"color_a": Color(0.45, 0.28, 0.14), "color_b": Color(0.36, 0.21, 0.10),
		"conductivity": 0.08, "capacity": 2.0,
		"ignite_temp": 260.0, "burn_prob": 0.03, "burn_residue": "ash", "residue_prob": 0.3 },
	{ "name": "metal", "label": "金属", "palette": true, "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 4.0, "break_to": "scrap",
		"color_a": Color(0.55, 0.58, 0.64), "color_b": Color(0.62, 0.65, 0.70),
		"conductivity": 0.9, "capacity": 1.5 },
	{ "name": "ice", "label": "氷", "palette": true, "style": "glass", "opacity": 0.85, "toughness": 0.6, "break_to": "ice_chips",
		"color_a": Color(0.70, 0.88, 1.00), "color_b": Color(0.80, 0.94, 1.00),
		"conductivity": 0.35, "capacity": 2.0, "spawn_temp": -30.0,
		"high_temp": 1.0, "high_to": "water", "high_prob": 0.02 },
	{ "name": "lava", "label": "溶岩", "palette": true, "behavior": "liquid", "style": "lava",
		"color_a": Color(0.55, 0.06, 0.02), "color_b": Color(1.00, 0.45, 0.08),
		"emission": Color(0.9, 0.25, 0.02),
		"density": 2.4, "dispersion": 0.15, "move_prob": 0.4, "conductivity": 0.4, "capacity": 6.0,
		"spawn_temp": 1400.0, "low_temp": 750.0, "low_to": "stone", "low_prob": 0.03,
		"spawn_prob": 0.12 },
	{ "name": "fire", "label": "火", "palette": true, "behavior": "gas", "style": "fire",
		"color_a": Color(1.0, 0.5, 0.1), "color_b": Color(1.0, 0.7, 0.2),
		"emission": Color(1.4, 0.55, 0.12),
		"density": -0.3, "dispersion": 0.5, "move_prob": 0.6, "conductivity": 0.6,
		"spawn_temp": 900.0, "self_heat": 900.0,
		"life_min": 12.0, "life_max": 40.0, "life_to": "smoke", "life_to_prob": 0.3,
		"spawn_prob": 0.3 },
	{ "name": "smoke", "label": "煙", "palette": true, "behavior": "gas", "style": "gas", "opacity": 0.55,
		"color_a": Color(0.30, 0.30, 0.33), "color_b": Color(0.42, 0.41, 0.44),
		"density": -0.6, "dispersion": 0.6, "move_prob": 0.5, "conductivity": 0.1,
		"life_min": 120.0, "life_max": 255.0, "spawn_prob": 0.2 },
	{ "name": "steam", "label": "蒸気", "palette": true, "behavior": "gas", "style": "gas", "opacity": 0.45,
		"color_a": Color(0.78, 0.85, 0.92), "color_b": Color(0.92, 0.95, 1.00),
		"density": -0.8, "dispersion": 0.7, "move_prob": 0.6, "conductivity": 0.12,
		"spawn_temp": 130.0, "low_temp": 85.0, "low_to": "water", "low_prob": 0.003,
		"spawn_prob": 0.2 },
	{ "name": "ash", "label": "灰", "behavior": "powder",
		"color_a": Color(0.36, 0.35, 0.34), "color_b": Color(0.50, 0.48, 0.46),
		"density": 0.9, "dispersion": 0.95, "move_prob": 0.5, "conductivity": 0.1,
		"spawn_prob": 0.12 },
	{ "name": "glass", "label": "ガラス", "style": "glass", "opacity": 0.6, "toughness": 1.5, "break_to": "glass_shards",
		"color_a": Color(0.55, 0.85, 0.80), "color_b": Color(0.70, 0.95, 0.92),
		"conductivity": 0.3, "capacity": 2.0,
		"high_temp": 1600.0, "high_to": "lava", "high_prob": 0.005 },
	{ "name": "spark", "label": "電気", "palette": true, "behavior": "gas", "style": "spark", "charger": true,
		"color_a": Color(0.8, 0.95, 1.0), "color_b": Color(0.6, 0.85, 1.0),
		"emission": Color(1.2, 2.2, 3.2),
		"density": -0.05, "dispersion": 0.9, "move_prob": 0.3, "conductivity": 0.5,
		"spawn_temp": 600.0, "life_min": 3.0, "life_max": 9.0, "spawn_prob": 0.35 },
	{ "name": "crystal", "label": "発光結晶", "palette": true, "style": "crystal", "conductive": true,
		"color_a": Color(0.30, 0.85, 1.00), "color_b": Color(0.85, 0.40, 1.00),
		"emission": Color(1.2, 1.2, 1.2),  # crystal は 色 × この強さ で光る
		"conductivity": 0.3, "capacity": 2.0, "shatter_temp": 600.0 },
	# 生き物の体(CreatureWorld が毎フレーム書き込む)。色は CreatureArt のパレット。
	# エサ(プランクトン):水よりほんの少し重く、ゆっくり沈む。ほのかに光る。くらげが食べる
	{ "name": "food", "label": "エサ", "palette": true, "behavior": "powder", "edible": true,
		"color_a": Color(0.55, 1.0, 0.55), "color_b": Color(0.85, 1.0, 0.45),
		"emission": Color(0.12, 0.35, 0.1),
		"density": 1.05, "dispersion": 0.6, "move_prob": 0.12, "conductivity": 0.2, "capacity": 1.0,
		"ignite_temp": 200.0, "burn_prob": 0.05, "burn_residue": "ash", "residue_prob": 0.5, "spawn_prob": 0.08 },
	# 水っぽい体なので電気を通し、熱は水と同じくらい伝わる。爆発では壊れず熱だけ受ける
	{ "name": "body", "label": "いきもの", "palette": false, "style": "sprite", "blast_resist": true,
		"color_a": Color(1.0, 0.6, 0.85), "color_b": Color(1.0, 0.6, 0.85),
		"density": 1.0, "conductivity": 0.35, "capacity": 1.5 },
	# 固体が砕けたかけら(パレットには出さない)
	{ "name": "wood_chips", "label": "木くず", "behavior": "powder",
		"color_a": Color(0.55, 0.36, 0.18), "color_b": Color(0.42, 0.27, 0.13),
		"density": 0.7, "dispersion": 0.5, "move_prob": 0.6, "conductivity": 0.08, "capacity": 2.0,
		"ignite_temp": 220.0, "burn_prob": 0.06, "burn_residue": "ash", "residue_prob": 0.3, "spawn_prob": 0.1 },
	{ "name": "glass_shards", "label": "ガラスのかけら", "behavior": "powder", "style": "glass", "opacity": 0.75,
		"color_a": Color(0.55, 0.85, 0.80), "color_b": Color(0.75, 0.97, 0.94),
		"density": 2.5, "dispersion": 0.3, "move_prob": 0.9, "conductivity": 0.3, "capacity": 2.0,
		"high_temp": 1600.0, "high_to": "lava", "high_prob": 0.005, "spawn_prob": 0.1 },
	{ "name": "ice_chips", "label": "氷のかけら", "behavior": "powder", "style": "glass", "opacity": 0.85,
		"color_a": Color(0.78, 0.92, 1.00), "color_b": Color(0.90, 0.97, 1.00),
		"density": 0.9, "dispersion": 0.4, "move_prob": 0.8, "conductivity": 0.35, "capacity": 2.0, "spawn_temp": -30.0,
		"high_temp": 1.0, "high_to": "water", "high_prob": 0.02, "spawn_prob": 0.1 },
	{ "name": "scrap", "label": "金属くず", "behavior": "powder", "style": "metal", "conductive": true,
		"color_a": Color(0.45, 0.47, 0.52), "color_b": Color(0.58, 0.60, 0.66),
		"density": 7.0, "dispersion": 0.2, "move_prob": 0.9, "conductivity": 0.9, "capacity": 1.5, "spawn_prob": 0.1 },
]

static var _defs: Array[Dictionary] = []
static var _ids: Dictionary = {}


## 省略値を補完した定義一覧(インデックス = 物質 ID)
static func all() -> Array[Dictionary]:
	if _defs.is_empty():
		for i in DEFINITIONS.size():
			var d: Dictionary = DEFAULTS.duplicate()
			d.merge(DEFINITIONS[i], true)
			d["id"] = i
			_defs.append(d)
			_ids[d["name"]] = i
		assert(_defs.size() <= MAX_MATERIALS)
	return _defs


static func id_of(material_name: String) -> int:
	all()
	return _ids.get(material_name, -1)


static func palette() -> Array[Dictionary]:
	return all().filter(func(d: Dictionary) -> bool: return d["palette"])


## GPU 用に float 配列へ詰める(sand_sim.glsl の F_* と並びを合わせる)
static func pack_gpu() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for d in all():
		var ca: Color = d["color_a"]
		var cb: Color = d["color_b"]
		var em: Color = d["emission"]
		out.append_array([ca.r, ca.g, ca.b, d["opacity"]])                                   # F_COL_A
		out.append_array([cb.r, cb.g, cb.b, 0.0])                                            # F_COL_B
		out.append_array([em.r, em.g, em.b, 1.0 if d["edible"] else 0.0])                    # F_EMIT (w: エサ)
		out.append_array([d["density"], BEHAVIORS[d["behavior"]], d["dispersion"], d["move_prob"]])  # F_PHYS
		out.append_array([d["conductivity"], d["capacity"], d["spawn_temp"], d["self_heat"]])        # F_HEAT
		# F_HI.w:傷のつきやすさ(丈夫さ×10 ×64 + かけらの物質ID)。0 なら傷つかない
		var tough := 0.0
		if d["toughness"] > 0.0:
			tough = roundf(d["toughness"] * 10.0) * 64.0 + _ref(d["break_to"])
		out.append_array([d["high_temp"], _ref(d["high_to"]), d["high_prob"], tough])                 # F_HI
		out.append_array([d["low_temp"], _ref(d["low_to"]), d["low_prob"], 1.0 if d["extinguishes"] else 0.0])  # F_LO
		out.append_array([d["ignite_temp"], d["burn_prob"], maxf(_ref(d["burn_residue"]), 0.0), d["residue_prob"]])  # F_BURN
		out.append_array([d["life_min"], d["life_max"], maxf(_ref(d["life_to"]), 0.0), d["life_to_prob"]])         # F_LIFE
		out.append_array([d["spawn_prob"], STYLES[d["style"]], maxf(_ref(d["flame"]), 0.0), 1.0 if d["indestructible"] else 0.0])  # F_MISC
		out.append_array([1.0 if d["conductive"] else 0.0, 1.0 if d["charger"] else 0.0, d["shatter_temp"], 1.0 if d["blast_resist"] else 0.0])  # F_EXTRA
	# 生き物のパレット(sand_sim.glsl の PAL_BASE = MAX_MATERIALS * STRIDE 個目から)
	out.resize(MAX_MATERIALS * STRIDE * 4)
	out.append_array(CreatureArt.palette_floats())
	return out


## 物質名 → ID(空文字は -1 = 変化なし)
static func _ref(material_name: String) -> float:
	if material_name == "":
		return -1.0
	var id := id_of(material_name)
	if id < 0:
		push_error("MaterialDB: 未定義の物質名 '%s'" % material_name)
	return float(id)
