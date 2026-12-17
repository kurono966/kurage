class_name Creature
extends RefCounted
## 生き物1匹(いまは くらげちゃん だけ)。
## 体はシミュレーションの格子に書き込まれ、GPU が数えた「体のまわりの様子」(probe)を受け取って動く。
##   物理:重力、浮力(まわりの液体の量と密度)、水と空気の抵抗、固体・粉との接触、
##         上に積もった粉の重さ、風、吸い込み、爆発、マウスでつかんで投げる
##   体調:体温(まわりから熱が伝わる)、電気、乾き、元気
##   行動:水の中では傘をすぼめて泳ぎ、陸では水へ向かって跳ね、熱いものから逃げ、埋まるともがく
##   一生:おなかが空くとエサを探して食べる。赤ちゃんは食べて育つ。
##         繁殖は本物のくらげ(ミズクラゲなど)を参考にした雄と雌のしくみ:元気でおなかいっぱいの おとなの雄は水の中に精子を出し、
##         精子は水にただよって広がる。近くにいる おとなの雌がそれを受け取ると受精して、しばらく卵を抱いたあと赤ちゃんを放す。
##         気絶したまま熱い・冷たい・乾く・しびれる・おなかが空いている状態が続くと、おほしさまになる(死ぬ)
##   個体差:名前・大きさ・色・性格・たくましさが1匹ずつ違う。どれも遺伝子で決まる。
##   遺伝:遺伝子は性質ごとに2つずつ(父から1つ・母から1つ)。赤ちゃんは両親それぞれの2つのうち1つずつを受け継ぐ(メンデルの法則)。
##         大きさ・色・たくましさは2つの まん中が出て、性格は「強い」ほうが出る(弱いほうは隠れていて、孫の代で出ることもある)。
##         ごくまれに遺伝子が少し変わる(突然変異)

enum State { SWIM, LAND, FLEE, BURIED, SHOCKED, FROZEN, FAINT, GRABBED }
## 性格
enum Trait { CALM, LIVELY, GLUTTON, TIMID, SOCIAL }
enum Sex { MALE, FEMALE }
const SEX_MARKS := ["♂", "♀"]
## 性格の遺伝子の強さ(2つ違う遺伝子を持つと、強いほうの性格が出る。同じ強さなら母から来たほうが出る)
const TRAIT_DOMINANCE := [3, 2, 2, 0, 1]
## 遺伝子:性質ごとに [父から, 母から] の2つ
const GENE_LOCI := ["size", "hue", "sat", "trait", "tough", "bell", "pattern", "tent", "horn", "wing", "power",
		"swim", "appetite", "growth", "lifespan", "fertility", "heat", "cold", "starve"]
## 力の遺伝子(めずらしい):0 なし / 1 電気 / 2 炎。片方でも持っていれば出る(電気と炎を 1 つずつなら 母から来たほう)
const POWER_NAMES := ["なし", "電気", "炎"]
const POWER_SHORT := ["", "でんき", "ほのお"]
## 電気クラゲ:近くの蓄電池に ⚡ を ためる(1 秒あたり。赤ちゃんは 少し)。届く距離(セル)
const ELEC_CHARGE := 0.5
const ELEC_RANGE := 40.0
## 炎クラゲ:水の中では まわりを ほんのり温める(この温度まで)。水の外では 火を ふく(間の秒)
const FIRE_WARM_TO := 27.0
const FIRE_BREATH := 2.2
## 電気・炎の子の 反撃の強さの おまけ(倍)・おなかの減り(倍)
const POWER_FIGHT := 1.25
const POWER_HUNGER := 1.15
## 量で表す形質の定義と効き方(genetics.gd。tough もここ)
const Genetics := preload("res://scripts/creatures/genetics.gd")
## テスト用:0 でなければ 乱数を この値から決まった順に作る(同じ結果を くりかえせる)
static var test_seed: int = 0
static var _seed_n: int = 0
## 見た目の遺伝子の強さ(大きいほうが出る。同じなら母から来たほう)
const BELL_DOMINANCE := [2, 1, 1, 1]      # まる が強い。ほかの形は両方そろうと出る
const PATTERN_DOMINANCE := [0, 2, 1, 1]   # 模様なし は弱い
const RARE_ALLELE := 0.03                 # はじめの くらげ が 角・羽の遺伝子を持つ確率(1つあたり)
const MUTATION_RATE := 0.04       # 1つの遺伝子が子に渡るときに変わる確率
## 触手の長さの遺伝子:長さは両親から1つずつ もらった2つの平均(足し算の遺伝)。
## 長い遺伝子どうしを集めれば親より長い子が生まれ、ときどきの突然変異で少しずつ記録がのびる。
## 長くなるほど のびる変異が小さくなる(TENT_MAX に近づくほど むずかしい)
const TENT_MIN := 0.5
const TENT_MAX := 3.0
## 触手ではたく(サメへの反撃):ふりかぶって → 打ちつけて → もどす
const WHIP_TIME := 0.6
const WHIP_HIT_PHASE := 0.45      # 打ちつける瞬間(アニメの進み 0〜1)
const WHIP_COOLDOWN := 1.1
## 立ち向かう強さの しきい(fight_power がこれ以上なら逃げずに はたく)
const FIGHT_POWER := 1.15
const TENT_MUTATION := 0.10       # 触手の遺伝子が子に渡るときに変わる確率(ほかの遺伝子より高め)
const SPAWN_TIME := 22.0          # 雄:元気でおなかいっぱいの状態がこれだけ続くと精子を出す
const BROOD_TIME := 16.0          # 雌:受精してから赤ちゃんを放すまで(卵を抱いている)
const TRAIT_NAMES := ["のんびり", "げんき", "くいしんぼう", "こわがり", "さみしがり"]
## ときどき つぶやく ひとこと(性格ごと)
const TRAIT_LINES := [["ふわぁ…", "のんびり〜"], ["わーい!", "それっ"], ["ごはん まだ?", "おなか へった〜"],
		["どきどき", "だいじょうぶ…?"], ["いっしょ♪", "まってー"]]
const SIZE_NAMES := ["小さめ", "ふつう", "大きめ"]
const SIZE_MIN := 1
const SIZE_MAX := 100


## 大きさ → 傘の幅(セル。小数のまま。絵は奇数に丸める)。1 で 11、50 で 15、100 で 23
static func size_width(s: float) -> float:
	return 15.0 + (s - 50.0) * (4.0 / 49.0 if s < 50.0 else 8.0 / 50.0)


## 大きさ → 傘の高さ(セル。小数のまま)。1 で 8、50 で 10、100 で 14
static func size_height(s: float) -> float:
	return 10.0 + (s - 50.0) * (1.0 / 24.5 if s < 50.0 else 0.08)


## 傘の幅(小数)。体の当たり・泳ぐ力・おなかの減り・強さは これで なめらかに変わる
func body_w() -> float:
	return size_width(size)


## 「ふつう(57)」
func size_name() -> String:
	return "%s(%d)" % [SIZE_NAMES[size_class], size]
const NICKNAMES := ["ぷるる", "もちこ", "ふわり", "くらら", "ぽよん", "ゆらり", "みずほ", "ぷかこ", "るるな", "しずく",
		"ぴのこ", "まりん", "ころん", "あわわ", "ちゃぷ", "てまり", "ぽぽ", "ふぶき", "ひかり", "そよか",
		"うるる", "ねむり", "もぐも", "きらら", "なみこ", "とろり", "ぷにお", "あまね", "こはく", "みゅう"]
## 色の候補 [いつもの桃色からの色相のずれ, 出やすさ]
const HUES := [[0.0, 4.0], [-0.1, 2.0], [-0.22, 1.5], [-0.38, 1.0], [-0.47, 0.8], [0.09, 1.5], [0.19, 0.8]]

const G := 110.0           # 重力加速度(セル/秒²)
const MAX_SPEED := 150.0
const DIRS: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]

# 種のパラメーター
var density: float = 1.04         # 水よりほんの少し重い:泳がないとゆっくり沈む
var swim_power: float = 30.0
var half_size: Vector2 = Vector2(7.5, 5.5)

const ADULT_SIZE := Vector2(7.5, 5.5)
## 大きさごとの体の半分の大きさ(CreatureArt の絵と合わせる)と泳ぐ力
const BABY_SIZE := Vector2(4.5, 3.5)
const GROW_TIME := 45.0       # 赤ちゃんがおとなになるまで(よく食べているときの秒数)
const DOOM_TIME := 5.0        # 気絶したまま、つらい状態がこれだけ続くと死ぬ

## 一生(おなか・成長・赤ちゃん・死)を動かすか。牧場だけ true(タイトルとラボでは false)
var lifecycle: bool = false
var baby: bool = false
var grow: float = 0.0
var food: float = 0.7          # おなか(0..1)
var dead: bool = false
var wants_baby: bool = false   # CreatureWorld が見て赤ちゃんを産ませる(雌が卵を抱き終えたとき)
var wants_spawn: bool = false  # CreatureWorld が見て水に精子を出させる(雄)
var just_grew: bool = false
var eaten: int = 0             # このフレームに食べたエサのセル数
## 生態系:体にためた有機物。1 以上たまると マリンスノーとして出す(ecosystem.gd)。食べると たまり、水の中で動いているだけでも少しずつ たまる
var snow_store: float = 0.0
## 生態系:まわりの水の酸素(0〜1。牧場が 水そう全体の値を入れる)。少ないと苦しい
var env_oxygen: float = 1.0
## 水の きれいさ 0..1(ecosystem.gd が入れる。マリンスノーが 少ないほど きれい。きもちに ひびく)
var env_clean: float = 1.0
const SNOW_PER_EATEN := 0.7      # 食べたセル 1 つあたり(残りは体になる)
const SNOW_BASAL := 0.06         # 1 秒あたり(ふつうの大きさ。大きいほど多い)
var _breed_t: float = 0.0
var _doom: float = 0.0
var _food_target: Variant = null
var _food_search_t: float = 0.0
var _seek_pw: float = 1.0       # このひと かきの 強さの倍率(エサへ 向かう時)
## つまみ食い:おなかが これより 空いていれば、SNACK_RANGE セル以内の エサを 食べに行く
const SNACK_BELOW := 0.9
const SNACK_RANGE := 45.0
var _hungry_say_t: float = 0.0

