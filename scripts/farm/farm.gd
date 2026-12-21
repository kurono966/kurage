class_name KurageFarm
extends Node2D
## くらげ牧場。水そうで くらげちゃんを育てて増やす。
##   - くらげはおなかが空くとエサを食べ、赤ちゃんは育ち、しあわせなおとなは赤ちゃんを産む
##   - しあわせなくらげが多いほどインクが増える。インクで物質(エサ・水・屋根の材料など)を置ける
##   - いつも風がふいていて、向きと強さが少しずつ変わる(砂・水面・空中の物・陸のくらげが流される)
##   - 毎日、天気や事件(熱波・寒波・かみなり・砂あらし・水もれ・噴火・強風・地震・大雨・にわかサメ)が予報のあとにやってくる。
##     インクの限られた物質で環境を整えて、くらげを守る
##   - くらげがみんな おほしさまになったら おしまい。何日つづいたか、何匹まで増えたかが記録になる
##   - 水そうの中身(水の深さ・砂の地形・岩・石)はシード値から作る(TankGen)。同じシードなら同じ水そうになる

const Shockwave := preload("res://scripts/shockwave.gd")
const BrushCursor := preload("res://scripts/brush_cursor.gd")
const TankGen := preload("res://scripts/farm/tank_gen.gd")
const SharksScript := preload("res://scripts/creatures/sharks.gd")
const CrabsScript := preload("res://scripts/creatures/crabs.gd")
const EcosystemScript := preload("res://scripts/farm/ecosystem.gd")
const PopulationScript := preload("res://scripts/farm/population.gd")
const CurrentViewScript := preload("res://scripts/farm/current_view.gd")
const MoverScript := preload("res://scripts/farm/mover.gd")
const PowerScript := preload("res://scripts/farm/power.gd")
const ToysScript := preload("res://scripts/farm/toys.gd")
const CleanersScript := preload("res://scripts/creatures/cleaners.gd")
const FarmSave := preload("res://scripts/farm/farm_save.gd")
const RescueScript := preload("res://scripts/farm/rescue.gd")
const ResearchScript := preload("res://scripts/farm/research.gd")
const ViewerScript := preload("res://scripts/farm/viewer.gd")
const GlowMusicScript := preload("res://scripts/farm/glow_music.gd")
const JournalScript := preload("res://scripts/farm/journal.gd")
const WeatherScript := preload("res://scripts/farm/weather.gd")
const DiagnosisScript := preload("res://scripts/farm/diagnosis.gd")
const MemorialScript := preload("res://scripts/farm/memorial.gd")
const CELL := SimView.CELL_SCALE
const SAVE_PATH := "user://farm.cfg"
## 世界の広さ(セル)。画面(480×270)より広く、カメラで拡大縮小・移動して見る。
## 横に長い(水そうの外にも壊れない床が両はしの近くまで続く)。くらげの体のドットは横 4096・縦 1024 セルまで
const WORLD := Vector2i(2304, 432)
## 壊れない床を世界の両はしから何セル手前で止めるか(その先は奈落)
const FLOOR_MARGIN := 6.0
## 水そうの大きさ(セル)と、床の下に残す奈落の高さ
const TANK_W := 384.0
const TANK_H := 157.0
const ABYSS_BELOW := 24.0
## 壊れない床の厚み(セル)。上の 4 行が水そうの底、残りは その下へ のびる(すり抜け防止)
const FLOOR_THICK := 12.0
## カメラ:拡大の上限、ホイール1回の倍率、キーでの移動の速さ(画面ピクセル/秒)、上の帯の高さ
const ZOOM_MAX := 3.0
const ZOOM_STEP := 1.15
const PAN_SPEED := 1100.0
const HUD_HEIGHT := 104.0
## かみなりが固体をえぐる半径(セル)と強さ(木は 255 で砕ける。丈夫さで割る)
const LIGHTNING_RADIUS := 4.5
const LIGHTNING_DEPTH := 10.0
const LIGHTNING_DAMAGE := 600
## 避雷針:まわりより高く突き出た金属は、先端から 45° の円すいの中に落ちるかみなりを引き寄せる(左右は最大この距離まで)
const ROD_REACH := 80.0

enum Tool { MATERIAL, ERASE, GRAB, INSPECT, CURRENT, MOVE, REPAIR }

## [物質名, 1セルあたりのインク]
const MATERIALS := [
	["food", 0.6], ["daphnia", 0.6], ["plankton", 0.4], ["water", 0.3], ["alcohol", 0.6], ["leaf", 0.3], ["plant", 0.6], ["sand", 0.4], ["wood", 0.8], ["stone", 0.8],
	["ice", 1.5], ["metal", 2.0], ["glass", 2.5], ["mesh", 1.5], ["lava", 3.0], ["bedrock", 1.6], ["fire", 1.0], ["oil", 0.5],
	# 装置は 1 台の値段(セルごとではない)
	["generator", 500.0], ["battery", 100.0], ["heater", 200.0], ["relay", 50.0], ["solar", 300.0], ["air_pump", 150.0], ["flow_pump", 180.0], ["feeder", 200.0],
	# おもちゃも 1 こ の値段
	["toy_ball", 80.0], ["toy_tunnel", 60.0],
	# そうじ役も 1 匹 の値段
	["shrimp", 120.0], ["clam", 100.0],
]
## 上の帯の分類(親カテゴリ → 物質)。数字キー 1〜 で分類をえらび、同じキーをもう一度押すと中の物質を順に切りかえる
const CATEGORIES := [
	{ "label": "エサ", "items": ["food", "daphnia"] },
	{ "label": "液体", "items": ["water", "alcohol", "lava"] },
	# 粉体:落ちて積もる物(砂・石つぶ・落ち葉)。固体:その場から動かない物
	{ "label": "粉体", "items": ["sand", "stone", "leaf"] },
	# ふるい:液体と気体だけが ぬける あみ(エサや砂は 止まる)
	{ "label": "固体", "items": ["wood", "bedrock", "ice", "metal", "glass", "mesh"] },
	{ "label": "植物", "items": ["plant", "plankton"] },
	# 火:置いた所で燃え、木・落ち葉・乾いた水草・油に燃えうつる。油は水に浮き、火がつくと 水面で燃えつづける
	{ "label": "火", "items": ["fire", "oil"] },
	# 装置:かみなり発電。発電機(避雷針つき)が かみなりを受けて ⚡ を 蓄電池に ためる。蓄電池をクリックして インクに変える
	{ "label": "装置", "items": ["generator", "solar", "battery", "heater", "air_pump", "flow_pump", "relay", "feeder"] },
	# おもちゃ:くらげが あそぶ(つかむツールで 動かせる・消すツールで クリックすると しまう)
	{ "label": "おもちゃ", "items": ["toy_ball", "toy_tunnel"] },
	# そうじ:底の よごれ(マリンスノー)や エサの残りを 食べる なかま。水が きれいだと くらげの きもちが よくなる
	{ "label": "そうじ", "items": ["shrimp", "clam"] },
]
## 消すと 1セルあたりこれだけインクが戻る。いちばん安い物質(砂 0.4)より少なくして、置いて消すだけで増やせないようにする。
## (GPU は消したセルの数しか数えていないので、物質ごとには変えていない)
const ERASE_REFUND := 0.2
## 水流ツール:押している間のインク(毎秒)・流れの速さの上限(セル/秒)・届く半径
const CURRENT_INK := 3.0       # 半径 25 セルの時。半径に比例
const CURRENT_MAX := 50.0
const CURRENT_RADIUS := 16.0    # ブラシの太さ × 3 を足す(ふつうの太さ 3 で 25 セル)
const CURRENT_DRAG_MIN := 1.5   # これより ゆっくりのマウスの動きは 向きを変えない(手ぶれ)
const CURRENT_GRIP := 30.0      # 押した所の流れが ねらいの速さに 近づく速さ(1 秒あたり)
const INK_LOCK_TIME := 1.0     # インクが 0 になったら、この秒数は置くのも消すのもできない
## なおすツール:もどした かべ 1 セルの インク(金属を 置くより 安い)
const REPAIR_COST := 0.5
## こさめ:出来事の ない 日の この時刻に、水が はじめの 量の DRIZZLE_LOW より 少なければ DRIZZLE_CHANCE で ふる。
## DRIZZLE_LEN 秒 または はじめの 量の DRIZZLE_STOP まで もどったら やむ
const DRIZZLE_START := 30.0
const DRIZZLE_LEN := 20.0
const DRIZZLE_LOW := 0.95
const DRIZZLE_STOP := 0.98
const DRIZZLE_CHANCE := 0.75
## 置く音の高さ(物質ごと)
const PLACE_PITCH := { "food": 1.3, "plankton": 1.5, "water": 0.85, "alcohol": 1.1, "leaf": 1.4, "plant": 1.25, "sand": 1.0, "wood": 0.9, "stone": 0.7,
		"ice": 1.5, "metal": 1.8, "glass": 1.65, "mesh": 1.7, "lava": 0.6, "bedrock": 0.55, "fire": 0.75, "oil": 0.8 }
## ふきだし → 効果音
const EMOTE_SFX := { "もぐもぐ": "eat", "ビリビリ": "zap", "あちち": "ouch", "!!": "ouch", "❄": "freeze",
		"きゅう…": "faint", "むぎゅ": "squish", "…はっ": "ready", "ぷはっ": "ready",
		"すき〜♡": "ready", "ハート キャッチ♡": "grow" }
const INK_MAX := 2500.0
## くらげが はじめて INK_GROW_FROM 匹以上になるたびに(これまでの最多を こえるたびに)インクの最大値が ふえる。
## 減っても もどらない(このゲームの間)
const INK_GROW_FROM := 6
const INK_GROW := 100.0
const INK_START := 1200.0
const INK_BASE := 5.0          # 毎秒(くらげがいなくても少しずつ増える)
const INK_PER_HAPPY := 4.0     # しあわせなくらげ1匹につき毎秒

const DAY_LENGTH := 60.0
const EVENT_START := 22.0      # 1日のうち、出来事が始まる時刻
const WARN_TIME := 10.0        # 予報が出てから始まるまで
## 一日の時間帯 [名前, 表示, はじまり(1日を 1 として)]。1日 60 秒なら 朝 0〜9 秒・昼 〜36 秒・夕方 〜45 秒・夜 〜60 秒。
## 夜が明けると 次の日の朝になる
const PHASES := [["morning", "朝", 0.0], ["noon", "昼", 0.15], ["evening", "夕方", 0.6], ["night", "夜", 0.75]]
const PHASE_ICON := { "morning": "☀", "noon": "☀", "evening": "☀", "night": "☾" }
const PHASE_COL := { "morning": Color(1.0, 0.8, 0.55), "noon": Color(1.0, 0.95, 0.6), "evening": Color(1.0, 0.6, 0.45), "night": Color(0.7, 0.78, 1.0) }
## 気温の ずれ:夜は これだけ 下がり、昼は これだけ 上がる(出来事の気温にも足す)
const NIGHT_CHILL := -3.0
const NOON_WARM := 2.0
const FOOD_INTERVAL := 14.0    # 自然に流れてくるエサの間隔(これだけでは足りない)

## 出来事 [名前, 予報の説明, 色, 何日目から]
const EVENTS := {
	"heat": ["あつい日", "日ざしで水面が熱くなる(底は涼しい)。屋根で日かげを作る・水流で底の冷たい水をかき混ぜる・氷で冷やす。ガラスの屋根は温室になって逆効果", Color(1.6, 0.7, 0.3), 2],
	"cold": ["さむい日", "水面から凍っていく。溶岩で温めよう", Color(0.6, 0.9, 1.6), 2],
	"sand": ["砂あらし", "空から砂と石がふってくる。屋根をつくろう", Color(1.4, 1.1, 0.6), 2],
	"thunder": ["かみなり", "水に落ちるとしびれる。屋根で受けるか、床につないだ金属の柱(避雷針)を水にふれないように高く立てよう", Color(1.2, 1.3, 2.0), 3],
	"leak": ["水もれ", "水そうに穴があく。ふさごう", Color(0.5, 0.8, 1.6), 3],
	"volcano": ["噴火", "空から溶岩がふってくる。受け止めてそらそう", Color(1.8, 0.5, 0.2), 4],
	"gale": ["強風", "強い風で砂や水が飛ばされ、陸のくらげは吹き飛ぶ。かべで風よけをつくろう。落ち葉も舞いこむ(水に落ちると、やがてエサになる)", Color(0.75, 1.5, 1.2), 3],
	"rain": ["大雨", "空から雨がふって水がふえる。あふれると くらげが外へ流されるかも。屋根でふせぐか、水を消してへらそう", Color(0.55, 0.75, 1.5), 2],
	"shark": ["にわかサメ", "空からサメがふってくる! くらげを食べてしまう。屋根で受けるか、つかんで水から出そう(溶岩や電気も苦手)", Color(0.7, 0.85, 1.4), 3],
	"bomb": ["爆弾低気圧", "空から爆弾がふってくる! 何かに当たると、少しして爆発する(水の中では ゆっくり しずむ)。屋根で受け止めよう(屋根は こわれる)。くらげは水草に隠れると やりすごせる", Color(1.7, 0.8, 0.5), 4],
	"crab": ["蟹曜日", "空からカニが ふってくる! カニは そのまま水そうに住みつき、底に落ちたエサやプランクトンを横取りして食べる。数が多すぎたら つかんで外へ出そう(溶岩に落ちると ゆであがる)", Color(1.6, 0.6, 0.45), 2],
	"wildfire": ["山火事", "風に のって 火の粉が とんでくる! 木の屋根・落ち葉・乾いた水草・油に燃えうつり、煙が水面を おおうと 水に酸素が とけにくくなる。金属・ガラス・石の屋根で受けるか、水をかけて消そう(火は 消すツールでも消せる)", Color(1.8, 0.7, 0.3), 3],
	"quake": ["地震", "大きくゆれて、置いた物にひびが入る(金属はじょうぶ)。水そうにも穴があくかも", Color(1.5, 1.05, 0.7), 3],
}

## 地震の地面の横ゆれの強さ(重力に対する比。本震で これくらい)
const QUAKE_ACCEL := 0.12
## 重力(1 セル = 1 cm として cm/秒²)と、水のゆれの減衰の大きさ(水は小さい)
const GRAVITY_CM := 980.0
const SLOSH_DAMPING := 0.05

## ふだんの風の強さの上限(sim.wind。1 で軽い物がほぼ毎ステップ流される)
const BREEZE_MAX := 0.22
## 風の向きが変わる速さ・強さがゆらぐ速さ
const BREEZE_TURN := 0.012
const BREEZE_GUST := 0.2

@onready var display: TextureRect = $Display
@onready var popups: Node2D = $Popups
@onready var brush_cursor: Node2D = $BrushCursor
@onready var hud: FarmHUD = $HUD

var sim: FallingSandSim
var creatures: CreatureWorld
var sharks: Node2D   # sharks.gd(にわかサメ)
var crabs: Node2D    # crabs.gd(蟹曜日。住みつく)
var cleaners: Node2D # cleaners.gd(そうじ役の エビ・貝。インクで置く)
## 水流の場と、それを見せる表示(current_view.gd)
var current: CurrentField
var current_view: Node2D
## 水流ツール:ドラッグの向き(なめらかにしたもの)と、前のフレームのマウスの位置
var _current_dir: Vector2 = Vector2.ZERO
var _current_prev: Variant = null
var _current_pushing: bool = false   # 水流ツールで 押している(矢印を出す)
## ステータスを出している生き物(Creature か サメの Dictionary。なければ null)と、カメラで追いかけるか
var _selected: Variant = null
## 開発者モード(F1)をこの回で使ったか(使ったら記録を残さない)
var _dev_used: bool = false
var _follow: bool = false
var rng := RandomNumberGenerator.new()
var tool: int = Tool.MATERIAL
var material_name: String = "food"
var ink: float = INK_START
## このゲームで いちばん多かった くらげの数(インクの最大値に使う)
var _peak_pop: int = 0

## いまの水そうのシード値
var tank_seed: int = 0
## 水そうのテーマの名前(森の池など)と、そのテーマの気温(事件のないときの気温)
var theme_name: String = ""
var _base_ambient: float = 20.0
## エアストーンの位置(泡の柱で上向きの水流を起こす)
var _air_stones: Array[Vector2] = []
## エアポンプが ふやしている 酸素の とけこみ(エアストーンの数と 同じ はかり)
var _pump_boost: float = 0.0
var _air_check_t: float = 0.0
## エアストーンの泡の柱の水流の速さ
const AIR_LIFT := 16.0
var day: int = 1
var day_t: float = 0.0
var event_id: String = ""        # 今日の出来事(予報が出てから終わるまで)
var event_active: bool = false
var event_left: float = 0.0
var event_len: float = 1.0
var over: bool = false

# 水そうの形(セル)
var tank_l: float
var tank_r: float
var tank_top: float
var water_top: float
var floor_y: float

var max_pop: int = 0
var born_count: int = 0
## この回で いちばん長い触手(赤ちゃんが こえると「新記録」)と、これまでの最長(セーブ)
var tent_record: float = 0.0
var _tent_best_ever: float = 0.0

var _fx: Node2D
## うごかすツール(範囲を えらんで 物質を うごかす)
var mover: RefCounted
## 鑑賞モード(H キー。表示を かくして カメラが 見どころを 追う)
var viewer: Node
## 光の音(glow_music.gd):くらげが 光るたびに その子の 色の 高さの 音
var glow_music: Node
var _strikes: Array[Dictionary] = []   # かみなりの予告 {x, t}
## 爆弾低気圧:落ちてくる爆弾 {pos, vel, landed(当たって火がついた), fuse(のこり秒), wet(水に入ってからの のこり秒。-1 = まだ)}
var _bombs: Array[Dictionary] = []
var _crabs_dropped: int = 0
var _floor_key: int = 1000000   # sim.request_floor の番号(爆弾ごと)     # 今回の蟹曜日で降ってきたカニの数
const BOMB_GRAVITY := 70.0     # セル/秒²
const BOMB_SINK := 9.0         # 水の中で しずむ速さ(セル/秒)
const BOMB_FUSE := 1.3         # 当たってから爆発までの秒数
const BOMB_WET_FUSE := 3.0     # 水に入ってから(底に着かなくても)爆発までの秒数
const BOMB_MAX := 6
var _event_timer: float = 0.0
var _volcano_x: float = 0.0
var _food_t: float = 3.0
## プランクトン・ミジンコが自然に湧く(水そうの中の数が上限より少ないとき)
## 生態系(マリンスノーを まん中にした 食べものの めぐり。ecosystem.gd)
var eco = EcosystemScript.new()
## かみなり発電(発電機・蓄電池)。power.gd
var power = PowerScript.new()
var toys = ToysScript.new()
## 雌雄の偏り・絶滅に対する 繁殖の救済。rescue.gd
var rescue = RescueScript.new()
## 一生の ふりかえり(墓碑の 記録)
var memorial = MemorialScript.new()
## 研究(はじめは 最低限の物だけ。研究で 使える物が ふえる)
var research = ResearchScript.new()
## 観察ノート(journal.gd):水そうで あった ことを 日ごとに 書きとめる
var journal = JournalScript.new()
## 天気の めぐり(おだやかな 時期 / あれる 時期・2日先までの 予報)
var weather = WeatherScript.new()
## 水そうの しんだん(右上の 帯の 先頭・I キーの 画面・あぶない時の 知らせ)
var diagnosis = DiagnosisScript.new()
var _diag_t: float = 0.0
var _diag_alerted: Dictionary = {}     ## しんだんの id → 知らせた 時(ゲームの 秒)
var _love_low: bool = false            ## ときめきの ブレーキが 強く きいている(観察ノートに 書いた)
var _love_changed: float = -999.0      ## さいごに _love_low が かわった 時(ゲームの 秒)
var _game_time: float = 0.0
## 水もれ・地震で あいた 穴 [[セル, 大きさ, あいた 時(ゲームの 秒)]](ふさがれたか しんだんで しらべる)
var holes: Array = []
## なおすツール:押している間、カーソルの まわりの もとの かべを 金属で もどす
var _repairing: bool = false
## こさめ:はじめの 水の 量(へっていれば、出来事の ない 日に こさめで 少し もどる)・のこり時間・ふった 日・ふる前の 水
var _water_full: float = 0.0
var _drizzle_left: float = 0.0
var _drizzle_t: float = 0.0
var _drizzle_day: int = -1
var _drizzle_from: int = 0
## 穴の 印(_update_holes が 0.25 秒ごとに しらべる)・ロードの すぐ後は「なおった」を 出さない
var _open_holes: Array = []
var _holes_t: float = 0.0
var _holes_quiet_t: float = 0.0
## 発見「光の 合唱」・「夜の 水そう」を 見はる 時間
var _find_t: float = 0.0
var _night_watch_t: float = 0.0
## しらべるツールで 見ている 所の 温度(発見「冷えた 溶岩」)
var _cursor_temp: float = 0.0
## なつき:水の中で カーソルが これだけ とまっていると「手」に なる(くらげが 気づく)
const HAND_STILL := 0.5
var _hand_anchor := Vector2.ZERO
var _hand_still_t: float = 0.0
var _hand_feed_t: float = 0.0
## 道具の番号 → 研究の 名前
const TOOL_KEYS := { Tool.ERASE: "erase", Tool.GRAB: "grab", Tool.INSPECT: "inspect", Tool.CURRENT: "current", Tool.MOVE: "move", Tool.REPAIR: "repair" }
var _power_bat: Dictionary = {}   # パネルで ひらいている装置(蓄電池・発電機・ヒーター)
## くらげ 集団の記録(世代・突然変異・日ごとの形質。進化の表示 G キー)
var population = PopulationScript.new()
var _last_event: String = ""
var _paused: bool = false
var _painting: bool = false
var _erasing: bool = false
var _shape_anchor: Variant = null
## インクが足りるか試し置きで調べている図形(Shift/Ctrl の直線・矩形)。stamp_tested で答えが届いたら置く
var _shape_test: Dictionary = {}
var _shape_rect: bool = false
var _shape_erase: bool = false
## マウスの下の物質(sim.cell_inspected で毎フレーム届く)
var _cursor_mat: int = 0
## 消すツールの右クリックで覚えた物質(-1 = 何でも消す)。右ボタンを押している間だけ使う
var _only_mat: int = -1
var _shape_only: int = -1
var _paint_cost: float = 0.0
var _ink_warn: float = 0.0
var _shake: float = 0.0
var _ambient_target: float = 20.0
## 日ざしの強さの目標(あつい日だけ。sim.sun_power を ゆっくり近づける)
var _sun_target: float = 0.0
var _leaf_t: float = 0.0
## 水面と底の水温(あつい日に表示する)
var _surf_t: float = 20.0
var _deep_t: float = 20.0
var _water_t_timer: float = 0.0
var _ink_lock: float = 0.0
var sfx: Sfx
var cam: Camera2D
# 風:ふだんのそよ風(少しずつ変わる)+ 出来事で足す分
var _breeze_noise := FastNoiseLite.new()
var _wind_time: float = 0.0
var breeze: Vector2 = Vector2.ZERO
var _wind_extra: Vector2 = Vector2.ZERO
## 水のゆれ(スロッシング):水そうの水がいちばん揺れやすい形(片側が上がると反対側が下がる)の傾き。
## 地震の地面の加速度で ゆすられる減衰振動として計算し、sim.slosh で液体に横向きの力としてかける
var _slosh: float = 0.0
var _slosh_v: float = 0.0
var _quake_phase: float = 0.0
var _ground_accel: float = 0.0       # 地面の横向きの加速度(重力に対する比)
var _streaks: Array[Vector3] = []   # 風の流れを見せる すじ (x, y, 長さの割合)
# 強風・地震
var _gale_dir: float = 1.0
var _quake_amp: float = 0.0
var _quake_burst: float = 0.0
var _quake_gap: float = 2.0
var _quake_hit_t: float = 0.0
var _quake_jolt_t: float = 0.0
var _quake_sound_t: float = 0.0
var _quake_cracked: bool = false
var _pan_anchor: Variant = null   # 中ボタンでつかんだ世界の位置
## 何もない所で 中ボタンを 押した 画面の位置(ほとんど 動かさずに はなせば、出ている 情報を とじる)
var _mid_click: Variant = null
const MID_CLICK_SLOP := 6.0       # これより 動かしたら 視点の ドラッグ(とじない)
var _mid_grab: bool = false       # 中ボタンで生き物をつかんでいる
## スポイト:この物質の上で右クリックしたら、置ける物質のうち これをえらぶ(ぬれた落ち葉 → 落ち葉 など)
const SPOIT_ALIAS := { "wet_leaf": "leaf" }


