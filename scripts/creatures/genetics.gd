extends RefCounted
## 遺伝形質の定義と、その効き方(一元管理)。
## くらげは どの形質も 遺伝子を2つ(父から / 母から)持つ(Creature.genes)。値は 1.0 が ふつう。
## 遺伝子型(2つの値)から 表現型(Creature.express が決める 実際の能力)を作り、さらに 年齢・環境で ゆれる。
## どの形質にも 良い面と 悪い面がある(すべて高い子が いちばん強い、には ならない)。数値は ここの定数で調整できる。

## 量で表す形質:[キー] = 名前・短い名前・はじめの ばらつき(標準偏差)・はんい・顕性(dom)
##   dom > 0:大きいほうが 強く出る / dom < 0:小さいほうが 強く出る / 0:2つの まん中
##   (tough は 前から ある「たくましさ」= 耐久力)
const TRAITS := {
	"swim": { "name": "遊泳能力", "short": "泳ぐ", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": 0.0,
		"good": "速く泳ぐ・流れに強い", "bad": "おなかが減りやすい" },
	"appetite": { "name": "食欲", "short": "食欲", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": 0.3,
		"good": "よく食べて 早く育つ", "bad": "おなかが減りやすい(エサ不足に弱い)" },
	"growth": { "name": "成長速度", "short": "成長", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": 0.0,
		"good": "早く おとなになる", "bad": "寿命が短い" },
	"lifespan": { "name": "寿命", "short": "寿命", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": -0.3,
		"good": "長生き", "bad": "恋に時間がかかる" },
	"fertility": { "name": "繁殖力", "short": "繁殖", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": 0.0,
		"good": "子どもが できやすい・ふたごも", "bad": "子育てで やせる・寿命が少し短い" },
	"heat": { "name": "暑さ耐性", "short": "暑さ", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": 0.3,
		"good": "あつい水に強い", "bad": "つめたい水に少し弱い・おなかが減る" },
	"cold": { "name": "寒さ耐性", "short": "寒さ", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": 0.3,
		"good": "つめたい水に強い", "bad": "あつい水に少し弱い・おなかが減る" },
	"starve": { "name": "空腹耐性", "short": "空腹", "sd": 0.12, "lo": 0.6, "hi": 1.6, "dom": 0.0,
		"good": "エサが なくても 長くもつ", "bad": "体が重くて 泳ぎ・成長が おそい" },
	"tough": { "name": "耐久力", "short": "耐久", "sd": 0.18, "lo": 0.7, "hi": 1.45, "dom": 0.0,
		"good": "ダメージに強い", "bad": "おなかが減る・少し おそい" },
}
## 表示の順
const ORDER := ["swim", "appetite", "growth", "lifespan", "fertility", "heat", "cold", "starve", "tough"]

# ---- 顕性 ----
## 子ごとに、形質ごとに この確率で「片方の親の遺伝子が 強く出る」(2つのうち 1 から遠いほうが 出る)
const STRONG_P := 0.2

# ---- 突然変異(遺伝子が 子に渡るときに)----
const MUT_RATE := 0.05          ## 1つの遺伝子が変わる確率
const MUT_SMALL_SD := 0.07      ## 小さな ずれ(上にも下にも)
const MUT_BIG_P := 0.25         ## 変わった時に 大きく変わる確率
const MUT_BIG_SD := 0.28
const MUT_FLIP_P := 0.1         ## 変わった時に 反対がわへ ひっくり返る確率(1.3 → 0.7 など)