# 個体差
var nickname: String = ""
var size: int = 50               # 大きさ 1〜100(遺伝子の2つの まん中。50 が ふつう)
var size_class: int = 1          # 呼び名の区分 0 小さめ / 1 ふつう / 2 大きめ(size から決まる)
var hue: float = 0.0             # いつもの桃色からの色相のずれ(-0.5..0.5)
var sat: float = 1.0             # あざやかさ(1 = そのまま)
var personality: int = Trait.CALM
var toughness: float = 1.0       # たくましさ(0.7..1.45)。受けるダメージが 1/toughness になり、気絶してからも長くもちこたえる
var sex: int = Sex.FEMALE
var genes: Dictionary = {}       # 性質 → [父から, 母から]
var generation: int = 1          # 何代目か(はじめの3匹が1代目)
## 量で表す形質の 出ている値(表現型。1.0 が ふつう。genetics.gd の TRAITS)。年齢などで さらに ゆれる
var traits: Dictionary = {}
## 生まれる時に起きた 突然変異 [{locus, from, to, kind}]
var mutations: Array = []
## 年齢(生まれてからの秒。はじめの くらげ は 途中から)と 寿命(秒)
var life_t: float = 0.0
var life_max: float = 1080.0
## 体の能力(express が traits から決める)
var ph_speed: float = 1.0        # 泳ぐ力の倍率
var ph_flow: float = 1.0         # 水流との つながり(小さいほど 流されにくい)
var ph_hunger: float = 1.0       # おなかの減りの倍率
var ph_gain: float = 1.0         # 1 セル食べて ふえる おなかの倍率
var ph_grow: float = 1.0         # 育つ速さの倍率
var ph_breed: float = 1.0        # 精子を出すまでの時間の倍率
var ph_fert: float = 1.0         # 受精しやすさ
var ph_twin: float = 0.0         # ふたごの確率
var ph_hot: float = 29.0         # 平気な水温の上
var ph_cold: float = 10.0        # 平気な水温の下
var babies_due: int = 1          # 雌:次に放す赤ちゃんの数
## 見た目(遺伝子から決まる。CreatureArt が描く)
var bell: int = 0                ## 傘の形 CreatureArt.Bell
var pattern: int = 0             ## 模様 CreatureArt.Pattern
var tent_len: float = 1.0        ## 触手の長さ(倍)
var horn: int = 0                ## 0 なし / 1 一本角 / 2 二本角(角があるとサメに食べられにくい)
var wing: int = 0                ## 0 なし / 1 天使の羽 / 2 こうもりの羽(羽があると水の外で ふわりと落ちる)
var elem: int = 0               ## 0 なし / 1 電気 / 2 炎(POWER_NAMES)
var power_t: float = 0.0         ## 炎を ふく・温める までの のこり秒(くらげの世界が使う)
var spark_t: float = 0.0         ## 電気の 光る のこり秒(⚡を 送った・反撃した 時。絵に使う)
var look_seed: int = 0           ## 水玉の位置など、遺伝しない その子だけの ちがい
var born_day: int = 0            # 生まれた日(0 = はじめから いた)
var children: int = 0            # 子どもの数(父・母どちらとしても)
var father_name: String = ""
var mother_name: String = ""
## どこから来たか:"" = 水そうで生まれた / はじめから いた、"sea" = 海から流れついた(繁殖の救済)
var origin: String = ""
var brooding: bool = false       # 雌:受精した卵を抱いている
var _brood_t: float = 0.0
var _mate_genes: Dictionary = {} # 受精した相手(雄)の遺伝子
var _mate_name: String = ""
var _mate_gen: int = 1
var _chat_t: float = 0.0
## さみしがり用:近くの仲間(CreatureWorld が入れる)
var friend: Creature = null
## 死んだわけ("" ふつう / "shark" サメに食べられた)
var cause: String = ""
## まわりの水流(セル/秒。CreatureWorld が毎フレーム入れる)。水の中では水に対して抵抗を受けるので、流れに運ばれる
var current: Vector2 = Vector2.ZERO
## ひと漕ぎで後ろへ押し出した水の勢い(CreatureWorld が水流の場に渡して 0 に戻す)
var jet: Vector2 = Vector2.ZERO
## 近くのサメなど、逃げたい相手の場所(_danger_t 秒のあいだ逃げる)
var _danger: Vector2 = Vector2.ZERO
var _danger_t: float = 0.0
## 何から逃げているか:"shark"(サメ)/ "bomb"(爆弾)/ "jelly"(おこった くらげ)。逃げる時の ひとこと と きもちの理由が変わる
var _danger_kind: String = "shark"

var pos: Vector2
var vel: Vector2 = Vector2.ZERO
var temp: float = 20.0
var hp: float = 100.0
var hydration: float = 1.0
var submerged: float = 0.0
var state: int = State.SWIM
var age: float = 0.0
var pulse_t: float = 0.0
var jitter: Vector2 = Vector2.ZERO
var emote: String = ""
var emote_t: float = 0.0
var grabbed: bool = false
var grab_target: Vector2 = Vector2.ZERO
var grounded: bool = false
var load: int = 0

var _action_t: float = 0.0
var _shock_t: float = 0.0
var _buried_t: float = 0.0
var _faint_t: float = 0.0
## 酔い(アルコールに触れると回る。0.25 ほろよい / 0.6 よっぱらい / 1.0 つぶれる)。少しずつ さめる
var drunk: float = 0.0
## いちばん酔った時の値(さめた時の二日酔いに使う)
var _drunk_peak: float = 0.0
## 二日酔いの残り時間(元気が戻らず、のろのろ泳ぐ)
var hangover_t: float = 0.0
## 体についたアルコールに火がついて燃えている残り時間(水にもぐると消える)
var burning_t: float = 0.0
## よっぱらいの「ひっく」:アルコールの息を少し吐く(creature_world が蒸気を置く)
var wants_hiccup: bool = false
var _hic_t: float = 3.0
## 暑くて涼しい水を探していた(涼しい所に着いたら「ひんやり〜」)
var _was_hot: bool = false
## 体に触れている水草の面の数(多いと隠れている)
var plant_n: int = 0
# ---- きもち(こころ)----
## 0..100。体の「元気」とは べつの、こころの 調子。まわり(仲間・隠れ家・おなか・こわい思い・わかれ)で 上下する。
## 低いと しあわせ になれず、恋も 元気の回復も おそくなる。高いと インクを 少し多くくれる
var mood: float = MOOD_START
var near_n: int = 0              ## 近く(MOOD_NEAR セル)にいる 仲間の数(くらげの世界が 1 秒ごとに 数える)
var _mood_ev: float = 0.0        ## できごとで 動いた ぶん(だんだん 0 へ もどる)
var _mood_ev_why: String = ""    ## さいごの できごと(きもちの わけ に出す)
var _mood_ev_t: float = 0.0
var _mood_say_t: float = 8.0
var _was_shocked: bool = false
var _was_burning: bool = false
var _was_faint: bool = false
# ---- けんか ----
var rival: Creature = null       ## いま けんかしている 相手
var quarrel_t: float = 0.0       ## けんかの のこり秒
var quarrel_why: String = ""
var quarrel_cd: float = 20.0     ## つぎに けんかできるまで(はじめは しない)
var grudge: Dictionary = {}      ## まだ おこっている 相手の名前 → のこり秒
var _avoid: Vector2 = Vector2.ZERO
# ---- おもちゃ(scripts/farm/toys.gd が 決める)----
var play_toy: int = 0            ## あそびに行く おもちゃの番号(0 = なし)
var play_point: Vector2 = Vector2.ZERO
var play_stage: int = 0          ## わっか:0 = 入り口へ / 1 = くぐる
var play_side: float = 1.0
var play_t: float = 0.0
var play_cd: float = 6.0
var toy_near: bool = false
var _avoid_t: float = 0.0
## 触手ではたく:残り時間(> 0 でアニメ中)、向き、次に はたけるまで、ねらったサメ、この一振りが当たったか
var whip_t: float = 0.0
var whip_dir: Vector2 = Vector2.DOWN
var whip_cd: float = 0.0
var whip_target: Variant = null
var whip_done: bool = false
## 立ち向かう相手(サメ)の位置と、向かっていく残り時間(強い子は仲間を守りに近づく)
var _foe: Vector2 = Vector2.ZERO
var _foe_t: float = 0.0
var _blink_t: float = 2.0
var _water_target: Variant = null
var _search_t: float = 0.0
var _rng := RandomNumberGenerator.new()

## 待機しぐさ:のんびり泳いでいる時だけ、ときどき する(性格で好みが ちがう)。
## look きょろきょろ / wink ウインク / yawn あくび / doze うとうと / dance ゆらゆら踊る / stretch のび〜 / wave 仲間に手(触手)をふる
var idle_kind: String = ""
var idle_t: float = 0.0
var idle_len: float = 1.0
var idle_side: int = 1          ## wave:ふる触手の側(仲間のいる側)
var _idle_cd: float = -1.0
const IDLE_LEN := { "look": 1.8, "wink": 0.6, "yawn": 1.5, "doze": 4.5, "dance": 2.2, "stretch": 1.3, "wave": 2.0 }
## この間は泳ぐのを休む(その場で しぐさをする)
const IDLE_HOLD := ["yawn", "doze", "stretch", "wave"]
var _hot_dir: Vector2 = Vector2.ZERO
var _contact_static: Array[int] = [0, 0, 0, 0]
var _contact_powder: Array[int] = [0, 0, 0, 0]


func _init(p: Vector2, is_baby: bool = false) -> void:
	pos = p
	if test_seed != 0:
		_seed_n += 1
		_rng.seed = hash(test_seed * 1000003 + _seed_n)
	else:
		_rng.randomize()
	randomize_traits()
	set_baby(is_baby)
	age = _rng.randf() * 10.0
	_action_t = _rng.randf_range(0.3, 1.0)
	_chat_t = _rng.randf_range(8.0, 25.0)


func set_baby(b: bool) -> void:
	baby = b
	half_size = BABY_SIZE if b else Vector2(body_w() / 2.0, size_height(size) / 2.0 + 0.5)
	swim_power = (22.0 if b else 30.0 + (body_w() - 15.0) * 1.5) * _swim_mult() * ph_speed


# ---------------- 個体差 ----------------

## はじめの くらげ:遺伝子をランダムに2つずつ持たせ、性別も決める
func randomize_traits() -> void:
	nickname = NICKNAMES[_rng.randi_range(0, NICKNAMES.size() - 1)]
	sex = Sex.MALE if _rng.randf() < 0.5 else Sex.FEMALE
	genes = {}
	for l in GENE_LOCI:
		genes[l] = [_random_allele(l), _random_allele(l)]
	look_seed = _rng.randi()
	express()
	# はじめの くらげ は 寿命の途中から(0〜40%)
	life_t = _rng.randf() * life_max * 0.4


func _random_allele(locus: String) -> Variant:
	match locus:
		"size":
			return clampi(roundi(_rng.randfn(50.0, 20.0)), SIZE_MIN, SIZE_MAX)
		"hue":
			return _pick_hue() + _rng.randf_range(-0.025, 0.025)
		"sat":
			return _rng.randf_range(0.8, 1.1)
		"trait":
			return _rng.randi_range(0, TRAIT_NAMES.size() - 1)
		"bell":
			var r := _rng.randf()
			return 0 if r < 0.4 else (1 if r < 0.6 else (2 if r < 0.8 else 3))
		"pattern":
			return 0 if _rng.randf() < 0.72 else _rng.randi_range(1, 3)
		"tent":
			return clampf(_rng.randfn(1.0, 0.18), 0.6, 1.45)
		"horn", "wing", "power":
			return _rng.randi_range(1, 2) if _rng.randf() < RARE_ALLELE else 0
		_:
			return Genetics.random_allele(locus, _rng)