func _ready() -> void:
	UiStyle.apply(self)
	rng.randomize()
	sfx = Sfx.new()
	add_child(sfx)
	hud.sfx = sfx
	sim = SimView.create(self, display, WORLD)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	move_child(sim, 0)
	sim.brush_material = MaterialDB.id_of(material_name)
	sim.brush_radius = 3.0
	sim.brush_counted.connect(_on_brush_counted)
	sim.stamp_tested.connect(_on_shape_tested)
	sim.void_edges = true

	creatures = CreatureWorld.new()
	creatures.lifecycle = true
	add_child(creatures)
	creatures.setup(sim, CELL)
	creatures.born.connect(func(c: Creature) -> void:
		born_count += 1
		c.begin_life(day)
		c.note(day, "うまれた")
		for o in creatures.creatures:
			if o != c and (o.nickname == c.mother_name or o.nickname == c.father_name):
				o.note(day, "子どもの %s が うまれた" % c.nickname)
		sfx.play("born", 1.0, 0.0, 0.3)
		c.born_day = day
		population.on_born(c, day)
		popup("赤ちゃん!(%s)" % ("男の子" if c.sex == Creature.Sex.MALE else "女の子"), c.pos, Color(1.5, 0.9, 1.3))
		viewer.notify(c, "%s が うまれた(%s)" % [c.nickname, "男の子" if c.sex == Creature.Sex.MALE else "女の子"], 3)
		if c.rare_look() != "":
			popup("めずらしい! %sの赤ちゃん" % c.rare_look(), c.pos + Vector2(0, -12), Color(1.6, 1.4, 0.6))
		_check_tent_record(c)
		_research_give(research.born_bonus(), c.pos + Vector2(0, -22))
		var parents := ""
		if c.mother_name != "" or c.father_name != "":
			parents = "(パパ %s・ママ %s)" % [c.father_name if c.father_name != "" else "?", c.mother_name if c.mother_name != "" else "?"]
		journal.add(day, "life", "%s が うまれた%s%s" % [c.nickname, parents, "  めずらしい %s!" % c.rare_look() if c.rare_look() != "" else ""])
		_discover("first_baby", c.pos)
		if c.rare_look() != "":
			_discover("rare", c.pos)
		if c.generation >= 3:
			_discover("third_gen", c.pos))
	creatures.grew.connect(func(c: Creature) -> void:
		sfx.play("grow", 1.0, 0.0, 0.3)
		popup("おとなに なった", c.pos, Color(1.2, 1.2, 1.5))
		c.note(day, "おとなに なった")
		viewer.notify(c, "%s が おとなに なった" % c.nickname, 1)
		_research_give(research.grow_bonus(), c.pos))
	creatures.emoted.connect(func(c: Creature, text: String) -> void:
		if EMOTE_SFX.has(text):
			# 赤ちゃんは少し高い声
			sfx.play(EMOTE_SFX[text], (1.25 if c.baby else 1.0) * randf_range(0.95, 1.05), -2.0, 0.15))
	creatures.died.connect(_on_died)
	# ポリプがえり:死ぬかわりに 小さな ポリプに もどり、しばらくして また 赤ちゃんとして 生きなおす
	creatures.reverted.connect(func(c: Creature) -> void:
		sfx.play("died", 1.4, -6.0, 0.3)
		popup("%s は ポリプに もどった…(%s)" % [c.nickname, c.polyp_why], c.pos, Color(0.8, 1.2, 1.5))
		popup("思い出を わすれて やりなおす", c.pos + Vector2(0, -12), Color(0.9, 0.9, 1.2))
		var rec: Dictionary = memorial.add(c.ended_life, day, "ポリプに もどった(%s)" % c.polyp_why, "polyp")
		hud.memorial_panel.announce(rec)
		viewer.notify(c, "%s は ポリプに もどった。%s" % [c.nickname, MemorialScript.epitaph(rec)], 3)
		journal.add(day, "life", "%s が ポリプに もどった(%s)" % [c.nickname, c.polyp_why])
		_discover("polyp", c.pos))
	creatures.budded.connect(func(c: Creature) -> void:
		c.begin_life(day)
		c.note(day, "ポリプから うまれなおした(%d回目の 一生)" % (c.polyp_n + 1))
		sfx.play("born", 0.9, 0.0, 0.3)
		popup("%s が また くらげに なった(%d回目の 一生)" % [c.nickname, c.polyp_n + 1], c.pos, Color(1.2, 1.4, 1.6))
		viewer.notify(c, "%s が また くらげに なった(%d回目の 一生)" % [c.nickname, c.polyp_n + 1], 3)
		journal.add(day, "life", "%s が ポリプから うまれなおした(%d回目の 一生)" % [c.nickname, c.polyp_n + 1])
		_discover("rebirth", c.pos))
	# けんか
	creatures.quarrel_started.connect(func(a: Creature, b: Creature, why: String) -> void:
		quarrels += 1
		a.note(day, "%s と けんか(%s)" % [b.nickname, why])
		b.note(day, "%s と けんか(%s)" % [a.nickname, why])
		sfx.play("ouch", 0.8, -4.0, 0.3)
		popup("けんか!(%s)" % why, (a.pos + b.pos) / 2.0 + Vector2(0, -14), Color(1.7, 0.7, 0.5))
		viewer.notify(a, "%s と %s が けんか(%s)" % [a.nickname, b.nickname, why], 2, 2.0)
		journal.add(day, "life", "%s と %s が けんか(%s)" % [a.nickname, b.nickname, why]))
	creatures.quarrel_hit.connect(func(a: Creature, b: Creature, at: Vector2, dmg: float) -> void:
		sfx.play("whip", randf_range(1.2, 1.4), -6.0, 0.05)
		var wave := Shockwave.new()
		wave.radius = 5.0 + dmg * 0.5
		wave.position = at * CELL
		add_child(wave))
	creatures.quarrel_ended.connect(_on_quarrel_ended)
	creatures.hand_event.connect(_on_hand_event)
	creatures.made_up.connect(func(a: Creature, b: Creature) -> void:
		a.note(day, "%s と なかなおり" % b.nickname)
		b.note(day, "%s と なかなおり" % a.nickname)
		sfx.play("ready", 1.2, -4.0, 0.3)
		popup("なかなおり♡", (a.pos + b.pos) / 2.0 + Vector2(0, -14), Color(1.6, 0.9, 1.3))
		viewer.caption_only("%s と %s が なかなおり" % [a.nickname, b.nickname])
		journal.add(day, "life", "%s と %s が なかなおり" % [a.nickname, b.nickname])
		_discover("make_up", (a.pos + b.pos) / 2.0))

	current = CurrentField.new(WORLD)
	creatures.current_field = current
	current_view = CurrentViewScript.new()
	add_child(current_view)
	current_view.setup(current, CELL)

	sharks = SharksScript.new()
	add_child(sharks)
	sharks.setup(sim, creatures, CELL)
	creatures.extra_bodies.append(sharks)
	crabs = CrabsScript.new()
	add_child(crabs)
	crabs.setup(sim, creatures, CELL)
	creatures.extra_bodies.append(crabs)
	cleaners = CleanersScript.new()
	add_child(cleaners)
	cleaners.setup(sim, creatures, CELL)
	creatures.extra_bodies.append(cleaners)
	cleaners.left.connect(func(cl: Dictionary, text: String) -> void:
		if text != "":
			popup(text, cl["pos"], Color(1.6, 0.9, 0.6)))
	cleaners.ate.connect(func(_cl: Dictionary) -> void:
		sfx.play("eat", 1.7, -14.0, 0.3))
	# おもちゃの体も 同じ格子に書く(体の番号 TOY_SLOT_BASE から)
	creatures.extra_bodies.append(toys)
	crabs.left.connect(func(cr: Dictionary, text: String) -> void:
		if text != "":
			popup(text, cr["pos"], Color(1.6, 0.9, 0.6)))
	crabs.splashed.connect(func(_pos: Vector2) -> void:
		sfx.play("throw", randf_range(1.1, 1.3), -4.0, 0.1))
	crabs.ate.connect(func(_cr: Dictionary) -> void:
		sfx.play("eat", 1.4, -8.0, 0.3))
	sharks.ate.connect(func(sh: Dictionary, _c: Creature) -> void:
		sfx.play("eat", 0.55, 2.0, 0.1))
	sharks.left.connect(func(sh: Dictionary, text: String) -> void:
		if text != "":
			# 空へ帰ったサメは画面の上の外にいるので、見える高さに出す
			var lp: Vector2 = sh["pos"]
			popup(text, Vector2(lp.x, maxf(lp.y, sky_y() + 30.0)), Color(0.8, 1.1, 1.6)))
	sharks.died.connect(func(sh: Dictionary, text: String) -> void:
		sfx.play("faint", 0.6, 0.0, 0.2)
		if text != "":
			popup(text, sh["pos"], Color(1.6, 1.4, 0.6)))
	sharks.decayed.connect(func(pos: Vector2, text: String) -> void:
		popup(text, pos, Color(0.9, 1.3, 0.9)))
	sharks.splashed.connect(func(pos: Vector2) -> void:
		sfx.play("throw", randf_range(0.6, 0.75), 0.0, 0.1))
	sharks.whipped.connect(func(sh: Dictionary, c: Creature, hit: Vector2, dmg: float, routed: bool) -> void:
		sfx.play("whip", randf_range(0.9, 1.15), 0.0, 0.04)
		var wave := Shockwave.new()
		wave.radius = 8.0 + dmg * 0.4
		wave.position = hit * CELL
		add_child(wave)
		_shake = minf(_shake + 0.08 + dmg * 0.006, 1.0)
		if routed:
			sfx.play("rout", 1.0, 0.0, 0.3)
			popup("サメを撃退した!", sh["pos"] + Vector2(0, -14), Color(1.7, 1.4, 0.6))
			c.say("やったー!", 1.6)
			var big := Shockwave.new()
			big.radius = 34.0
			big.position = sh["pos"] * CELL
			add_child(big))

	var readout := TempReadout.new()
	add_child(readout)
	readout.setup(sim, func(screen: Vector2) -> bool: return over or hud.is_point_over_ui(screen))
	sim.cell_inspected.connect(func(m: int, t: float) -> void:
		_cursor_mat = m
		_cursor_temp = t)
	sim.stats_updated.connect(_on_sim_stats)
	sim.eco_counted.connect(eco.on_counted)

	_fx = Node2D.new()
	_fx.z_index = 7
	# うごかすツールの かげ(ドット)を くっきり
	_fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mover = MoverScript.new(self)
	viewer = ViewerScript.new(self)
	add_child(viewer)
	glow_music = GlowMusicScript.new()
	add_child(glow_music)
	_fx.draw.connect(_draw_fx)
	add_child(_fx)

	var mats := []
	for m in MATERIALS:
		var d: Dictionary = MaterialDB.all()[MaterialDB.id_of(m[0])]
		mats.append({ "name": m[0], "label": d["label"], "cost": m[1], "color": d["color_a"], "unit": "" if PowerScript.is_device(m[0]) or ToysScript.is_toy(m[0]) or CleanersScript.is_cleaner(m[0]) else "/1" })
	hud.build(mats, CATEGORIES)
	hud.item_lock = func(n: String) -> String: return _lock_name(research.item_unlocked(n), ResearchScript.project_for_item(n))
	hud.tool_lock = func(id: int) -> String:
		var t: String = TOOL_KEYS.get(id, "")
		return _lock_name(research.tool_unlocked(t), ResearchScript.project_for_tool(t))
	hud.research_panel.research = research
	hud.research_panel.label_of = func(n: String) -> String: return MaterialDB.all()[MaterialDB.id_of(n)]["label"]
	hud.research_panel.chosen.connect(_on_research_chosen)
	hud.memorial_panel.memorial = memorial
	hud.research_panel.notebook_requested.connect(_toggle_notebook)
	hud.journal_panel.journal = journal
	hud.journal_panel.research = research
	journal.added.connect(hud.journal_panel.on_added)
	hud.eco_panel.eco = eco
	hud.eco_panel.diag = diagnosis
	hud.eco_panel.diagnosis_requested.connect(_toggle_diagnosis)
	hud.diagnosis_panel.diag = diagnosis
	hud.diagnosis_panel.research = research
	hud.diagnosis_panel.look_requested.connect(_look_at)
	hud.weather_level_chosen.connect(set_weather_level)
	hud.weather_level = func() -> int: return weather.level
	hud.eco_panel.highlight_requested.connect(_on_highlight)
	hud.evo_panel.population = population
	hud.evo_panel.creatures = creatures
	hud.speed_cycled.connect(_cycle_speed)
	hud.power_panel.command.connect(_on_power_command)
	hud.power_panel.heater_action.connect(_on_heater_action)
	hud.dev_panel.build(EVENTS)
	hud.dev_panel.event_requested.connect(_dev_event)
	hud.dev_panel.action_requested.connect(_dev_action)
	hud.creature_panel.closed.connect(func() -> void: _select(null))
	hud.creature_panel.follow_toggled.connect(func(on: bool) -> void: _follow = on)
	# 一覧で選んだ子:選んで カメラが追いかける
	hud.jelly_list.picked.connect(func(c: Creature) -> void:
		if not creatures.creatures.has(c):
			return
		_select(c)
		_follow = true
		hud.creature_panel.show_creature(c, day)
		hud.creature_panel._follow_btn.button_pressed = true)
	hud.material_selected.connect(func(n: String) -> void:
		sfx.play("click")
		if not research.item_unlocked(n):
			_locked_popup(ResearchScript.project_for_item(n))
			return
		material_name = n
		_set_tool(Tool.MATERIAL))
	hud.tool_selected.connect(_on_tool_button)
	hud.resume_requested.connect(func() -> void:
		sfx.play("click")
		_set_paused(false))
	hud.retry_requested.connect(func() -> void:
		sfx.play("click")
		_new_game(tank_seed))
	hud.new_tank_requested.connect(func(s: int) -> void:
		sfx.play("click")
		_new_game(s))
	hud.title_requested.connect(func() -> void:
		# タイトルへ もどる前に オートセーブ(書きおわってから もどる)
		if not over and FarmSave.path_of("auto") != "":
			save_game("auto", true, func() -> void: get_tree().change_scene_to_file("res://scenes/title.tscn"))
		else:
			get_tree().change_scene_to_file("res://scenes/title.tscn"))
	hud.save_requested.connect(func(slot: String) -> void:
		sfx.play("click")
		save_game(slot))
	hud.load_requested.connect(func(slot: String) -> void:
		sfx.play("click")
		load_game(slot))
	var start_slot := FarmSave.load_on_start
	FarmSave.load_on_start = ""
	_new_game()
	if start_slot != "":
		load_game(start_slot)


# ---------------- 進行 ----------------

## seed:水そうのシード値(-1 なら新しく選ぶ)
func _new_game(seed: int = -1) -> void:
	tank_seed = seed if seed >= 0 else TankGen.random_seed(rng)
	_set_paused(false)
	hud.close_dialog()
	_set_highlight("")
	over = false
	_dev_used = hud.dev_panel.visible
	research.reset()
	memorial.reset()
	journal.reset()
	weather.reset(weather_default())
	diagnosis.reset()
	_diag_alerted.clear()
	holes.clear()
	_repairing = false
	_open_holes.clear()
	_holes_quiet_t = 2.0
	_water_full = 0.0
	_drizzle_left = 0.0
	_drizzle_day = -1
	_love_low = false
	_love_changed = -999.0
	_find_t = 0.0
	_night_watch_t = 0.0
	research.dev = hud.dev_panel.visible
	hud.refresh_locks()
	if TOOL_KEYS.has(tool) and not research.tool_unlocked(TOOL_KEYS[tool]):
		_set_tool(Tool.MATERIAL)
	day = 1
	day_t = 0.0
	ink = INK_START
	_peak_pop = 0
	_ink_lock = 0.0
	event_id = ""
	event_active = false
	_strikes.clear()
	_bombs.clear()
	power.reset()
	toys.clear()
	_power_bat = {}
	if hud.power_panel != null:
		hud.power_panel.visible = false
	_shape_test = {}
	max_pop = 0
	born_count = 0
	quarrels = 0
	tent_record = 0.0
	_sun_target = 0.0
	sim.sun_power = 0.0
	sim.wind = Vector2.ZERO
	_breeze_noise.seed = rng.randi()
	_breeze_noise.frequency = 1.0
	_wind_time = rng.randf() * 1000.0
	_wind_extra = Vector2.ZERO
	_slosh = 0.0
	_slosh_v = 0.0
	_ground_accel = 0.0
	_quake_amp = 0.0
	sim.gravity = 0
	sim.reset()
	_select(null)
	creatures.clear()
	sharks.clear()
	crabs.clear()
	cleaners.clear()
	current.clear()
	var t := _build_tank()
	eco.reset()
	population.reset()
	_seed_plankton()
	_air_stones = t["air_stones"]
	_air_check_t = 2.0
	reset_view()
	rescue.reset()
	# はじめの3匹:雄と雌が少なくとも1匹ずつ(3匹目はどちらか)
	var first_sex := [Creature.Sex.MALE, Creature.Sex.FEMALE]
	first_sex.shuffle()
	var n := 0
	for p in TankGen.spawn_points(t, 3):
		var c := creatures.spawn(p)
		c.food = 0.6
		if n < 2:
			c.sex = first_sex[n]
		# はじめの3匹は 若い
		c.life_t = c.life_max * randf_range(0.0, 0.1)
		c.begin_life(1)
		c.note(1, "この水そうに やってきた")
		population.add_founder(c)
		n += 1
	var names := PackedStringArray()
	for c in creatures.creatures:
		tent_record = maxf(tent_record, c.tent_len)
		names.append(c.nickname)
	journal.add(1, "life", "新しい 水そう(%s・シード %d)に くらげが やってきた:%s" % [theme_name, tank_seed, "・".join(names)])
	var tcfg := ConfigFile.new()
	tcfg.load(SAVE_PATH)
	_tent_best_ever = tcfg.get_value("farm", "tent", 0.0)
	material_name = "food"
	_set_tool(Tool.MATERIAL)
	hud.select_material(material_name)
	hud.banner("1日目 ・ %s" % theme_name, "エサをあげて、くらげを増やそう。しあわせなくらげはインクをくれる", Color(1.05, 0.62, 0.92), 4.0)


## 水そう:壊れない底と金属の左右の壁の器と、シード値から作る中身(水・砂・岩・石)。上は空いていて、天気や事件は空からやってくる
## 触手の新記録:この回で いちばん長い触手の赤ちゃんが生まれたら知らせる。これまでの最長をこえたらセーブする
func _check_tent_record(c: Creature) -> void:
	if c.tent_len <= tent_record + 0.004:
		return
	tent_record = c.tent_len
	if c.tent_len < 1.3:
		return
	var ever := c.tent_len > _tent_best_ever + 0.004 and not _dev_used
	popup(("触手の最長記録! ×%.2f" if ever else "触手の新記録! ×%.2f") % c.tent_len, c.pos + Vector2(0, -22),
			Color(1.7, 1.2, 0.5) if ever else Color(1.0, 1.5, 1.6))
	if ever:
		_tent_best_ever = c.tent_len
		var cfg := ConfigFile.new()
		cfg.load(SAVE_PATH)
		cfg.set_value("farm", "tent", _tent_best_ever)
		if _records_writable():
			cfg.save(SAVE_PATH)


## 最高記録(farm.cfg)を 書いてよいか。テスト(-s で スクリプトから 動かしている時)は 遊んでいる人の 記録を よごさない
func _records_writable() -> bool:
	return FarmSave.dir_override == "" and FarmSave.base_dir() != ""


func _build_tank() -> Dictionary:
	var w := float(sim.width)
	var h := float(sim.height)
	var wall := MaterialDB.id_of("wall")
	var R := FallingSandSim.SHAPE_RECT
	var P := FallingSandSim.BRUSH_PAINT
	# 世界のまん中、下の端から少し浮かせて置く。まわりと下は奈落(世界の端に来た物は消える)
	var base := h - ABYSS_BELOW
	tank_l = roundf((w - TANK_W) / 2.0)
	tank_r = tank_l + TANK_W
	tank_top = base - TANK_H
	floor_y = base - 4.0
	# 左右の壁は金属(プレイヤーが消したり、こわれたりする)。壊れない壁は底だけ。
	# 先に金属の壁を下の端まで敷き、その上から壊れない床で上書きする(壁の足もとは床になり、すき間や凹みができない)
	var metal := MaterialDB.id_of("metal")
	sim.stamp(P, R, Vector2(tank_l - 3, tank_top), Vector2(tank_l, base), 1, metal)
	sim.stamp(P, R, Vector2(tank_r, tank_top), Vector2(tank_r + 3, base), 1, metal)
	# 壊れない床:世界の両はし ぎりぎり(少し手前)まで。水そうの外にこぼれた物も床に乗る
	# 置くブラシは空いた所(気体・液体)にしか置けないので、床の範囲を一度消してから置く(金属の壁の足もとも床になる)
	var floor_a := Vector2(FLOOR_MARGIN, base - 3)
	var floor_b := Vector2(w - 1.0 - FLOOR_MARGIN, base + FLOOR_THICK - 4.0)
	sim.stamp(FallingSandSim.BRUSH_ERASE, R, floor_a, floor_b, 1, 0)
	sim.stamp(P, R, floor_a, floor_b, 1, wall)
	# テーマの気温は 置く前に決める(置いた水がその温度に向かう。氷の洞窟の万年氷が とけないように)
	var th := TankGen.theme_of(tank_seed)
	theme_name = TankGen.THEME_NAMES[th]
	_base_ambient = TankGen.THEME_AMBIENT[th]
	_ambient_target = _base_ambient
	sim.ambient_temp = _base_ambient
	var t := TankGen.build(sim, tank_seed, tank_l, tank_r, tank_top, floor_y)
	water_top = t["water_top"]
	return t