# ---- 効き方(1.0 からの ずれ × 係数)----
const SWIM_SPEED := 0.8         ## 泳ぐ力 ×遊泳^0.8
const SWIM_FLOW := 0.4          ## 水流に流されにくさ(流れとの つながり ×(1 - (遊泳-1)×0.4))
const SWIM_HUNGER := 0.5        ## 遊泳が高いと おなかが減る
const APPETITE_GAIN := 1.0      ## 1 セル食べて ふえる おなか ×食欲
const APPETITE_HUNGER := 1.0    ## おなかの減り ×食欲
const APPETITE_GROW := 0.5      ## 育つ速さ ×食欲^0.5
const APPETITE_SEEK := 0.25     ## 食欲が高いと 早めに エサを探す(探しはじめる おなかの高さ +0.25×(食欲-1))
const GROWTH_LIFE := 0.45       ## 成長が速いと 寿命が短い
const LIFE_BASE := 18.0 * 60.0  ## 寿命の基準(秒 = 18 日)
const LIFE_SPREAD := 0.15       ## 寿命の 個体ごとの ゆらぎ(遺伝しない)
const LIFE_BREED := 0.6         ## 寿命が長いと 恋(精子を出すまで)が おそい ×寿命^0.6
const OLD_DEATH := 0.012        ## 寿命を こえた後、1 秒ごとに おほしさまになる確率(さらに 1 日ごとに ふえる)
const FERT_BREED := 1.0         ## 繁殖力が高いと 精子を出すまでが はやい ÷繁殖^1
const FERT_CATCH := 1.0         ## 受精しやすさ ×繁殖
const FERT_TWIN := 0.7          ## ふたごの確率 (繁殖-1)×0.7(0〜0.45)
const FERT_COST := 1.0          ## 精子・子育てで減る おなか ×繁殖
const FERT_LIFE := 0.25         ## 繁殖力が高いと 寿命が少し短い
const COMFORT_HI := 29.0        ## ふつうの子が 平気な水温の上(℃)
const COMFORT_LO := 10.0        ## ふつうの子が 平気な水温の下(℃)
const HEAT_SHIFT := 18.0        ## 暑さ耐性 1 あたり 上が のびる(℃)
const COLD_SHIFT := 18.0        ## 寒さ耐性 1 あたり 下が のびる(℃)
const CROSS_SHIFT := 7.0        ## 暑さに強いと 下も 上がる / 寒さに強いと 上も 下がる(℃)
const HEAT_HURT := 0.6          ## 平気な はんいの外 1℃ あたり 1 秒の 元気の減り
const TEMP_HUNGER := 0.25       ## 耐性が高い(1 より上)と おなかが減る
const STARVE_HURT := 1.0        ## おなか 0 の時の 元気の減り ÷空腹耐性^1
const STARVE_SLOW := 0.6        ## おなかが少ない(30% 未満)時の 減りの おそさ ÷空腹耐性^0.6
const STARVE_SWIM := 0.35       ## 空腹耐性が高いと 泳ぎが おそい
const STARVE_GROW := 0.5        ## 空腹耐性が高いと 育つのが おそい
const TOUGH_HUNGER := 0.4       ## 耐久力が高いと おなかが減る
const TOUGH_SWIM := 0.2         ## 耐久力が高いと 少し おそい
const CURRENT_STRESS := 24.0    ## これより速い水流の中では つかれる(セル/秒)
const CURRENT_HUNGER := 0.5     ## 速い流れで ふえる おなかの減り(遊泳で へる)

## 見た目:この値を こえると 見た目にも 出る
const LOOK_HI := 1.25


static func random_allele(locus: String, rng: RandomNumberGenerator) -> float:
	var d: Dictionary = TRAITS[locus]
	return clampf(rng.randfn(1.0, d["sd"]), d["lo"], d["hi"])


## 遺伝子を1つ 子に渡す。変われば [新しい値, "どう変わったか"]、変わらなければ [そのまま, ""]
static func pass_allele(locus: String, a: float, rng: RandomNumberGenerator) -> Array:
	if rng.randf() >= MUT_RATE:
		return [a, ""]
	var d: Dictionary = TRAITS[locus]
	var r := rng.randf()
	var v: float
	var kind: String
	if r < MUT_FLIP_P:
		v = 2.0 - a
		kind = "反転"
	elif r < MUT_FLIP_P + MUT_BIG_P:
		v = a + rng.randfn(0.0, MUT_BIG_SD)
		kind = "大"
	else:
		v = a + rng.randfn(0.0, MUT_SMALL_SD)
		kind = "小"
	return [clampf(v, d["lo"], d["hi"]), kind]


## 2つの遺伝子から 出る値。strong なら 1 から遠いほうが そのまま出る
static func express_value(locus: String, pair: Array, strong: bool) -> float:
	var a := float(pair[0])
	var b := float(pair[1])
	if strong:
		return a if absf(a - 1.0) >= absf(b - 1.0) else b
	var dom: float = TRAITS[locus]["dom"]
	var mid := (a + b) / 2.0
	if dom > 0.0:
		return lerpf(mid, maxf(a, b), dom)
	if dom < 0.0:
		return lerpf(mid, minf(a, b), -dom)
	return mid


## この子の この形質で「強く出る」か(look_seed から決まる。遺伝しない)
static func is_strong(look_seed: int, locus: String) -> bool:
	return absi(hash(str(look_seed) + locus)) % 1000 < int(STRONG_P * 1000.0)


## 能力の ひとこと(表現型 v の高さ)
static func grade(v: float) -> String:
	if v >= 1.3:
		return "とても高い"
	if v >= 1.12:
		return "高い"
	if v > 0.88:
		return "ふつう"
	if v > 0.7:
		return "低い"
	return "とても低い"