## 強いほうの遺伝子(同じ強さなら2つ目 = 母から来たほう)
static func _dominant(pair: Array, dominance: Array) -> int:
	var a := int(pair[0])
	var b := int(pair[1])
	return a if dominance[a] > dominance[b] else b


## 足りない遺伝子(前の版の くらげ・古い記録)を ふつうの ばらつきで おぎなう
func ensure_genes() -> void:
	for l in GENE_LOCI:
		if not genes.has(l) or not (genes[l] is Array) or genes[l].size() != 2:
			genes[l] = [_random_allele(l), _random_allele(l)]


## 遺伝子から見た目と性質を決める
func express() -> void:
	ensure_genes()
	# 量で表す形質(表現型)
	for l in Genetics.ORDER:
		traits[l] = Genetics.express_value(l, genes[l], Genetics.is_strong(look_seed, l))
	_derive_abilities()
	var s0: int = genes["size"][0]
	var s1: int = genes["size"][1]
	# 大きさ:2つの まん中(ちょうど間なら大きいほうへ)
	size = clampi(ceili((s0 + s1) / 2.0), SIZE_MIN, SIZE_MAX)
	size_class = 0 if size < 34 else (2 if size >= 67 else 1)
	hue = (float(genes["hue"][0]) + float(genes["hue"][1])) / 2.0
	sat = (float(genes["sat"][0]) + float(genes["sat"][1])) / 2.0
	# 性格:強いほうの遺伝子が出る
	var t0: int = genes["trait"][0]
	var t1: int = genes["trait"][1]
	personality = t0 if TRAIT_DOMINANCE[t0] > TRAIT_DOMINANCE[t1] else t1
	toughness = clampf(float(traits["tough"]) + (body_w() - 15.0) * 0.04, 0.7, 1.45)
	# 見た目:形と模様は強いほう、触手は まん中、角と羽は「ある」が強い(片方でも持っていれば出る)
	bell = _dominant(genes["bell"], BELL_DOMINANCE)
	pattern = _dominant(genes["pattern"], PATTERN_DOMINANCE)
	tent_len = (float(genes["tent"][0]) + float(genes["tent"][1])) / 2.0
	horn = _dominant(genes["horn"], [0, 1, 1])
	wing = _dominant(genes["wing"], [0, 1, 1])
	elem = _dominant(genes["power"], [0, 1, 1])
	# 炎の子は 暑さに強く 寒さに弱い
	if elem == 2:
		ph_hot += 6.0
		ph_cold += 2.0
	set_baby(baby)


## 形質(traits)から 体の能力を決める。良い面と悪い面が いっしょに出る(genetics.gd の定数)
func _derive_abilities() -> void:
	var G := Genetics
	var sw: float = traits["swim"]
	var ap: float = traits["appetite"]
	var gr: float = traits["growth"]
	var lf: float = traits["lifespan"]
	var fe: float = traits["fertility"]
	var ht: float = traits["heat"]
	var cd: float = traits["cold"]
	var sv: float = traits["starve"]
	var tg: float = traits["tough"]
	ph_speed = pow(sw, G.SWIM_SPEED) * (1.0 - (sv - 1.0) * G.STARVE_SWIM) * (1.0 - (tg - 1.0) * G.TOUGH_SWIM)
	ph_flow = clampf(1.0 - (sw - 1.0) * G.SWIM_FLOW, 0.6, 1.3)
	ph_hunger = (1.0 + (sw - 1.0) * G.SWIM_HUNGER) * pow(ap, G.APPETITE_HUNGER) \
			* (1.0 + G.TEMP_HUNGER * (maxf(ht - 1.0, 0.0) + maxf(cd - 1.0, 0.0))) * (1.0 + maxf(tg - 1.0, 0.0) * G.TOUGH_HUNGER)
	ph_gain = pow(ap, G.APPETITE_GAIN)
	ph_grow = gr * pow(ap, G.APPETITE_GROW) / pow(sv, G.STARVE_GROW)
	ph_breed = pow(lf, G.LIFE_BREED) / pow(fe, G.FERT_BREED)
	ph_fert = pow(fe, G.FERT_CATCH)
	ph_twin = clampf((fe - 1.0) * G.FERT_TWIN, 0.0, 0.45)
	ph_hot = G.COMFORT_HI + (ht - 1.0) * G.HEAT_SHIFT - maxf(cd - 1.0, 0.0) * G.CROSS_SHIFT
	ph_cold = G.COMFORT_LO - (cd - 1.0) * G.COLD_SHIFT + maxf(ht - 1.0, 0.0) * G.CROSS_SHIFT
	# 寿命:遺伝子 × 成長の速さ・繁殖力の代償 × その子だけの ゆらぎ(look_seed から。遺伝しない)
	var wob := 1.0 + G.LIFE_SPREAD * (float(absi(hash(look_seed + 77)) % 2001) / 1000.0 - 1.0)
	life_max = G.LIFE_BASE * lf * (1.0 - (gr - 1.0) * G.GROWTH_LIFE) * (1.0 - maxf(fe - 1.0, 0.0) * G.FERT_LIFE) * wob
	life_max = maxf(life_max, G.LIFE_BASE * 0.3)


## 年を とった(寿命を こえた)
func is_old() -> bool:
	return lifecycle and not baby and life_t > life_max


## 年齢(日。1 日 = 60 秒)
func age_days() -> float:
	return life_t / 60.0


## とくに高い形質・低い形質 [[キー, 値], ...](1 から遠い順に 2 つまで)
func standout_traits(high: bool) -> Array:
	var out := []
	for l in Genetics.ORDER:
		var v: float = traits.get(l, 1.0)
		if (high and v >= 1.12) or (not high and v <= 0.88):
			out.append([l, v])
	out.sort_custom(func(a: Array, b: Array) -> bool: return absf(a[1] - 1.0) > absf(b[1] - 1.0))
	return out.slice(0, 2)


## 遺伝子を1つ子に渡す(ごくまれに少し変わる)。量で表す形質の変わり方は genetics.gd。変われば mutations に残す
func _pass_allele(locus: String, allele: Variant) -> Variant:
	if Genetics.TRAITS.has(locus):
		var r: Array = Genetics.pass_allele(locus, float(allele), _rng)
		if r[1] != "":
			mutations.append({ "locus": locus, "from": float(allele), "to": r[0], "kind": r[1] })
		return r[0]
	if _rng.randf() >= (TENT_MUTATION if locus == "tent" else MUTATION_RATE):
		return allele
	match locus:
		"size":
			return clampi(int(allele) + roundi(_rng.randfn(0.0, 12.0)), SIZE_MIN, SIZE_MAX)
		"hue":
			return float(allele) + _rng.randf_range(-0.12, 0.12)
		"sat":
			return clampf(float(allele) + _rng.randf_range(-0.12, 0.12), 0.7, 1.15)
		"trait":
			return _rng.randi_range(0, TRAIT_NAMES.size() - 1)
		"bell", "pattern":
			return _rng.randi_range(0, 3)
		"tent":
			var a := float(allele)
			var step := _rng.randfn(0.0, 0.14)
			if step > 0.0:
				step *= clampf((TENT_MAX - a) / 1.5, 0.08, 1.0)
			return clampf(a + step, TENT_MIN, TENT_MAX)
		"horn", "wing", "power":
			# 突然変異で 角・羽・力が 出たり なくなったりする
			var r := _rng.randf()
			var v := 0 if r < 0.5 else (1 if r < 0.75 else 2)
			if v != int(allele):
				mutations.append({ "locus": locus, "from": float(allele), "to": float(v), "kind": "見た目" })
			return v
	return allele


## 両親から遺伝子を1つずつ受け継ぐ(それぞれの2つのうち、どちらが来るかは半々)。性別も半々
func inherit(mother: Creature, f_genes: Dictionary, f_name: String, f_gen: int) -> void:
	genes = {}
	mutations = []
	mother.ensure_genes()
	for l in GENE_LOCI:
		# 古い くらげ の遺伝子に その形質が なければ ふつうの値
		var fp: Array = f_genes[l] if f_genes.has(l) else [_random_allele(l), _random_allele(l)]
		var from_f: Variant = fp[_rng.randi_range(0, 1)]
		var from_m: Variant = mother.genes[l][_rng.randi_range(0, 1)]
		genes[l] = [_pass_allele(l, from_f), _pass_allele(l, from_m)]
	sex = Sex.MALE if _rng.randf() < 0.5 else Sex.FEMALE
	father_name = f_name
	mother_name = mother.nickname
	generation = maxi(mother.generation, f_gen) + 1
	look_seed = _rng.randi()
	express()
	life_t = 0.0


## 海から流れついた子(繁殖の救済):水そうの くらげたち pool の 遺伝子から、形質ごとに 2 匹を えらんで 1 つずつ受け継ぐ
## (同じ海で 暮らす なかまなので、まったく 関係のない 能力には ならない。突然変異も ふつうに 起きる)。性別は s
func inherit_pool(pool: Array, s: int) -> void:
	genes = {}
	mutations = []
	var top := 1
	for p in pool:
		p.ensure_genes()
		top = maxi(top, p.generation)
	for l in GENE_LOCI:
		var a: Creature = pool[_rng.randi_range(0, pool.size() - 1)]
		var b: Creature = pool[_rng.randi_range(0, pool.size() - 1)]
		genes[l] = [_pass_allele(l, a.genes[l][_rng.randi_range(0, 1)]), _pass_allele(l, b.genes[l][_rng.randi_range(0, 1)])]
	sex = s
	father_name = ""
	mother_name = ""
	origin = "sea"
	generation = top
	look_seed = _rng.randi()
	express()
	life_t = 0.0


## 卵を受け取れる雌か(おとなで、卵を抱いていなくて、水の中で元気)
func is_fertile() -> bool:
	return lifecycle and sex == Sex.FEMALE and not baby and not brooding and not dead and food > 0.4 \
			and submerged > 0.5 and (state == State.SWIM or state == State.FLEE)


## 精子を受け取って受精する
func fertilize(father_genes: Dictionary, f_name: String, f_gen: int) -> void:
	brooding = true
	_brood_t = 0.0
	_mate_genes = father_genes.duplicate(true)
	_mate_name = f_name
	_mate_gen = f_gen
	say("ハート キャッチ♡", 1.8)


## 何から逃げているか → 逃げる時の ひとこと・きもちの理由
const DANGER_LINES := { "shark": "サメだ〜!", "bomb": "ばくだんだ〜!", "jelly": "こわい〜" }
const DANGER_MOOD := { "shark": "サメに おいかけられた", "bomb": "爆弾が こわかった", "jelly": "おこられて にげた" }


## 近くの こわいもの(サメ・爆弾・おこった くらげ)から しばらく逃げる。kind は DANGER_LINES の キー
func flee_from(p: Vector2, kind: String = "shark") -> void:
	# 水草に隠れていれば、じっとしてやりすごす
	if is_hidden():
		if emote_t <= 0.0:
			say("しーっ… かくれんぼ", 1.4)
		return
	if _danger_t <= 0.0:
		mood_event(-18.0 if personality == Trait.TIMID else -9.0, DANGER_MOOD.get(kind, DANGER_MOOD["shark"]))
	_danger = p
	_danger_kind = kind
	_danger_t = 0.8