func _process(delta: float) -> void:
	# カメラと操作は 速さを上げても ふつうの速さ(Engine.time_scale で のびた分を もどす)
	var real_delta := delta / maxf(Engine.time_scale, 0.01)
	_update_camera(real_delta)
	viewer.update(real_delta)
	glow_music.update(real_delta, creatures.creatures, _view_cells(), 1.0 - daylight(), viewer.on)
	var cell := _mouse_cell()
	_update_input(real_delta, cell)
	_update_hand(real_delta, cell)
	creatures.set_grab_target(cell)
	sharks.set_grab_target(cell)
	crabs.set_grab_target(cell)
	cleaners.set_grab_target(cell)
	toys.set_grab_target(cell)
	if tool == Tool.MOVE:
		mover.update(cell)
	_update_selection()
	var card: Control = hud.creature_panel.card
	hud.jelly_list.refresh(creatures.creatures, _selected, delta, card.global_position.y - 12.0 if card.visible else 1000.0)
	if hud.dev_panel.visible:
		hud.dev_panel.set_info(_dev_info())
	creatures.hovered = creatures.creature_at(cell, 4.0) if tool == Tool.GRAB else null
	creatures.inspected = creatures.creature_at(cell, 3.0) if not hud.mouse_over_ui() and not viewer.on else null
	# マウスを乗せた生き物の上に、ステータスで チェックした項目も出す
	creatures.inspect_lines = hud.creature_panel.creature_pin_lines(creatures.inspected) if creatures.inspected != null else PackedStringArray()
	var sh: Dictionary = sharks.shark_at(cell) if creatures.inspected == null and not hud.mouse_over_ui() else {}
	sharks.hovered = sh
	sharks.hover_lines = hud.creature_panel.shark_pin_lines(sh) if not sh.is_empty() else PackedStringArray()
	var dt := 0.0 if (_paused or over) else delta
	# おしまいの後も水そうは動かしておく(操作だけ止める)
	sim.paused = _paused
	cleaners.update(delta, sharks.sharks)
	if dt > 0.0:
		_check_fallen()
		_update_day(dt)
		_update_drizzle(dt)
		_update_holes(dt)
		_update_ink(dt)
		_update_research(dt)
		_update_food(dt)
		eco.update(dt, sim, creatures.creatures, _air_stones.size() + _pump_boost * 2.0, rng,
				Rect2(tank_l, water_top, tank_r - tank_l, floor_y - water_top))
		_update_diagnosis(dt)
		_update_wind(dt)
		_update_current(dt, cell)
		_update_bombs(dt)
		_update_power(dt)
		_update_toys(dt, cell)
		# そうじ役:食べた よごれは 栄養塩に もどる。貝が こしとれる量は 水の よごれ具合で 決まる
		cleaners.dirt = 1.0 - eco.cleanliness()
		eco.cleaner_count = cleaners.count()
		eco.cleaned_today = cleaners.eaten_today
		eco.on_cleaned(cleaners.eaten_snow)
		cleaners.eaten_snow = 0
		_update_rescue(dt)
		if _ink_lock > 0.0:
			_ink_lock -= dt
			if _ink_lock <= 0.0:
				_ink_lock = 0.0
				sfx.play("ready")
	sim.ambient_temp = move_toward(sim.ambient_temp, _ambient_target + diurnal_temp(), 12.0 * delta)
	sim.sun_power = move_toward(sim.sun_power, _sun_target, 0.02 * delta)
	_update_shake(delta)
	_update_cursor()
	_update_hud()
	_fx.queue_redraw()


func _update_day(dt: float) -> void:
	day_t += dt
	_update_phase()
	var pop := creatures.creatures.size()
	max_pop = maxi(max_pop, pop)
	if pop == 0 and not over:
		_game_over()
		return

	# 予報 → 出来事 → 終わり
	weather.plan(day, EVENTS, rng)
	if day >= 2 and event_id == "" and day_t >= EVENT_START - WARN_TIME and day_t < EVENT_START and weather.event_on(day) != "":
		event_id = weather.event_on(day)
		_last_event = event_id
		var e: Array = EVENTS[event_id]
		hud.banner("予報:もうすぐ %s" % e[0], e[1], e[2], 3.0)
		sfx.play("warn")
	if event_id != "" and not event_active and day_t >= EVENT_START and event_left <= 0.0:
		_start_event()
	if event_active:
		event_left -= dt
		_tick_event(dt)
		if event_left <= 0.0:
			_end_event()

	if day_t >= DAY_LENGTH:
		day_t = 0.0
		population.sample_day(creatures.creatures, day)
		day += 1
		cleaners.eaten_today = 0
		event_id = ""
		event_left = 0.0
		var was_rough: bool = bool(weather.on(day - 1)[1])
		weather.plan(day, EVENTS, rng)
		var w: Array = weather.on(day)
		if bool(w[1]) != was_rough:
			journal.add(day, "event", "あれる 時期に 入った(出来事が つづきそう)" if bool(w[1]) else "おだやかな 時期に もどった")
		var today := "きょうは %s" % (EVENTS[w[0]][0] if String(w[0]) != "" else "おだやか")
		hud.banner("%d日目" % day, "くらげ %d匹 ・ %s" % [pop, today], Color(1.05, 0.62, 0.92), 2.0)
		sfx.play("day")
		save_game("auto", true)


## 1日の うち いまは どこか(0..1)
func day_frac() -> float:
	return clampf(day_t / DAY_LENGTH, 0.0, 1.0)


## いまの時間帯の番号(PHASES の 並び)
func phase_index() -> int:
	var f := day_frac()
	var i := 0
	for k in PHASES.size():
		if f >= float(PHASES[k][2]):
			i = k
	return i


func phase_name() -> String:
	return PHASES[phase_index()][0]


## 日の明るさ 0(夜)〜 1(昼)。朝は 少しずつ明るく、夕方は 少しずつ暗く
func daylight() -> float:
	var f := day_frac()
	var m: float = PHASES[1][2]
	var e: float = PHASES[2][2]
	var n: float = PHASES[3][2]
	if f < m:
		return lerpf(0.15, 1.0, smoothstep(0.0, m, f))
	if f < e:
		return 1.0
	if f < n:
		return 1.0 - smoothstep(e, n, f)
	return 0.0


## 朝焼け・夕焼けの強さ 0..1
func dusk_glow() -> float:
	var f := day_frac()
	var a := maxf(1.0 - absf(f - 0.06) / 0.08, 0.0)
	var b := maxf(1.0 - absf(f - 0.66) / 0.09, 0.0)
	return maxf(a, b)


## 時間帯の 気温の ずれ
func diurnal_temp() -> float:
	return lerpf(NIGHT_CHILL, NOON_WARM, daylight())


## 時間帯の 表示(HUD):「☀ 昼」など
func phase_text() -> String:
	var ph := phase_name()
	return "%s %s" % [PHASE_ICON[ph], PHASES[phase_index()][1]]


## 時間帯が かわった時:空・くらげに 知らせる
var _last_phase: String = ""


func _update_phase() -> void:
	var ph := phase_name()
	sim.night = 1.0 - daylight()
	sim.dusk = dusk_glow()
	# 深さの光:水面から 底へ むかって 暗く 青く(描画だけ)
	sim.deep = 1.0
	sim.deep_surf = water_top
	sim.deep_bottom = floor_y
	sim.deep_left = tank_l
	sim.deep_right = tank_r
	creatures.night = 1.0 - daylight()
	eco.daylight = daylight()
	if ph == _last_phase:
		return
	var first := _last_phase == ""
	_last_phase = ph
	if first:
		return
	match ph:
		"evening":
			hud.toast("夕方になった", PHASE_COL[ph])
			viewer.caption_only("夕方になった")
		"night":
			hud.toast("夜になった  くらげたちは ねむくなる", PHASE_COL[ph])
			viewer.caption_only("夜になった  くらげたちは ねむくなる")
			for c in creatures.creatures:
				if c.state == Creature.State.SWIM and c.submerged > 0.8 and randf() < 0.5:
					c.say("おやすみ…", 1.5)
		"morning":
			# 朝は 新しい日の はじまり(バナーは 日が かわった時に 出る)
			viewer.caption_only("%d日目の 朝" % day)
			for c in creatures.creatures:
				if c.state == Creature.State.SWIM and randf() < 0.3:
					c.say("おはよ〜", 1.5)


## 日がたつほど長く・強くなる
func _strength() -> float:
	return 1.0 + (day - 2) * 0.15


func _start_event() -> void:
	event_active = true
	event_len = minf(14.0 + day * 1.5, 30.0)
	event_left = event_len
	_event_timer = 0.0
	var e: Array = EVENTS[event_id]
	hud.banner(e[0] + "!", e[1], e[2], 2.0)
	journal.add(day, "event", "%s が きた。%s" % [e[0], String(e[1]).get_slice("。", 0)])
	viewer.notify(Vector2((tank_l + tank_r) * 0.5, (tank_top + floor_y) * 0.5 - 10.0), "%s!  %s" % [e[0], String(e[1]).get_slice("。", 0)], 3, 0.9, 10.0)
	sfx.play("event")
	match event_id:
		"heat":
			# 暑さの主役は日ざし(上から まっすぐ。屋根の下は日かげ)。気温は少し上がるだけ
			_ambient_target = minf(36.0 + day * 2.0, 55.0)
			_sun_target = minf(0.07 + day * 0.008, 0.14)
		"cold":
			_ambient_target = maxf(-25.0 - day * 3.0, -60.0)
		"leak":
			_make_hole(3.0 + minf(day * 0.4, 4.0), "穴があいた!")
		"volcano":
			_volcano_x = rng.randf_range(tank_l + 30, tank_r - 30)
		"gale":
			# ふだんの風と同じ向きに強まることが多い
			_gale_dir = signf(breeze.x) if breeze.x != 0.0 and rng.randf() < 0.7 else (1.0 if rng.randf() < 0.5 else -1.0)
			sfx.play("gust", 1.0, 0.0, 0.5)
		"crab":
			_crabs_dropped = 0
		"wildfire":
			# 火の粉は 風上から(ふだんの風の向き。なければ どちらか)
			_fire_side = -signf(breeze.x) if absf(breeze.x) > 0.02 else (1.0 if rng.randf() < 0.5 else -1.0)
		"quake":
			_quake_amp = 0.0
			_quake_burst = 0.0
			_quake_hit_t = 0.0
			_quake_cracked = false


## 左右どちらかの壁の、水面より下に穴をあける(水もれ・地震)
func _make_hole(size: float, text: String) -> void:
	var left := rng.randf() < 0.5
	var x := tank_l - 3.0 if left else tank_r
	var y := rng.randf_range(water_top + 15.0, floor_y - 14.0)
	sim.stamp(FallingSandSim.BRUSH_ERASE, FallingSandSim.SHAPE_RECT, Vector2(x - 1, y), Vector2(x + 4, y + size), 1, 0,
			FallingSandSim.STAMP_SOLID)
	popup(text, Vector2(x + 1.5, y - 4), Color(0.6, 0.9, 1.8))
	holes.append([Vector2(x + 1.5, y + size * 0.5), size, _game_time])
	if holes.size() > 12:
		holes.pop_front()


func _tick_event(dt: float) -> void:
	_event_timer -= dt
	var s := _strength()
	match event_id:
		"sand":
			if _event_timer <= 0.0:
				_event_timer = 0.12 / s
				var x := rng.randf_range(tank_l - 10, tank_r + 10)
				var m := "stone" if rng.randf() < 0.25 else "sand"
				sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(x, sky_y()), Vector2(x, sky_y()),
						rng.randf_range(1.5, 3.0), MaterialDB.id_of(m), FallingSandSim.STAMP_SOLID)
		"thunder":
			if _event_timer <= 0.0:
				_event_timer = maxf(2.6 / s, 1.0)
				_strikes.append({ "x": rng.randf_range(tank_l + 5, tank_r - 5), "t": 0.9 })
		"volcano":
			if _event_timer <= 0.0:
				_event_timer = 0.25 / s
				_volcano_x = clampf(_volcano_x + rng.randf_range(-6.0, 6.0), tank_l + 10, tank_r - 10)
				var vx := _volcano_x + rng.randf_range(-12.0, 12.0)
				sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(vx, sky_y()), Vector2(vx, sky_y()),
						rng.randf_range(1.5, 2.5), MaterialDB.id_of("lava"), FallingSandSim.STAMP_SOLID)
		"gale":
			_tick_gale(dt, s)
		"wildfire":
			_tick_wildfire(s)
		"rain":
			_tick_rain(s)
		"shark":
			# にわか雨のように、ぱらぱらと何匹か降ってくる
			if _event_timer <= 0.0:
				_event_timer = rng.randf_range(3.5, 6.0) / s
				if sharks.count() < mini(1 + day / 4, 3):
					sharks.drop(rng.randf_range(tank_l + 20.0, tank_r - 20.0), sky_y() + 6.0)
		"bomb":
			if _event_timer <= 0.0:
				_event_timer = rng.randf_range(1.6, 2.6) / s
				if _bombs.size() < BOMB_MAX:
					_bombs.append({ "pos": Vector2(rng.randf_range(tank_l + 8.0, tank_r - 8.0), sky_y() + 2.0),
							"vel": Vector2(rng.randf_range(-6.0, 6.0), 0.0), "landed": false, "fuse": 0.0, "wet": -1.0,
							"qid": _next_floor_key() })
		"crab":
			# ぽつぽつ降ってくる(1 回の出来事で 2〜4 匹。水そうには 10 匹まで)
			if _event_timer <= 0.0:
				_event_timer = rng.randf_range(3.0, 5.0) / s
				if _crabs_dropped < 2 + mini(day / 3, 2) and crabs.count() < crabs.MAX_CRABS:
					_crabs_dropped += 1
					crabs.drop(rng.randf_range(tank_l + 15.0, tank_r - 15.0), sky_y() + 4.0)
		"quake":
			_tick_quake(dt, s)
	# かみなり:予告の線が出てから落ちる
	for st in _strikes.duplicate():
		st["t"] -= dt
		if st["t"] <= 0.0:
			_strikes.erase(st)
			_strike(st["x"])


func _next_floor_key() -> int:
	_floor_key += 1
	return _floor_key


## 爆弾を動かす(事件が終わっても、落ちている分は最後まで)。
## 着地はセル単位:爆弾の いちばん下の行のすぐ下に 床になるセル(sim.request_floor)が来たら止まる。
## 爆弾の絵は floor(pos) を中心に 行 -3〜+2(いちばん下の行 = floor(pos.y) + 2)
func _update_bombs(dt: float) -> void:
	if _bombs.is_empty():
		return
	var occ: OccMap = creatures.occ
	for b in _bombs.duplicate():
		var p: Vector2 = b["pos"]
		var v: Vector2 = b["vel"]
		var cell_v := occ.raw(occ.block_of(p)) if occ != null else 0
		var in_water := OccMap.liquid(cell_v) >= 8
		if not b["landed"]:
			if in_water:
				# 水の中:ゆっくり しずむ。しばらくすると底に着かなくても爆発する
				v = v.lerp(Vector2(0.0, BOMB_SINK), minf(dt * 4.0, 1.0))
				if b["wet"] < 0.0:
					b["wet"] = BOMB_WET_FUSE
					sfx.play("throw", randf_range(0.8, 1.0), -6.0, 0.1)
			else:
				v.y = minf(v.y + BOMB_GRAVITY * dt, 90.0)
			var np := p + v * dt
			var fl: int = sim.floor_of(b["qid"])
			var hit := false
			if fl >= 0:
				# 床の行のすぐ上まで来たら着地(爆弾の下の行 = 床の行 - 1 になる所で止める)
				if floorf(np.y) + 2.0 >= fl - 1:
					np.y = fl - 3.0 + 0.5
					hit = true
			elif fl == -2:
				# まだ床の様子が届いていない(落ちはじめ):4セル単位の要約で見る
				var nv := occ.raw(occ.block_of(np + Vector2(0, 3.0))) if occ != null else 0
				hit = OccMap.metal(nv) or OccMap.solid(nv) + OccMap.hard(nv) + OccMap.powder(nv) >= 6
				if hit:
					np = p
			p = np
			if hit:
				# 何かに当たった:止まって導火線に火がつく
				b["landed"] = true
				b["fuse"] = BOMB_FUSE
				v = Vector2.ZERO
				sfx.play("click", 0.6, -3.0, 0.05)
			if b["wet"] > 0.0:
				b["wet"] -= dt
				if b["wet"] <= 0.0 and not b["landed"]:
					b["landed"] = true
					b["fuse"] = 0.0
		else:
			b["fuse"] -= dt
			# 止まった後に足もとが なくなったら(屋根がこわれた・砂がくずれた)落ちる。床まで下がる
			var fl2: int = sim.floor_of(b["qid"])
			var bottom := floorf(p.y) + 2.0
			if fl2 == -1:
				p.y += 40.0 * dt
			elif fl2 >= 0 and fl2 - 1 > bottom:
				p.y = minf(p.y + 40.0 * dt, fl2 - 3.0 + 0.5)
		b["pos"] = p
		b["vel"] = v
		# 次のフレームの床さがし:爆弾の下の行から、落ちる速さぶん下まで(横は爆弾の幅)
		var depth := 6 + ceili(absf(v.y) * dt * 3.0)
		sim.request_floor(b["qid"], Rect2i(floori(p.x) - 2, floori(p.y) + 2, 4, depth))
		# まわりの くらげ は こわがって逃げる
		if b["landed"] or b["wet"] > 0.0:
			for c in creatures.creatures:
				if c.pos.distance_to(p) < 26.0:
					c.flee_from(p, "bomb")
		if p.y > sim.height or p.x < 0.0 or p.x > sim.width:
			_bombs.erase(b)
			sim.forget_floor(b["qid"])
		elif b["landed"] and b["fuse"] <= 0.0:
			_bombs.erase(b)
			sim.forget_floor(b["qid"])
			_bomb_explode(p, in_water)


func _bomb_explode(p: Vector2, in_water: bool) -> void:
	var r := 7.0 + minf(_strength() - 1.0, 1.0) * 3.0
	sim.explode(p, r, 170.0)
	# 水の中は水がクッションになって、くらげへの衝撃は少し弱い
	for c in creatures.creatures.duplicate():
		# 水草に隠れている子は守られる
		if c.is_hidden():
			continue
		c.blast(p, r, 110.0 if in_water else 140.0)
	sharks.blast(p, r)
	var wave := Shockwave.new()
	wave.radius = r * 1.8 * CELL
	wave.position = p * CELL
	add_child(wave)
	_shake = minf(_shake + 0.45, 1.0)
	sfx.play("boom", randf_range(0.9, 1.1), 0.0, 0.05)


## 上から見て、その列で最初に当たる物のブロック(なければ -1)。金属は細い棒でも当たる
func _column_top(occ: OccMap, bx: int) -> int:
	for by in range(int(sky_y() / FallingSandSim.OCC_BLOCK), occ.size.y):
		var v := occ.raw(Vector2i(bx, by))
		if OccMap.metal(v) or OccMap.liquid(v) + OccMap.solid(v) + OccMap.hard(v) + OccMap.powder(v) >= 6:
			return by
	return -1


## 避雷針の先端を探す。落ちるはずの所 hit より高く突き出た金属で、先端から 45° の円すいの中に hit があるもの。
## いちばん「強い」(高さの差 - 横の距離 が大きい)ものを返す。なければ null
func _find_rod(occ: OccMap, hit: Vector2) -> Variant:
	var B := FallingSandSim.OCC_BLOCK
	var hb := occ.block_of(hit)
	var reach := int(ROD_REACH / B)
	var best: Variant = null
	var best_score := 0.0
	for bx in range(hb.x - reach, hb.x + reach + 1):
		if bx < 0 or bx >= occ.size.x:
			continue
		var by := _column_top(occ, bx)
		if by < 0 or not OccMap.metal(occ.raw(Vector2i(bx, by))):
			continue
		var rise := float(hb.y - by) * B
		var dx := absf(float(bx - hb.x)) * B
		if rise <= 0.0 or dx > rise:
			continue
		var score := rise - dx
		if best == null or score > best_score:
			best_score = score
			best = Vector2i(bx, by)
	return best


## 避雷針の金属をたどって調べる(4セル単位のブロックで)。
## grounded:金属だけで壊れない床(地面)までつながっている。wet:つながった金属のどこかが水などの液体にふれている
func _rod_network(occ: OccMap, start: Vector2i) -> Dictionary:
	var grounded := false
	var wet := false
	var seen := { start: true }
	var queue: Array[Vector2i] = [start]
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not queue.is_empty() and seen.size() < 8000:
		var b: Vector2i = queue.pop_back()
		var v := occ.raw(b)
		if OccMap.liquid(v) > 0:
			wet = true
		for d in dirs:
			var n: Vector2i = b + d
			if n.x < 0 or n.y < 0 or n.x >= occ.size.x or n.y >= occ.size.y:
				continue
			var nv := occ.raw(n)
			if OccMap.liquid(nv) > 0:
				wet = true
			if OccMap.hard(nv) > 0:
				grounded = true
			elif OccMap.metal(nv) and not seen.has(n):
				seen[n] = true
				queue.append(n)
	return { "grounded": grounded, "wet": wet, "seen": seen }


## かみなり:上から見て最初に当たる物(液体・固体・粉)に電気を流す。
## 近くに避雷針(突き出た金属)があればそこへ落ちる。避雷針が金属で床までつながっていて(接地)、
## 水にふれていなければ、電気は地面へ逃げて水やくらげはしびれず、避雷針も傷まない。
## 水にふれていれば、接地していても金属から水へ電気が流れる。接地していなければ金属に電気が流れ、えぐれる
func _strike(x: float) -> void:
	var occ := creatures.occ
	var hit := Vector2(x, floor_y)
	if occ != null:
		var by := _column_top(occ, occ.block_of(Vector2(x, 0)).x)
		if by >= 0:
			hit = Vector2(x, by * FallingSandSim.OCC_BLOCK)
		var rod: Variant = _find_rod(occ, hit)
		# 発電機の 避雷針に まっすぐ 落ちた時も 避雷針に 落ちた あつかい(それより高い金属が ないので 上では 見つからない)
		if rod == null:
			for d in power.devices:
				if d["kind"] == "gen" and PowerScript.rod_rect(d).grow(2.0).has_point(hit + Vector2(0, 2)):
					rod = occ.block_of(hit + Vector2(0, 1))
					break
		if rod != null:
			var rb: Vector2i = rod
			x = OccMap.center_of(rb).x
			hit = Vector2(x, rb.y * FallingSandSim.OCC_BLOCK)
			var net := _rod_network(occ, rb)
			# 発電機に つながった避雷針:水にふれていなければ 電気を ためる(発電機が電気を受けるので 地面への接地は いらない)
			if not net["wet"] and power.count("gen") > 0:
				var res: Dictionary = power.on_strike(net["seen"])
				if not res["gen"].is_empty():
					_on_power_strike(res, x, hit)
					return
			if net["grounded"]:
				_flash.append({ "x": x, "y": hit.y + 2.0, "t": 0.25 })
				_shake = minf(_shake + 0.3, 1.0)
				sfx.play("thunder", randf_range(0.85, 1.1), 0.0, 0.2)
				if not net["wet"]:
					popup("避雷針に落ちた", hit + Vector2(0, -6), Color(1.2, 1.3, 2.0))
					return
				# 水にふれた避雷針:電気は金属を通って水にも流れる(金属は接地しているので傷まない)
				popup("避雷針が水にふれていて電気が流れた", hit + Vector2(0, -6), Color(1.5, 1.2, 0.8))
				sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, hit, hit, 3.0,
						MaterialDB.id_of("spark"), FallingSandSim.STAMP_SOLID)
				return
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, hit, hit, 3.0, MaterialDB.id_of("spark"), FallingSandSim.STAMP_SOLID)
	# 落ちた所の固体(屋根など)はえぐれる。当たった所(4セル単位の粗い位置)から下へ突き抜ける線にそって傷をつける。
	# 強さは木なら 線の上で一気に砕ける くらい
	sim.stamp(FallingSandSim.BRUSH_DAMAGE, FallingSandSim.SHAPE_ROUND, hit, hit + Vector2(0, LIGHTNING_DEPTH),
			LIGHTNING_RADIUS, LIGHTNING_DAMAGE, 0)
	var wave := Shockwave.new()
	wave.radius = 40.0
	wave.position = hit * CELL
	add_child(wave)
	_shake = minf(_shake + 0.5, 1.0)
	sfx.play("thunder", randf_range(0.85, 1.1), 0.0, 0.2)
	_flash.append({ "x": x, "y": hit.y, "t": 0.25 })


var _flash: Array[Dictionary] = []


# ---------------- 繁殖の救済 ----------------

## 片方の性別に 繁殖できる おとなが いない状態が 続くと、その性別の 赤ちゃんが 海から 流れつく(rescue.gd)
func _update_rescue(dt: float) -> void:
	var r: Dictionary = rescue.update(dt, creatures.creatures, ink, FallingSandSim.MAX_CREATURES - creatures.creatures.size())
	if r.has("recovered"):
		popup("%s が もどった(救済は とりやめ)" % RescueScript.sex_marks(r["recovered"]),
				Vector2((tank_l + tank_r) / 2.0, water_top - 10.0), Color(0.8, 1.3, 1.0))
	if r.has("spawn"):
		_rescue_spawn(r["spawn"], r["cost"])


