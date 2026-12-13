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
	"intoxicant": 0.0,        # いきものを酔わせる強さ(体に触れている間、酔いが回る。アルコール)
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
	# アルコール:水より軽くて よく流れる。水と混ざると うすいアルコールになり、水の中に広がっていく。
	# 78℃で蒸発し、火がつくと青い炎で一気に燃える(燃えると水蒸気が残る)。いきものが触れると酔っぱらう
	{ "name": "alcohol", "label": "アルコール", "palette": true, "behavior": "liquid", "style": "liquid",
		"color_a": Color(0.58, 0.76, 1.00), "color_b": Color(0.68, 0.84, 1.00),
		"density": 0.79, "dispersion": 1.0, "move_prob": 0.9, "conductivity": 0.2, "capacity": 1.2,
		"high_temp": 78.0, "high_to": "alcohol_vapor", "high_prob": 0.04,
		"ignite_temp": 300.0, "burn_prob": 0.06, "burn_residue": "steam", "residue_prob": 0.15, "flame": "blue_fire",
		"intoxicant": 1.0, "spawn_prob": 0.15 },
	# うすいアルコール(水割り):水とほぼ同じだが、少し酔わせる。まわりの水と入れかわって広がる。
	# 火がつくと ときどき青い炎を出し、燃えたあとは水が残る。いきものが飲むと(体に触れると)水にもどる
	{ "name": "dilute_alcohol", "label": "うすいアルコール", "behavior": "liquid", "style": "liquid", "conductive": true,
		"color_a": Color(0.32, 0.50, 0.92), "color_b": Color(0.36, 0.58, 0.96),
		"density": 1.0, "dispersion": 1.0, "move_prob": 0.82, "conductivity": 0.4, "capacity": 1.4,
		"high_temp": 85.0, "high_to": "alcohol_vapor", "high_prob": 0.03,
		"low_temp": -15.0, "low_to": "ice", "low_prob": 0.01,
		"ignite_temp": 420.0, "burn_prob": 0.04, "burn_residue": "water", "residue_prob": 0.7, "flame": "blue_fire",
		"intoxicant": 0.45, "spawn_prob": 0.15 },
	# アルコールの蒸気:火がつくと ぼっと燃え広がる。冷えると液にもどる。吸いこむと少し酔う
	{ "name": "alcohol_vapor", "label": "アルコールの蒸気", "behavior": "gas", "style": "gas", "opacity": 0.28,
		"color_a": Color(0.80, 0.86, 1.00), "color_b": Color(0.90, 0.94, 1.00),
		"density": -0.5, "dispersion": 0.7, "move_prob": 0.5, "conductivity": 0.1,
		"spawn_temp": 80.0, "low_temp": 45.0, "low_to": "alcohol", "low_prob": 0.004,
		"ignite_temp": 250.0, "burn_prob": 0.9, "burn_residue": "steam", "residue_prob": 0.1, "flame": "blue_fire",
		"life_min": 150.0, "life_max": 255.0, "intoxicant": 0.3, "spawn_prob": 0.2 },
	# 青い炎(アルコールの炎):ふつうの火より短く、すすを出さない
	{ "name": "blue_fire", "label": "青い炎", "behavior": "gas", "style": "fire",
		"color_a": Color(0.3, 0.55, 1.0), "color_b": Color(0.55, 0.75, 1.0),
		"emission": Color(0.3, 0.55, 1.5),
		"density": -0.3, "dispersion": 0.5, "move_prob": 0.65, "conductivity": 0.6,
		"spawn_temp": 800.0, "self_heat": 800.0,
		"life_min": 16.0, "life_max": 40.0, "spawn_prob": 0.3 },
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
	# 酸:触れた物を溶かす(REACTIONS)。溶かすたびに少しずつ減る。水に入れると薄まって熱くなる
	{ "name": "acid", "label": "酸", "palette": true, "behavior": "liquid", "style": "liquid", "conductive": true,
		"color_a": Color(0.45, 0.85, 0.12), "color_b": Color(0.62, 0.95, 0.20),
		"emission": Color(0.06, 0.16, 0.0),
		"density": 1.2, "dispersion": 0.9, "move_prob": 0.8, "conductivity": 0.4, "capacity": 1.5,
		"high_temp": 120.0, "high_to": "acid_fume", "high_prob": 0.05, "spawn_prob": 0.15 },
	{ "name": "acid_fume", "label": "酸の煙", "behavior": "gas", "style": "gas", "opacity": 0.5,
		"color_a": Color(0.55, 0.75, 0.30), "color_b": Color(0.70, 0.85, 0.45),
		"density": -0.5, "dispersion": 0.7, "move_prob": 0.5, "conductivity": 0.1,
		"life_min": 40.0, "life_max": 120.0, "spawn_prob": 0.2 },
	# 塩:水に溶けて塩水になる。氷に触れると溶かして冷える
	{ "name": "salt", "label": "塩", "palette": true, "behavior": "powder",
		"color_a": Color(0.95, 0.95, 0.97), "color_b": Color(0.84, 0.86, 0.90),
		"density": 1.3, "dispersion": 0.8, "move_prob": 0.65, "conductivity": 0.25, "spawn_prob": 0.12 },
	# 塩水:水より重く、-12℃ まで凍らない。煮詰めると塩が残る
	{ "name": "brine", "label": "塩水", "behavior": "liquid", "style": "liquid", "conductive": true,
		"color_a": Color(0.22, 0.52, 0.80), "color_b": Color(0.28, 0.60, 0.86),
		"density": 1.1, "dispersion": 1.0, "move_prob": 0.8, "conductivity": 0.45, "capacity": 1.5,
		"high_temp": 103.0, "high_to": "salt", "high_prob": 0.04,
		"low_temp": -12.0, "low_to": "ice", "low_prob": 0.01,
		"extinguishes": true, "spawn_prob": 0.15 },
]