## サメへの反撃の強さ:大きさ・たくましさ・触手の長さ・体力(角があると少し強い)。ふつうの くらげ で 1.0 くらい
func fight_power() -> float:
	var hpk := clampf(hp / 100.0, 0.3, 1.0)
	return (1.0 + (body_w() - 15.0) * 0.15) * toughness * (0.6 + 0.4 * tent_len) * hpk * (1.15 if horn > 0 else 1.0) \
			* (POWER_FIGHT if elem > 0 else 1.0)


## 反撃に必要な強さ(性格で変わる:こわがりは なかなか立ち向かわない、げんき は少し勇ましい)
func fight_need() -> float:
	match personality:
		Trait.TIMID:
			return FIGHT_POWER * 1.35
		Trait.LIVELY:
			return FIGHT_POWER * 0.9
	return FIGHT_POWER


## サメから逃げずに触手で立ち向かうか(赤ちゃん・弱っている子・水の外の子は逃げる)
func fights() -> bool:
	if dead or baby or grabbed or submerged < 0.5 or hp < 35.0 or drunk >= 1.0:
		return false
	if state != State.SWIM and state != State.FLEE:
		return false
	return fight_power() >= fight_need()


## 触手の届く距離(体の中心から)。打ちつけるときは少し伸びる
func whip_reach() -> float:
	return half_size.y * 0.5 + (4.0 + (body_w() - 13.0) / 2.0) * tent_len * 1.3 + 1.0


## 触手ではたき始める(当たるかどうかは WHIP_HIT_PHASE の瞬間に Sharks が決める)
func start_whip(at: Vector2, target: Variant) -> void:
	whip_t = WHIP_TIME
	whip_cd = WHIP_COOLDOWN
	whip_dir = (at - pos).normalized() if at.distance_to(pos) > 0.1 else Vector2.DOWN
	whip_target = target
	whip_done = false
	pulse_t = 0.0
	if emote_t <= 0.0:
		say(["えいっ!", "それっ!", "ビシッ!"][_rng.randi_range(0, 2)], 0.7)


## 近くで狩りをしているサメに向かっていく(触手が届く所まで)
func guard_against(p: Vector2) -> void:
	if _foe_t <= 0.0:
		_action_t = minf(_action_t, 0.2)
		if emote_t <= 0.0 and _rng.randf() < 0.4:
			say(["まもる!", "こっちだ!", "まけないぞ"][_rng.randi_range(0, 2)], 1.0)
	_foe = p
	_foe_t = 0.6


## 打ちつける瞬間を過ぎて、まだ当たり判定をしていない
func whip_strike_due() -> bool:
	return whip_t > 0.0 and not whip_done and 1.0 - whip_t / WHIP_TIME >= WHIP_HIT_PHASE


## 水草の中に隠れている(サメから見えない)
func is_hidden() -> bool:
	return plant_n >= 3 and not dead


## 卵を抱き終えて生まれる赤ちゃんに渡す、相手(父)の情報
func mate_info() -> Array:
	return [_mate_genes, _mate_name, _mate_gen]


func _pick_hue() -> float:
	var total := 0.0
	for h in HUES:
		total += h[1]
	var r := _rng.randf() * total
	for h in HUES:
		r -= h[1]
		if r <= 0.0:
			return h[0]
	return 0.0


## たくましさ(1〜5 の星の数)
func toughness_stars() -> int:
	return clampi(roundi((toughness - 0.7) / 0.75 * 4.0) + 1, 1, 5)


## 「ぷるる ♀  こわがり・大きめ  たくましさ ★★★☆☆  たまご」
func profile() -> String:
	var kind: String = "赤ちゃん" if baby else size_name()
	var st := toughness_stars()
	var t := "%s %s  %s・%s  たくましさ %s" % [nickname, SEX_MARKS[sex], TRAIT_NAMES[personality], kind, "★".repeat(st) + "☆".repeat(5 - st)]
	if horn > 0:
		t += "  つの"
	if wing > 0:
		t += "  はね"
	if elem > 0:
		t += "  " + POWER_SHORT[elem]
	if brooding:
		t += "  たまご"
	return t


## めずらしい見た目の呼び名("" なら ふつう)
func rare_look() -> String:
	var parts: Array[String] = []
	if horn > 0:
		parts.append(CreatureArt.HORN_NAMES[horn])
	if wing > 0:
		parts.append(CreatureArt.WING_NAMES[wing])
	if elem > 0:
		parts.append(POWER_NAMES[elem] + "クラゲ")
	return "・".join(parts)


## 「2代目  パパ もちこ / ママ ふわり」(はじめの くらげ は空)
func lineage() -> String:
	if father_name == "" and mother_name == "":
		return ""
	return "%d代目  パパ %s / ママ %s" % [generation, father_name, mother_name]


## シェーダーに渡す色の情報(あざやかさ×100 の整数部 + 色相のずれ 0..1)
## 暑さに強い子は 少し あたたかい色、寒さに強い子は 少し つめたい色。お年よりは 色が うすい
func color_code() -> float:
	var h := hue
	if float(traits.get("heat", 1.0)) >= Genetics.LOOK_HI:
		h += 0.035
	if float(traits.get("cold", 1.0)) >= Genetics.LOOK_HI:
		h -= 0.035
	var sa := sat * (0.7 if is_old() else 1.0)
	return floorf(sa * 100.0) + fposmod(h, 1.0) * 0.999


func _swim_mult() -> float:
	match personality:
		Trait.CALM:
			return 0.85
		Trait.LIVELY:
			return 1.15
	return 1.0


## 動く間隔の倍率(のんびりは ゆっくり、げんきは せかせか)
func _act_mult() -> float:
	match personality:
		Trait.CALM:
			return 1.5
		Trait.LIVELY:
			return 0.65
	return 1.0


## おなかの減りやすさ
func _hunger_mult() -> float:
	var bw := body_w()
	var m: float = 1.0 + (bw - 15.0) * (0.075 if bw < 15.0 else 0.1)
	match personality:
		Trait.CALM:
			m *= 0.8
		Trait.LIVELY:
			m *= 1.25
		Trait.GLUTTON:
			m *= 1.15
	m *= ph_hunger
	if elem > 0:
		m *= POWER_HUNGER
	# おなかが少ない時は 空腹耐性が高いほど 減りが おそい
	if food < 0.3:
		m /= pow(float(traits.get("starve", 1.0)), Genetics.STARVE_SLOW)
	# 速い水流の中では 流されないよう がんばって つかれる(泳ぎが うまいほど 楽)
	var cur := current.length() * submerged
	if cur > Genetics.CURRENT_STRESS:
		m *= 1.0 + (cur / Genetics.CURRENT_STRESS - 1.0) * Genetics.CURRENT_HUNGER / maxf(ph_speed, 0.4)
	return m


## ダメージを受ける(たくましいほど少ない)
func _hurt(amount: float) -> void:
	hp -= amount / toughness


## ひと漕ぎ:傘をすぼめて水を後ろへ押し出し、その反動で進む(押し出した水は水流になる)
func _stroke(imp: Vector2) -> void:
	vel += imp
	if submerged > 0.3:
		jet -= imp * submerged


## 地震でゆさぶられる
func quake(power: float) -> void:
	if grabbed or dead:
		return
	vel += Vector2(_rng.randf_range(-1.0, 1.0) * 55.0, _rng.randf_range(-0.7, 0.2) * 40.0) * power
	if emote_t <= 0.0 and _rng.randf() < 0.25 * power:
		if personality == Trait.TIMID:
			say("こわいよ〜", 1.2)
			pulse_t = 0.3
		else:
			say("ゆれてる!" if _rng.randf() < 0.5 else "わわわ", 1.0)


## しあわせ:水の中で、おなかが満ちていて、元気で、暑くも寒くもない(インクを生む)
func is_happy() -> bool:
	if hangover_t > 0.0 or burning_t > 0.0 or drunk > 0.8:
		return false
	# 水温は その子の 平気な はんい(暑さ耐性・寒さ耐性)の中で しあわせ
	# 体が だいじょうぶ でも、きもちが しずんでいると しあわせ ではない
	return not dead and state == State.SWIM and food > 0.3 and hp > 60.0 and temp > ph_cold - 1.0 and temp < ph_hot + 1.0 and env_oxygen >= 0.3 \
			and mood >= MOOD_LOW


func tint() -> int:
	if _shock_t > 0.0 and int(age * 16.0) % 2 == 0:
		return CreatureArt.Tint.SHOCK
	if state == State.FROZEN:
		return CreatureArt.Tint.FROZEN
	if burning_t > 0.0 and int(age * 10.0) % 3 == 0:
		return CreatureArt.Tint.BURNT
	if hp < 35.0 and temp > 45.0 or hp < 15.0:
		return CreatureArt.Tint.BURNT
	return CreatureArt.Tint.NORMAL


func face() -> String:
	match state:
		State.FAINT:
			return "faint"
		State.SHOCKED, State.FLEE:
			return "ouch"
		State.BURIED:
			return "ouch" if int(age * 3.0) % 2 == 0 else "normal"
		State.FROZEN:
			return "normal"
	if burning_t > 0.0:
		return "ouch"
	if drunk >= 0.25:
		return "drunk"
	if hydration < 0.4 or hp < 40.0 or food <= 0.05 or hangover_t > 0.0 or (submerged > 0.5 and env_oxygen < 0.3) \
			or (mood < MOOD_LOW and idle_kind != "doze"):
		return "sad"
	if eaten > 0 or (emote == "もぐもぐ" and emote_t > 0.0):
		return "happy"
	match idle_kind:
		"doze":
			return "doze"
		"yawn":
			return "yawn"
		"wink":
			return "wink"
		"dance":
			return "happy"
		"stretch":
			if idle_progress() > 0.55:
				return "happy"
	if _blink_t < 0.12:
		return "blink"
	# ごきげんな子は よく にこにこ する
	if state == State.SWIM and submerged > 0.8 and fmod(age, 9.0) < (3.5 if mood >= MOOD_HIGH else 1.2):
		return "happy"
	return "normal"


func say(text: String, t: float = 1.2) -> void:
	emote = text
	emote_t = t
	said = text


## このフレームに言ったこと(CreatureWorld が emoted で知らせて空にする。効果音用)
var said: String = ""


## 爆発に巻き込まれた
func blast(center: Vector2, r: float, power: float) -> void:
	var reach := r * 2.0 + half_size.x
	var d := pos.distance_to(center)
	if d >= reach:
		return
	var k := 1.0 - d / reach
	var dir := (pos - center).normalized() if d > 0.1 else Vector2.UP
	vel += dir * power * k
	_hurt(25.0 * k)
	say("こわい…" if personality == Trait.TIMID else "!!", 1.0)
	mood_event(-20.0 * k * (1.5 if personality == Trait.TIMID else 1.0), "ばくはつで びっくりした")