## 海から 赤ちゃんくらげが 流れつく:水そうの はしの 水面に 波が立ち、内がわへ ただよってくる
func _rescue_spawn(sexes: Array, cost: float) -> void:
	var pool: Array = creatures.creatures.duplicate()
	if pool.is_empty():
		return
	ink = maxf(ink - cost, 0.0)
	var left := rng.randf() < 0.5
	var got: Array = []
	for k in sexes.size():
		var x := (tank_l + 8.0 + k * 6.0) if left else (tank_r - 8.0 - k * 6.0)
		var p := Vector2(x, water_top + 6.0 + k * 4.0)
		var c := creatures.spawn(p, true)
		if c == null:
			break
		c.inherit_pool(pool, sexes[k])
		c.food = 0.7
		c.born_day = day
		c.vel = Vector2(14.0 if left else -14.0, 3.0)
		c.say("ぷかぁ…", 1.6)
		population.add_rescued(c, day)
		c.begin_life(day)
		c.note(day, "海から ながれついた")
		journal.add(day, "life", "%s が 海から ながれついた" % c.nickname)
		sim.push(p, 10.0, 40.0)
		got.append(c)
	if got.is_empty():
		return
	sfx.play("born", 0.8, -2.0, 0.3)
	var marks := ""
	for c in got:
		marks += RescueScript.sex_mark(c.sex)
	var at: Vector2 = (got[0] as Creature).pos + Vector2(0, -10)
	popup("海から 赤ちゃんが 流れついた %s" % marks, at, Color(0.7, 1.3, 1.6))
	hud.banner("海から 赤ちゃんくらげが 流れついた", "%s %d匹%s。おとなに なれば 繁殖できる" % [marks, got.size(),
			"(インク -%d)" % roundi(cost) if cost >= 1.0 else "(インクが なくても 1匹は 流れつく)"], Color(0.7, 1.2, 1.5), 1.6)


## 繁殖の帯の文字
func _breed_text() -> Array:
	var base := "おとな ♂%d ♀%d" % [rescue.fertile_m, rescue.fertile_f]
	var st: Dictionary = rescue.status()
	match st["kind"]:
		"grow":
			return [base + "   %sの おとなが いない(赤ちゃんが 育つのを まっている)" % RescueScript.sex_marks(st["sexes"]), true, false]
		"wait":
			return [base + "   ⚠ %sの おとなが いない … 海から 流れつくまで %s" % [RescueScript.sex_marks(st["sexes"]), _mmss(st["left"])], true, false]
		"cool":
			return [base + "   ⚠ %sの おとなが いない … 次に 流れつけるまで %s" % [RescueScript.sex_marks(st["sexes"]), _mmss(st["left"])], true, false]
	# ときめきの ブレーキ(増えすぎ・酸素・エサ)
	if eco.love < 0.9 and not eco.love_why(creatures.creatures.size()).is_empty():
		var w: Array = eco.love_why(creatures.creatures.size())[0]
		var word := "とまっている" if eco.love < 0.05 else "ゆっくり"
		return [base + "   ♡ ときめき %s:%s" % [word, w[1]], false, true]
	return [base, false, false]


static func _mmss(t: float) -> String:
	var s := ceili(t)
	return "%d:%02d" % [s / 60, s % 60]


# ---------------- かみなり発電 ----------------

## 発電機に かみなりが落ちた
func _on_power_strike(res: Dictionary, x: float, hit: Vector2) -> void:
	_flash.append({ "x": x, "y": hit.y + 2.0, "t": 0.25 })
	_shake = minf(_shake + 0.3, 1.0)
	sfx.play("thunder", randf_range(0.85, 1.1), 0.0, 0.2)
	sfx.play("zap", 0.8, -4.0, 0.2)
	var gen: Dictionary = res["gen"]
	var at: Vector2 = PowerScript.body_rect(gen).get_center() + Vector2(0, -8)
	if res["stored"] > 0.0:
		popup("発電! ⚡+%d" % roundi(res["stored"]), at, Color(0.7, 1.6, 0.9))
	elif power.batteries_near(gen).is_empty():
		popup("発電したけど 蓄電池に つながっていない!(%d セル以内に置くか、中継地点で つなごう)" % roundi(PowerScript.LINK_RANGE), at, Color(1.5, 1.1, 0.6))
	else:
		popup("蓄電池が いっぱい", at, Color(1.5, 1.1, 0.6))


## おもちゃを置く(1 こ ぶん 先に払う)
func _place_toy(n: String, cell: Vector2) -> void:
	var cost := ToysScript.cost_of(n)
	if not can_use_ink() or ink < cost:
		hud.flash_ink()
		sfx.play("noink")
		popup("インクが足りない(%d いる)" % roundi(cost), cell, Color(1.6, 0.6, 0.6))
		return
	if toys.is_full():
		popup("おもちゃは %d こまで" % FallingSandSim.MAX_TOYS, cell, Color(1.4, 0.8, 0.6))
		return
	ink -= cost
	toys.place(n, cell)
	sfx.play("place", 1.3, 0.0, 0.05)
	popup("%s を置いた" % ("ボール" if n == "toy_ball" else "トンネル"), cell + Vector2(0, -14), Color(1.5, 1.1, 1.4))


## そうじ役(エビ・貝)を置く(1 匹 ぶん 先に払う)
func _place_cleaner(n: String, cell: Vector2) -> void:
	var cost := CleanersScript.cost_of(n)
	if not can_use_ink() or ink < cost:
		hud.flash_ink()
		sfx.play("noink")
		popup("インクが足りない(%d いる)" % roundi(cost), cell, Color(1.6, 0.6, 0.6))
		return
	if cleaners.is_full():
		popup("そうじ役は %d 匹まで" % FallingSandSim.MAX_CLEANERS, cell, Color(1.4, 0.8, 0.6))
		return
	ink -= cost
	cleaners.place(n, cell)
	sfx.play("place", 1.5, 0.0, 0.05)
	popup("%s を はなした" % CleanersScript.NAMES[n], cell + Vector2(0, -10), Color(1.1, 1.4, 1.5))


## おもちゃ:動かして、あそんだ できごとを 出す
func _update_toys(dt: float, cell: Vector2) -> void:
	if toys.toys.is_empty():
		for c in creatures.creatures:
			c.toy_near = false
			c.play_toy = 0
		return
	for e in toys.update(dt, creatures, current, sim.width, sim.height, rng):
		var c: Creature = e["c"]
		match e["type"]:
			"kick":
				c.say(["ポーン!", "えいっ♪", "それ〜"][rng.randi() % 3], 1.0)
				c.mood_event(5.0, "ボールで あそんだ")
				sfx.play("throw", randf_range(1.4, 1.6), -6.0, 0.05)
			"pass":
				var o: Creature = e["other"]
				var rally: int = e["toy"]["rally"]
				c.say("パス!" if rally < 3 else "ラリー %d!" % rally, 1.0)
				c.mood_event(6.0, "%s と ボールあそび" % o.nickname)
				o.mood_event(4.0, "%s と ボールあそび" % c.nickname)
				sfx.play("click", randf_range(1.2, 1.4), -4.0, 0.05)
				if rally >= 3:
					popup("ラリー %d!" % rally, e["toy"]["pos"] + Vector2(0, -10), Color(1.6, 1.3, 0.7))
			"tunnel":
				c.say(["くぐった♪", "わ〜い!", "いぇい!"][rng.randi() % 3], 1.1)
				c.mood_event(5.0, "トンネルを くぐった")
				sfx.play("ready", randf_range(1.2, 1.4), -6.0, 0.05)
			"giveup":
				if c.emote_t <= 0.0:
					c.say("とどかない…", 1.0)


## 装置を置く(インクは 1 台分 先に払う)
func _place_device(n: String, cell: Vector2) -> void:
	var cost := PowerScript.cost_of(n)
	if not can_use_ink() or ink < cost:
		hud.flash_ink()
		sfx.play("noink")
		popup("インクが足りない(%d いる)" % roundi(cost), cell, Color(1.6, 0.6, 0.6))
		return
	ink -= cost
	power.place(sim, n, cell)
	sfx.play("place", 0.6, 0.0, 0.05)
	popup("%s を置いた" % MaterialDB.all()[MaterialDB.id_of(n)]["label"], cell + Vector2(0, -10), Color(0.8, 1.3, 1.6))


func _open_device(dev: Dictionary) -> void:
	_open_battery(dev)


func _open_battery(bat: Dictionary) -> void:
	_power_bat = bat
	hud.power_panel.visible = true
	_refresh_power_panel()
	sfx.play("grab", 1.3, -6.0)


func _refresh_power_panel() -> void:
	if _power_bat.is_empty():
		return
	match _power_bat["kind"]:
		"relay":
			var n: Dictionary = power.net_counts(_power_bat)
			var all: Array = power.network(_power_bat)
			var ch := 0.0
			for d in all:
				if d["kind"] == "bat":
					ch += d["charge"]
			hud.power_panel.show_relay(n, ch)
			return
		"feed":
			var flv: Array = PowerScript.FEED_LEVELS[clampi(int(_power_bat.get("level", 1)), 0, PowerScript.FEED_LEVELS.size() - 1)]
			hud.power_panel.show_feeder(_power_bat.get("on", true), flv[0], PowerScript.feed_state_text(_power_bat), PowerScript.FEED_INK,
					avg_food(), int(_power_bat.get("drops", 0)))
			return
		"pump":
			var plv: Array = PowerScript.PUMP_LEVELS[clampi(int(_power_bat.get("level", 0)), 0, PowerScript.PUMP_LEVELS.size() - 1)]
			hud.power_panel.show_pump(_power_bat.get("on", true), plv[0], PowerScript.pump_state_text(_power_bat), eco.oxygen,
					power.charge_near(_power_bat), plv[1])
			return
		"flow":
			var wlv: Array = PowerScript.FLOW_LEVELS[clampi(int(_power_bat.get("level", 1)), 0, PowerScript.FLOW_LEVELS.size() - 1)]
			var wdn: String = PowerScript.FLOW_DIRS[clampi(int(_power_bat.get("dir", 0)), 0, PowerScript.FLOW_DIRS.size() - 1)][0]
			hud.power_panel.show_flow(_power_bat.get("on", true), wlv[0], wdn, PowerScript.flow_state_text(_power_bat),
					power.charge_near(_power_bat), wlv[1], wlv[2])
			return
		"sun":
			var sb: Array = power.batteries_near(_power_bat)
			var sc := 0.0
			for b in sb:
				sc += b["charge"]
			hud.power_panel.show_solar(float(_power_bat.get("light", 1.0)), str(_power_bat.get("weather", "晴れ")), float(_power_bat.get("rate", 0.0)),
					PowerScript.sun_state_text(_power_bat), sb.size(), sc, PowerScript.BAT_CAP * sb.size(), float(_power_bat.get("made", 0.0)))
			return
		"gen":
			var bats: Array = power.batteries_near(_power_bat)
			hud.power_panel.show_generator(bats.size(), power.charge_near(_power_bat), PowerScript.BAT_CAP * bats.size(), int(_power_bat.get("strikes", 0)))
			return
		"heat":
			var lv: Array = PowerScript.HEAT_LEVELS[_power_bat["level"]]
			hud.power_panel.show_heater(_power_bat["on"], lv[0], _power_bat["target"], _power_bat["water_t"],
					PowerScript.state_text(_power_bat), power.charge_near(_power_bat), lv[1])
			return
	hud.power_panel.show_state(_power_bat["charge"], PowerScript.BAT_CAP, power.total_charge(), power.total_capacity(),
			power.gens_near(_power_bat), ink_max() - ink)


## 蓄電池のコマンド:⚡ を インクに変える
func _on_power_command(amount: float) -> void:
	var got: float = power.convert(_power_bat, amount, ink_max() - ink)
	if got <= 0.0:
		return
	ink = minf(ink + got, ink_max())
	sfx.play("ready", 1.2, -2.0)
	popup("インク +%d" % roundi(got), PowerScript.body_rect(_power_bat).get_center() + Vector2(0, -10), Color(1.5, 0.7, 1.3))
	_refresh_power_panel()


## ヒーターの パネルの操作:オン・オフ / 強さ / 設定水温
func _on_heater_action(action: String) -> void:
	var d := _power_bat
	if d.is_empty() or not (d["kind"] in ["heat", "pump", "feed", "flow"]):
		return
	match action:
		"toggle":
			d["on"] = not d["on"]
			sfx.play("grab", 1.6 if d["on"] else 1.0, -4.0)
		"level":
			var nlv: int = { "pump": PowerScript.PUMP_LEVELS.size(), "feed": PowerScript.FEED_LEVELS.size(), "flow": PowerScript.FLOW_LEVELS.size() }.get(d["kind"], PowerScript.HEAT_LEVELS.size())
			d["level"] = (int(d["level"]) + 1) % nlv
			sfx.play("grab", 1.2 + 0.2 * d["level"], -6.0)
		"dir":
			d["dir"] = (int(d.get("dir", 0)) + 1) % PowerScript.FLOW_DIRS.size()
			sfx.play("grab", 1.3, -6.0)
		"up":
			d["target"] = minf(d["target"] + PowerScript.TARGET_STEP, PowerScript.TARGET_MAX)
			sfx.play("grab", 1.4, -8.0)
		"down":
			d["target"] = maxf(d["target"] - PowerScript.TARGET_STEP, PowerScript.TARGET_MIN)
			sfx.play("grab", 1.1, -8.0)
	_refresh_power_panel()


## こわれた装置を見張り、ヒーターを動かし、パネルを書きかえる
## ソーラーパネルの 日ざし:[倍率, 天気の名前]。出来事が 起きている間だけ かわる
func sun_weather() -> Array:
	var w: Array = [1.0, "晴れ"]
	if event_active and PowerScript.SUN_WEATHER.has(event_id):
		w = PowerScript.SUN_WEATHER[event_id]
	var dl := daylight()
	if dl <= 0.01:
		return [0.0, "夜"]
	var ph: String = PHASES[phase_index()][1]
	return [float(w[0]) * dl, "%s・%s" % [w[1], ph]]


func _update_power(dt: float) -> void:
	power.update_heaters(dt, sim, current)
	power.update_jellies(dt, creatures.creatures)
	power.update_solar(dt, creatures.occ, sun_weather())
	_pump_boost = power.update_pumps(dt, creatures.occ, eco.oxygen)
	power.update_flows(dt, creatures.occ, current)
	_update_feeders(dt)
	_update_highlight(dt)
	# 動いている ポンプは エアストーンと同じく 上向きの 水流も つくる
	for d in power.devices:
		if d["kind"] == "pump" and d.get("state", "") == "pump":
			var pc: Vector2 = PowerScript.body_rect(d).get_center()
			var y := pc.y - 6.0
			while y > water_top + 3.0:
				current.drive_toward(Vector2(pc.x, y), Vector2(0, -AIR_LIFT), 4.0, minf(dt * 3.0, 1.0))
				y -= 8.0
	for d in power.update(dt, creatures.occ):
		var lost := " ⚡%d が きえた" % roundi(d["charge"]) if d["kind"] == "bat" and d["charge"] >= 1.0 else ""
		popup(PowerScript.label_of(d["kind"]) + " が こわれた" + lost, PowerScript.body_rect(d).get_center(), Color(1.6, 0.7, 0.5))
		if is_same(d, _power_bat):
			_power_bat = {}
			hud.power_panel.visible = false
	if hud.power_panel.visible:
		_refresh_power_panel()


## こさめ:出来事の ない 日に、水そうの 水が はじめより へっていれば ときどき ふる(水が 少し もどる)。
## 雨つぶは 空から ふる 水なので、屋根が あると 入らない。はじめの 量の DRIZZLE_STOP まで もどると やむ
func _update_drizzle(dt: float) -> void:
	if _water_full <= 0.0:
		# はじめの 水の 量(水が おちついてから はかる。古い セーブは ロードした 時の 量)
		if day > 1 or day_t >= 2.0:
			_water_full = float(tank_water())
		return
	if _drizzle_left > 0.0:
		_drizzle_left -= dt
		if float(tank_water()) >= _water_full * DRIZZLE_STOP:
			_drizzle_left = minf(_drizzle_left, 2.0)
		_tick_drizzle(dt)
		if _drizzle_left <= 0.0:
			_end_drizzle()
		return
	if day < 2 or _drizzle_day == day or day_t < DRIZZLE_START or day_t > DRIZZLE_START + 10.0:
		return
	if event_active or event_id != "" or weather.event_on(day) != "":
		return
	# 水が つめたい 間は ふらない(氷は 水に 数えないので、とけると 多すぎに なる)
	if eco.water_temp < 3.0:
		return
	_drizzle_day = day
	_drizzle_from = tank_water()
	if float(_drizzle_from) >= _water_full * DRIZZLE_LOW or rng.randf() >= DRIZZLE_CHANCE:
		return
	_drizzle_left = DRIZZLE_LEN
	_drizzle_t = 0.0
	var at := Vector2((tank_l + tank_r) * 0.5, tank_top - 14.0)
	popup("こさめが ふってきた(水が 少し もどる)", at, Color(0.7, 0.9, 1.6))
	viewer.caption_only("こさめが ふってきた")


func _tick_drizzle(dt: float) -> void:
	_drizzle_t -= dt
	if _drizzle_t > 0.0:
		return
	# 始めと 終わりは まばら
	var t := DRIZZLE_LEN - _drizzle_left
	var ramp := clampf(minf(t, _drizzle_left) / 3.0, 0.25, 1.0)
	_drizzle_t = 0.07 / ramp
	var x := rng.randf_range(tank_l - 30.0, tank_r - 10.0)
	var y := sky_y() + rng.randf_range(0.0, 6.0)
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(x, y), Vector2(x + 40.0, y), 0.5,
			MaterialDB.id_of("water"), 0)


func _end_drizzle() -> void:
	_drizzle_left = 0.0
	var gain := roundi(float(tank_water() - _drizzle_from) / maxf(_water_full, 1.0) * 100.0)
	if gain >= 1:
		journal.add(day, "event", "こさめが ふって、水そうの 水が もどった(+%d%%)" % gain)
	else:
		journal.add(day, "event", "こさめが ふったが、水そうには ほとんど 入らなかった(屋根や 穴は ない?)")


## 大雨:水そうのまわりの広い範囲に、空から雨つぶ(水)をふらせる。始めと終わりは小雨。
## 空中の水は横に散らばらずに まっすぐ落ち、風があれば流されて斜めにふる
func _tick_rain(s: float) -> void:
	if _event_timer > 0.0:
		return
	var t := event_len - event_left
	var ramp := clampf(minf(t, event_left) / 4.0, 0.15, 1.0)
	_event_timer = 0.02 / (s * ramp)
	# 短い横線を確率で塗る(水は 15% の確率で置かれる)ので、1回で数つぶの雨になる
	var x := rng.randf_range(tank_l - 220.0, tank_r + 160.0)
	x = clampf(x, FLOOR_MARGIN, float(sim.width) - 70.0)
	var y := sky_y() + rng.randf_range(0.0, 6.0)
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, Vector2(x, y), Vector2(x + 70.0, y), 0.5,
			MaterialDB.id_of("water"), 0)


## 強風:始めと終わりはゆっくり強まり・弱まる。突風でときどき さらに強くなる
func _tick_gale(dt: float, s: float) -> void:
	var t := event_len - event_left
	var ramp := clampf(minf(t, event_left) / 3.0, 0.0, 1.0)
	var gust := 0.75 + 0.25 * _breeze_noise.get_noise_2d(_wind_time * 0.6, 50.0) * 2.0
	var power := minf(0.5 + 0.12 * s, 0.95) * gust * ramp
	_wind_extra = Vector2(_gale_dir * power, -0.05 * power)
	# 風上から落ち葉が舞いこんでくる(水に落ちると、やがてエサになる)
	_leaf_t -= dt
	if _leaf_t <= 0.0 and ramp > 0.3:
		_leaf_t = rng.randf_range(0.08, 0.2)
		var span := tank_r - tank_l
		var x := rng.randf_range(tank_l - span * 0.3, tank_r - span * 0.3) if _gale_dir > 0.0 else rng.randf_range(tank_l + span * 0.3, tank_r + span * 0.3)
		var p := Vector2(x, rng.randf_range(sky_y() + 4.0, water_top - 40.0))
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, rng.randf_range(0.6, 1.4), MaterialDB.id_of("leaf"), FallingSandSim.STAMP_SOLID)
	if _event_timer <= 0.0:
		_event_timer = rng.randf_range(2.0, 3.5)
		if ramp > 0.5:
			sfx.play("gust", rng.randf_range(0.85, 1.15), -4.0, 1.0)


## 地震:初めに小さくゆれ(初期微動)、それから大きくゆれ(本震)、あとは ときどき余震。
## ゆれている間、置いた固体に傷がつき、水や砂の表面が左右にゆさぶられ、くらげも飛ばされる
func _tick_quake(dt: float, s: float) -> void:
	var p := 1.0 - event_left / event_len
	var target := 0.0
	if p < 0.12:
		target = 0.25
	elif p < 0.45:
		target = 1.0
	else:
		# 余震:ゆれる(_quake_burst > 0)→ しずまる(_quake_gap 秒)をくり返す
		_quake_burst -= dt
		if _quake_burst <= -_quake_gap:
			_quake_burst = rng.randf_range(0.6, 1.4)
			_quake_gap = rng.randf_range(1.5, 3.5)
		target = 0.55 * (1.0 - p) * 2.0 if _quake_burst > 0.0 else 0.05
	_quake_amp = move_toward(_quake_amp, target, dt * 2.5)
	var a := _quake_amp
	_shake = maxf(_shake, a * 0.9)
	# 地面の横ゆれの加速度。地震の波はいろいろな周期がまざるので、水そうの水が揺れやすい周期の近く(ときどき ずれる)と、
	# 速い細かいゆれを重ねる。水が揺れやすい周期に近いほど、ゆれは だんだん大きくなる(共振)
	var w := _slosh_omega()
	var detune := 1.0 + _breeze_noise.get_noise_2d(_wind_time * 0.3, 300.0) * 0.8
	_quake_phase += dt * w * detune
	var fast := _breeze_noise.get_noise_2d(_wind_time * 9.0, 400.0) * 2.0
	_ground_accel = QUAKE_ACCEL * a * (0.7 * sin(_quake_phase) + 0.5 * fast)
	# 置いた固体に傷をつける(金属はほとんど傷つかない)
	_quake_hit_t -= dt
	if a > 0.3 and _quake_hit_t <= 0.0:
		_quake_hit_t = 0.06 / a
		var c := Vector2(rng.randf_range(tank_l - 20, tank_r + 20), rng.randf_range(tank_top - 90, floor_y))
		sim.stamp(FallingSandSim.BRUSH_DAMAGE, FallingSandSim.SHAPE_ROUND, c, c, rng.randf_range(8.0, 16.0),
				int(140.0 * s * a), 0)
	# くらげをゆさぶる
	_quake_jolt_t -= dt
	if a > 0.1 and _quake_jolt_t <= 0.0:
		_quake_jolt_t = 0.22
		creatures.quake(a)
	# 本震では、日がたつと水そうに ひびが入ることがある
	if not _quake_cracked and a > 0.9 and day >= 4:
		_quake_cracked = true
		if rng.randf() < minf(0.25 + (day - 4) * 0.1, 0.6):
			_make_hole(2.0 + minf(day * 0.2, 2.0), "ひびが入った!")
	_quake_sound_t -= dt
	if a > 0.15 and _quake_sound_t <= 0.0:
		_quake_sound_t = 1.1
		sfx.play("quake", rng.randf_range(0.85, 1.1), linear_to_db(clampf(a, 0.2, 1.0)), 0.5)