## 接触反応:a と b が隣り合うと、1 ステップあたり prob の確率で反応する。
##   a_to / b_to … 反応後の物質("" なら変わらない、"empty" なら消える)
##   a_chance / b_chance … 反応したとき、実際に a_to / b_to に変わる確率(省略は 1。小さくすると長もちする)
##   heat … 反応したとき両方のセルの温度に足す(負なら冷える)
##   b に配列を書くと、その全部と反応する
## 隣のセルとは 1 ステップに 1 組だけペアになるので、隣接する 1 組あたりの実際の速さは prob の 1/4 ほど
const REACTION_DEFAULTS := { "a_to": "", "b_to": "", "a_chance": 1.0, "b_chance": 1.0, "prob": 0.1, "heat": 0.0 }

const REACTIONS: Array[Dictionary] = [
	# 酸は物を溶かして煙にする。溶かすたびに 1/3 ほどの確率で酸も減る
	{ "a": "acid", "b": ["wood", "wood_chips", "food", "ash"], "a_to": "empty", "a_chance": 0.3,
		"b_to": "acid_fume", "prob": 0.25, "heat": 15.0 },
	{ "a": "acid", "b": ["stone", "sand", "salt"], "a_to": "empty", "a_chance": 0.35,
		"b_to": "acid_fume", "prob": 0.07, "heat": 10.0 },
	{ "a": "acid", "b": ["metal", "scrap"], "a_to": "empty", "a_chance": 0.4,
		"b_to": "acid_fume", "prob": 0.03, "heat": 25.0 },
	{ "a": "acid", "b": ["glass", "glass_shards"], "a_to": "empty", "a_chance": 0.5,
		"b_to": "acid_fume", "prob": 0.015, "heat": 5.0 },
	{ "a": "acid", "b": ["ice", "ice_chips"], "b_to": "water", "prob": 0.1 },
	# 水で薄まると水になり、熱が出る
	{ "a": "acid", "b": ["water", "brine"], "a_to": "water", "prob": 0.03, "heat": 20.0 },
	# 塩は水に溶ける
	{ "a": "salt", "b": "water", "a_to": "empty", "b_to": "brine", "prob": 0.15 },
	# 塩は氷を溶かし、まわりを冷やす(冬の道にまく塩)
	{ "a": "salt", "b": ["ice", "ice_chips"], "a_to": "brine", "b_to": "water", "prob": 0.08, "heat": -12.0 },
	{ "a": "brine", "b": ["ice", "ice_chips"], "b_to": "water", "prob": 0.02, "heat": -4.0 },
	# アルコールは水と混ざる(本物は どんな割合でも混ざる)。混ざると うすいアルコールになり、
	# うすいアルコールは まわりの水と入れかわって、水の中に だんだん広がる
	{ "a": "alcohol", "b": "water", "a_to": "dilute_alcohol", "b_to": "dilute_alcohol", "prob": 0.006 },
	{ "a": "dilute_alcohol", "b": "water", "a_to": "water", "b_to": "dilute_alcohol", "prob": 0.02 },
	# いきもの(くらげ・サメ)が うすいアルコールを飲む:触れていると少しずつ水にもどる
	{ "a": "dilute_alcohol", "b": "body", "a_to": "water", "prob": 0.004 },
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
		out.append_array([cb.r, cb.g, cb.b, d["intoxicant"]])                                # F_COL_B (w: 酔わせる強さ)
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
	# 生き物のパレット(sand_sim.glsl の PAL_BASE = MAX_MATERIALS * STRIDE 個目から 64 色)
	out.resize(MAX_MATERIALS * STRIDE * 4)
	var pal := CreatureArt.palette_floats()
	pal.resize(64 * 4)
	out.append_array(pal)
	# 接触反応の表(sand_sim.glsl の REACT_BASE から MAX_MATERIALS × MAX_MATERIALS 個)
	out.append_array(reaction_table())
	return out


## [自分 * MAX_MATERIALS + 相手] = (自分の変化先, 相手の変化先, 確率, 熱)。
## 変化先は「物質ID + 変わらない確率」(-1 = 変わらない)。確率 0 なら反応しない。
## 自分と相手を入れかえた側にも同じ確率で書くので、2つのセルが同じ乱数で同じ判断をする
static func reaction_table() -> PackedFloat32Array:
	var n := MAX_MATERIALS
	var t := PackedFloat32Array()
	t.resize(n * n * 4)
	for r in REACTIONS:
		var d: Dictionary = REACTION_DEFAULTS.duplicate()
		d.merge(r, true)
		var a := id_of(d["a"])
		if a < 0:
			push_error("MaterialDB: 反応の物質名 '%s' が未定義" % d["a"])
			continue
		var a_to := _to_code(d["a_to"], d["a_chance"])
		var b_to := _to_code(d["b_to"], d["b_chance"])
		var bs: Array = d["b"] if d["b"] is Array else [d["b"]]
		for bn in bs:
			var b := id_of(bn)
			if b < 0:
				push_error("MaterialDB: 反応の物質名 '%s' が未定義" % bn)
				continue
			if a == b:
				push_error("MaterialDB: 同じ物質どうしの反応は書けない('%s')" % bn)
				continue
			var i := (a * n + b) * 4
			var j := (b * n + a) * 4
			if t[i + 2] > 0.0:
				push_error("MaterialDB: '%s' と '%s' の反応が2つある" % [d["a"], bn])
			t[i] = a_to; t[i + 1] = b_to; t[i + 2] = d["prob"]; t[i + 3] = d["heat"]
			t[j] = b_to; t[j + 1] = a_to; t[j + 2] = d["prob"]; t[j + 3] = d["heat"]
	return t


## 変化先の符号化:物質ID + 変わらない確率(0..0.99)。"" なら -1(変わらない)
static func _to_code(material_name: String, chance: float) -> float:
	if material_name == "":
		return -1.0
	return _ref(material_name) + clampf(1.0 - chance, 0.0, 0.99)


## 物質名 → ID(空文字は -1 = 変化なし)
static func _ref(material_name: String) -> float:
	if material_name == "":
		return -1.0
	var id := id_of(material_name)
	if id < 0:
		push_error("MaterialDB: 未定義の物質名 '%s'" % material_name)
	return float(id)