## gv: 重力の向き, wind: 外からの力(風・吸い込み)
func update(dt: float, pr: PackedInt32Array, gv: Vector2, ext: Vector2, world: Node) -> void:
	age += dt
	emote_t = maxf(emote_t - dt, 0.0)
	pulse_t = maxf(pulse_t - dt, 0.0)
	whip_cd = maxf(whip_cd - dt, 0.0)
	_foe_t = maxf(_foe_t - dt, 0.0)
	if whip_t > 0.0:
		whip_t = maxf(whip_t - dt, 0.0)
		if whip_t <= 0.0:
			whip_target = null
	_blink_t -= dt
	if _blink_t < 0.0:
		_blink_t = _rng.randf_range(2.0, 5.0)
	_read_probe(pr, dt)
	_update_condition(dt)
	_update_mood(dt, world)
	_update_life(dt)
	_decide(dt, gv, world)
	_update_idle(dt, world)
	_physics(dt, gv, ext, pr)
	jitter = Vector2(_rng.randf_range(-1, 1), 0) if _shock_t > 0.0 else Vector2.ZERO


# ---------------- 待機しぐさ ----------------

## しぐさをしてよい(落ち着いて のんびり泳いでいる)
func _idle_calm() -> bool:
	return state == State.SWIM and submerged > 0.8 and not grabbed and _foe_t <= 0.0 and not _was_hot \
			and _danger_t <= 0.0 and burning_t <= 0.0 and drunk < 0.25 and hangover_t <= 0.0 \
			and hp > 50.0 and food > 0.45 and hydration > 0.5 and whip_t <= 0.0 and rival == null and play_toy == 0


func _update_idle(dt: float, world: Node) -> void:
	if _idle_cd < 0.0:
		_idle_cd = _rng.randf_range(2.0, 9.0)
	if not _idle_calm():
		idle_kind = ""
		idle_t = 0.0
		return
	if idle_kind != "":
		idle_t -= dt
		if idle_t <= 0.0:
			idle_kind = ""
			_idle_cd = _rng.randf_range(5.0, 12.0) * (0.6 if personality == Trait.LIVELY else 1.0)
		return
	# 夜は しぐさの間かくが みじかい(すぐ うとうと する)
	var nt0: float = world.night if world != null and "night" in world else 0.0
	_idle_cd -= dt * (1.0 + 2.0 * nt0)
	if _idle_cd > 0.0:
		return
	# 近くの仲間(手をふる相手)
	var mate: Creature = null
	var best := 50.0
	if world != null and "creatures" in world:
		for o in world.creatures:
			if o != self and not o.dead and o.pos.distance_to(pos) < best:
				best = o.pos.distance_to(pos)
				mate = o
	var w := { "look": 3.0, "stretch": 2.0, "wink": 1.0, "yawn": 1.0, "doze": 1.0, "dance": 1.0, "wave": 3.0 if mate != null else 0.0 }
	# 夜は ねむい:うとうと・あくびが ふえ、おどりは へる
	var nt: float = world.night if world != null and "night" in world else 0.0
	if nt > 0.0:
		w["doze"] += 8.0 * nt
		w["yawn"] += 2.0 * nt
		w["dance"] *= 1.0 - 0.8 * nt
		w["wave"] *= 1.0 - 0.6 * nt
	# きもち:ごきげんだと おどる・手をふる、しょんぼり だと うつむいて きょろきょろ
	if mood >= MOOD_HIGH:
		w["dance"] += 2.5
		w["wave"] *= 1.5
	elif mood < MOOD_LOW:
		w["dance"] *= 0.15
		w["wave"] *= 0.3
		w["look"] += 2.0
	match personality:
		Trait.CALM:
			w["doze"] += 3.0; w["yawn"] += 2.0
		Trait.LIVELY:
			w["dance"] += 3.0; w["wink"] += 2.0
		Trait.GLUTTON:
			w["look"] += 2.0; w["yawn"] += 1.0
		Trait.TIMID:
			w["look"] += 3.0
		Trait.SOCIAL:
			w["wink"] += 1.0
			if mate != null:
				w["wave"] += 4.0
	var total := 0.0
	for k in w:
		total += w[k]
	var r := _rng.randf() * total
	var kind := "look"
	for k in w:
		r -= w[k]
		if r <= 0.0:
			kind = k
			break
	idle_kind = kind
	# おどる・手をふると 少し 気が はれる
	if kind == "dance" or kind == "wave":
		mood_event(3.0, "")
	idle_len = IDLE_LEN[kind] * (1.0 + 1.5 * nt if kind == "doze" else 1.0)
	idle_t = idle_len
	if kind == "wave":
		idle_side = 1 if mate.pos.x >= pos.x else -1
	if emote_t <= 0.0:
		var line: String = { "yawn": "ふぁ〜", "doze": "zzz…", "dance": "♪", "wave": "おーい", "stretch": "のび〜" }.get(kind, "")
		if line != "":
			say(line, idle_len if kind == "doze" else 1.0)


## しぐさの進み(0 → 1)
func idle_progress() -> float:
	return clampf(1.0 - idle_t / maxf(idle_len, 0.01), 0.0, 1.0)


## 目の向き(-1 左 / 0 / 1 右):きょろきょろ、または泳いでいく向きを見る
func eye_dx() -> int:
	if idle_kind == "look":
		return -1 if fmod(idle_t, 0.9) < 0.45 else 1
	if state == State.SWIM and absf(vel.x) > 14.0:
		return 1 if vel.x > 0.0 else -1
	return 0


# ---------------- まわりの様子 ----------------

var _liquid_above: int = 0
var _hot_n: int = 0
var _cold_n: int = 0
var _charge_n: int = 0


func _read_probe(pr: PackedInt32Array, dt: float) -> void:
	if pr.size() < FallingSandSim.PROBE_FIELDS:
		return
	var n := pr[0]
	if n > 0:
		temp = float(pr[1]) / 64.0 / n - 1000.0
	_charge_n = pr[2]
	var bt := maxi(pr[3], 1)
	var liquid := 0
	for k in 4:
		_contact_static[k] = pr[4 + k]
		_contact_powder[k] = pr[8 + k]
		liquid += pr[12 + k]
	_liquid_above = pr[15]
	submerged = lerpf(submerged, clampf(liquid / float(bt) * 1.15, 0.0, 1.0), minf(dt * 8.0, 1.0))
	_hot_n = pr[17]
	if _hot_n > 0:
		_hot_dir = (pos - Vector2(pr[18], pr[19]) / _hot_n).normalized()
	_cold_n = pr[20]
	load = pr[21]
	plant_n = pr[27]
	# アルコールに触れている割合だけ酔いが回る(たくましい子は少し強い)
	var ix := pr[26] / 10.0 / bt
	if ix > 0.0:
		drunk = minf(drunk + ix * 0.7 * dt / toughness, 1.6)
	eaten = pr[25]


func _liquid_density(pr: PackedInt32Array) -> float:
	var liquid := pr[12] + pr[13] + pr[14] + pr[15]
	return pr[16] / 10.0 / liquid if liquid > 0 else 1.0


# ---------------- 体調 ----------------

func _update_condition(dt: float) -> void:
	# 水の中にいると潤い、外にいると少しずつ乾く
	if submerged > 0.3:
		hydration = minf(hydration + dt * 0.5, 1.0)
	else:
		hydration = maxf(hydration - dt * 0.025, 0.0)
	# 熱い・冷たい(炎の子は 熱に強い)
	if temp > (90.0 if elem == 2 else 50.0):
		_hurt((temp - (90.0 if elem == 2 else 50.0)) * 0.25 * dt)
	if state != State.FROZEN and state != State.FAINT and temp < -3.0:
		state = State.FROZEN
		say("❄", 1.5)
	if state == State.FROZEN:
		if temp > 4.0:
			state = State.LAND
			say("ぷはっ", 1.2)
		else:
			_hurt(2.5 * dt)
	spark_t = maxf(spark_t - dt, 0.0)
	# 電気(電気の子は しびれない)
	if _charge_n > 0 and elem != 1:
		if _shock_t <= 0.0:
			say("ビリビリ", 1.0)
		_shock_t = 0.7
		_hurt(6.0 * dt)
	_shock_t = maxf(_shock_t - dt, 0.0)
	_update_drunk(dt)
	if hydration <= 0.0:
		_hurt(2.0 * dt)
	if food <= 0.0 and lifecycle:
		_hurt(1.5 * Genetics.STARVE_HURT * dt / pow(float(traits.get("starve", 1.0)), Genetics.STARVE_HURT))
	# 水温:平気な はんい(暑さ耐性・寒さ耐性で決まる)の外では 体調を くずす
	if submerged > 0.5 and lifecycle and state != State.FROZEN:
		var over := maxf(temp - ph_hot, 0.0) + maxf(ph_cold - temp, 0.0)
		if over > 0.0:
			_hurt(over * Genetics.HEAT_HURT * dt)
			if emote_t <= 0.0 and _rng.randf() < dt * 0.12:
				say("あつくて ぐったり…" if temp > ph_hot else "さむい…", 1.3)
	# マリンスノーのもと:食べた分と、水の中で生きている分
	if submerged > 0.5 and state != State.FROZEN and state != State.FAINT:
		snow_store += eaten * SNOW_PER_EATEN + dt * SNOW_BASAL * body_w() / 15.0 * (0.5 if baby else 1.0)
	# 酸素不足:水の中で 酸素が少ないと苦しい(元気が減る)
	if submerged > 0.5 and env_oxygen < 0.3:
		_hurt((0.3 - env_oxygen) * 12.0 * dt)
		if emote_t <= 0.0 and _rng.randf() < dt * 0.15:
			say("くるしい…", 1.4)
	# 水の中で落ち着いていると元気が戻る(おなかが空っぽだと戻らない)
	if submerged > 0.5 and temp < minf(40.0, ph_hot + 2.0) and temp > maxf(0.0, ph_cold - 2.0) and (food > 0.05 or not lifecycle) and hangover_t <= 0.0 and drunk < 0.8 and env_oxygen >= 0.3:
		hp = minf(hp + 3.0 * dt * (1.2 if personality == Trait.CALM else 1.0) * (0.5 if is_old() else 1.0) * mood_heal(), 100.0)
	if hp <= 0.0 and state != State.FAINT:
		state = State.FAINT
		_faint_t = 6.0
		hp = 0.0
		say("きゅう…", 2.0)


# ---------------- きもち(こころ)----------------

const MOOD_START := 65.0
const MOOD_LOW := 35.0           ## これより下は しょんぼり(しあわせ に なれない)
const MOOD_HIGH := 80.0          ## これより上は ごきげん
const MOOD_BASE := 60.0          ## 何もない時の きもち
const MOOD_RATE := 0.05          ## 目標へ 近づく速さ(1 秒あたり、差に対して。だいたい 20 秒で 6 割)
const MOOD_EV_FADE := 0.012      ## できごとの ぶんが うすれる速さ(1 秒あたり。1 分で 半分くらい)
const MOOD_NEAR := 45.0          ## 「近くの仲間」の きょり(セル)
const MOOD_CROWD := 7            ## これ以上 近くに いると きゅうくつ
const MOOD_NAMES := ["しょんぼり", "ふつう", "ごきげん"]