## 風:ふだんのそよ風は、向きと強さがノイズでゆっくり変わる。出来事の分を足して sim に渡す
func _update_wind(dt: float) -> void:
	_wind_time += dt
	var dir := clampf(_breeze_noise.get_noise_2d(_wind_time * BREEZE_TURN, 0.0) * 2.2, -1.0, 1.0)
	var gust := clampf(0.55 + _breeze_noise.get_noise_2d(_wind_time * BREEZE_GUST, 100.0) * 0.9, 0.0, 1.0)
	var lift := _breeze_noise.get_noise_2d(_wind_time * 0.05, 200.0) * 0.06
	breeze = Vector2(dir * BREEZE_MAX * gust, lift * gust)
	if not event_active or (event_id != "gale" and event_id != "wildfire"):
		_wind_extra = _wind_extra.move_toward(Vector2.ZERO, dt * 0.5)
	if not event_active or event_id != "quake":
		_ground_accel = 0.0
	_update_slosh(dt)
	sim.wind = breeze + _wind_extra
	_update_streaks(dt)


## 水そうの水がいちばん揺れやすい ゆれの速さ(角振動数 rad/秒)。水の波の式 ω² = g k tanh(k h) で、
## 1 セル = 1 cm として、波長は水そうの幅の 2 倍(k = π / 幅)、h は水の深さ(底の砂の分を少し引く)
func _slosh_omega() -> float:
	var k := PI / TANK_W
	var h := maxf(floor_y - water_top - 20.0, 20.0)
	return sqrt(GRAVITY_CM * k * tanh(k * h))


## 水のゆれ:地面の加速度でゆすられる減衰振動。じっとしていれば傾き = 地面の加速度と同じ大きさで逆向き
## (止まった水そうを横に加速すると、水面は加速と反対側が高くなる)。水の揺れはなかなか おさまらない(減衰が小さい)
func _update_slosh(dt: float) -> void:
	var w := _slosh_omega()
	var steps := maxi(1, ceili(dt * w * 4.0))
	var h := dt / steps
	for i in steps:
		var acc := -2.0 * SLOSH_DAMPING * w * _slosh_v - w * w * (_slosh + _ground_accel)
		_slosh_v += acc * h
		_slosh += _slosh_v * h
	_slosh = clampf(_slosh, -0.8, 0.8)
	sim.slosh = _slosh


## 風のすじ:空の部分を風に流されて動く短い線
func _update_streaks(dt: float) -> void:
	var w := float(sim.width)
	var top := 0.0
	var bottom := water_top
	var want := int(70.0 * w / 768.0)
	if _streaks.size() < want:
		for i in want - _streaks.size():
			_streaks.append(Vector3(rng.randf() * w, rng.randf_range(top, bottom), rng.randf()))
	var v := (breeze + _wind_extra) * 320.0
	for i in _streaks.size():
		var st := _streaks[i]
		st.x += v.x * dt * (0.7 + st.z * 0.6)
		st.y += v.y * dt + sin(_wind_time * 1.3 + st.z * 9.0) * 4.0 * dt
		if st.x < -20.0 or st.x > w + 20.0 or st.y < top or st.y > bottom:
			st = Vector3(w + 10.0 if v.x < 0.0 else -10.0, rng.randf_range(top, bottom), rng.randf())
		_streaks[i] = st


## 風の向きと強さの文字(HUD 用)
func wind_text() -> String:
	var wx := breeze.x + _wind_extra.x
	var a := absf(wx)
	if a < 0.02:
		return "風  なし"
	var arrow := "→" if wx > 0.0 else "←"
	var n := 1 if a < 0.1 else (2 if a < 0.25 else (3 if a < 0.5 else 4))
	var names := ["そよ風", "風", "強い風", "暴風"]
	return "風  %s  %s" % [arrow.repeat(n), names[n - 1]]


func _end_event() -> void:
	# 出来事を のりこえた(一生の きろく)
	if EVENTS.has(event_id):
		var alive := 0
		for c in creatures.creatures:
			if not c.dead and not c.polyp:
				c.note(day, "%sを のりこえた" % EVENTS[event_id][0])
				alive += 1
		journal.add(day, "event", "%s が おさまった(くらげ %d匹)" % [EVENTS[event_id][0], alive])
		if alive > 0:
			_discover("storm", Vector2((tank_l + tank_r) * 0.5, water_top + 20.0))
	event_active = false
	_ambient_target = _base_ambient
	_sun_target = 0.0
	_strikes.clear()
	_quake_amp = 0.0
	sharks.send_home()
	hud.banner("%s が おさまった" % EVENTS[event_id][0], "", Color(0.8, 1.2, 0.9), 1.5)
	sfx.play("calm")
	# 今日の出来事はおしまい(残しておくと、次のフレームで同じ出来事がまた始まってしまう)
	event_id = ""


## はじめの水そうに 植物プランクトンと 動物プランクトンの群れを いくつか入れる(生態系の たね)
func _seed_plankton() -> void:
	for k in 5:
		var p := Vector2(rng.randf_range(tank_l + 20, tank_r - 20), rng.randf_range(water_top + 8, floor_y - 14))
		var zoo := k >= 3
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, 3.0 if zoo else 5.0,
				MaterialDB.id_of("daphnia" if zoo else "plankton"), 0)


func _on_sim_stats(counts: PackedInt32Array) -> void:
	eco.on_stats(counts)
	_update_fire_watch(counts)


# ---------------- 火事 ----------------

## 山火事:火の粉が ふってくる側(-1 左 / 1 右)
var _fire_side: float = 1.0
## 燃えている(火・青い炎)セルの数と、火事の知らせ
var fire_cells: int = 0
var _fire_alarm: bool = false
const FIRE_ALARM := 40          # 燃えている セルが これより多いと「火事だ!」
const FIRE_CALM := 6            # これより少なくなると「火が消えた」


## 山火事:風上の空から 火の粉が 風に のって ななめに ふってくる。風も 少し強まる
func _tick_wildfire(s: float) -> void:
	if _event_timer > 0.0:
		return
	_event_timer = 0.09 / s
	var w := tank_r - tank_l
	# 風上の はしから 水そうの まん中くらいまで
	var x := (tank_l - 20.0 if _fire_side < 0.0 else tank_r + 20.0) - _fire_side * rng.randf_range(0.0, w * 0.75)
	var p := Vector2(x, sky_y() + rng.randf_range(0.0, 10.0))
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, rng.randf_range(0.8, 1.6), MaterialDB.id_of("ember"),
			FallingSandSim.STAMP_SOLID)
	# 風下へ 少し強い風(火の粉を 水そうの上へ運ぶ)
	_wind_extra = _wind_extra.move_toward(Vector2(-_fire_side * 0.18 * minf(s, 1.6), 0.0), 0.02)


## 燃えている セルを数えて、火事を知らせる(出来事の 山火事でも、プレイヤーの火・かみなり・溶岩からの火でも)
func _update_fire_watch(counts: PackedInt32Array) -> void:
	var f_id := MaterialDB.id_of("fire")
	var b_id := MaterialDB.id_of("blue_fire")
	if counts.size() <= maxi(f_id, b_id):
		return
	fire_cells = counts[f_id] + counts[b_id]
	if not _fire_alarm and fire_cells > FIRE_ALARM:
		_fire_alarm = true
		hud.banner("火事だ!", "水をかけるか、消すツールで火を消そう。煙が水面をおおうと 酸素が へる", Color(1.9, 0.6, 0.25), 2.0)
		sfx.play("event", 1.3, -2.0)
	elif _fire_alarm and fire_cells < FIRE_CALM:
		_fire_alarm = false
		hud.banner("火が消えた", "", Color(0.8, 1.2, 0.9), 1.2)


## 生態系の帯・図で えらんだ物を 画面で 点滅させる(もう一度 えらぶと やめる。HIGHLIGHT_TIME 秒で 自動で やめる)
const HIGHLIGHT_TIME := 10.0
const HIGHLIGHT_MAT := { "snow": "marine_snow", "phyto": "plankton", "zoo": "daphnia" }
const HIGHLIGHT_NAME := { "snow": "マリンスノー", "phyto": "植物プランクトン", "zoo": "動物プランクトン", "jelly": "くらげ" }
var _hl_key: String = ""
## このゲームで おきた けんかの 回数
var quarrels: int = 0
var _hl_t: float = 0.0


func _on_highlight(key: String) -> void:
	if key == _hl_key:
		_set_highlight("")
		return
	match key:
		"nutrient":
			hud.toast("栄養塩は 水に とけていて 見えない(数だけ わかる)", Color(0.95, 0.85, 0.5))
			return
		"oxygen":
			hud.toast("酸素は 水に とけていて 見えない(水面の 泡や 水草が ふやす)", Color(0.55, 0.8, 1.0))
			return
	_set_highlight(key)
	var n: int = creatures.creatures.size() if key == "jelly" else int({ "snow": eco.snow, "phyto": eco.phyto, "zoo": eco.zoo }[key])
	hud.toast("%s を 点滅中(%d)  もう一度 クリックで やめる" % [HIGHLIGHT_NAME[key], n], Color(1.0, 0.85, 0.35))
	sfx.play("grab", 1.5, -8.0)


func _set_highlight(key: String) -> void:
	_hl_key = key
	_hl_t = HIGHLIGHT_TIME
	sim.highlight_mat = MaterialDB.id_of(HIGHLIGHT_MAT[key]) if HIGHLIGHT_MAT.has(key) else 0
	hud.eco_panel.active_key = key
	hud.eco_panel._refresh_t = 0.0


func _update_highlight(dt: float) -> void:
	if _hl_key == "":
		return
	_hl_t -= dt
	if _hl_t <= 0.0:
		_set_highlight("")


## けんかの おわり(a = かった子、how = ko / split / calm / draw)
func _on_quarrel_ended(a: Creature, b: Creature, how: String) -> void:
	var mid := (a.pos + b.pos) / 2.0 + Vector2(0, -14)
	match how:
		"ko":
			popup("%s の かち" % a.nickname, mid, Color(1.6, 1.3, 0.6))
		"split":
			popup("けんか おしまい(ひきはなした)", mid, Color(0.9, 1.2, 1.6))
		"calm":
			popup("なだめられて おしまい", mid, Color(0.9, 1.4, 1.0))
		_:
			popup("ぷいっ(けんか おしまい)", mid, Color(1.2, 1.1, 1.0))


## くらげを えらんだ時:まわりに 黄色い 光の わが ひろがる
func _draw_highlight() -> void:
	if _hl_key != "jelly":
		return
	var tm := Time.get_ticks_msec() / 1000.0
	var pulse := 0.5 + 0.5 * sin(tm * 9.0)
	for c in creatures.creatures:
		var r: float = (c.half_size.length() + 3.0) * CELL
		var ph := fmod(tm * 1.2, 1.0)
		_fx.draw_arc(c.pos * CELL, r, 0.0, TAU, 32, Color(2.2, 1.7, 0.35, 0.45 + 0.5 * pulse), CELL * 0.6)
		_fx.draw_arc(c.pos * CELL, r * (1.0 + ph * 0.8), 0.0, TAU, 32, Color(2.2, 1.7, 0.35, 0.5 * (1.0 - ph)), CELL * 0.4)


## くらげの おなかの へいきん(いなければ 1)
func avg_food() -> float:
	var cs: Array = creatures.creatures
	if cs.is_empty():
		return 1.0
	var t := 0.0
	for c in cs:
		t += c.food
	return t / cs.size()


## 自動エサやり器:間かくごとに インクを使って 下に エサを まく。みんな おなかいっぱいなら まかない
func _update_feeders(dt: float) -> void:
	var avg := -1.0
	for d in power.devices:
		if d["kind"] != "feed":
			continue
		if not d.get("on", true):
			d["state"] = "off"
			continue
		var lv: Array = PowerScript.FEED_LEVELS[clampi(int(d.get("level", 1)), 0, PowerScript.FEED_LEVELS.size() - 1)]
		d["_drop"] = minf(float(d.get("_drop", 0.0)) - dt, float(lv[1]))
		if avg < 0.0:
			avg = avg_food()
		if avg >= PowerScript.FEED_FULL:
			d["state"] = "full"
			d["_drop"] = maxf(d["_drop"], 1.0)
			continue
		if not can_use_ink() or ink < PowerScript.FEED_INK:
			d["state"] = "noink"
			d["_drop"] = maxf(d["_drop"], 1.0)
			continue
		d["state"] = "wait"
		if d["_drop"] > 0.0:
			continue
		d["_drop"] = float(lv[1])
		d["drops"] = int(d.get("drops", 0)) + 1
		d["glow"] = 0.8
		ink -= PowerScript.FEED_INK
		var r := PowerScript.body_rect(d)
		var food_id := MaterialDB.id_of("food")
		for k in PowerScript.FEED_DOTS:
			var p := Vector2(r.get_center().x + rng.randf_range(-PowerScript.FEED_SPREAD, PowerScript.FEED_SPREAD), r.end.y + rng.randf_range(1.0, 4.0))
			sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, 1.4, food_id, 0)
		sfx.play("place", 1.6, -10.0, 0.05)


## 自然に流れてくるエサ(従来の受け身の供給)。生態系が育つまでの 救済として、
## はじめの 2 日と、動物プランクトンが少ない時だけ 流れてくる
func _update_food(dt: float) -> void:
	_food_t -= dt
	if _food_t > 0.0:
		return
	_food_t = FOOD_INTERVAL
	if day > 2 and eco.zoo >= eco.ZOO_LOW * 3:
		return
	var p := Vector2(rng.randf_range(tank_l + 10, tank_r - 10), water_top + rng.randf_range(2, 8))
	sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_ROUND, p, p, 1.6, MaterialDB.id_of("food"), FallingSandSim.STAMP_SOLID)


## 画面の左右・下の端まで来たくらげは奈落に落ちて いなくなる(水そうの中では端に届かない)。
## つかんでいる間は落ちない
func _check_fallen() -> void:
	var w := float(sim.width)
	var h := float(sim.height)
	for c: Creature in creatures.creatures.duplicate():
		if c.grabbed:
			continue
		var hs: Vector2 = c.half_size
		# CreatureWorld は体が画面からはみ出さないよう位置を止めるので、止まる所まで来たら落ちたとみなす
		if c.pos.y >= h - hs.y - 1.5 or c.pos.x <= hs.x + 1.5 or c.pos.x >= w - hs.x - 1.5:
			creatures.remove(c)
			popup("奈落に落ちてしまった…", Vector2(clampf(c.pos.x, 20.0, w - 20.0), h - 12.0), Color(0.8, 0.8, 1.3))
			sfx.play("faint", 0.8, 0.0, 0.2)


func _on_died(c: Creature) -> void:
	var msg := "おほしさまに なった…"
	if c.cause == "shark":
		msg = "サメに食べられた…"
	elif c.cause == "dry":
		msg = "%s の ポリプが ひからびた…" % c.nickname
	elif c.cause == "old":
		msg = "%s は 寿命を まっとうした(%.1f 日)" % [c.nickname, c.age_days()]
	popup(msg, c.pos, Color(1.3, 1.2, 0.6))
	# 一生の ふりかえり(墓碑)。長く いっしょに いた 仲間は「おわかれ」を おぼえておく
	var rec: Dictionary = memorial.add(c.life_snapshot(), day, _death_reason(c), "died")
	hud.memorial_panel.announce(rec)
	journal.add(day, "life", "%s が なくなった(%s・%s)" % [c.nickname, _death_reason(c), MemorialScript.dates(rec)])
	for o in creatures.creatures:
		if o != c and not o.dead and float(o.company.get(c.nickname, 0.0)) >= 60.0:
			o.note(day, "%s と おわかれ" % c.nickname)
	viewer.notify(c.pos, "%s(%s)  %s" % [c.nickname, MemorialScript.dates(rec), MemorialScript.epitaph(rec)], 3, 2.0, 9.0)
	population.on_died(c, day)
	sfx.play("died", 1.0, 0.0, 0.3)
	var wave := Shockwave.new()
	wave.radius = 30.0
	wave.position = c.pos * CELL
	add_child(wave)


# ---------------- 天気の めぐり ----------------

## 天気の きびしさの きまり(設定に のこる。新しい 水そうは これで はじまる)
func weather_default() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Sfx.SETTINGS_PATH) == OK:
		return clampi(int(cfg.get_value("farm", "weather", 1)), 0, 2)
	return 1


## ポーズ画面で きびしさを えらんだ:この 水そうの これからの 天気を たて直す(きょう・あしたは 予報どおり)
func set_weather_level(k: int) -> void:
	weather.set_level(k, day, EVENTS, rng)
	if _records_writable():
		var cfg := ConfigFile.new()
		cfg.load(Sfx.SETTINGS_PATH)
		cfg.set_value("farm", "weather", weather.level)
		cfg.save(Sfx.SETTINGS_PATH)


func _weather_name(d: int) -> String:
	var ev := weather.event_on(d)
	return EVENTS[ev][0] if ev != "" else "おだやか"


## 予報に マウスを のせた時の くわしい 説明
func _forecast_tip() -> String:
	var lines := PackedStringArray(["天気よほう(%s)" % weather.spell_text(day)])
	for k in 3:
		var d := day + k
		var ev := weather.event_on(d)
		var head: String = ["きょう", "あした", "あさって"][k]
		if ev == "":
			lines.append("%s(%d日目):おだやか" % [head, d])
		else:
			lines.append("%s(%d日目):%s … %s" % [head, d, EVENTS[ev][0], EVENTS[ev][1]])
	lines.append("天気の きびしさ:%s(ポーズ画面で かえられる)" % WeatherScript.LEVEL_NAMES[weather.level])
	return "\n".join(lines)


# ---------------- 水そうの しんだん ----------------

## 1 秒ごとに しらべる。あぶない(level 2)ことが 新しく おきたら 知らせる(同じ ことは 2 分に 1 回まで)
func _update_diagnosis(dt: float) -> void:
	_game_time += dt
	_diag_t -= dt
	if _diag_t > 0.0:
		return
	_diag_t = 1.0
	diagnosis.update(1.0, self)
	# 水の にごり(見ただけで わかるように):よごれ と 植物プランクトンの ふえすぎ
	sim.murk = clampf((0.65 - eco.cleanliness()) / 0.65, 0.0, 1.0)
	sim.bloom = clampf((float(eco.phyto) / maxf(eco.PHYTO_CAP_FRAC * eco.water, 1.0) - 0.6) / 0.4, 0.0, 1.0)
	_update_love_note()
	for i in diagnosis.issues:
		if int(i["level"]) < 2:
			continue
		var id: String = i["id"]
		if _game_time - float(_diag_alerted.get(id, -999.0)) < 120.0:
			_diag_alerted[id] = maxf(float(_diag_alerted.get(id, -999.0)), _game_time - 60.0)
			continue
		_diag_alerted[id] = _game_time
		var why: String = i["why"][0] if not (i["why"] as Array).is_empty() else ""
		journal.add(day, "event", "しんだん:%s%s" % [i["title"], ("(%s)" % i["value"]) if String(i["value"]) != "" else ""])
		if viewer.on:
			continue
		hud.banner("⚠ %s" % i["title"], "%s   [I] しんだん" % why, Color(1.6, 0.75, 0.6), 3.0)
		sfx.play("warn", 0.8)


## ときめきの ブレーキが 強く きき始めた・ゆるんだ 時に 観察ノートと 小さな おしらせ(1 分は くりかえさない)
func _update_love_note() -> void:
	var n := creatures.creatures.size()
	if _game_time - _love_changed < 60.0:
		return
	if not _love_low and eco.love < 0.4 and n >= 4:
		var why: Array = eco.love_why(n)
		if why.is_empty():
			return
		_love_low = true
		_love_changed = _game_time
		var text := ""
		match String(why[0][0]):
			"crowd":
				text = "くらげが %d匹に ふえて、水そうが きゅうくつに なった(目安 %d匹)" % [n, eco.room()]
			"oxygen":
				text = "水の 酸素が へって、くるしくて 恋どころでは なくなった"
			_:
				text = "エサが たりなくて、みんな おなかを すかせている"
		journal.add(day, "life", "%s。ときめきが ゆっくりに なり、赤ちゃんが できにくい" % text)
		if not viewer.on:
			hud.toast("♡ ときめきが ゆっくりに なった … %s" % why[0][1], Color(1.0, 0.68, 0.85))
	elif _love_low and eco.love > 0.8:
		_love_low = false
		_love_changed = _game_time
		journal.add(day, "life", "水そうに よゆうが もどって、ときめきが もとに もどった")
		if not viewer.on:
			hud.toast("♡ ときめきが もとに もどった", Color(1.0, 0.68, 0.85))


func _toggle_diagnosis() -> void:
	if not hud.diagnosis_panel.is_open() and hud.eco_panel._detail_open:
		hud.eco_panel.toggle()
	hud.diagnosis_panel.toggle()
	sfx.play("click")


## しんだんの「見る」:カメラを その場所へ
func _look_at(cell: Vector2) -> void:
	_follow = false
	cam.position = cell * CELL
	_clamp_camera()
	popup("ここ", cell + Vector2(0, -6), Color(1.6, 1.2, 0.6))


## 穴の 印:0.25 秒ごとに ふさがれていない 穴を しらべる(ふさがった 穴は ここで 一覧から 消える)
func _update_holes(dt: float) -> void:
	_holes_quiet_t = maxf(_holes_quiet_t - dt, 0.0)
	_holes_t -= dt
	if _holes_t > 0.0:
		return
	_holes_t = 0.25
	_open_holes = open_holes() if not holes.is_empty() else []
	# 発見「かべの ひび」:穴が あいて 3 秒 たっても あいていたら(出来事の バナーと かさならないように)
	if not _open_holes.is_empty() and not research.is_found("crack"):
		for h in holes:
			if (h as Array).size() <= 2 or _game_time - float(h[2]) >= 3.0:
				_discover("crack", h[0])
				break


## 穴の 印(ドット):かべの 外がわに 点めつする しずくと、もれて 落ちる 水の つぶ。くずれていれば その上に 「かべが くずれた」
const DROP_ICON := [Vector2i(0, -3), Vector2i(-1, -2), Vector2i(0, -2), Vector2i(1, -2), Vector2i(-2, -1), Vector2i(-1, -1), Vector2i(0, -1),
		Vector2i(1, -1), Vector2i(2, -1), Vector2i(-2, 0), Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]
func _draw_holes() -> void:
	if _open_holes.is_empty() or viewer.on:
		return
	var tm := Time.get_ticks_msec() / 1000.0
	var font := ThemeDB.fallback_font
	for h in _open_holes:
		var p: Vector2 = h["pos"]
		var broken: bool = h["broken"]
		var left := p.x < (tank_l + tank_r) * 0.5
		var ox := (tank_l - 9.0) if left else (tank_r + 8.0)
		var c := (Vector2(ox, p.y)).floor()
		var blink := 0.55 + 0.45 * sin(tm * 6.0)
		var col := Color(1.6, 0.85, 0.45, blink) if broken else Color(0.55, 0.9, 1.7, blink)
		for q in DROP_ICON:
			_fx.draw_rect(Rect2((c + Vector2(q)) * CELL, Vector2(CELL, CELL)), col)
		# もれて 落ちる つぶ(かべの 外がわを 下へ)
		for k in 3:
			var f := fmod(tm * 0.9 + k / 3.0, 1.0)
			var d := (Vector2(c.x + (2.0 if left else -2.0), c.y + 3.0 + f * 12.0)).floor()
			_fx.draw_rect(Rect2(d * CELL, Vector2(CELL, CELL)), Color(0.55, 0.9, 1.7, 0.8 * (1.0 - f)))
		var t := "かべが くずれた" if broken else "水もれ"
		var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var tp := (c + Vector2(0, -6)) * CELL - Vector2(tw * 0.5, 0)
		if left:
			tp.x = minf(tp.x, (tank_l - 5.0) * CELL - tw)
		else:
			tp.x = maxf(tp.x, (tank_r + 5.0) * CELL)
		_fx.draw_string_outline(font, tp, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.85))
		_fx.draw_string(font, tp, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(col, 1.0))


