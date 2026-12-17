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
## style(描画の質感): flat / bevel / liquid / metal / fire / lava / gas / glass / crystal / spark / plant
##   plant(水草)は描き方のほかに ふるまいも特別(sand_sim.glsl):水の中で上へ育つ・葉を出す・泡を出す・
##   水から出ると枯れて life_to の物質になる・いきものの体は通りぬける(体は水草の後ろに隠れる)
##   mesh(ふるい)も ふるまいが特別(sand_sim.glsl の filter_step):動かない固体だが、液体と気体だけを 1 セルずつ
##   あずかって(寿命の欄に物質ID、向きの欄に横の向き)反対側へ わたす。粉・エサ・砂・プランクトン・いきものは通さない

const MAX_MATERIALS := 64
## GPU 上の1物質あたりの vec4 の数(sand_sim.glsl の STRIDE と一致させる)
const STRIDE := 11

const BEHAVIORS := { "empty": 0, "static": 1, "powder": 2, "liquid": 3, "gas": 4, "heavy": 5 }
const STYLES := { "flat": 0, "bevel": 1, "liquid": 2, "metal": 3, "fire": 4, "lava": 5, "gas": 6, "glass": 7, "crystal": 8, "spark": 9, "sprite": 10, "plant": 11, "airstone": 12, "rock": 13, "plankton": 14, "daphnia": 15, "snow": 16, "mesh": 17 }
## pack_gpu の欄の番号(FallingSandSim.set_material_value で使う)
const F_LO := 6
const F_LIFE := 8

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
		"ignite_temp": 260.0, "burn_prob": 0.012, "burn_residue": "ash", "residue_prob": 0.3 },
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
	# 植物プランクトン:水の中をふわふわ ただよう 青緑の小さなつぶ(sand_sim.glsl の ST_PLANKTON)。くらげは食べない(動物プランクトンが食べる)。
	# 栄養塩と日ざしで となりの水に ふえる(1ステップの確率 = low_prob の欄。生態系 ecosystem.gd が書きかえる。低温の変化は -1000℃ で使わない)。
	# 寿命:水の中で 1ステップに life_min の確率で死ぬ(life_max は 0)。死がい・水から出た・煮えた → マリンスノー
	{ "name": "plankton", "label": "植物プランクトン", "palette": true, "behavior": "powder", "style": "plankton",
		"color_a": Color(0.45, 1.0, 0.8), "color_b": Color(0.75, 1.0, 0.55),
		"emission": Color(0.15, 0.45, 0.35),
		"density": 1.0, "dispersion": 0.3, "move_prob": 0.03, "conductivity": 0.2, "capacity": 1.0,
		"high_temp": 42.0, "high_to": "marine_snow", "high_prob": 0.01,
		"low_temp": -1000.0, "low_prob": 0.0,
		"ignite_temp": 200.0, "burn_prob": 0.05, "burn_residue": "ash", "residue_prob": 0.5,
		"life_min": 0.00012, "life_to": "marine_snow", "spawn_prob": 0.25 },
	# ミジンコ:プランクトンより大きく、ぴょんぴょん はねるように泳ぐ(ST_DAPHNIA)。くらげが食べる
	# 動物プランクトン(ミジンコなど):植物プランクトンを食べて ふえる(反応 daphnia + plankton)。くらげ・カニのエサ。
	# 寿命・死がいは 植物プランクトンと同じ(死ぬ確率 life_min は 生態系が 酸素不足の時に上げる)
	{ "name": "daphnia", "label": "動物プランクトン", "palette": true, "behavior": "powder", "style": "daphnia", "edible": true,
		"color_a": Color(1.0, 0.55, 0.35), "color_b": Color(1.0, 0.75, 0.45),
		"emission": Color(0.25, 0.1, 0.05),
		"density": 1.0, "dispersion": 0.3, "move_prob": 0.03, "conductivity": 0.2, "capacity": 1.0,
		"high_temp": 42.0, "high_to": "marine_snow", "high_prob": 0.01,
		"ignite_temp": 200.0, "burn_prob": 0.05, "burn_residue": "ash", "residue_prob": 0.5,
		"life_min": 0.00008, "life_to": "marine_snow", "spawn_prob": 0.35 },
	# 水っぽい体なので電気を通し、熱は水と同じくらい伝わる。爆発では壊れず熱だけ受ける
	{ "name": "body", "label": "いきもの", "palette": false, "style": "sprite", "blast_resist": true,
		"color_a": Color(1.0, 0.6, 0.85), "color_b": Color(1.0, 0.6, 0.85),
		"density": 1.0, "conductivity": 0.35, "capacity": 1.5 },
	# 固体が砕けたかけら(パレットには出さない)
	# 落ち葉:とても軽い粉。水に浮かび、風でよく飛ぶ。よく燃える(灰が残る)。
	# 水を吸うと「ぬれた落ち葉」になって沈み、やがて分解されて エサ(水の中)や 泥(底の砂の上)になる
	{ "name": "leaf", "label": "落ち葉", "palette": true, "behavior": "powder",
		"color_a": Color(0.86, 0.42, 0.14), "color_b": Color(0.95, 0.72, 0.22),
		"density": 0.45, "dispersion": 0.7, "move_prob": 0.4, "conductivity": 0.06, "capacity": 0.8,
		"ignite_temp": 210.0, "burn_prob": 0.3, "burn_residue": "ash", "residue_prob": 0.35, "spawn_prob": 0.1 },
	# ぬれた落ち葉:水より少し重いので ゆっくり沈む。燃えにくいが、100℃ を超えると乾いて落ち葉にもどる
	{ "name": "wet_leaf", "label": "ぬれた落ち葉", "behavior": "powder",
		"color_a": Color(0.42, 0.26, 0.11), "color_b": Color(0.55, 0.36, 0.14),
		"density": 1.15, "dispersion": 0.4, "move_prob": 0.25, "conductivity": 0.3, "capacity": 1.4,
		"high_temp": 100.0, "high_to": "leaf", "high_prob": 0.02, "spawn_prob": 0.1 },
	# 水草:水の中で上へ育つ(寿命の欄に くきの高さ、種の欄で その株の高さの上限と色が決まる)。ときどき横に葉を出し、
	# 先から酸素の泡を出す。日ざしがあると よく育つ。水から出ると枯れて落ち葉に、45℃ を超える水では しおれて ぬれた落ち葉になる。
	# いきものは通りぬけられ、くらげは中に隠れられる(サメに見つからない)
	{ "name": "plant", "label": "水草", "palette": true, "behavior": "static", "style": "plant",
		"color_a": Color(0.14, 0.50, 0.22), "color_b": Color(0.32, 0.70, 0.26),
		"conductivity": 0.3, "capacity": 1.5,
		"high_temp": 45.0, "high_to": "wet_leaf", "high_prob": 0.003,
		"ignite_temp": 260.0, "burn_prob": 0.05, "burn_residue": "ash", "residue_prob": 0.3,
		"life_to": "leaf", "spawn_prob": 0.3,
		# 低温の変化は使わない(-1000℃)。low_to の欄を「そばの水に湧く生き物」に使う(sand_sim.glsl の水草の所)
		"low_temp": -1000.0, "low_to": "plankton" },
	# 岩盤:落ちない石。崩れない(支えがなくても浮いたまま形をたもつ)ので、アーチ・ほら穴・張り出しが作れる。
	# 水そうの生成で使う(パレットにはない。消すツールでは消せる)。とても熱いと溶岩になる
	{ "name": "bedrock", "label": "岩盤", "style": "rock",
		"color_a": Color(0.36, 0.33, 0.33), "color_b": Color(0.47, 0.43, 0.40),
		"conductivity": 0.3, "capacity": 2.2,
		"high_temp": 1500.0, "high_to": "lava", "high_prob": 0.003 },
	# エアストーン:水の中で泡を出しつづける石。泡の柱は上向きの水流を起こす(KurageFarm が水流の場に足す)。
	# 泡は sand_sim.glsl の st == ST_AIRSTONE で出す
	{ "name": "air_stone", "label": "エアストーン", "style": "airstone",
		"color_a": Color(0.42, 0.50, 0.56), "color_b": Color(0.56, 0.64, 0.70),
		"conductivity": 0.3, "capacity": 2.0 },
	# 地熱の岩:いつも 90℃ 以上をたもつ赤く光る岩(火山の泉の熱のもと)。溶岩と ちがって冷えて固まらない
	{ "name": "hot_rock", "label": "地熱の岩", "style": "lava",
		"color_a": Color(0.42, 0.08, 0.03), "color_b": Color(0.85, 0.30, 0.06),
		"emission": Color(0.5, 0.12, 0.01),
		"conductivity": 0.5, "capacity": 2.0, "spawn_temp": 90.0, "self_heat": 90.0 },
	# 万年氷:冷たい ほら穴の氷。10℃ を超えると ゆっくり とける(ふつうの氷は 1℃ で とける)
	{ "name": "glacier_ice", "label": "万年氷", "style": "glass", "opacity": 0.85, "toughness": 0.8, "break_to": "ice_chips",
		"color_a": Color(0.55, 0.78, 0.98), "color_b": Color(0.72, 0.90, 1.00),
		"conductivity": 0.3, "capacity": 2.0, "spawn_temp": -10.0,
		"high_temp": 10.0, "high_to": "water", "high_prob": 0.002 },
	# 泥:ねばって あまり崩れない重い粉。熱で乾くと砂になる
	{ "name": "mud", "label": "泥", "palette": true, "behavior": "powder",
		"color_a": Color(0.30, 0.22, 0.14), "color_b": Color(0.40, 0.30, 0.18),
		"density": 1.8, "dispersion": 0.25, "move_prob": 0.35, "conductivity": 0.35, "capacity": 1.6,
		"high_temp": 150.0, "high_to": "sand", "high_prob": 0.01, "spawn_prob": 0.12 },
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
	# マリンスノー:生きものから出る 有機物の小さなつぶ。青白く ほのかに光り、水の中を ゆれながら ゆっくり沈む(ST_SNOW。水流に運ばれる)。
	# 水にふれていると 微生物に分解されて 水にもどり、そのぶん 水の栄養塩がふえる(1ステップの確率 = low_prob の欄。生態系が書きかえる)
	{ "name": "marine_snow", "label": "マリンスノー", "behavior": "powder", "style": "snow",
		"color_a": Color(0.86, 0.93, 1.0), "color_b": Color(0.70, 0.84, 1.0),
		"emission": Color(0.16, 0.24, 0.38),
		"density": 1.0, "dispersion": 0.3, "move_prob": 0.02, "conductivity": 0.2, "capacity": 1.0,
		# low_to は 温度では 使わない(-1000℃)。「溶かす」時の行き先(そうじ役が 食べた よごれは 水にもどる。sand_sim.glsl)
		"low_temp": -1000.0, "low_to": "water", "low_prob": 0.0004,
		"ignite_temp": 200.0, "burn_prob": 0.05, "burn_residue": "ash", "residue_prob": 0.5, "spawn_prob": 0.2 },
	# かみなり発電(牧場):発電機と蓄電池の本体。電気を通す固体(避雷針の金属と つながる)。こわれると 金属くず
	{ "name": "generator", "label": "発電機", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 3.0, "break_to": "scrap",
		"color_a": Color(0.72, 0.42, 0.2), "color_b": Color(0.62, 0.34, 0.16),
		"conductivity": 0.9, "capacity": 1.5 },
	{ "name": "battery", "label": "蓄電池", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 3.0, "break_to": "scrap",
		"color_a": Color(0.22, 0.42, 0.34), "color_b": Color(0.18, 0.36, 0.3),
		"conductivity": 0.9, "capacity": 1.5 },
	{ "name": "heater", "label": "ヒーター", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 3.0, "break_to": "scrap",
		"color_a": Color(0.42, 0.26, 0.24), "color_b": Color(0.36, 0.22, 0.2),
		"conductivity": 0.9, "capacity": 1.5 },
	{ "name": "solar", "label": "ソーラーパネル", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 2.0, "break_to": "scrap",
		"color_a": Color(0.16, 0.24, 0.48), "color_b": Color(0.12, 0.19, 0.4),
		"conductivity": 0.9, "capacity": 1.5 },
	{ "name": "air_pump", "label": "エアポンプ", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 3.0, "break_to": "scrap",
		"color_a": Color(0.3, 0.5, 0.55), "color_b": Color(0.25, 0.42, 0.47),
		"conductivity": 0.9, "capacity": 1.5 },
	{ "name": "flow_pump", "label": "水流ポンプ", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 3.0, "break_to": "scrap",
		"color_a": Color(0.46, 0.5, 0.56), "color_b": Color(0.38, 0.42, 0.48),
		"conductivity": 0.9, "capacity": 1.5 },
	{ "name": "feeder", "label": "自動エサやり器", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 3.0, "break_to": "scrap",
		"color_a": Color(0.62, 0.5, 0.3), "color_b": Color(0.54, 0.43, 0.25) },
	# おもちゃ(scripts/farm/toys.gd)。おもちゃの体は くらげと同じ「いきもの」のドット(body)で 格子に書く。ここは パレットの 名前と色だけ
	{ "name": "toy_ball", "label": "ボール", "behavior": "static",
		"color_a": Color(1.0, 0.5, 0.65), "color_b": Color(0.4, 0.8, 1.0) },
	{ "name": "toy_tunnel", "label": "トンネル", "behavior": "static",
		"color_a": Color(1.0, 0.85, 0.35), "color_b": Color(0.55, 0.75, 0.9) },
	{ "name": "relay", "label": "中継地点", "style": "metal", "conductive": true, "blast_resist": true,
		"toughness": 3.0, "break_to": "scrap",
		"color_a": Color(0.62, 0.66, 0.72), "color_b": Color(0.52, 0.56, 0.62) },
	# 火の粉:山火事で 風に のって ふってくる、燃えている小さな かけら。軽い粉で ゆっくり落ちながら 熱を保ち(self_heat)、
	# ふれた 木・落ち葉・乾いた水草に 燃えうつる(とても熱いので 1 つぶでも 木に火がつく)。数秒で 灰になる。水に ふれると じゅっと消えて 灰になる。
	# 熱容量を 1 より小さくすると 熱の計算が ふきとぶ(伝わりやすさ × 0.25 × 4 / 熱容量 が 1 をこえると不安定)
	{ "name": "ember", "label": "火の粉", "behavior": "powder", "style": "fire",
		"color_a": Color(1.0, 0.55, 0.15), "color_b": Color(1.0, 0.75, 0.3),
		"emission": Color(1.6, 0.6, 0.12),
		"density": 0.35, "dispersion": 0.9, "move_prob": 0.3, "conductivity": 0.7, "capacity": 1.0,
		"spawn_temp": 1000.0, "self_heat": 1000.0,
		"life_min": 150.0, "life_max": 255.0, "life_to": "ash", "life_to_prob": 1.0,
		"spawn_prob": 0.3 },
	# ふるい(フィルター):金属の あみ。液体と気体だけが 1 セルずつ 通りぬけ、粉・エサ・砂・プランクトン・いきものは 止まる。
	# 寿命の欄は あずかっている物質に使うので、傷はつかない(toughness 0)。セーブの物質IDが ずれないよう、物質は 末尾に足す
	{ "name": "mesh", "label": "ふるい", "palette": true, "style": "mesh",
		"color_a": Color(0.62, 0.66, 0.70), "color_b": Color(0.52, 0.56, 0.60),
		"conductivity": 0.5, "capacity": 1.5 },
	# そうじ役(scripts/creatures/cleaners.gd)。体は いきものの ドット(body)で 格子に書く。ここは パレットの 名前と色だけ
	{ "name": "shrimp", "label": "エビ", "behavior": "static",
		"color_a": Color(0.92, 0.38, 0.26), "color_b": Color(0.7, 0.24, 0.16) },
	{ "name": "clam", "label": "貝", "behavior": "static",
		"color_a": Color(0.5, 0.58, 0.72), "color_b": Color(0.98, 0.9, 0.7) },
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
	# 落ち葉は水を吸うと ぬれて沈む(水も少し減る)。ぬれた落ち葉は水の中で分解されて エサに、
	# 底の砂・泥・石の上では 泥になる
	{ "a": "leaf", "b": ["water", "brine", "dilute_alcohol"], "a_to": "wet_leaf", "b_to": "empty", "b_chance": 0.15, "prob": 0.004 },
	{ "a": "wet_leaf", "b": "water", "a_to": "food", "prob": 0.0012 },
	# 生態系:動物プランクトンが 植物プランクトンを食べて ふえる。食べ残しのエサは 水の中で くずれて マリンスノーになる
	{ "a": "daphnia", "b": "plankton", "b_to": "daphnia", "prob": 0.06 },
	{ "a": "food", "b": "water", "a_to": "marine_snow", "prob": 0.00015 },
	{ "a": "wet_leaf", "b": ["sand", "mud", "stone"], "a_to": "mud", "prob": 0.003 },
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


## 物質ID → 上に物が乗れるか(床になるか)。固体・粉体で、いきものの体・水草・泳ぐつぶ・エサ は床にしない
## (爆弾・カニ・サメの着地をセル単位で調べるのに使う。FallingSandSim.request_floor)
static func floor_lut() -> PackedByteArray:
	if _floor_lut.is_empty():
		_floor_lut.resize(256)
		for d in all():
			var b: String = d["behavior"]
			var st: String = d["style"]
			# マリンスノーも 床にしない(ふわふわの よごれ。カニ・エビは もぐって、エビは そこで 食べる)
			var ok: bool = (b == "static" or b == "powder" or b == "heavy") and d["name"] != "body" \
					and st != "plant" and st != "plankton" and st != "daphnia" and st != "snow" and not d["edible"]
			_floor_lut[d["id"]] = 1 if ok else 0
	return _floor_lut


static var _floor_lut: PackedByteArray = PackedByteArray()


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