## いまの まわりから 決まる きもちの 目標への 影響:[[わけ, 大きさ], ...](大きさ 0 のものは 入れない)
func mood_factors() -> Array:
	var out: Array = []
	var p := personality
	# 仲間
	if near_n == 0:
		var v: float = { Trait.SOCIAL: -30.0, Trait.CALM: -2.0, Trait.TIMID: -10.0 }.get(p, -8.0)
		out.append(["ひとりぼっち", v])
	elif near_n >= MOOD_CROWD:
		out.append(["きゅうくつ(%d匹が すぐ そば)" % near_n, { Trait.TIMID: -18.0, Trait.SOCIAL: -3.0, Trait.CALM: -12.0 }.get(p, -9.0)])
	else:
		out.append(["仲間が そばにいる", 14.0 if p == Trait.SOCIAL else 7.0])
	if p == Trait.SOCIAL and friend != null and not friend.dead and friend.pos.distance_to(pos) < 30.0:
		out.append(["なかよしの %s と いっしょ" % friend.nickname, 8.0])
	# 隠れ家(水草の中)
	if is_hidden():
		out.append(["水草に かくれて 安心", 15.0 if p == Trait.TIMID else 5.0])
	elif p == Trait.TIMID and _night > 0.5 and near_n == 0:
		out.append(["夜の くらやみが こわい", -8.0])
	# おなか
	if lifecycle:
		if food < 0.15:
			out.append(["はらぺこ", -25.0 if p == Trait.GLUTTON else -14.0])
		elif food > 0.7:
			out.append(["おなか いっぱい", 12.0 if p == Trait.GLUTTON else 4.0])
	# 体
	if hp < 40.0 and state != State.FAINT:
		out.append(["体が つらい", -12.0])
	if submerged > 0.5 and (temp > ph_hot or temp < ph_cold):
		out.append(["水が あつい" if temp > ph_hot else "水が つめたい", -10.0])
	if submerged > 0.5 and env_oxygen < 0.3:
		out.append(["いきぐるしい", -15.0])
	# 水の きれいさ(そうじ役の エビ・貝が マリンスノーを 食べると きれいになる)
	if submerged > 0.5:
		if env_clean >= 0.75:
			out.append(["水が きれいで 気もちいい", 4.0 + 6.0 * (env_clean - 0.75) / 0.25])
		elif env_clean < 0.4:
			out.append(["水が よごれている", -4.0 - 10.0 * (0.4 - env_clean) / 0.4])
	if submerged < 0.3 and state != State.GRABBED:
		out.append(["水の外で 不安", -10.0])
	# 水の流れ:げんきな子は 流れが たのしい、のんびりな子は 落ちつかない
	var cur := current.length()
	if submerged > 0.5 and cur > 10.0 and p == Trait.LIVELY:
		out.append(["流れが たのしい", 10.0])
	elif submerged > 0.5 and cur > 26.0 and p == Trait.CALM:
		out.append(["流れが はやくて 落ちつかない", -8.0])
	# つかまれている
	if state == State.GRABBED:
		out.append(["つかまれている", 6.0 if p == Trait.LIVELY else (-20.0 if p == Trait.TIMID else -8.0)])
	# おもちゃ
	if toy_near and state == State.SWIM:
		out.append(["おもちゃが そばにある", 8.0 if p == Trait.LIVELY else 3.0])
	# けんか
	if rival != null:
		out.append(["%s と けんか中" % rival.nickname, -10.0])
	elif not grudge.is_empty():
		out.append(["%s に まだ おこっている" % "・".join(PackedStringArray(grudge.keys())), -5.0])
	# お酒
	if hangover_t > 0.0:
		out.append(["ふつかよい", -15.0])
	elif drunk > 0.15 and drunk < 0.8:
		out.append(["ほろよい", 10.0])
	return out


## きもちの 目標(まわりが このままなら だんだん ここへ)
func mood_target() -> float:
	var t := MOOD_BASE
	for f in mood_factors():
		t += float(f[1])
	return clampf(t, 0.0, 100.0)


## できごと(サメ・ばくはつ・わかれ・赤ちゃん など)で きもちが すぐ動く。why = "" なら わけは 書きかえない
func mood_event(amount: float, why: String) -> void:
	if dead:
		return
	# のんびりな子は つらい事を 気にしにくい
	if amount < 0.0 and personality == Trait.CALM:
		amount *= 0.6
	_mood_ev = clampf(_mood_ev + amount, -60.0, 40.0)
	mood = clampf(mood + amount * 0.5, 0.0, 100.0)
	if why != "":
		_mood_ev_why = why
		_mood_ev_t = 20.0


var _night: float = 0.0


func _update_mood(dt: float, world: Node) -> void:
	_night = world.night if world != null and "night" in world else 0.0
	# 体の できごと(はじまった時だけ)
	var shocked := _shock_t > 0.0
	if shocked and not _was_shocked:
		mood_event(-8.0, "ビリビリ しびれた")
	_was_shocked = shocked
	var burning := burning_t > 0.0
	if burning and not _was_burning and elem != 2:
		mood_event(-12.0, "やけど しそうだった")
	_was_burning = burning
	var faint := state == State.FAINT
	if faint and not _was_faint:
		mood_event(-15.0, "きぜつ した")
	_was_faint = faint
	# 食べると うれしい(くいしんぼうは とても)
	if eaten > 0:
		mood_event(minf(eaten * (1.0 if personality == Trait.GLUTTON else 0.5), 4.0), "")
	if dead or faint or state == State.FROZEN:
		return
	# できごとの ぶんは だんだん うすれる
	_mood_ev = move_toward(_mood_ev, 0.0, absf(_mood_ev) * MOOD_EV_FADE * dt + 0.05 * dt)
	_mood_ev_t = maxf(_mood_ev_t - dt, 0.0)
	var target := clampf(mood_target() + _mood_ev, 0.0, 100.0)
	var rate := MOOD_RATE * (0.8 if personality == Trait.CALM else 1.0)
	mood = clampf(mood + (target - mood) * minf(rate * dt, 1.0), 0.0, 100.0)
	# ときどき 気もちを 口に出す
	_mood_say_t -= dt
	if _mood_say_t <= 0.0:
		_mood_say_t = _rng.randf_range(14.0, 26.0)
		if emote_t <= 0.0 and submerged > 0.5:
			if mood < MOOD_LOW:
				say(["しょんぼり…", "はぁ…", "さみしいな…" if near_n == 0 else "なんだか つかれた…"][_rng.randi() % 3], 1.6)
			elif mood >= MOOD_HIGH and _rng.randf() < 0.6:
				say(["♪", "ごきげん〜", "るんるん♪"][_rng.randi() % 3], 1.3)


## 0 しょんぼり / 1 ふつう / 2 ごきげん
func mood_level() -> int:
	return 0 if mood < MOOD_LOW else (2 if mood >= MOOD_HIGH else 1)


## 元気の もどる速さの倍率(こころが 体にも ひびく):しょんぼり 0.6 〜 ごきげん 1.25
func mood_heal() -> float:
	return 0.6 if mood < MOOD_LOW else (1.25 if mood >= MOOD_HIGH else 1.0)


## ときめきの たまる速さの倍率:0.7(きもち 0)〜 1.3(きもち 100)
func mood_love() -> float:
	return 0.7 + 0.6 * mood / 100.0


## しあわせな子が くれる インクの倍率:0.75 + 0.5 × きもち(きもち 50 で 1、100 で 1.25)
func mood_ink() -> float:
	return 0.75 + 0.5 * mood / 100.0


## きもちの わけ(大きい順に いくつか)。できごとが 新しければ それも
func mood_reasons(n: int = 3) -> Array:
	var f := mood_factors()
	if _mood_ev_t > 0.0 and _mood_ev_why != "" and absf(_mood_ev) > 2.0:
		f.append([_mood_ev_why, _mood_ev])
	f.sort_custom(func(a: Array, b: Array) -> bool: return absf(a[1]) > absf(b[1]))
	return f.slice(0, n)


## おなかが すいて エサを さがす くらい(くいしんぼう・食欲の 高い子は 早め)
func wants_food() -> bool:
	return food < (0.85 if personality == Trait.GLUTTON else 0.65) + (float(traits["appetite"]) - 1.0) * Genetics.APPETITE_SEEK


# ---------------- けんか ----------------

const QUARREL_TEMPER := [0.3, 1.4, 1.2, 0.5, 0.6]   ## 性格ごとの おこりやすさ(のんびり・げんき・くいしんぼう・こわがり・さみしがり)
const QUARREL_MIN_HP := 35.0     ## けんかで ここより 元気が へったら「まいった」
const GRUDGE_TIME := 75.0        ## けんかの あと おこっている 秒


## おこりやすさ:性格 × きもち(しずむほど おこりっぽい)× きゅうくつ × はらぺこ
func temper() -> float:
	var t: float = QUARREL_TEMPER[personality]
	t *= clampf(1.0 + (55.0 - mood) / 35.0, 0.4, 2.5)
	if near_n >= MOOD_CROWD:
		t *= 1.8
	if lifecycle and food < 0.3:
		t *= 1.5
	if drunk > 0.3:
		t *= 1.6
	return t


## けんかを してもいい 状態(おとなで、水の中で 落ちついて 泳いでいる)
func can_quarrel() -> bool:
	return not dead and not baby and not grabbed and state == State.SWIM and submerged > 0.6 and rival == null \
			and quarrel_cd <= 0.0 and hp > QUARREL_MIN_HP + 15.0 and not brooding


func start_quarrel(o: Creature, why: String, dur: float) -> void:
	rival = o
	quarrel_t = dur
	quarrel_why = why
	idle_kind = ""
	_action_t = 0.0
	mood_event(-6.0, "%s と けんかした(%s)" % [o.nickname, why])
	say(["むっ!", "ぷんぷん!", "なにさ!", "やる気?"][_rng.randi() % 4], 1.2)


## how:"win" / "lose" / "draw" / "split"(はなされた)/ "calm"(なだめられた)
func end_quarrel(how: String) -> void:
	if rival == null:
		return
	var o := rival
	rival = null
	quarrel_t = 0.0
	quarrel_cd = 25.0
	grudge[o.nickname] = GRUDGE_TIME * (0.6 if personality == Trait.CALM else 1.0)
	match how:
		"win":
			mood_event(4.0 if personality == Trait.LIVELY else 1.0, "%s に けんかで かった" % o.nickname)
			say("ふんっ", 1.2)
		"lose":
			mood_event(-8.0, "%s に けんかで まけた" % o.nickname)
			say("まいった…", 1.4)
		"calm":
			grudge[o.nickname] = float(grudge[o.nickname]) * 0.5
			say("…わかったよ", 1.2)
		_:
			say("ふんだ", 1.2)


## おこっている相手と なかなおり
func make_up(o: Creature) -> void:
	grudge.erase(o.nickname)
	mood_event(10.0, "%s と なかなおりした" % o.nickname)