## なおすツールを えらんでいる 間:もとの かべの 形を 点線で 見せ、カーソルの まわりで もどる 所を うすく ぬる
func _draw_repair_ghost() -> void:
	if tool != Tool.REPAIR or viewer.on or over:
		return
	var line := Color(0.55, 1.2, 1.5, 0.55)
	for w in _wall_spans():
		var xa := float(w[0]) - 1.0
		var xb := float(w[1])
		var y := tank_top - 1.0
		while y < floor_y:
			_fx.draw_rect(Rect2(Vector2(xa, y) * CELL, Vector2(CELL, CELL)), line)
			_fx.draw_rect(Rect2(Vector2(xb, y) * CELL, Vector2(CELL, CELL)), line)
			y += 2.0
		for x in range(int(xa), int(xb) + 1, 2):
			_fx.draw_rect(Rect2(Vector2(x, tank_top - 1.0) * CELL, Vector2(CELL, CELL)), line)
	if hud.mouse_over_ui():
		return
	var cell := _mouse_cell()
	var r := repair_radius()
	for w in _wall_spans():
		if cell.x < float(w[0]) - 1.0 - r or cell.x > float(w[1]) + r:
			continue
		var y0 := maxf(tank_top, floorf(cell.y - r)) - 1.0
		var y1 := minf(floor_y - 1.0, ceilf(cell.y + r))
		if y1 < y0:
			continue
		_fx.draw_rect(Rect2(Vector2(float(w[0]) - 1.0, y0) * CELL, Vector2(float(w[1]) - float(w[0]) + 2.0, y1 - y0 + 1.0) * CELL),
				Color(0.6, 1.3, 1.6, 0.22 if can_use_ink() else 0.08))


## 水そうの 中の 液体の セル数(しんだん用。もれて 外へ 出た 水は 数えない)
func tank_water() -> int:
	var occ = creatures.occ
	var n := 0
	var b0: Vector2i = occ.block_of(Vector2(tank_l, tank_top))
	var b1: Vector2i = occ.block_of(Vector2(tank_r - 1.0, floor_y))
	for by in range(b0.y, b1.y + 1):
		for bx in range(b0.x, b1.x + 1):
			n += OccMap.liquid(occ.raw(Vector2i(bx, by)))
	return n


## まだ ふさがれていない 穴の うち、いちばん 新しい 物(なければ null)。{ "pos": セル, "broken": 穴から 上の かべが くずれ落ちたか }
func open_hole() -> Variant:
	var hs := open_holes()
	return hs[0] if not hs.is_empty() else null


## まだ ふさがれていない 穴(新しい 順)。
## 穴の 下の かべと くらべる。水面の すぐ下の かべ(固い 物。つくりなおした かべが 少し ずれていても よい)が 半分 なければ
## くずれている。穴の ブロックが 半分 あいていれば あいている。つまった 砂・がれきは いまは ふさいでいる ものと 数えるが、
## また 流れ出すので、一覧から 消すのは 固い 物で ふさがった 時だけ
func open_holes() -> Array:
	var out := []
	var occ = creatures.occ
	var hard := func(c: Vector2) -> int:
		var r: int = occ.raw(occ.block_of(c))
		return OccMap.solid(r) + OccMap.hard(r)
	for k in range(holes.size() - 1, -1, -1):
		var p: Vector2 = holes[k][0]
		# あけた すぐ後は まだ 世界に とどいていない(かべが 見えるので「ふさがった」と まちがえない)
		if (holes[k] as Array).size() > 2 and _game_time - float(holes[k][2]) < 1.0:
			out.append({ "pos": p, "broken": false })
			continue
		# 下の かべ(床の 近くなら 壊れない 床も かべと 数える)
		var half := mini(hard.call(p + Vector2(0, 10)), 16) * 0.5
		var top_y := minf(p.y - 10.0, water_top + 4.0)
		var wall_up := 0
		for dx in [-4.0, 0.0, 4.0]:
			wall_up = maxi(wall_up, hard.call(Vector2(p.x + dx, top_y)))
		var ra: int = occ.raw(occ.block_of(p + Vector2(0, -10)))
		if wall_up < half or OccMap.solid(ra) + OccMap.hard(ra) + OccMap.powder(ra) < half:
			out.append({ "pos": p, "broken": true })
			continue
		var rh: int = occ.raw(occ.block_of(p))
		var here: int = hard.call(p)
		if here + OccMap.powder(rh) < half:
			out.append({ "pos": p, "broken": false })
			continue
		if here >= half:
			holes.remove_at(k)
			_on_hole_fixed(p)
	return out


## 穴が 固い 物で ふさがった(なおすツール・木や 石で)。ロードの すぐ後は だまって 消す
func _on_hole_fixed(p: Vector2) -> void:
	if _holes_quiet_t > 0.0:
		return
	popup("かべが なおった!", p + Vector2(0, -6), Color(0.7, 1.6, 1.0))
	sfx.play("ready", 1.3, -6.0, 0.2)
	if holes.is_empty():
		journal.add(day, "event", "水そうの かべの 穴を ぜんぶ ふさいだ")


## 墓碑の「さいご」
func _death_reason(c: Creature) -> String:
	match c.cause:
		"shark":
			return "サメに 食べられた"
		"dry":
			return "ポリプのまま ひからびた"
		"old":
			return "寿命を まっとうした"
	if c.hydration < 0.2:
		return "水の外で ひからびた"
	if c.burning_t > 0.0:
		return "燃えてしまった"
	if c.temp > c.ph_hot + 6.0:
		return "暑さに たえられなかった"
	if c.temp < c.ph_cold - 6.0:
		return "寒さに たえられなかった"
	if c.submerged > 0.5 and c.env_oxygen < 0.3:
		return "水の 酸素が たりなかった"
	if c.load >= 6:
		return "砂に うもれた"
	if c.food <= 0.02:
		return "おなかが すきすぎた"
	return "力つきた"


func _game_over() -> void:
	_set_viewing(false)
	over = true
	_painting = false
	_erasing = false
	creatures.release()
	sfx.play("over")
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	var best_days: int = cfg.get_value("farm", "days", 0)
	var best_pop: int = cfg.get_value("farm", "pop", 0)
	var record := false
	# 開発者モードを使った回は記録を残さない
	if not _dev_used:
		record = day > best_days or max_pop > best_pop
		best_days = maxi(best_days, day)
		best_pop = maxi(best_pop, max_pop)
		cfg.set_value("farm", "days", best_days)
		cfg.set_value("farm", "pop", best_pop)
		if _records_writable():
			cfg.save(SAVE_PATH)
	hud.show_over(day, max_pop, born_count, best_days, best_pop, record, _dev_used)


# ---------------- セーブ・ロード ----------------

## 牧場の 変数で そのまま 保存する物
const SAVE_KEYS := ["day", "day_t", "ink", "_peak_pop", "tank_seed", "theme_name", "_base_ambient", "water_top",
	"tank_l", "tank_r", "tank_top", "floor_y", "max_pop", "born_count", "tent_record", "event_id", "event_active",
	"event_left", "event_len", "_event_timer", "_volcano_x", "_gale_dir", "_fire_side", "_crabs_dropped", "_last_event",
	"_ambient_target", "_sun_target", "_dev_used", "_food_t", "_wind_time", "quarrels"]
var _saving: bool = false
var _save_queue: Array = []


## セーブ:世界の セルを 読んでから(1〜2 フレーム後)ファイルに書く。quiet:オートセーブ(小さく 知らせる)。done:書きおわったら 呼ぶ
## セル以外の状態は たのんだ時点で写し取る(待つ間に新規開始・ロードが起きても、別の状態を保存しないため)。
## セーブ中に たのまれた分は順番待ちにして、書きおわってから処理する(done を先に呼ばない)。
func save_game(slot: String, quiet: bool = false, done: Callable = Callable()) -> void:
	if over or FarmSave.path_of(slot) == "":
		if done.is_valid():
			done.call()
		return
	if _saving:
		_save_queue.append([slot, quiet, done])
		return
	_start_save(slot, quiet, done)


func _start_save(slot: String, quiet: bool, done: Callable) -> void:
	_saving = true
	var f := {}
	for k in SAVE_KEYS:
		f[k] = get(k)
	f["_air_stones"] = Array(_air_stones)
	f["breeze_seed"] = _breeze_noise.seed
	f["ambient"] = sim.ambient_temp
	f["sun"] = sim.sun_power
	var mats := []
	for d in MaterialDB.all():
		mats.append(d["name"])
	var alive := creatures.creatures.filter(func(c: Creature) -> bool: return not c.dead)
	var snap := {
		"slot": slot, "quiet": quiet, "done": done,
		"day": day, "pop": alive.size(), "theme": theme_name, "seed": tank_seed,
		"tank_l": tank_l, "tank_r": tank_r, "tank_top": tank_top,
		"body": {
			"w": sim.width, "h": sim.height, "mats": mats, "farm": f,
			"creatures": alive.map(func(c: Creature) -> Dictionary: return c.save_state()),
			"crabs": FarmSave.plain(crabs.crabs), "sharks": FarmSave.plain(sharks.sharks),
			"power": FarmSave.plain(power.devices),
			"toys": FarmSave.plain(toys.toys),
			"cleaners": FarmSave.plain(cleaners.cleaners),
			"eco": { "nutrient": eco.nutrient, "microbes": eco.microbes, "oxygen": eco.oxygen, "history": eco.history.duplicate(true) },
			"pop": population.to_dict(), "rescue": rescue.to_dict(), "current": current.v.duplicate(),
			"research": research.to_dict(),
			"memorial": memorial.to_dict(),
			"journal": journal.to_array(),
			"weather": weather.to_dict(), "holes": holes.duplicate(true), "love_low": _love_low, "water_full": _water_full,
		},
	}
	sim.request_cells(_on_cells_for_save.bind(snap))


func _on_cells_for_save(cells: PackedByteArray, snap: Dictionary) -> void:
	_saving = false
	var slot: String = snap["slot"]
	var quiet: bool = snap["quiet"]
	var done: Callable = snap["done"]
	var body: Dictionary = snap["body"]
	body["cells"] = cells
	var header := { "time": Time.get_unix_time_from_system(), "day": snap["day"], "pop": snap["pop"], "theme": snap["theme"], "seed": snap["seed"] }
	var ok := FarmSave.write(slot, header, body)
	if ok:
		if quiet:
			popup("オートセーブ", Vector2((snap["tank_l"] + snap["tank_r"]) / 2.0, snap["tank_top"] - 6.0), Color(0.7, 0.9, 1.2, 0.8))
		else:
			hud.banner("セーブした", "%s(%d日目・くらげ %d匹)" % [FarmSave.slot_name(slot), snap["day"], snap["pop"]], Color(0.7, 1.3, 1.0), 1.6)
			sfx.play("ready", 1.2, -4.0)
	elif not quiet:
		hud.banner("セーブできなかった", "", Color(1.5, 0.6, 0.5), 2.0)
	if done.is_valid():
		done.call()
	if not _save_queue.is_empty():
		var next: Array = _save_queue.pop_front()
		_start_save(next[0], next[1], next[2])


## セーブ本体の形の確認(大きさ・型)。ここを通らない物はロードを始めない
func _valid_save_body(b: Dictionary) -> bool:
	if b.is_empty() or int(b.get("w", 0)) != sim.width or int(b.get("h", 0)) != sim.height:
		return false
	if not (b.get("farm") is Dictionary):
		return false
	var cells: Variant = b.get("cells")
	if not (cells is PackedByteArray) or (cells as PackedByteArray).size() != sim.width * sim.height * 8:
		return false
	for k in ["mats", "creatures", "crabs", "sharks", "power", "cleaners"]:
		if b.has(k) and not (b[k] is Array):
			return false
	for k in ["eco", "pop", "rescue"]:
		if b.has(k) and not (b[k] is Dictionary):
			return false
	for d in b.get("creatures", []):
		if not (d is Dictionary):
			return false
	return true


## ロード:ファイルから 牧場を もどす。いったん 新しい水そうを 作ってから、世界の セルと 状態を 上書きする
func load_game(slot: String) -> bool:
	var b := FarmSave.read_body(slot)
	# 現在の世界を壊す前に、中身の形を確かめる(失敗したら今の進行をそのまま残す)
	if not _valid_save_body(b):
		hud.banner("ロードできなかった", "%s が 読めない" % FarmSave.slot_name(slot), Color(1.5, 0.6, 0.5), 2.0)
		return false
	var f: Dictionary = b["farm"]
	_new_game(int(f.get("tank_seed", 0)))
	hud.close_dialog()
	_set_paused(false)
	creatures.clear()
	crabs.clear()
	sharks.clear()
	power.reset()
	population.reset()
	rescue.reset()
	if not sim.load_cells(_remap_cells(b["cells"], b.get("mats", []))):
		hud.banner("ロードできなかった", "世界の大きさが ちがう", Color(1.5, 0.6, 0.5), 2.0)
		return false
	for k in SAVE_KEYS:
		if f.has(k):
			set(k, f[k])
	_air_stones.assign(f.get("_air_stones", []))
	_breeze_noise.seed = int(f.get("breeze_seed", _breeze_noise.seed))
	sim.ambient_temp = float(f.get("ambient", _base_ambient))
	sim.sun_power = float(f.get("sun", 0.0))
	if event_active and not EVENTS.has(event_id):
		event_active = false
		event_id = ""
	for d in b.get("creatures", []):
		var now: Dictionary = d.get("now", {})
		var c := creatures.spawn(now.get("pos", Vector2((tank_l + tank_r) / 2.0, water_top + 20.0)), bool(d.get("baby", false)))
		if c == null:
			break
		c.load_state(d)
		c.emote = ""
		c.emote_t = 0.0
	crabs.crabs.assign(b.get("crabs", []))
	for c in crabs.crabs:
		c["qid"] = crabs._next_key()
	sharks.sharks.assign(b.get("sharks", []))
	for s in sharks.sharks:
		s["qid"] = sharks._next_key()
	power.devices.assign(b.get("power", []))
	toys.load_from(b.get("toys", []))
	cleaners.load_from(b.get("cleaners", []))
	# 粗い地図が ロードした世界に かわるまで こわれたか 見ない(古い地図で こわれた あつかいに しない)
	for d in power.devices:
		d["t"] = 0.0
	var e: Dictionary = b.get("eco", {})
	eco.nutrient = float(e.get("nutrient", eco.nutrient))
	eco.microbes = float(e.get("microbes", eco.microbes))
	eco.oxygen = float(e.get("oxygen", eco.oxygen))
	eco.history = (e.get("history", {}) as Dictionary).duplicate(true)
	population.from_dict(b.get("pop", {}))
	rescue.from_dict(b.get("rescue", {}))
	memorial.from_array(b.get("memorial", []))
	journal.from_array(b.get("journal", []))
	weather.from_dict(b.get("weather", {}), weather_default())
	weather.plan(day, EVENTS, rng)
	holes = (b.get("holes", []) as Array).duplicate(true)
	# あいた 時は 前の 遊びの 時計なので 使わない
	for h in holes:
		if (h as Array).size() > 2:
			h[2] = -999.0
	_open_holes.clear()
	_holes_quiet_t = 2.0
	_repairing = false
	_water_full = float(b.get("water_full", 0.0))
	_drizzle_left = 0.0
	_love_low = bool(b.get("love_low", false))
	_love_changed = -999.0
	diagnosis.reset()
	_diag_alerted.clear()
	# 研究の きろくが ない 古いセーブは ぜんぶ 解放済み
	if b.has("research"):
		research.from_dict(b["research"])
	else:
		research.unlock_all()
	hud.refresh_locks()
	var cv: PackedFloat32Array = b.get("current", PackedFloat32Array())
	if cv.size() == current.v.size():
		current.v = cv
	material_name = "food"
	_set_tool(Tool.MATERIAL)
	hud.select_material(material_name)
	hud.banner("ロードした", "%s ・ %d日目 ・ %s" % [FarmSave.slot_name(slot), day, theme_name], Color(0.7, 1.3, 1.0), 2.0)
	return true


## 物質の 並びが セーブの時と ちがえば、セルの 物質の番号を 名前で 付けかえる(なくなった物質は 空気)
func _remap_cells(cells: PackedByteArray, names: Array) -> PackedByteArray:
	var all := MaterialDB.all()
	var same := names.size() == all.size()
	if same:
		for i in names.size():
			if names[i] != all[i]["name"]:
				same = false
				break
	if same or names.is_empty():
		return cells
	var map := PackedInt32Array()
	map.resize(256)
	for i in 256:
		map[i] = i if i < all.size() else 0
	for i in names.size():
		map[i] = maxi(MaterialDB.id_of(names[i]), 0)
	var a := cells.to_int32_array()
	for i in range(0, a.size(), 2):
		var x := a[i]
		a[i] = (x & ~0xFF) | map[x & 0xFF]
	return a.to_byte_array()


# ---------------- 開発者モード ----------------

## 好きな出来事を いますぐ起こす(日数の条件は無視。起きている出来事は先に終わらせる)
func _dev_event(id: String) -> void:
	if over:
		return
	_dev_used = true
	if event_active:
		_end_event()
	event_id = id
	_last_event = id
	_start_event()


func _dev_action(action: String) -> void:
	if over:
		return
	_dev_used = true
	sfx.play("click")
	match action:
		"end":
			if event_active:
				_end_event()
			elif event_id != "":
				event_id = ""   # 予報だけ出ている出来事を取り消す
		"next_day":
			if event_active:
				_end_event()
			event_id = ""
			day_t = DAY_LENGTH
		"day_up":
			day = mini(day + 1, 99)
		"day_down":
			day = maxi(day - 1, 1)
		"ink":
			ink = ink_max()
		"jelly", "rare":
			var c := creatures.spawn(Vector2(rng.randf_range(tank_l + 30.0, tank_r - 30.0), water_top + 25.0))
			if c == null:
				popup("これ以上 ふやせない(%d匹まで)" % FallingSandSim.MAX_CREATURES, _mouse_cell(), Color(1.4, 0.8, 0.6))
				return
			c.food = 0.8
			if action == "rare":
				# 角か羽(または両方)を持たせる
				var r := rng.randf()
				if r < 0.67:
					c.genes["horn"][0] = rng.randi_range(1, 2)
				if r >= 0.33:
					c.genes["wing"][0] = rng.randi_range(1, 2)
				# 電気か炎の力(半分くらいの子)
				if rng.randf() < 0.5:
					c.genes["power"][0] = rng.randi_range(1, 2)
				c.express()
				popup("めずらしい! %s" % c.rare_look(), c.pos + Vector2(0, -12), Color(1.6, 1.4, 0.6))


## 開発者モードのパネルに出す、いまの様子
func _dev_info() -> String:
	var ev := "なし"
	if event_active:
		ev = "%s(のこり %d秒・強さ ×%.2f)" % [EVENTS[event_id][0], ceili(event_left), _strength()]
	elif event_id != "":
		ev = "予報:%s" % EVENTS[event_id][0]
	return "%d日目  %d / %d秒   くらげ %d匹  サメ %d匹\n出来事:%s\n強さは日数で決まる(×%.2f)" % [
			day, int(day_t), int(DAY_LENGTH), creatures.creatures.size(), sharks.count(), ev, _strength()]


static func load_best() -> Vector2i:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	return Vector2i(cfg.get_value("farm", "days", 0), cfg.get_value("farm", "pop", 0))


# ---------------- 鑑賞モード ----------------

func _set_viewing(v: bool) -> void:
	if v == viewer.on:
		return
	if v:
		_select(null)
		_set_highlight("")
		_painting = false
		_erasing = false
		_shape_anchor = null
		mover.cancel()
		creatures.release()
		sharks.release()
		crabs.release()
		cleaners.release()
		hud.visible = false
		current_view.show_arrows = false
		viewer.enter()
	else:
		viewer.exit()
		hud.visible = true
	sfx.play("click")


## 鑑賞モードの 操作:H・Esc で もどる、T・M・F11 は ふだんどおり。左クリックで その子を 追う、右クリックで 次の 見どころ。
## ホイール・ドラッグ(左/中)で 自分で 見る(しばらく さわらないと 自動に もどる)
func _viewing_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_H, KEY_ESCAPE:
				_set_viewing(false)
			KEY_T:
				_cycle_speed()
			KEY_M:
				Sfx.toggle_mute()
			KEY_N:
				_toggle_glow_music()
			KEY_F11:
				var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
			KEY_Z:
				viewer.skip()
		return
	if not event is InputEventMouseButton:
		return
	var e := event as InputEventMouseButton
	if e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		zoom_at(cam.zoom.x * (ZOOM_STEP if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP), get_global_mouse_position())
		viewer.manual()
	elif e.button_index == MOUSE_BUTTON_LEFT or e.button_index == MOUSE_BUTTON_MIDDLE:
		if e.pressed:
			_pan_anchor = get_global_mouse_position()
			_mid_click = get_viewport().get_mouse_position()
		else:
			_pan_anchor = null
			# 動かさずに はなした = クリック:その子を 追う(何もない所なら 自動に もどる)
			if _mid_click != null and (_mid_click as Vector2).distance_to(get_viewport().get_mouse_position()) <= MID_CLICK_SLOP and e.button_index == MOUSE_BUTTON_LEFT:
				viewer.lock_on(creatures.creature_at(_mouse_cell(), 5.0))
			_mid_click = null
	elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
		viewer.skip()


# ---------------- 研究 ----------------

func _lock_name(ok: bool, p: Dictionary) -> String:
	return "" if ok or p.is_empty() else String(p["name"])


func _locked_popup(p: Dictionary) -> void:
	var name: String = p.get("name", "?")
	popup("🔒 研究「%s」で 使えるようになる [K]" % name, _mouse_cell(), Color(1.4, 1.1, 0.6))
	sfx.play("click", 0.7, -6.0)


func _update_research(dt: float) -> void:
	# 開発者モード(F1)の間は ぜんぶ 使える
	if research.dev != hud.dev_panel.visible:
		research.dev = hud.dev_panel.visible
		hud.refresh_locks()
	hud.research_panel.hide_strip = hud.jelly_list.visible or hud.journal_panel.is_open()
	_research_finished(research.tick(dt, creatures.happy_weight()))
	_check_finds(dt)


## ボーナスの ひらめき(赤ちゃん・おとなに なった)
func _research_give(amount: float, at: Vector2) -> void:
	popup("ひらめき +%d" % roundi(amount), at, Color(1.0, 1.3, 1.6, 0.85))
	_research_finished(research.give(amount))


## 発見「光の 合唱」:そばに 仲間が いて、光が これだけ そろった くらげが 2 匹(なかよし・家族ほど そろいやすい)
const CHORUS_SYNC := 0.8


## ときどき 見はる 発見:光の 合唱(そばの 仲間と 光が そろった くらげが 2 匹)・夜の 水そう(夜に 鑑賞モードで 20 秒)
func _check_finds(dt: float) -> void:
	if viewer.on and phase_name() == "night":
		_night_watch_t += dt
		if _night_watch_t >= 20.0:
			_discover("night_watch", Vector2((tank_l + tank_r) * 0.5, water_top + 20.0))
	_find_t -= dt
	if _find_t > 0.0:
		return
	_find_t = 1.0
	if not research.is_found("chorus"):
		var n := 0
		var at := Vector2.ZERO
		for c in creatures.creatures:
			if not c.dead and not c.polyp and c.near_n >= 1 and c.glow_sync >= CHORUS_SYNC:
				n += 1
				at = c.pos
		if n >= 2:
			_discover("chorus", at)


