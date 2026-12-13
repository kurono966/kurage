extends RefCounted
## 雌雄の偏り・絶滅に対する 繁殖の救済。
## 水そうの くらげの 雌雄と「繁殖できる おとな」の数を見張り、片方の性別に 繁殖できる おとなが いなくなって、
## その性別の 赤ちゃん(いずれ おとなになる子)も いない状態が DELAY 秒 続くと、その性別の 赤ちゃんが 海から 1〜2 匹 流れつく。
## - 待っている間に その性別が 自然に もどれば(生まれる・育つ)、タイマーは 取り消し
## - 救済の後 COOLDOWN 秒は 次の救済を しない(無限に 補充できないように)
## - 1 匹ごとに インクを INK_COST 払う。足りなくても 1 匹は かならず 流れつく(最低限の保証)
## - 流れついた子は 水そうの くらげたちの 遺伝子から 受け継ぐ(同じ海の なかま。Creature.inherit_pool)
## 数え方:繁殖できる = 生きている おとな(赤ちゃんでない)。お年よりも 繁殖はできる。

## 繁殖できない状態が これだけ続くと 流れつく(ゲームの秒。1 日 = 60 秒)
var delay: float = 90.0
## 救済の後、次の救済までの 最短の間
var cooldown_len: float = 240.0
## 1 匹あたりの インク
var ink_cost: float = 120.0
## 1 回に 流れつく数の上限(インクが足りれば 2 匹)
var max_per: int = 2

const SEXES := [0, 1]   # Creature.Sex.MALE, FEMALE

# ---- いまの数(update ごと) ----
var males: int = 0
var females: int = 0
var fertile_m: int = 0
var fertile_f: int = 0
var baby_m: int = 0
var baby_f: int = 0

# ---- 状態(保存する) ----
## 繁殖できない状態(どちらかの性別に 繁殖できる おとなが いない)が 続いている秒
var infertile_t: float = 0.0
## 流れつくまでの 残り秒(< 0 なら 待っていない)
var timer: float = -1.0
## 次の救済が できるまでの 残り秒
var cooldown: float = 0.0
## 待っている性別(タイマーの対象)
var waiting_sexes: Array = []
## これまでに 流れついた数
var rescued_total: int = 0


func reset() -> void:
	infertile_t = 0.0
	timer = -1.0
	cooldown = 0.0
	waiting_sexes = []
	rescued_total = 0
	males = 0
	females = 0
	fertile_m = 0
	fertile_f = 0
	baby_m = 0
	baby_f = 0


func count(creatures: Array) -> void:
	males = 0
	females = 0
	fertile_m = 0
	fertile_f = 0
	baby_m = 0
	baby_f = 0
	for c in creatures:
		if c.dead:
			continue
		var m: bool = c.sex == 0
		if m:
			males += 1
		else:
			females += 1
		if c.baby:
			if m:
				baby_m += 1
			else:
				baby_f += 1
		elif m:
			fertile_m += 1
		else:
			fertile_f += 1


func fertile(s: int) -> int:
	return fertile_m if s == 0 else fertile_f


func babies(s: int) -> int:
	return baby_m if s == 0 else baby_f


## 繁殖できる おとなが いない性別
func lacking() -> Array:
	var out: Array = []
	for s in SEXES:
		if fertile(s) == 0:
			out.append(s)
	return out


## 救済が いる性別(繁殖できる おとなも、育てば おとなになる 赤ちゃんも いない)
func needed() -> Array:
	var out: Array = []
	for s in SEXES:
		if fertile(s) == 0 and babies(s) == 0:
			out.append(s)
	return out


## 毎フレーム。ink:いまのインク、room:あと何匹 入れるか。
## 救済が起きる時は { "spawn": [性別, ...], "cost": 払うインク } を返す。取り消された時は { "recovered": [性別...] }。ふだんは {}
func update(dt: float, creatures: Array, ink: float, room: int) -> Dictionary:
	count(creatures)
	cooldown = maxf(cooldown - dt, 0.0)
	var pop := males + females
	if pop == 0:
		# 全滅は ゲームの おしまい(救済しない)
		timer = -1.0
		waiting_sexes = []
		return {}
	infertile_t = infertile_t + dt if not lacking().is_empty() else 0.0
	var need := needed()
	if need.is_empty():
		if timer >= 0.0:
			var rec := waiting_sexes.duplicate()
			timer = -1.0
			waiting_sexes = []
			return { "recovered": rec }
		return {}
	if cooldown > 0.0:
		timer = -1.0
		waiting_sexes = need
		return {}
	if timer < 0.0:
		timer = delay
	waiting_sexes = need
	timer -= dt
	if timer > 0.0:
		return {}
	# 流れつく
	if room <= 0:
		timer = 10.0      # 水そうが いっぱい(ふつうは 起きない):少し待って もう一度
		return {}
	var spawn: Array = []
	var cost := 0.0
	var left := ink
	for s in need:
		if spawn.size() >= room:
			break
		# 1 匹目は かならず(インクが 足りなければ ある分だけ 払う)。2 匹目は インクが足りる時だけ
		spawn.append(s)
		var pay := minf(left, ink_cost)
		cost += pay
		left -= pay
		var extra := 1
		while extra < max_per and spawn.size() < room and left >= ink_cost:
			spawn.append(s)
			cost += ink_cost
			left -= ink_cost
			extra += 1
	rescued_total += spawn.size()
	timer = -1.0
	waiting_sexes = []
	cooldown = cooldown_len
	return { "spawn": spawn, "cost": cost }


## HUD に出す 状態。kind:"ok" / "grow"(赤ちゃんが育つのを待つ) / "wait"(流れつくのを待つ) / "cool"(次の救済まで待つ)
func status() -> Dictionary:
	var lack := lacking()
	if males + females == 0 or lack.is_empty():
		return { "kind": "ok" }
	var need := needed()
	if need.is_empty():
		return { "kind": "grow", "sexes": lack }
	if timer >= 0.0:
		return { "kind": "wait", "sexes": need, "left": timer }
	return { "kind": "cool", "sexes": need, "left": cooldown }


static func sex_mark(s: int) -> String:
	return "♂" if s == 0 else "♀"


static func sex_marks(a: Array) -> String:
	var t := ""
	for s in a:
		t += sex_mark(s)
	return t


func to_dict() -> Dictionary:
	return { "infertile_t": infertile_t, "timer": timer, "cooldown": cooldown, "waiting": waiting_sexes.duplicate(),
		"rescued": rescued_total }


func from_dict(d: Dictionary) -> void:
	infertile_t = float(d.get("infertile_t", 0.0))
	timer = float(d.get("timer", -1.0))
	cooldown = float(d.get("cooldown", 0.0))
	waiting_sexes = (d.get("waiting", []) as Array).duplicate()
	rescued_total = int(d.get("rescued", 0))