## 相手の 触手が 当たった
func take_slap(from: Creature, dmg: float) -> void:
	hp = maxf(hp - dmg / toughness, QUARREL_MIN_HP - 5.0)
	vel += (pos - from.pos).normalized() * 35.0
	pulse_t = 0.3
	if emote_t <= 0.0 or _rng.randf() < 0.4:
		say(["いたっ", "うぅ", "やったな!", "ぽかっ"][_rng.randi() % 4], 0.8)


# ---------------- 酔い ----------------

const DRUNK_TALK := ["ひっく", "ふにゃ〜", "いい気分♪", "♪〜", "ぐるぐる〜"]
const DRUNK_TALK_HEAVY := ["まだ のめるぞ〜", "ひっく! ひっく!", "せかいが まわる〜", "うぃ〜"]


func _update_drunk(dt: float) -> void:
	_drunk_peak = maxf(_drunk_peak, drunk)
	if drunk > 0.0:
		drunk = maxf(drunk - dt * 0.025, 0.0)
		# のみすぎると体にさわる
		if drunk > 0.8:
			_hurt((drunk - 0.8) * 4.0 * dt)
		# つぶれる
		if drunk >= 1.0 and state != State.FAINT and state != State.FROZEN:
			state = State.FAINT
			_faint_t = 8.0
			say("つぶれた… zzz", 2.5)
		# おしゃべり・ひっく
		if state == State.SWIM or state == State.LAND:
			_hic_t -= dt
			if _hic_t <= 0.0 and drunk > 0.2:
				_hic_t = _rng.randf_range(2.0, 5.0) / (0.5 + drunk)
				if emote_t <= 0.0:
					var lines: Array = DRUNK_TALK_HEAVY if drunk > 0.6 and _rng.randf() < 0.5 else DRUNK_TALK
					var t: String = lines[_rng.randi() % lines.size()]
					say(t, 1.2)
					if t.begins_with("ひっく"):
						vel += Vector2(0, -12.0)
						if drunk > 0.5:
							wants_hiccup = true
		# さめた:たくさん飲んだ子は二日酔い
		if drunk <= 0.1 and _drunk_peak > 0.7:
			_drunk_peak = 0.0
			hangover_t = 25.0
			say("あたま いたい…", 2.0)
		elif drunk <= 0.0:
			_drunk_peak = 0.0
	hangover_t = maxf(hangover_t - dt, 0.0)
	# 体のアルコールに火がつく(フィクション:よっぱらいは よく燃える)。水にもぐると消える
	if drunk > 0.4 and _hot_n > 0 and submerged < 0.7 and burning_t <= 0.0:
		burning_t = 3.0 + drunk * 3.0
		say("ぼっ! あちちち!", 1.5)
		pulse_t = 0.5
	if burning_t > 0.0:
		burning_t -= dt
		if elem != 2:
			_hurt(7.0 * dt)
		drunk = maxf(drunk - dt * 0.08, 0.0)   # アルコールが燃えて減る
		if submerged > 0.85:
			burning_t = 0.0
			say("じゅっ… ふぅ", 1.5)
		elif burning_t <= 0.0:
			say("きえた…", 1.2)


## 暑い時に、いちばん涼しい水のほうの向き(暑くなければ ZERO)。
## 体はゆっくり温まるので、まわりの水温(水流の場が持つ)でも暑さを感じる
func _cool_dir(world: Node) -> Vector2:
	var field = world.get("current_field")
	var here: float = field.temp_at(pos) if field != null else NAN
	var feel := temp if is_nan(here) else maxf(temp, here)
	if feel > 32.0 and not _was_hot:
		_was_hot = true
		say("あつい〜", 1.2)
	elif feel < 27.0 and _was_hot:
		_was_hot = false
		say("ひんやり〜", 1.4)
	if feel <= 29.0 or field == null:
		return Vector2.ZERO
	var best := Vector2.ZERO
	var best_t: float = feel
	for k in 8:
		var d := Vector2.from_angle(k * TAU / 8.0)
		for r in [14.0, 30.0]:
			var t: float = field.temp_at(pos + d * r)
			if not is_nan(t) and t < best_t - 0.8:
				best_t = t
				best = d
	return best


## 酔って ふらふら:泳ぐ向きを ぐらつかせる
func _drunk_dir(dir: Vector2) -> Vector2:
	if drunk <= 0.15:
		return dir
	return dir.rotated(_rng.randf_range(-1.0, 1.0) * PI * minf(drunk, 1.0) * 0.8)


func drunk_label() -> String:
	if burning_t > 0.0:
		return "もえてる!"
	if drunk >= 1.0:
		return "つぶれた"
	if drunk >= 0.6:
		return "よっぱらい"
	if drunk >= 0.25:
		return "ほろよい"
	if hangover_t > 0.0:
		return "二日酔い"
	return ""


# ---------------- 一生 ----------------

func _update_life(dt: float) -> void:
	just_grew = false
	if not lifecycle:
		food = 0.7
		return
	# おなか
	food = maxf(food - dt / (80.0 if baby else 100.0) * _hunger_mult(), 0.0)
	if eaten > 0 and state != State.FAINT:
		food = minf(food + eaten * (0.05 if personality == Trait.GLUTTON else 0.04) * ph_gain, 1.0)
		if emote_t <= 0.2:
			say("もぐもぐ", 0.8)
	_hungry_say_t -= dt
	if food < (0.35 if personality == Trait.GLUTTON else 0.2) and _hungry_say_t <= 0.0 and state != State.FAINT:
		_hungry_say_t = 6.0
		say("おなかすいた", 1.5)
	# 成長
	if baby and food > 0.25 and state != State.FAINT:
		grow += dt / GROW_TIME * ph_grow
		if grow >= 1.0:
			set_baby(false)
			just_grew = true
			say("おとなになった!", 2.0)
	# 繁殖:雄は元気でおなかいっぱいの状態が続くと水に精子を出す(さみしがりは仲間が近いと早い)
	if sex == Sex.MALE and not baby and is_happy() and food > 0.6 and submerged > 0.5:
		var near := personality == Trait.SOCIAL and friend != null and friend.pos.distance_to(pos) < 30.0
		_breed_t += dt * (1.35 if near else 1.0) * mood_love()
		if _breed_t >= SPAWN_TIME * ph_breed:
			_breed_t = 0.0
			wants_spawn = true
			food -= 0.12 * pow(float(traits["fertility"]), Genetics.FERT_COST)
	# 雌は受精した卵を抱いて育て、赤ちゃんを放す(気絶している間は育たない)
	if brooding and state != State.FAINT:
		_brood_t += dt
		if _brood_t >= BROOD_TIME:
			brooding = false
			wants_baby = true
			babies_due = 2 if _rng.randf() < ph_twin else 1
			food = maxf(food - 0.3 * babies_due * pow(float(traits["fertility"]), Genetics.FERT_COST), 0.0)
	# 年を とる:寿命を こえると 少しずつ 弱り、いつか おほしさまになる(1 日ごとに なりやすい)
	life_t += dt
	if is_old() and state != State.GRABBED:
		var over_days := (life_t - life_max) / 60.0
		if _rng.randf() < dt * Genetics.OLD_DEATH * (1.0 + over_days):
			cause = "old"
			dead = true
			return
	# 気絶したまま、つらい状態が続くと死ぬ
	if state == State.FAINT:
		var harsh := temp > 50.0 or temp < -3.0 or (hydration <= 0.0 and submerged < 0.3) \
				or food <= 0.0 or (_charge_n > 0 and elem != 1) or load >= 6
		_doom = _doom + dt / toughness if harsh else maxf(_doom - dt * 0.5, 0.0)
		if _doom >= DOOM_TIME:
			dead = true
	else:
		_doom = 0.0


## いまの つらさ(0..1)。気絶中に表示する
func doom_ratio() -> float:
	return clampf(_doom / DOOM_TIME, 0.0, 1.0)


# ---------------- 行動 ----------------