## 発見した(はじめての 時だけ):ひらめき・研究が すすむ・ノートに 書く・おしらせ
func _discover(id: String, at: Vector2) -> void:
	var res: Dictionary = research.discover(id, day)
	if res.is_empty():
		return
	var d: Dictionary = res["d"]
	var sub := "ひらめき +%d" % roundi(float(d["bonus"]))
	var boosted: PackedStringArray = res["boosted"]
	if not boosted.is_empty():
		sub += "・研究が すすんだ:" + "・".join(boosted)
	for p in ResearchScript.PROJECTS:
		if p.get("find", "") == id:
			sub += "・かくれた 研究「%s」が あらわれた" % p["name"]
	journal.add(day, "find", "発見「%s」:%s" % [d["name"], d["text"]])
	hud.banner("発見!  %s" % d["name"], String(d["text"]) + "\n" + sub + "   (J:観察ノート)", Color(1.0, 0.85, 0.5), 4.0)
	popup("★ 発見:%s" % d["name"], at + Vector2(0, -16), Color(1.7, 1.4, 0.6))
	viewer.caption_only("発見:%s  %s" % [d["name"], d["text"]])
	sfx.play("ready", 1.5, -2.0, 0.2)
	hud.refresh_locks()
	_research_finished(res["finished"])


## J キー・研究の 一覧の ボタン:観察ノート(研究の 一覧と かさならないように とじる)
func _toggle_notebook() -> void:
	if hud.research_panel.is_open():
		hud.research_panel.toggle()
	hud.journal_panel.toggle()
	sfx.play("click")


func _research_finished(id: String) -> void:
	if id == "":
		return
	var p := ResearchScript.project(id)
	hud.refresh_locks()
	viewer.caption_only("研究 完了:%s" % p["name"])
	var un := ResearchScript.unlock_names(p, hud.research_panel.label_of)
	journal.add(day, "research", "研究「%s」が 完了。%s" % [p["name"], ("使えるように なった:" + un) if un != "" else p["desc"]])
	hud.banner("研究 完了!  %s" % p["name"], ("使えるようになった:" + un if un != "" else p["desc"]) + "   (K:次の研究を えらぶ)",
			Color(0.7, 1.4, 1.0), 3.5)
	sfx.play("grow", 1.3, -2.0)


func _on_research_chosen(id: String) -> void:
	if research.choose(id):
		sfx.play("click")
		# たくわえだけで 終わることも ある
		if research.is_done(id):
			_research_finished(id)


# ---------------- インク ----------------

## インクの最大値:基本 + くらげの最多数が INK_GROW_FROM をこえた分 × INK_GROW
func ink_max() -> float:
	return INK_MAX + INK_GROW * maxi(_peak_pop - INK_GROW_FROM + 1, 0)


func ink_rate() -> float:
	return INK_BASE + INK_PER_HAPPY * creatures.happy_weight()


func _update_ink(dt: float) -> void:
	var n := creatures.creatures.size()
	if n > _peak_pop:
		var before := ink_max()
		_peak_pop = n
		if ink_max() > before:
			popup("インクの最大値 +%d (%d)" % [int(ink_max() - before), int(ink_max())],
					Vector2((tank_l + tank_r) / 2.0, water_top - 12.0), Color(1.5, 0.7, 1.3))
	ink = minf(ink + ink_rate() * dt, ink_max())


## 実際に置いたセルの数だけ払い、消したセルの数だけ戻る(GPU が数えて毎フレーム届く)
func _on_brush_counted(placed: int, erased: int) -> void:
	var before := ink
	ink = clampf(ink - placed * _paint_cost + erased * ERASE_REFUND, 0.0, ink_max())
	if placed > 0:
		sfx.play("place", PLACE_PITCH.get("metal" if tool == Tool.REPAIR else material_name, 1.0) * randf_range(0.93, 1.07), -3.0, 0.07)
	if erased > 0:
		sfx.play("erase", randf_range(0.9, 1.1), -3.0, 0.08)
	# 使い切ったら少しのあいだ置けない(インクが少し戻ってもすぐにはできない。消すのはいつでもできる)
	if before > 0.0 and ink <= 0.0:
		_ink_lock = INK_LOCK_TIME
		_painting = false
		_erasing = false
		hud.flash_ink()
		sfx.play("noink")
		popup("インク切れ!", _mouse_cell(), Color(1.6, 0.6, 0.6))


## 置けるか(インクがあって、インク切れの待ち時間でもない)。消すのはインクがなくてもできる
func can_use_ink() -> bool:
	return ink > 0.0 and _ink_lock <= 0.0


func _cost_of(n: String) -> float:
	for m in MATERIALS:
		if m[0] == n:
			return m[1]
	return 1.0


# ---------------- 入力 ----------------

func _unhandled_input(event: InputEvent) -> void:
	if viewer.on:
		_viewing_input(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		match key:
			KEY_ESCAPE:
				if not over:
					_set_paused(not _paused)
			KEY_F3:
				creatures.debug_visible = not creatures.debug_visible
			KEY_F1:
				hud.dev_panel.visible = not hud.dev_panel.visible
				if hud.dev_panel.visible:
					_dev_used = true
				sfx.play("click")
			KEY_L:
				hud.jelly_list.toggle()
				sfx.play("click")
			KEY_K:
				if hud.journal_panel.is_open():
					hud.journal_panel.close()
				hud.research_panel.toggle()
				sfx.play("click")
			KEY_J:
				_toggle_notebook()
			KEY_H:
				if not (_paused or over):
					_set_viewing(true)
			KEY_O:
				if hud.diagnosis_panel.is_open():
					hud.diagnosis_panel.close()
				hud.eco_panel.toggle()
				sfx.play("click")
			KEY_I:
				_toggle_diagnosis()
			KEY_T:
				_cycle_speed()
			KEY_G:
				hud.evo_panel.toggle()
				sfx.play("click")
			KEY_M:
				var muted := Sfx.toggle_mute()
				popup("音:オフ" if muted else "音:オン", _mouse_cell(), Color(1.2, 1.2, 1.4))
			KEY_N:
				_toggle_glow_music()
			KEY_F11:
				var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
			KEY_Q:
				_set_tool(Tool.MATERIAL)
			KEY_C:
				_set_tool(Tool.CURRENT)
			KEY_E:
				_set_tool(Tool.ERASE)
			KEY_F:
				_set_tool(Tool.GRAB)
			KEY_R:
				_set_tool(Tool.INSPECT)
			KEY_B:
				_set_tool(Tool.REPAIR)
			KEY_V:
				# うごかす。もう一度 押すと 形(円・四角・なげなわ)を かえる
				if tool == Tool.MOVE:
					_cycle_move_shape()
					sfx.play("click")
				else:
					_set_tool(Tool.MOVE)
			KEY_Z:
				reset_view()
			_:
				# 数字キー:分類をえらぶ。いま その分類の物質を使っていれば、次の物質へ
				if key >= KEY_1 and key <= KEY_9 and key - KEY_1 < CATEGORIES.size():
					# 研究で 使える物だけを 順に
					var items: Array = (CATEGORIES[key - KEY_1]["items"] as Array).filter(func(n: String) -> bool: return research.item_unlocked(n))
					if items.is_empty():
						_locked_popup(ResearchScript.project_for_item(CATEGORIES[key - KEY_1]["items"][0]))
						return
					var cur := hud.category_choice(key - KEY_1)
					if not items.has(cur):
						cur = items[0]
					if tool == Tool.MATERIAL and items.has(material_name):
						cur = items[(items.find(material_name) + 1) % items.size()]
					material_name = cur
					hud.select_material(material_name)
					_set_tool(Tool.MATERIAL)
		return
	# 拡大縮小・移動はポーズ中やおしまいの後もできる(Ctrl+ホイールはブラシの太さ)
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var up := e.button_index == MOUSE_BUTTON_WHEEL_UP
			# うごかすツール(円):ホイールで 円の 大きさ(拡大縮小は Ctrl+ホイール)
			if tool == Tool.MOVE and mover.is_quick() and not (_paused or over):
				if e.ctrl_pressed:
					zoom_at(cam.zoom.x * (ZOOM_STEP if up else 1.0 / ZOOM_STEP), get_global_mouse_position())
				else:
					mover.change_radius(up)
				return
			if e.ctrl_pressed:
				if not (_paused or over):
					sim.brush_radius = clampf(sim.brush_radius + (1.0 if up else -1.0), 1.0, 14.0)
			else:
				zoom_at(cam.zoom.x * (ZOOM_STEP if up else 1.0 / ZOOM_STEP), get_global_mouse_position())
			return
		if e.button_index == MOUSE_BUTTON_MIDDLE:
			# 中ボタン:装置の上なら パネルを開く。生き物の上なら つかむ(はなすと はなす)。何もない所ならドラッグで視点を動かす
			if e.pressed:
				var dev: Dictionary = {} if (_paused or over) or hud.mouse_over_ui() else power.device_at(_mouse_cell())
				if not dev.is_empty():
					_open_device(dev)
				elif not (_paused or over) and not hud.mouse_over_ui() and _grab_at(_mouse_cell()):
					_mid_grab = true
				else:
					_pan_anchor = get_global_mouse_position()
					_mid_click = get_viewport().get_mouse_position() if not hud.mouse_over_ui() else null
			else:
				_pan_anchor = null
				if _mid_click != null:
					if (_mid_click as Vector2).distance_to(get_viewport().get_mouse_position()) <= MID_CLICK_SLOP:
						_dismiss_info()
					_mid_click = null
				if _mid_grab:
					_mid_grab = false
					_release_grab()
			return
	if _paused or over or not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			# 蓄電池をクリック(置く・しらべるツールで。しらべるツールなら どの装置でも):パネルを開く
			if mb.pressed and (tool == Tool.MATERIAL or tool == Tool.INSPECT):
				var bat: Dictionary = power.device_at(_mouse_cell()) if tool == Tool.INSPECT else power.battery_at(_mouse_cell())
				if not bat.is_empty():
					_open_battery(bat)
					return
			# 装置は 1 クリックで 1 台置く(ぬったり ドラッグしたりは しない)
			if tool == Tool.MATERIAL and PowerScript.is_device(material_name):
				if mb.pressed:
					_place_device(material_name, _mouse_cell())
				return
			if tool == Tool.MATERIAL and ToysScript.is_toy(material_name):
				if mb.pressed:
					_place_toy(material_name, _mouse_cell())
				return
			if tool == Tool.MATERIAL and CleanersScript.is_cleaner(material_name):
				if mb.pressed:
					_place_cleaner(material_name, _mouse_cell())
				return
			# 消すツールで エビ・貝を クリック:水そうから 出す(インクが 半分 もどる)
			if tool == Tool.ERASE and mb.pressed and not hud.mouse_over_ui():
				var cl: Dictionary = cleaners.cleaner_at(_mouse_cell())
				if not cl.is_empty():
					var back: float = CleanersScript.cost_of(cl["kind"]) * 0.5
					cleaners.remove(cl)
					ink = minf(ink + back, ink_max())
					sfx.play("erase", 1.4, -4.0, 0.05)
					popup("%s を 水そうから 出した(インク +%d)" % [CleanersScript.NAMES[cl["kind"]], roundi(back)], _mouse_cell(), Color(0.9, 1.2, 1.5))
					return
			# 消すツールで おもちゃを クリック:しまう(インクが 半分 もどる)
			if tool == Tool.ERASE and mb.pressed and not hud.mouse_over_ui():
				var ty: Dictionary = toys.toy_at(_mouse_cell())
				if not ty.is_empty():
					var back: float = ToysScript.BALL_COST if ty["kind"] == "ball" else ToysScript.TUNNEL_COST
					back *= 0.5
					toys.remove(ty)
					ink = minf(ink + back, ink_max())
					sfx.play("erase", 1.2, -4.0, 0.05)
					popup("%s を しまった(インク +%d)" % ["ボール" if ty["kind"] == "ball" else "トンネル", roundi(back)], _mouse_cell(), Color(0.9, 1.2, 1.5))
					return
			if tool == Tool.MOVE:
				if mb.pressed:
					if not hud.mouse_over_ui():
						mover.press(_mouse_cell())
				else:
					mover.release(_mouse_cell())
				return
			if tool == Tool.GRAB:
				if mb.pressed:
					_grab_at(_mouse_cell())
				else:
					_release_grab()
				return
			if tool == Tool.CURRENT:
				# 水流ツール:押している間 _update_current が流れを起こす
				_current_prev = null
				_current_dir = Vector2.ZERO
				return
			if tool == Tool.REPAIR:
				# なおすツール:押している間 _update_input が かべを もどす
				_repairing = mb.pressed and not hud.mouse_over_ui()
				return
			if tool == Tool.INSPECT:
				if mb.pressed:
					# しらべる:くらげ(いなければサメ)を選んでステータスを出す。何もない所なら選ぶのをやめる
					var c := creatures.creature_at(_mouse_cell(), 4.0)
					var sh: Dictionary = {} if c != null else sharks.shark_at(_mouse_cell())
					if c != null:
						_select(c)
						_discover("jelly", c.pos)
					elif not sh.is_empty():
						_select(sh)
						_discover("shark", _mouse_cell())
					else:
						_select(null)
						_inspect_cell()
				return
			_on_button(mb, tool == Tool.ERASE)
		MOUSE_BUTTON_RIGHT:
			if tool == Tool.MOVE:
				if mb.pressed and mover.state != MoverScript.St.WAITING:
					mover.cancel()
				return
			if tool == Tool.CURRENT:
				return   # 右ボタンは流れを しずめる(_update_current)
			if tool == Tool.ERASE:
				if mb.pressed:
					# 消すツールの右クリック:押した所の物質を覚えて、それだけ消す
					if not _pick_only_mat():
						return
				else:
					_only_mat = -1
				_on_button(mb, true)
				return
			# ふだんの右クリック:スポイト(マウスの下の物質をえらぶ)
			if mb.pressed:
				_spoit()


## しらべるツールで 物質を クリック:はじめて 見た 物なら 発見
func _inspect_cell() -> void:
	var all := MaterialDB.all()
	if _cursor_mat <= 0 or _cursor_mat >= all.size():
		return
	var n: String = all[_cursor_mat].get("name", "")
	var id: String = research.inspect_match(n, _cursor_temp)
	if id != "":
		_discover(id, _mouse_cell())


## 何もない所を 中クリック:くらげ・サメの 情報(ステータス)と 装置の パネルを とじる
func _dismiss_info() -> void:
	var had := _selected != null or hud.power_panel.visible
	_select(null)
	_power_bat = {}
	hud.power_panel.visible = false
	if had:
		sfx.play("click", 0.8, -6.0)


## 上の帯の ツールの ボタン。うごかすツールを 使っている時に もう一度 押すと 形を かえる
func _on_tool_button(id: int) -> void:
	sfx.play("click")
	if id == Tool.MOVE and tool == Tool.MOVE:
		_cycle_move_shape()
		hud.select_tool(id)
		return
	_set_tool(id)


func _cycle_move_shape() -> void:
	mover.next_shape()
	hud.set_tool_sub(Tool.MOVE, "%s [V]" % mover.shape_name())
	popup("うごかす:%s で えらぶ" % mover.shape_name(), _mouse_cell(), Color(0.9, 1.3, 1.6))


## つかむ:くらげ → サメ → カニ の順に、マウスの下にいるものをつかむ。つかめたら true
func _grab_at(cell: Vector2) -> bool:
	var c := creatures.creature_at(cell, 4.0)
	# くらげが いなければ おもちゃ
	if c == null:
		var ty: Dictionary = toys.toy_at(cell)
		if not ty.is_empty():
			toys.grab(ty)
			sfx.play("grab")
			return true
	# くらげがいなければサメをつかむ(水から出せば やがて空へ帰る)
	var sh: Dictionary = {} if c != null else sharks.shark_at(cell)
	# くらげ・サメがいなければ カニをつかむ
	var cr: Dictionary = crabs.crab_at(cell) if c == null and sh.is_empty() else {}
	# それも いなければ エビ・貝
	var cl: Dictionary = cleaners.cleaner_at(cell) if c == null and sh.is_empty() and cr.is_empty() else {}
	creatures.grab(c)
	sharks.grab(sh)
	crabs.grab(cr)
	cleaners.grab(cl)
	if c != null:
		_select(c)
	elif not sh.is_empty():
		_select(sh)
	var got := c != null or not sh.is_empty() or not cr.is_empty() or not cl.is_empty()
	if got:
		sfx.play("grab")
	return got


func _release_grab() -> void:
	if creatures.is_grabbing() or sharks.is_grabbing() or crabs.is_grabbing() or toys.is_grabbing() or cleaners.is_grabbing():
		sfx.play("throw")
	toys.release()
	cleaners.release()
	creatures.release()
	sharks.release()
	crabs.release()


## スポイト:マウスの下の物質を、置く物質にする(置けない物質なら そう出す)
func _spoit() -> void:
	var m := _cursor_mat
	var all := MaterialDB.all()
	var d: Dictionary = all[m] if m > 0 and m < all.size() else {}
	if d.is_empty() or d.get("name", "") == "body":
		return
	var n: String = SPOIT_ALIAS.get(d["name"], d["name"])
	var ok := false
	for mm in MATERIALS:
		if mm[0] == n:
			ok = true
	if not ok:
		popup("%s は 置けない" % d.get("label", "?"), _mouse_cell(), Color(1.2, 1.2, 1.4))
		return
	if not research.item_unlocked(n):
		_locked_popup(ResearchScript.project_for_item(n))
		return
	material_name = n
	hud.select_material(n)
	_set_tool(Tool.MATERIAL)
	popup("スポイト:%s" % all[MaterialDB.id_of(n)]["label"], _mouse_cell(), Color(1.0, 1.3, 1.5))
	sfx.play("click")


## マウスの下の物質を「これだけ消す」物質にする。空気・壊れない壁・くらげの体なら覚えない(false)
func _pick_only_mat() -> bool:
	var m := _cursor_mat
	var all := MaterialDB.all()
	var d: Dictionary = all[m] if m > 0 and m < all.size() else {}
	if d.is_empty() or d.get("indestructible", false) or d.get("name", "") == "body":
		_only_mat = -1
		popup("消せる物質の上で右クリック", _mouse_cell(), Color(1.2, 1.2, 1.4))
		return false
	_only_mat = m
	popup("%s だけ消す" % d.get("label", "?"), _mouse_cell(), Color(1.0, 1.3, 1.5))
	sfx.play("click")
	return true


func _on_button(mb: InputEventMouseButton, erase: bool) -> void:
	if mb.pressed and (mb.shift_pressed or mb.ctrl_pressed):
		_shape_anchor = _mouse_cell()
		_shape_rect = mb.ctrl_pressed
		_shape_erase = erase
		_shape_only = _only_mat if erase else -1
		return
	if not mb.pressed and _shape_anchor != null and _shape_erase == erase:
		_commit_shape()
		return
	if erase:
		_erasing = mb.pressed
	else:
		_painting = mb.pressed


func _commit_shape() -> void:
	var from: Vector2 = _shape_anchor
	_shape_anchor = null
	if not _shape_erase and not can_use_ink():
		_no_ink(_mouse_cell())
		return
	var shape := FallingSandSim.SHAPE_RECT if _shape_rect else FallingSandSim.SHAPE_ROUND
	var flags := FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_KEEP_WALLS | FallingSandSim.STAMP_COUNT
	if _shape_erase:
		var only := _shape_only
		_shape_only = -1
		if only >= 0:
			flags |= FallingSandSim.STAMP_ONLY_MAT
		sim.stamp(FallingSandSim.BRUSH_ERASE, shape, from, _mouse_cell(), sim.brush_radius, maxi(only, 0), flags)
	else:
		# 図形はいちどにたくさん置くので、先に試し置きで「置けるセルの数」を数え、インクが足りるときだけ置く
		if not _shape_test.is_empty():
			return
		_shape_test = { "shape": shape, "from": from, "to": _mouse_cell(), "radius": sim.brush_radius,
				"mat": MaterialDB.id_of(material_name), "cost": _cost_of(material_name), "name": material_name }
		sim.stamp(FallingSandSim.BRUSH_PAINT, shape, from, _shape_test["to"], sim.brush_radius, _shape_test["mat"],
				FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_TEST)


func _on_shape_tested(count: int) -> void:
	if _shape_test.is_empty():
		return
	var t := _shape_test
	_shape_test = {}
	if count <= 0:
		return
	var need: float = count * float(t["cost"])
	if need > ink or not can_use_ink():
		_no_ink(t["to"])
		popup("インクが足りない(%d いる)" % ceili(need), t["to"], Color(1.6, 0.6, 0.8))
		return
	_paint_cost = t["cost"]
	sim.stamp(FallingSandSim.BRUSH_PAINT, t["shape"], t["from"], t["to"], t["radius"], t["mat"],
			FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_KEEP_WALLS | FallingSandSim.STAMP_COUNT)


func _update_input(delta: float, cell: Vector2) -> void:
	var allow: bool = not _paused and not over and not viewer.on
	_painting = _painting and allow and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	_erasing = _erasing and allow and tool == Tool.ERASE and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or
			Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if _shape_anchor != null:
		var btn := MOUSE_BUTTON_RIGHT if _shape_erase and tool != Tool.ERASE else MOUSE_BUTTON_LEFT
		if not Input.is_mouse_button_pressed(btn) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_commit_shape()
	# なおすツール:押している間、もとの かべを もどす(インクが いる)
	_repairing = _repairing and allow and tool == Tool.REPAIR and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if _repairing:
		if can_use_ink():
			_paint_cost = REPAIR_COST
			_repair_at(cell)
		else:
			_ink_warn -= delta
			if _ink_warn <= 0.0:
				_ink_warn = 0.6
				_no_ink(cell)
	var mode := FallingSandSim.BRUSH_NONE
	var want := _erasing or (_painting and tool == Tool.MATERIAL)
	if _erasing:
		# 消すのはインクがなくてもできる(インクが戻る)
		mode = FallingSandSim.BRUSH_ERASE
		_paint_cost = 0.0
	elif want and can_use_ink():
		mode = FallingSandSim.BRUSH_PAINT
		_paint_cost = _cost_of(material_name)
	elif want:
			_ink_warn -= delta
			if _ink_warn <= 0.0:
				_ink_warn = 0.6
				_no_ink(cell)
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_only_mat = -1
	sim.brush_flags = FallingSandSim.STAMP_KEEP_WALLS | FallingSandSim.STAMP_COUNT
	sim.brush_material = MaterialDB.id_of(material_name)
	if mode == FallingSandSim.BRUSH_ERASE and _only_mat >= 0:
		sim.brush_flags |= FallingSandSim.STAMP_ONLY_MAT
		sim.brush_material = _only_mat
	sim.brush_pos = cell
	sim.brush_mode = mode
	# なつき:手で エサを まいた(近くの くらげが「手の エサ」と おぼえる)
	if mode == FallingSandSim.BRUSH_PAINT and (material_name == "food" or material_name == "daphnia"):
		_hand_feed_t -= delta
		if _hand_feed_t <= 0.0:
			_hand_feed_t = 0.3
			creatures.hand_fed(cell)
	else:
		_hand_feed_t = 0.0


## 水そうの 左右の かべ(はじめに 金属で つくった 所)。[x0, x1] は stamp の 角(x0 - 1 .. x1 の 列)。
## 上は tank_top - 1 から、下は 壊れない 床の 上(floor_y - 1)まで
func _wall_spans() -> Array:
	return [[tank_l - 3.0, tank_l], [tank_r, tank_r + 3.0]]


func repair_radius() -> float:
	return maxf(sim.brush_radius, 2.0) + 1.0


## なおすツール:カーソルの まわりに ある もとの かべを 金属で もどす。つまった がれき・砂・水も 上書きする。
## もとの かべの 外には 何も 置かない。もどした セルの 数だけ インクを 払う(brush_counted)
func _repair_at(cell: Vector2) -> void:
	var r := repair_radius()
	var metal := MaterialDB.id_of("metal")
	var flags := FallingSandSim.STAMP_SOLID | FallingSandSim.STAMP_KEEP_WALLS | FallingSandSim.STAMP_COUNT | FallingSandSim.STAMP_REPLACE_LOOSE
	for w in _wall_spans():
		if cell.x < float(w[0]) - 1.0 - r or cell.x > float(w[1]) + r:
			continue
		var y0 := maxf(tank_top, floorf(cell.y - r))
		var y1 := minf(floor_y - 1.0, ceilf(cell.y + r))
		if y1 < y0:
			continue
		sim.stamp(FallingSandSim.BRUSH_PAINT, FallingSandSim.SHAPE_RECT, Vector2(w[0], y0), Vector2(w[1], y1), 1, metal, flags)


## なつき:水の中で とまっている カーソルが「手」(置く・消す・つかむ 間と、鑑賞モード・パネルの上では 手に ならない)
func _update_hand(delta: float, cell: Vector2) -> void:
	if creatures.hand_pin != null:
		creatures.hand = creatures.hand_pin
		return
	var vp := get_viewport()
	var ok: bool = not viewer.on and not _paused and not over and not _painting and not _erasing and not creatures.is_grabbing() \
			and vp.get_visible_rect().has_point(vp.get_mouse_position()) and not hud.mouse_over_ui() \
			and Rect2(tank_l, water_top, tank_r - tank_l, floor_y - water_top).has_point(cell)
	if not ok:
		_hand_still_t = 0.0
		_hand_anchor = cell
		creatures.hand = null
		return
	if cell.distance_to(_hand_anchor) > 2.0:
		_hand_anchor = cell
		_hand_still_t = 0.0
	else:
		_hand_still_t += delta
	creatures.hand = cell if _hand_still_t >= HAND_STILL else null


## 手との できごと(一生の きろく・ノート・おしらせ)
func _on_hand_event(c: Creature, kind: String) -> void:
	match kind:
		"fed_first":
			c.note(day, "はじめて 手から ごはんを もらった")
		"tamed":
			c.note(day, "手に なついた")
			popup("%s が なついた ♥" % c.nickname, c.pos + Vector2(0, -14), Color(1.7, 1.0, 1.3))
			journal.add(day, "life", "%s が あなたの 手に なついた(とまっている 手に よってくる)" % c.nickname)
			viewer.notify(c, "%s が あなたの 手に なついた" % c.nickname, 2)
			sfx.play("ready", 1.3, -2.0, 0.3)
			_discover("hand", c.pos)
		"feared":
			c.note(day, "手を こわがるように なった")
			popup("%s は 手が こわくなった…" % c.nickname, c.pos + Vector2(0, -14), Color(0.9, 1.0, 1.5))
			journal.add(day, "life", "%s が あなたの 手を こわがるように なった" % c.nickname)
		"rescued":
			c.note(day, "手に たすけられた")
			popup("%s を たすけた(なつき ↑)" % c.nickname, c.pos + Vector2(0, -14), Color(1.0, 1.5, 1.1))
			journal.add(day, "life", "%s を 手で たすけた" % c.nickname)
		"thrown":
			popup("なげられて びっくり(なつき ↓)", c.pos + Vector2(0, -12), Color(1.3, 1.1, 0.9))


# ---------------- 水流 ----------------

## エアストーンの泡の柱:石の上の水を水面まで押し上げる(まわりの水は横から回りこんで、ゆっくり回る流れになる)。
## 石が消されたら(OccMap で固い物がなくなったら)やめる
func _tick_air_stones(dt: float) -> void:
	if _air_stones.is_empty():
		return
	_air_check_t -= dt
	var check := _air_check_t <= 0.0
	if check:
		_air_check_t = 1.0
	for k in range(_air_stones.size() - 1, -1, -1):
		var p: Vector2 = _air_stones[k]
		if check and OccMap.solid(creatures.occ.raw(creatures.occ.block_of(p + Vector2(0, 1)))) == 0:
			_air_stones.remove_at(k)
			continue
		var y := p.y - 3.0
		while y > water_top + 3.0:
			current.drive_toward(Vector2(p.x, y), Vector2(0, -AIR_LIFT), 4.0, minf(dt * 3.0, 1.0))
			y -= 8.0

## 水流の場を進めて、シミュレーターに渡す。水流ツールの操作もここで
##   左ドラッグ:ドラッグした向きに水を押し流す(止めて押し続けると、同じ向きに押し続ける。インクを少し使う)
##   右ドラッグ:そのあたりの流れを しずめる
func _update_current(dt: float, cell: Vector2) -> void:
	current.update_mask(creatures.occ)
	_tick_air_stones(dt)
	_water_t_timer -= dt
	if _water_t_timer <= 0.0:
		_water_t_timer = 0.5
		_measure_water_temp()
	var using := tool == Tool.CURRENT and not hud.mouse_over_ui()
	_current_pushing = using and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if _current_pushing:
		var mv := Vector2.ZERO
		if _current_prev != null:
			mv = (cell - (_current_prev as Vector2)) / maxf(dt, 0.001)
		_current_prev = cell
		_push_current(cell, mv, dt)
	elif using and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		current.drive_toward(cell, Vector2.ZERO, current_radius(), dt * 10.0)
		_current_prev = null
	else:
		_current_prev = null
	current.step(dt)
	current_view.show_arrows = tool == Tool.CURRENT and not viewer.on
	sim.current = current.v
	sim.current_active = current.is_active()


## 水流ツールで 押している向きを、カーソルの所に 大きな矢印で出す(押していない時は 出さない)
func _draw_current_arrow() -> void:
	if tool != Tool.CURRENT or not _current_pushing or _current_prev == null or _current_dir.length() <= 2.0:
		return
	var c := (_current_prev as Vector2) * CELL
	var d := _current_dir.normalized()
	var n := Vector2(-d.y, d.x)
	var len := current_radius() * CELL * (0.6 + 0.4 * _current_dir.length() / CURRENT_MAX)
	var tip := c + d * len
	var col := Color(0.9, 1.6, 2.0, 0.9)
	var dark := Color(0.02, 0.05, 0.1, 0.6)
	var head := PackedVector2Array([tip, tip - d * CELL * 8.0 + n * CELL * 5.0, tip - d * CELL * 8.0 - n * CELL * 5.0])
	# ふちどり(暗い色)の上に 明るい矢印。くらげや 泡に かくれないように
	_fx.draw_line(c - d * len * 0.35, tip - d * CELL * 4.0, dark, CELL * 2.6)
	_fx.draw_colored_polygon(PackedVector2Array([tip + d * CELL, head[1] - d * CELL + n * CELL, head[2] - d * CELL - n * CELL]), dark)
	_fx.draw_line(c - d * len * 0.35, tip - d * CELL * 4.0, col, CELL * 1.4)
	_fx.draw_colored_polygon(head, col)


## 水流ツールの とどく半径(セル)。ブラシの太さ(Ctrl+ホイール)で 変わる
func current_radius() -> float:
	return clampf(CURRENT_RADIUS + sim.brush_radius * 3.0, CURRENT_RADIUS, 60.0)


## 水流ツールで 押す。mv:このフレームの マウスの動き(セル/秒)。
## 動かした向きに、ゆっくり動かしても しっかりした強さで 押す(止めても 同じ向きに 押しつづける)。
## 半径が 大きいほど インクを使う
func _push_current(cell: Vector2, mv: Vector2, dt: float) -> void:
	if mv.length() > CURRENT_DRAG_MIN:
		var want := mv.normalized() * clampf(mv.length() * 1.5, CURRENT_MAX * 0.7, CURRENT_MAX)
		_current_dir = want if _current_dir.length() < 2.0 else _current_dir.lerp(want, minf(dt * 10.0, 1.0))
	if _current_dir.length() <= 2.0:
		return
	var r := current_radius()
	var cost := CURRENT_INK * (r / 25.0) * dt
	if can_use_ink() and ink >= cost:
		ink -= cost
		current.drive_toward(cell, _current_dir, r, dt * CURRENT_GRIP)
	else:
		_ink_warn -= dt
		if _ink_warn <= 0.0:
			_ink_warn = 0.6
			_no_ink(cell)


## 水そうの中の列ごとに、いちばん上と いちばん下の水のマスの水温を平均する
func _measure_water_temp() -> void:
	var c := current
	var x0 := clampi(int(tank_l / CurrentField.CELL) + 1, 0, c.gw - 1)
	var x1 := clampi(int(tank_r / CurrentField.CELL) - 1, 0, c.gw - 1)
	var st := 0.0
	var dt_sum := 0.0
	var n := 0
	for x in range(x0, x1 + 1):
		var top := -1
		var bot := -1
		for y in c.gh:
			if c.kind[y * c.gw + x] == CurrentField.Kind.WATER:
				if top < 0:
					top = y
				bot = y
		if top >= 0:
			st += c.temp[top * c.gw + x]
			dt_sum += c.temp[bot * c.gw + x]
			n += 1
	if n > 0:
		_surf_t = st / n
		_deep_t = dt_sum / n


func _no_ink(cell: Vector2) -> void:
	hud.flash_ink()
	sfx.play("noink", 1.0, -2.0, 0.3)
	if _ink_lock > 0.0:
		popup("インク切れ  あと %.1f 秒" % _ink_lock, cell, Color(1.6, 0.6, 0.6))
	else:
		popup("インクがたりない", cell, Color(1.6, 0.6, 0.6))


func _set_tool(t: int) -> void:
	# 研究で まだ 使えない 道具
	if TOOL_KEYS.has(t) and not research.tool_unlocked(TOOL_KEYS[t]):
		_locked_popup(ResearchScript.project_for_tool(TOOL_KEYS[t]))
		if tool == Tool.MATERIAL:
			hud.select_material(material_name)
		else:
			hud.select_tool(tool)
		return
	if t == Tool.MATERIAL and not research.item_unlocked(material_name):
		material_name = "food"
	tool = t
	if t != Tool.MOVE:
		mover.cancel()
	if t == Tool.MATERIAL:
		hud.select_material(material_name)
	else:
		hud.select_tool(t)
	if t != Tool.GRAB:
		creatures.release()
		sharks.release()
		crabs.release()
		cleaners.release()


## ステータスを出す生き物を選ぶ(null でやめる)
func _select(target: Variant) -> void:
	if target != null and typeof(target) == typeof(_selected) and target == _selected:
		return
	if target != null:
		sfx.play("click")
	_selected = target
	creatures.selected = target if target is Creature else null
	sharks.selected = target if target is Dictionary else {}
	if target == null:
		_follow = false
		hud.creature_panel.hide_panel()


## 選んだ生き物のステータスを毎フレーム出す。いなくなったら(食べられた・帰った)選ぶのをやめる
func _update_selection() -> void:
	if _selected == null:
		return
	if _selected is Creature:
		var c: Creature = _selected
		if not creatures.creatures.has(c):
			_select(null)
			return
		hud.creature_panel.show_creature(c, day)
	else:
		var sh: Dictionary = _selected
		if not sharks.sharks.has(sh):
			_select(null)
			return
		hud.creature_panel.show_shark(sh)


func _selected_pos() -> Variant:
	if _selected is Creature:
		return (_selected as Creature).pos
	if _selected is Dictionary:
		return (_selected as Dictionary)["pos"]
	return null


## 時間の速さ ×1〜×4(Engine.time_scale。水そう・生き物・日の進みが まとめて速くなる)。
## シミュレーションの 1 フレームに進める歩数の上限も 速さに合わせて広げる
const SPEEDS := [1, 2, 3, 4]
var speed_k: int = 1


func _cycle_speed() -> void:
	set_speed(SPEEDS[(SPEEDS.find(speed_k) + 1) % SPEEDS.size()])
	sfx.play("click")


func set_speed(k: int) -> void:
	speed_k = clampi(k, 1, 4)
	Engine.time_scale = float(speed_k)
	sim.max_steps_per_frame = 4 + 2 * (speed_k - 1)
	hud.set_speed(speed_k)


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _set_paused(p: bool) -> void:
	if p != _paused:
		sfx.play("click")
	_paused = p
	if p:
		hud.show_pause()
	else:
		hud.close_dialog()


# ---------------- カメラ ----------------

## 最初の見え方:水そう全体がちょうど画面に入る(拡大 1 倍 = 1セル 4 ピクセル)
func reset_view() -> void:
	cam.zoom = Vector2.ONE
	var view := get_viewport_rect().size
	cam.position = Vector2((tank_l + tank_r) * 0.5 * CELL, (floor_y + 10.0) * CELL - view.y * 0.5)
	_clamp_camera()


## いちばん縮小したとき:世界が画面にぴったり入る大きさの さらに半分まで(まわりの何もない所も見える)
const ZOOM_OUT_EXTRA := 0.5


func zoom_min() -> float:
	var view := get_viewport_rect().size
	return maxf(view.x / (sim.width * CELL), view.y / (sim.height * CELL)) * ZOOM_OUT_EXTRA


## マウスの下の場所が動かないように拡大縮小する
func zoom_at(z: float, pivot: Vector2) -> void:
	z = clampf(z, zoom_min(), ZOOM_MAX)
	var old := cam.zoom.x
	# 画面の中心から見たマウスの位置(画面ピクセル)は変わらないので、世界の位置を合わせ直す
	var off := (pivot - cam.position) * old
	cam.zoom = Vector2(z, z)
	cam.position = pivot - off / z
	_clamp_camera()


func _update_camera(delta: float) -> void:
	if _pan_anchor != null:
		if viewer.on:
			viewer.manual()
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or (viewer.on and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
			# つかんだ所がマウスについてくるように動かす
			cam.position += (_pan_anchor as Vector2) - get_global_mouse_position()
		else:
			_pan_anchor = null
	var dir := Vector2.ZERO
	# シードを入力している間は、キーで動かさない
	if get_viewport().gui_get_focus_owner() is LineEdit:
		_clamp_camera()
		return
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir != Vector2.ZERO:
		cam.position += dir.normalized() * PAN_SPEED / cam.zoom.x * delta
		if viewer.on:
			viewer.manual()
		# 自分で動かしたら追いかけるのをやめる
		if _follow:
			_follow = false
			hud.creature_panel._follow_btn.button_pressed = false
	elif _follow and _pan_anchor == null:
		var sp: Variant = _selected_pos()
		if sp != null:
			cam.position = cam.position.lerp((sp as Vector2) * CELL, minf(delta * 5.0, 1.0))
	_clamp_camera()


## 世界の外が見えないようにする(上だけは帯の下に隠れる分まで行ける)
func _clamp_camera() -> void:
	var half := get_viewport_rect().size * 0.5 / cam.zoom.x
	var world := Vector2(sim.width, sim.height) * CELL
	var lo := Vector2(half.x, half.y - HUD_HEIGHT / cam.zoom.x)
	var hi := world - half
	cam.position.x = clampf(cam.position.x, lo.x, hi.x) if lo.x <= hi.x else world.x * 0.5
	cam.position.y = clampf(cam.position.y, lo.y, hi.y) if lo.y <= hi.y else world.y * 0.5


func _mouse_cell() -> Vector2:
	return get_global_mouse_position() / CELL


## N キー:光の音を 消す / 戻す
func _toggle_glow_music() -> void:
	var muted: bool = GlowMusicScript.toggle_mute()
	if viewer.on:
		viewer.caption_only("光の音:" + ("オフ" if muted else "オン"))
	else:
		popup("光の音:オフ" if muted else "光の音:オン", _mouse_cell(), Color(1.0, 1.2, 1.5))


## 画面に 見えている 範囲(セル)
func _view_cells() -> Rect2:
	var half := get_viewport_rect().size * 0.5 / cam.zoom.x / CELL
	return Rect2(cam.position / CELL - half, half * 2.0)


# ---------------- 表示 ----------------

func _update_hud() -> void:
	var babies := 0
	for c in creatures.creatures:
		if c.baby:
			babies += 1
	var text := ""
	var warn := false
	var prog := 0.0
	if event_active:
		text = "%s! のこり %d秒" % [EVENTS[event_id][0], ceili(event_left)]
		if event_id == "heat":
			text += "   水面 %d℃ / 底 %d℃" % [roundi(_surf_t), roundi(_deep_t)]
		warn = true
		prog = event_left / event_len
	elif event_id != "":
		text = "もうすぐ %s(あと %d秒)" % [EVENTS[event_id][0], ceili(EVENT_START - day_t)]
		warn = true
		prog = (day_t - (EVENT_START - WARN_TIME)) / WARN_TIME
	else:
		# 予報:きょう(まだなら)・あした・あさって
		var parts := PackedStringArray()
		var ev_today := weather.event_on(day)
		if ev_today != "" and day_t < EVENT_START:
			parts.append("きょう %s" % EVENTS[ev_today][0])
		parts.append("あした %s" % _weather_name(day + 1))
		parts.append("あさって %s" % _weather_name(day + 2))
		text = "  ".join(parts)
		prog = day_t / DAY_LENGTH
	var males := 0
	for c in creatures.creatures:
		if c.sex == Creature.Sex.MALE:
			males += 1
	var bt: Array = _breed_text()
	hud.set_breed(bt[0], bt[1], bt[2])
	hud.set_status({ "day": day, "pop": creatures.creatures.size(), "babies": babies, "happy": creatures.happy_count(),
			"males": males, "females": creatures.creatures.size() - males,
			"ink": ink, "ink_max": ink_max(), "ink_rate": ink_rate(), "ink_lock": _ink_lock,
			"event_text": "%s   %s" % [phase_text(), text], "event_warn": warn, "event_tip": _forecast_tip(), "event_progress": clampf(prog, 0.0, 1.0), "wind": wind_text(), "seed": tank_seed, "theme": theme_name })


## 空から物がふってくる高さ:世界のいちばん上(画面の外の上から来る)。
## どんなに高い所に屋根を作っても、その上から降ってくる。いちばん上の1行は奈落なので、その1つ下
func sky_y() -> float:
	return 2.0


## 風のすじ、かみなりの予告線、落ちた瞬間の光、気絶したくらげの「あぶない」表示
func _draw_fx() -> void:
	_draw_current_arrow()
	_draw_repair_ghost()
	_draw_holes()
	var ghost: String = material_name if tool == Tool.MATERIAL and not hud.mouse_over_ui() and not (_paused or over) else ""
	power.draw(_fx, CELL, ghost, _mouse_cell(), can_use_ink() and ink >= PowerScript.cost_of(ghost))
	toys.draw_ghost(_fx, CELL, ghost, _mouse_cell(), can_use_ink() and ToysScript.is_toy(ghost) and ink >= ToysScript.cost_of(ghost))
	_draw_highlight()
	mover.draw(_fx, CELL)
	var wv := breeze + _wind_extra
	var wl := wv.length()
	if wl > 0.02:
		var dir := wv / wl
		var len := clampf(wl * 60.0, 3.0, 40.0)
		var alpha := clampf(wl * 1.2, 0.08, 0.4)
		for st in _streaks:
			var p := Vector2(st.x, st.y) * CELL
			_fx.draw_line(p, p - dir * len * (0.6 + st.z * 0.8) * CELL, Color(0.85, 0.95, 1.1, alpha * (0.5 + st.z * 0.5)), CELL * 0.5)
	for st in _strikes:
		var x: float = st["x"] * CELL
		var a := 0.35 + 0.35 * sin(st["t"] * 30.0)
		var y := sky_y() * CELL
		while y < floor_y * CELL:
			_fx.draw_rect(Rect2(x - CELL * 0.5, y, CELL, CELL * 2), Color(1.2, 1.3, 2.0, a))
			y += CELL * 5
	for b in _bombs:
		# 黒い丸い爆弾 + 導火線の火花(火がつくと赤く点滅)
		var bp: Vector2 = (b["pos"] as Vector2).floor() * CELL
		var lit: bool = b["landed"] or b["wet"] > 0.0
		var blink := lit and fmod(Time.get_ticks_msec() / 1000.0, 0.2 if b["landed"] else 0.4) < 0.1
		var body := Color(1.0, 0.3, 0.22) if blink else Color(0.16, 0.16, 0.22)
		var rim := Color(0.6, 0.6, 0.75)
		# 直径 6 セルの丸(ふちは明るい色。夜空でも見えるように)
		for dy in range(-3, 3):
			for dx in range(-3, 3):
				var q := Vector2(dx + 0.5, dy + 0.5)
				if q.length() > 3.1:
					continue
				var col := rim if q.length() > 2.2 else body
				if dx == -2 and dy == -2:
					col = Color(0.9, 0.9, 1.0)
				_fx.draw_rect(Rect2(bp + Vector2(dx, dy) * CELL, Vector2(CELL, CELL)), col)
		# 口金・導火線・火花
		_fx.draw_rect(Rect2(bp + Vector2(-1, -4) * CELL, Vector2(CELL * 2, CELL)), Color(0.5, 0.5, 0.6))
		_fx.draw_rect(Rect2(bp + Vector2(0, -5) * CELL, Vector2(CELL, CELL)), Color(0.6, 0.45, 0.3))
		_fx.draw_rect(Rect2(bp + Vector2(1, -6) * CELL, Vector2(CELL, CELL)), Color(0.6, 0.45, 0.3))
		var spark := Color(2.2, 1.6, 0.4) if fmod(Time.get_ticks_msec() / 70.0, 2.0) < 1.0 else Color(2.0, 0.7, 0.2)
		_fx.draw_rect(Rect2(bp + Vector2(1, -7) * CELL, Vector2(CELL, CELL)), spark)
		_fx.draw_rect(Rect2(bp + Vector2(2, -7) * CELL, Vector2(CELL, CELL)), spark * Color(1, 1, 1, 0.5))
	for f in _flash.duplicate():
		f["t"] -= get_process_delta_time()
		if f["t"] <= 0.0:
			_flash.erase(f)
			continue
		var x: float = f["x"] * CELL
		var pts := PackedVector2Array()
		var yy := sky_y() * CELL
		var xx := x
		while yy < f["y"] * CELL:
			pts.append(Vector2(xx, yy))
			yy += 24.0
			xx = x + rng.randf_range(-14, 14)
		pts.append(Vector2(x, f["y"] * CELL))
		_fx.draw_polyline(pts, Color(2.5, 2.6, 3.5, f["t"] * 4.0), 4.0)
	for c in creatures.creatures:
		if c.state == Creature.State.FAINT and c.doom_ratio() > 0.0:
			var p := (c.pos + Vector2(-6, -c.half_size.y - 3)) * CELL
			_fx.draw_rect(Rect2(p, Vector2(12 * CELL, CELL)), Color(0, 0, 0, 0.6))
			_fx.draw_rect(Rect2(p, Vector2(12 * CELL * c.doom_ratio(), CELL)), Color(1.6, 0.3, 0.3))


func popup(text: String, cell: Vector2, col: Color) -> void:
	# 鑑賞モードでは 出さない(字幕が かわりに 出る)
	if viewer != null and viewer.on:
		return
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.position = cell * CELL - Vector2(60, 70)
	popups.add_child(l)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 50.0, 1.6)
	tw.tween_property(l, "modulate:a", 0.0, 1.6).set_delay(0.6)
	tw.chain().tween_callback(l.queue_free)


func _update_shake(delta: float) -> void:
	_shake = maxf(_shake - delta * 2.5, 0.0)
	var mat := display.material as ShaderMaterial
	if mat == null:
		return
	var off := Vector2.ZERO
	if _shake > 0.0:
		var a := _shake * _shake * 0.01
		off = Vector2(randf_range(-a, a), randf_range(-a, a) * 1.6)
	mat.set_shader_parameter("shake", off)


func _update_cursor() -> void:
	var mouse := get_global_mouse_position()
	var cur := brush_cursor as BrushCursor
	cur.visible = not hud.mouse_over_ui() and not over and not viewer.on
	cur.position = mouse
	cur.kind = BrushCursor.Kind.BRUSH
	cur.erase = _erasing or tool == Tool.ERASE or (_shape_anchor != null and _shape_erase)
	var move_r: float = mover.radius if mover.is_quick() and mover.state == MoverScript.St.IDLE else 1.5
	cur.radius = (move_r if tool == Tool.MOVE else 1.5 if tool == Tool.GRAB or tool == Tool.INSPECT else (current_radius() if tool == Tool.CURRENT
			else repair_radius() if tool == Tool.REPAIR else sim.brush_radius)) * CELL
	cur.wind_dir = Vector2.ZERO
	cur.anchor = null
	if _shape_anchor != null:
		var a: Vector2 = _shape_anchor
		cur.anchor = (a + Vector2(0.5, 0.5)) * CELL - mouse
		cur.rect_mode = _shape_rect
	cur.queue_redraw()