func _decide(dt: float, gv: Vector2, world: Node) -> void:
	_danger_t = maxf(_danger_t - dt, 0.0)
	_avoid_t = maxf(_avoid_t - dt, 0.0)
	play_cd = maxf(play_cd - dt, 0.0)
	quarrel_cd = maxf(quarrel_cd - dt, 0.0)
	for k in grudge.keys():
		grudge[k] = float(grudge[k]) - dt
		if grudge[k] <= 0.0:
			grudge.erase(k)
	# 速い流れに運ばれていると、ときどき声が出る
	if current.length() > 26.0 and submerged > 0.5 and emote_t <= 0.0 and _rng.randf() < dt * 0.35:
		say("ながされる〜" if _rng.randf() < 0.6 else "わ〜い", 1.2)
	if grabbed:
		state = State.GRABBED
		return
	if state == State.GRABBED:
		state = State.LAND
	if state == State.FROZEN:
		return
	if state == State.FAINT:
		_faint_t -= dt
		if _faint_t <= 0.0 and temp < 45.0 and temp > 0.0 and (hydration > 0.1 or submerged > 0.3) and food > 0.0:
			hp = 35.0
			state = State.LAND
			say("…はっ", 1.2)
		return
	if _shock_t > 0.0:
		state = State.SHOCKED
		return

	var in_water := submerged > 0.35
	_buried_t = _buried_t + dt if load >= 6 else 0.0
	if load >= 6:
		state = State.BURIED
	elif (_hot_n > 0 and elem != 2) or temp > (36.0 if personality == Trait.TIMID else 42.0) + (25.0 if elem == 2 else 0.0) or _danger_t > 0.0:
		state = State.FLEE
	elif in_water:
		state = State.SWIM
	else:
		state = State.LAND

	# 性格のひとこと(落ち着いている時だけ)
	_chat_t -= dt
	if _chat_t <= 0.0:
		_chat_t = _rng.randf_range(18.0, 40.0)
		if state == State.SWIM and emote_t <= 0.0 and hp > 50.0:
			var lines: Array = TRAIT_LINES[personality]
			say(lines[_rng.randi_range(0, lines.size() - 1)], 1.4)

	_action_t -= dt
	if _action_t > 0.0:
		return
	var up := -gv
	match state:
		State.BURIED:
			# もがくほど強くなる
			_action_t = 0.45
			vel += up * minf(30.0 + _buried_t * 12.0, 90.0) + Vector2(_rng.randf_range(-15, 15), 0)
			pulse_t = 0.3
			if emote_t <= 0.0:
				say("むぎゅ", 1.0)
		State.FLEE:
			_action_t = 0.5
			var scared := _danger_t > 0.0
			var away := (pos - _danger).normalized() if scared else (_hot_dir if _hot_dir != Vector2.ZERO else up)
			_stroke((away + up * (0.0 if in_water else 0.6)).normalized() * swim_power * (1.6 if personality == Trait.TIMID else 1.3))
			pulse_t = 0.35
			if emote_t <= 0.0:
				say(DANGER_LINES.get(_danger_kind, DANGER_LINES["shark"]) if scared else "あちち", 1.0)
		State.SWIM:
			# あくび・うとうと・のび・手をふる 間は その場で(泳がない)
			if idle_kind in IDLE_HOLD:
				_action_t = 0.25
				return
			_action_t = _rng.randf_range(0.8, 1.6) * _act_mult()
			var dir := Vector2.from_angle(_rng.randf() * TAU)
			# 水面に出そうなら下か横へ
			if _liquid_above == 0 and dir.dot(up) > 0.0:
				dir -= up * dir.dot(up) * 1.6
			# 沈みすぎないよう、少し上向きを好む
			dir += up * 0.35
			# さみしがりは仲間のそばへ
			if personality == Trait.SOCIAL and friend != null:
				var tf := friend.pos - pos
				if tf.length() > 18.0:
					dir = tf.normalized() * 1.2 + dir * 0.5
			# おなかが空いていたらエサのほうへ(くいしんぼうは早めに探す)。
			# 少し空いているだけでも、近く(SNACK_RANGE)に エサが あれば つまみに行く
			var hungry := wants_food()
			var snack := not hungry and food < SNACK_BELOW
			if hungry or snack:
				_food_search_t -= _action_t
				# いまの目あての エサが なくなったら すぐ 探しなおす
				if _food_target != null and not world.food_at(_food_target):
					_food_target = null
					_food_search_t = 0.0
				if _food_search_t <= 0.0:
					_food_search_t = (1.0 if hungry else 2.5) / clampf(float(traits["appetite"]), 0.6, 1.6)
					var found: Variant = world.nearest_food(pos, half_size.length() + 4.0, INF if hungry else SNACK_RANGE)
					# 目あてが まだ あって、新しいほうが そんなに近くなければ 目あてを 変えない(あっちこっち しないように)
					if found != null and (_food_target == null
							or (found as Vector2).distance_to(pos) < (_food_target as Vector2).distance_to(pos) * 0.75):
						_food_target = found
					elif found == null:
						_food_target = null
				if _food_target != null:
					var tf: Vector2 = (_food_target as Vector2) - pos
					var dist := tf.length()
					if dist > 1.0:
						# ほぼ まっすぐ エサへ。ひと かきの間を みじかく(はらぺこほど せかせか)
						dir = tf.normalized() * 2.5 + dir * 0.25
						_action_t = _rng.randf_range(0.4, 0.6) * sqrt(_act_mult()) * (0.8 if food < 0.25 else 1.0)
						_seek_pw = 1.25 if food < 0.25 else 1.1
						# エサの すぐそばでは 行きすぎないよう やさしく
						if dist < half_size.x + 4.0:
							_seek_pw = 0.45
							_action_t *= 1.4
					if emote_t <= 0.0 and hungry and food < 0.3 and _rng.randf() < 0.15:
						say("ごはん!", 0.9)
			else:
				_food_target = null
			# おもちゃで あそぶ(おなかが すいていて エサが 見つかっている時は ごはんが 先)
			if play_toy != 0 and (not hungry or _food_target == null):
				var tp := play_point - pos
				if tp.length() > 1.0:
					dir = tp.normalized() * 2.4 + dir * 0.2
					_action_t = _rng.randf_range(0.35, 0.55)
					_seek_pw = 1.2 if tp.length() > 12.0 else 0.8
			# 暑い:まわりの水温をくらべて、涼しいほうへ(とても暑いと ごはんより優先)
			var cool := _cool_dir(world)
			if cool != Vector2.ZERO:
				dir = cool * (2.2 if _was_hot else 1.2) + dir * 0.4
			# けんか:相手のまわりを ぐるぐる しながら 触手が届く所へ
			if rival != null:
				var tr := rival.pos - pos
				var want := whip_reach() * 0.75
				var side := Vector2(-tr.y, tr.x).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
				dir = (tr.normalized() * (2.0 if tr.length() > want else -0.6) + side * 0.8).normalized()
				_action_t *= 0.45
				_seek_pw = 1.0
			# おこっている相手からは はなれる
			elif _avoid_t > 0.0:
				dir = (pos - _avoid).normalized() * 1.5 + dir * 0.5
			# サメに立ち向かう:触手が届く所まで近づく
			if _foe_t > 0.0:
				var tf := _foe - pos
				if tf.length() > 4.0:
					dir = tf.normalized() * 2.0 + dir * 0.2
					_action_t *= 0.5
			dir = _drunk_dir(dir.normalized())
			var pw := swim_power * _seek_pw * (1.0 if hydration > 0.3 else 0.6)
			_seek_pw = 1.0 * (0.6 if hangover_t > 0.0 else 1.0) * (0.8 if is_old() else 1.0)
			# よっぱらいは せかせか ふらふら
			if drunk > 0.25:
				_action_t *= 1.0 - minf(drunk, 1.0) * 0.4
			# 燃えている子は あわてて下へ(水にもぐって消したい)
			if burning_t > 0.0:
				dir = (-up + dir * 0.3).normalized()
				pw *= 1.6
			_stroke(dir * pw)
			pulse_t = 0.35
		State.LAND:
			_action_t = _rng.randf_range(1.0, 1.8) * _act_mult()
			if not grounded:
				_action_t = 0.2
				return
			_search_t -= 1.0
			if _search_t <= 0.0 or _water_target == null:
				_search_t = 2.0
				_water_target = world.nearest_liquid(pos)
			var side := Vector2(-up.y, up.x)
			var s := _rng.randf_range(-1.0, 1.0)
			if _water_target != null:
				var to: Vector2 = (_water_target as Vector2) - pos
				s = signf(to.dot(side))
			vel += up * 34.0 + side * s * 26.0
			pulse_t = 0.35
			if hydration < 0.5 and emote_t <= 0.0:
				say("みず…", 1.2)


# ---------------- 物理 ----------------

func _physics(dt: float, gv: Vector2, ext: Vector2, pr: PackedInt32Array) -> void:
	var down_k := DIRS.find(gv)
	var rho := density * (0.92 if state == State.FROZEN else 1.0)
	var rho_l := _liquid_density(pr) if pr.size() >= FallingSandSim.PROBE_FIELDS else 1.0
	# 重力と浮力
	var buoy := submerged * rho_l / rho
	vel += gv * G * (1.0 - buoy) * dt
	# 千鳥足ならぬ千鳥泳ぎ:左右に ゆらゆら
	if drunk > 0.25 and state == State.SWIM:
		vel.x += sin(age * 2.7 + float(look_seed % 7)) * minf(drunk, 1.0) * 26.0 * dt
	# 羽のある子は、水の外では羽ばたいて ふわりと落ちる
	if wing > 0 and submerged < 0.3 and not grabbed and state != State.FAINT and state != State.FROZEN:
		var fall := vel.dot(gv)
		if fall > 24.0:
			vel -= gv * (fall - 24.0) * minf(dt * 5.0, 1.0)
	# 風などは水の中ではあまり効かない
	vel += ext * (1.0 - submerged * 0.7) * dt
	# 上に積もった粉に押される
	vel += gv * minf(load, 40) * 1.5 * dt
	# 抵抗(水の中では まわりの水に対して。流れがあれば運ばれる)
	var flow := current * submerged * ph_flow
	vel = flow + (vel - flow) * exp(-(0.4 + 3.5 * submerged) * dt)

	if grabbed:
		vel = (grab_target - pos) * 14.0

	# 接触:固体の面にはめり込まない。粉は下なら乗れる、横・上なら押しのけながら進む
	grounded = false
	for k in 4:
		var d := DIRS[k]
		var into := vel.dot(d)
		var st := _contact_static[k]
		var pw := _contact_powder[k]
		if k == down_k and st + pw >= 3:
			grounded = true
		if into <= 0.0:
			continue
		if st >= 2:
			vel -= d * into * (1.15 if not grabbed else 1.0)
		elif pw >= 2:
			if k == down_k:
				vel -= d * into
			else:
				# 粉の中は重いが、もがけば少しずつ進める(押しのけた粉は体の後ろへ回る)
				var rate := pw * (2.0 if state != State.BURIED else 0.8)
				vel -= d * into * minf(rate * dt, 0.9)
	if grounded and not grabbed:
		var tangent := vel - gv * vel.dot(gv)
		vel -= tangent * minf(dt * 5.0, 1.0)

	# 壁にめり込んでいたら押し戻す
	if pr.size() >= FallingSandSim.PROBE_FIELDS and pr[22] > 2:
		var bc := Vector2(pr[23], pr[24]) / pr[22]
		var out := (pos - bc).normalized()
		pos += out * minf(pr[22] * 0.06, 1.2)
		var into_wall := vel.dot(-out)
		if into_wall > 0.0:
			vel += out * into_wall

	vel = vel.limit_length(MAX_SPEED)
	pos += vel * dt


# ---------------- 保存 ----------------

## 遺伝情報と 個体の記録を 辞書にする(保存用)
func to_dict() -> Dictionary:
	return { "v": 2, "genes": genes.duplicate(true), "sex": sex, "nickname": nickname, "generation": generation,
		"look_seed": look_seed, "life_t": life_t, "born_day": born_day, "children": children,
		"father": father_name, "mother": mother_name, "baby": baby, "grow": grow, "mutations": mutations.duplicate(true),
		"origin": origin }


## セーブ・ロード用:to_dict(遺伝子・名前・家族)に くわえて いまの ようす(位置・おなか・元気・体温・卵 など)
const STATE_KEYS := ["pos", "vel", "food", "hp", "temp", "hydration", "submerged", "snow_store", "state", "age",
	"_breed_t", "brooding", "_brood_t", "_mate_genes", "_mate_name", "_mate_gen", "babies_due",
	"drunk", "_drunk_peak", "hangover_t", "burning_t", "_faint_t", "env_oxygen", "mood", "_mood_ev", "_mood_ev_why", "_mood_ev_t",
	"grudge", "quarrel_cd"]


func save_state() -> Dictionary:
	var d := to_dict()
	var s := {}
	for k in STATE_KEYS:
		var v: Variant = get(k)
		s[k] = v.duplicate(true) if v is Dictionary else v
	d["now"] = s
	return d


func load_state(d: Dictionary) -> void:
	from_dict(d)
	var s: Dictionary = d.get("now", {})
	for k in s:
		if k in STATE_KEYS:
			set(k, s[k])


## 辞書から もどす。古い記録で 足りない遺伝子は ふつうの ばらつきで おぎなう(ensure_genes)
func from_dict(d: Dictionary) -> void:
	genes = (d.get("genes", {}) as Dictionary).duplicate(true)
	sex = int(d.get("sex", sex))
	nickname = String(d.get("nickname", nickname))
	generation = int(d.get("generation", 1))
	look_seed = int(d.get("look_seed", look_seed))
	born_day = int(d.get("born_day", 0))
	children = int(d.get("children", 0))
	father_name = String(d.get("father", ""))
	mother_name = String(d.get("mother", ""))
	origin = String(d.get("origin", ""))
	mutations = (d.get("mutations", []) as Array).duplicate(true)
	grow = float(d.get("grow", 0.0))
	baby = bool(d.get("baby", false))
	express()
	life_t = float(d.get("life_t", life_max * 0.2))
