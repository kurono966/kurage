#[compute]
#version 450

// PIXEL PHYSICS LAB — セルオートマトン本体
// 1つのシェーダーを pass_id で使い分ける:
//   BRUSH     : マウスによる生成・消去(src をその場で書き換え)
//   REACT     : 熱伝導・燃焼・状態変化・寿命・粒子の発生(src → dst)
//   MOVE      : Margolus 近傍(2x2 ブロック)による移動(dst をその場で書き換え)
//   FLOW      : 液体の横移動だけを行う追加パス(水面を素早く平らにする)
//   ELEC      : 電気の伝播(dst をその場で書き換え)
//   PARTICLES : 格子に乗らない自由粒子(火の粉・火花・破片・水滴)の移動と描き込み
//   LIGHT_SEED: 発光をライトマップ(1/4 解像度)に集める
//   BLUR_H/V  : ライトマップをぼかして周囲へ光を広げる
//   RENDER    : セル → 色(HDR)。ライト・残像を合成して画像に書き出す
//   EXPLODE   : 爆発。範囲内の物質を「飛ぶ物質」(自由粒子)に変えて吹き飛ばし、空気を火球にする
//   SUCK      : 吸引。表面の物質を剥がして「飛ぶ物質」にし、カーソルへ引き寄せる
//   WIND      : 風・吸引。2x2 ブロック単位で物質を風下へずらす(src/dst ではなく dst をその場で)

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0, std430) restrict buffer SrcCells { uvec2 cells[]; } src;
layout(set = 0, binding = 1, std430) restrict buffer DstCells { uvec2 cells[]; } dst;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image2D out_img;
layout(set = 0, binding = 3, std430) restrict readonly buffer Materials { vec4 v[]; } mats;
layout(set = 0, binding = 4, std430) restrict buffer Stats { uint counts[]; } stats;
layout(set = 0, binding = 5, std430) restrict buffer Particles { vec4 v[]; } parts;
layout(set = 0, binding = 6, std430) restrict buffer ParticleCtl { uint head; } pctl;
layout(set = 0, binding = 7, rgba16f) uniform restrict image2D light_a;
layout(set = 0, binding = 8, rgba16f) uniform restrict image2D light_b;
layout(set = 0, binding = 9, rgba16f) uniform restrict image2D trail;
layout(set = 0, binding = 10, rgba16f) uniform restrict image2D overlay;  // 飛んでいる物質(不透明)
// ゲーム用:OCC_BLOCK×OCC_BLOCK セルごとの中身の要約(CPU が読み出して、くらげの移動・経路探索に使う)
layout(set = 0, binding = 11, std430) restrict writeonly buffer Occupancy { uint occ[]; } occ;
// 生き物の体:CPU が毎フレーム送る「体のドット」の一覧(x 9bit / y 9bit / 色番号 6bit / 生き物番号 4bit)
layout(set = 0, binding = 12, std430) restrict readonly buffer BodyPixels { uint pix[]; } body;
// 生き物ごとの情報 [id*2]: 中心 xy, 速度 xy  [id*2+1]: 体温, 横半径, 縦半径, -
layout(set = 0, binding = 13, std430) restrict readonly buffer Creatures { vec4 v[]; } crt;
// 生き物ごとの周りの様子(PROBE_FIELDS 個ずつ。CPU が読み出して物理と行動に使う)
layout(set = 0, binding = 14, std430) restrict buffer Probe { uint v[]; } probe;
// ブラシで実際に置いた / 消したセルの数(インクの計算用。毎フレーム 0 に戻す)
// dry:試し置き(flags bit4)で置けるはずだったセルの数。tested:試し置きが動いたら 1
layout(set = 0, binding = 15, std430) restrict buffer BrushLog { uint placed; uint erased; uint dry; uint tested; uint decomp; uint grow; uint dissolved; uint pad1; } blog;
// 固体の支え:壊れない壁から何セルたどった所か(SUP_NONE = 壁につながったことがない)
layout(set = 0, binding = 16, std430) restrict buffer Support { uint s[]; } sup;
// 水流の場(CUR_CELL セル四方ごとの流れの速さ。セル/秒。CurrentField)
layout(set = 0, binding = 17, std430) restrict readonly buffer Current { vec2 v[]; } curf;
// 日ざし:power は水面が1ステップに温まる度数(0 なら日ざしなし)。col[x] は列ごとの光の届き方(pass_sun が書く)
//   bit 0-9:水面(光が最初に液体に入る行)  10-19:光が止まる行(固体・粉)  20-29:最初のガラスの行(1023 = なし)
// night:夜の暗さ(0 = 昼 / 1 = 夜)、dusk:朝焼け・夕焼けの強さ(0..1)。どちらも 0 なら いつもの絵(タイトル・ラボ)
// hl:点滅させる物質の番号(0 = なし。生態系の帯などで えらんだ物を 画面で さがしやすくする)
// deep:水そうの 深さの光の 強さ(0 = なし。牧場だけ 1)。surf・bottom:水面と 底の 行、tl・tr:水そうの 左右の 列
// murk:水の にごり(よごれ 0..1。灰みどりに くもる)、bloom:植物プランクトンの ふえすぎ(0..1。みどりに なる)
layout(set = 0, binding = 18, std430) restrict buffer Sun {
	float power; float night; float dusk; float hl;
	float deep; float surf; float bottom; float tl; float tr; float murk; float bloom; float pad2;
	uint col[];
} sunb;

layout(push_constant, std430) uniform Params {
	ivec2 size;
	int pass_id;
	int frame;
	ivec2 offset;
	int gravity;      // 下位 8bit:重力の向き 0:下 1:上 2:右 3:左 / 上位:水のゆれ(slosh × 1000、符号つき)
	int brush_mat;
	vec2 brush_pos;
	vec2 brush_prev;
	float brush_radius;
	int brush_mode;   // 0:なし 1:生成 2:消去 3:傷 4:温める
	float time;
	float ambient;
	float dt;         // 粒子用の経過時間(一時停止中は 0)
	int particle_count;
	ivec2 light_size;
	vec2 fx_pos;      // 爆発・吸引・風ブラシの中心(セル座標)
	float fx_radius;
	int fx_mode;      // 0:なし 1:吸引 2:風ブラシ
	vec2 wind;        // 画面全体の風
	vec2 fx_dir;      // 風ブラシの向き×強さ / 爆発・吸引では x が強さ
	int brush_shape;  // 0:円(線分) 1:矩形
	int brush_flags;  // bit0: 確率を無視して隙間なく置く
	int body_count;   // 体のドットの数
	int body_mat;     // 体の物質ID
} pc;

#define PASS_BRUSH 0
#define PASS_REACT 1
#define PASS_MOVE 2
#define PASS_RENDER 3
#define PASS_FLOW 4
#define PASS_ELEC 5
#define PASS_PARTICLES 6
#define PASS_LIGHT_SEED 7
#define PASS_BLUR_H 8
#define PASS_BLUR_V 9
#define PASS_EXPLODE 10
#define PASS_WIND 11
#define PASS_SUCK 12
#define PASS_OCC 13
#define PASS_PUSH 14

#define PASS_BODY_CLEAR 15
#define PASS_BODY_WRITE 16
#define PASS_PROBE 17
#define PASS_BODY_MARK 18
#define PASS_SUPPORT 19
#define PASS_SUN 20
#define SUN_NONE 1023u
// 光が水に入ってから、強さが 1/e になる深さ(セル)
#define SUN_DEPTH 12.0
#define SUP_NONE 65535u
// 壁からこれより遠い固体は崩れる(つながりが切れると数がどんどん増えていき、ここを超える)
#define SUP_LIMIT 900u

#define OCC_BLOCK 4
// occ の各 uint のビット
//   0-4  : 固体(置いた物質。体当たりで壊せる)の数
//   5-9  : 壊れない壁の数
//   10-14: 粉・重い粒の数
//   15-19: 液体の数
//   20   : 熱い(150度以上)
//   21   : 電気が流れている

#define FX_NONE 0
#define FX_SUCTION 1
#define FX_WIND 2

// material_db.gd の pack_gpu() と並びを合わせる
#define STRIDE 11u
#define F_COL_A 0u
#define F_COL_B 1u
#define F_EMIT 2u
#define F_PHYS 3u
#define F_HEAT 4u
#define F_HI 5u
#define F_LO 6u
#define F_BURN 7u
#define F_LIFE 8u
#define F_MISC 9u
#define F_EXTRA 10u

#define BEH_EMPTY 0
#define BEH_STATIC 1
#define BEH_POWDER 2
#define BEH_LIQUID 3
#define BEH_GAS 4
#define BEH_HEAVY 5

#define ST_FLAT 0
#define ST_BEVEL 1
#define ST_LIQUID 2
#define ST_METAL 3
#define ST_FIRE 4
#define ST_LAVA 5
#define ST_GAS 6
#define ST_GLASS 7
#define ST_PLANT 11
#define ST_PLANKTON 14
#define ST_DAPHNIA 15
#define ST_SNOW 16
#define ST_MESH 17   // ふるい:液体と気体だけを 1 セルずつ あずかって 通す(filter_step)
#define ST_AIRSTONE 12
#define ST_ROCK 13
#define ST_CRYSTAL 8
#define ST_SPARK 9
#define ST_SPRITE 10   // 生き物の体:色は seed 番目のパレット色

// 生き物の色パレット(物質データの後ろに 64 色。rgb + 発光の強さ)
#define PAL_BASE (64u * STRIDE)
// 接触反応の表(パレットの後ろに 64×64 個。[自分*64 + 相手] = 自分の変化先, 相手の変化先, 確率, 熱)
#define REACT_BASE (PAL_BASE + 64u)
#define PROBE_FIELDS 32u
// くらげ の番号の数(falling_sand_sim.gd の MAX_CREATURES と同じ)。これより後の番号はサメなど
#define CREATURE_SLOTS 100u
// おもちゃの番号(falling_sand_sim.gd の TOY_SLOT_BASE と同じ)。おもちゃは エサを 食べずに おしのける
#define TOY_SLOTS_FROM 118u
// そうじ役(エビ・貝。cleaners.gd)の体の番号のはじめ。エサ と マリンスノー(よごれ)を 食べる
#define CLEANER_SLOTS_FROM 130u

// 自由粒子の種類
#define PK_EMBER 0    // 火の粉:ふわっと昇って消える
#define PK_SPARK 1    // 火花:跳ねる
#define PK_SHARD 2    // 破片:落ちて跳ねる
#define PK_MIST 3     // 湯気:昇って消える
#define PK_DROP 4     // 水滴:落ちて当たると消える
#define PK_MOTE 5     // 光の粒:漂って消える(衝突なし)
#define PK_MATTER 6   // 飛ぶ物質:着地すると格子に戻る
#define PK_BUBBLE 7   // 泡:水の中をゆれながら昇り、水の外に出るとはじける

// 1粒子あたりの vec4 の数
//   0: 位置, 速度
//   1: 色, 残り寿命
//   2: 重力倍率, 空気抵抗, 種類, 最大寿命
//   3: (PK_MATTER のみ)物質ID, 温度, seed, -
#define PSTRIDE 4u

// 電気:charge がこの値以上の間は「通電中」、それ未満は不応期
#define CHARGE_MAX 15u
#define CHARGE_ACTIVE 12u
#define ELEC_FATIGUE_STEP 64u   // 1回電気が流れると溜まる疲れ(1ステップに1ずつ抜ける)
#define ELEC_FATIGUE_MAX 192u   // これ以上疲れた液体は電気を通さない(4回目で止まる)

#define LIGHT_GAIN 10.0

// 画面外を表す仮想物質(動かない・熱を通さない)
#define BOUNDARY 255u

// ---------------- 共通 ----------------

vec4 mp(uint m, uint f) { return mats.v[m * STRIDE + f]; }

int beh(uint m) { return m == BOUNDARY ? BEH_STATIC : int(mp(m, F_PHYS).y + 0.5); }
float dens(uint m) { return m == BOUNDARY ? 1e9 : mp(m, F_PHYS).x; }
float cond(uint m) { return m == BOUNDARY ? 0.0 : mp(m, F_HEAT).x; }
int style_of(uint m) { return int(mp(m, F_MISC).y + 0.5); }
bool conductive(uint m) { return m != BOUNDARY && mp(m, F_EXTRA).x > 0.0; }
bool charger(uint m) { return m != BOUNDARY && mp(m, F_EXTRA).y > 0.0; }
bool blast_resist(uint m) { return m == BOUNDARY || mp(m, F_EXTRA).w > 0.0; }
bool indestructible(uint m) { return m == BOUNDARY || mp(m, F_MISC).w > 0.0; }
bool edible(uint m) { return m != BOUNDARY && mp(m, F_EMIT).w > 0.0; }
// 水の中を泳ぐ つぶ(プランクトン・ミジンコ)
bool swimmer(uint m) { if (m == BOUNDARY || m == 0u) return false; int s = style_of(m); return s == ST_PLANKTON || s == ST_DAPHNIA; }
// 水の中を ただようつぶ(泳ぐつぶ + マリンスノー)
bool drifter(uint m) { if (m == BOUNDARY || m == 0u) return false; int s = style_of(m); return s == ST_PLANKTON || s == ST_DAPHNIA || s == ST_SNOW; }
// いきものを酔わせる強さ(アルコール)
float intoxicant(uint m) { return m == BOUNDARY || m == 0u ? 0.0 : mp(m, F_COL_B).w; }
// 傷がつく固体(F_HI.w = 丈夫さ×10 ×64 + かけらの物質ID)
bool damageable(uint m) { return m != BOUNDARY && m != 0u && mp(m, F_HI).w >= 64.0 && int(mp(m, F_PHYS).y + 0.5) == BEH_STATIC; }
float toughness(uint m) { return floor(mp(m, F_HI).w / 64.0) / 10.0; }
uint break_to(uint m) { return uint(mp(m, F_HI).w + 0.5) % 64u; }

uint c_mat(uvec2 c) { return c.x & 0xFFu; }
uint c_seed(uvec2 c) { return (c.x >> 8u) & 0xFFu; }
uint c_life(uvec2 c) { return (c.x >> 16u) & 0xFFu; }
uint c_dir(uvec2 c) { return (c.x >> 24u) & 1u; }
uint c_charge(uvec2 c) { return (c.x >> 25u) & 0xFu; }
float c_temp(uvec2 c) { return uintBitsToFloat(c.y); }

uvec2 make_cell(uint m, uint seed, uint life, uint dir, float t) {
	return uvec2((m & 0xFFu) | ((seed & 0xFFu) << 8u) | ((life & 0xFFu) << 16u) | ((dir & 1u) << 24u),
			floatBitsToUint(t));
}

uvec2 with_charge(uvec2 c, uint ch) { return uvec2((c.x & ~(0xFu << 25u)) | ((ch & 0xFu) << 25u), c.y); }
uvec2 flip_dir(uvec2 c) { return uvec2(c.x ^ (1u << 24u), c.y); }

uint pcg(uint v) {
	uint state = v * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return (word >> 22u) ^ word;
}

float rnd(ivec2 p, uint salt) {
	uint h = pcg(uint(p.x) * 1973u ^ pcg(uint(p.y) * 9277u ^ pcg(uint(pc.frame) * 26699u ^ salt)));
	return float(h) * (1.0 / 4294967296.0);
}

float hash_static(ivec2 p, uint salt) {
	return float(pcg(uint(p.x) * 7919u ^ pcg(uint(p.y) * 104729u ^ salt))) * (1.0 / 4294967296.0);
}

bool inb(ivec2 p) { return p.x >= 0 && p.y >= 0 && p.x < pc.size.x && p.y < pc.size.y; }
uint idx(ivec2 p) { return uint(p.y * pc.size.x + p.x); }

int gdir() { return pc.gravity & 255; }
// 水そうごとゆすられたときに液体が受ける横向きの力(重力に対する比。+ なら右へ押される)
float slosh_tilt() { return float(pc.gravity >> 8) / 1000.0; }

ivec2 gravity_vec() {
	if (gdir() == 1) return ivec2(0, -1);
	if (gdir() == 2) return ivec2(1, 0);
	if (gdir() == 3) return ivec2(-1, 0);
	return ivec2(0, 1);
}

uint rand_life(uint m, float r) {
	vec4 L = mp(m, F_LIFE);
	if (L.y <= 0.0) return 0u;
	return uint(clamp(mix(L.x, L.y, r), 2.0, 255.0));
}

// ---------------- 自由粒子の発生 ----------------

void spawn(vec2 pos, vec2 vel, vec3 col, float life, float grav, float drag, int kind) {
	if (pc.particle_count <= 0) return;
	uint slot = (atomicAdd(pctl.head, 1u) % uint(pc.particle_count)) * PSTRIDE;
	parts.v[slot] = vec4(pos, vel);
	parts.v[slot + 1u] = vec4(col, life);
	parts.v[slot + 2u] = vec4(grav, drag, float(kind), life);
	parts.v[slot + 3u] = vec4(0.0);
}

// 格子の物質を「飛ぶ物質」にする。着地すると同じ物質・温度で格子に戻る
void spawn_matter(vec2 pos, vec2 vel, uvec2 cell) {
	if (pc.particle_count <= 0) return;
	uint m = c_mat(cell);
	vec3 col = mix(mp(m, F_COL_A).rgb, mp(m, F_COL_B).rgb, float(c_seed(cell)) / 255.0);
	uint slot = (atomicAdd(pctl.head, 1u) % uint(pc.particle_count)) * PSTRIDE;
	parts.v[slot] = vec4(pos, vel);
	parts.v[slot + 1u] = vec4(col, 4.0);
	parts.v[slot + 2u] = vec4(1.0, 0.25, float(PK_MATTER), 4.0);
	parts.v[slot + 3u] = vec4(float(m), c_temp(cell), float(c_seed(cell)), 0.0);
}

// 重力に対する「上」と「横」
vec2 up_dir() { return -vec2(gravity_vec()); }
vec2 side_dir() { vec2 g = vec2(gravity_vec()); return vec2(g.y, g.x); }

vec2 rand_dir(ivec2 p, uint salt) {
	float a = rnd(p, salt) * 6.2831853;
	return vec2(cos(a), sin(a));
}

void spawn_shards(ivec2 p, vec3 col, int n, vec2 away) {
	vec2 c = vec2(p) + 0.5;
	for (int k = 0; k < n; k++) {
		vec2 d = normalize(rand_dir(p, 300u + uint(k)) + away * 0.8 + up_dir() * 0.6);
		float sp = mix(50.0, 150.0, rnd(p, 310u + uint(k)));
		spawn(c, d * sp, col * 1.6, mix(0.6, 1.4, rnd(p, 320u + uint(k))), 1.0, 0.4, PK_SHARD);
	}
	if (rnd(p, 330u) < 0.6) {
		spawn(c, up_dir() * mix(10.0, 30.0, rnd(p, 331u)) + rand_dir(p, 332u) * 15.0,
				col * 2.2, mix(1.2, 2.5, rnd(p, 333u)), -0.05, 1.2, PK_MOTE);
	}
}

// ---------------- 固体の傷 ----------------

uvec2 with_life(uvec2 c, uint l) { return uvec2((c.x & ~(0xFFu << 16u)) | ((l & 0xFFu) << 16u), c.y); }

// 傷(寿命の欄)に raw / 丈夫さ を足した値。端数は確率で切り上げる
uint add_damage(uint m, uint dmg, float raw, ivec2 p, uint salt) {
	float d = raw / max(toughness(m), 0.1);
	float n = float(dmg) + floor(d) + (rnd(p, salt) < fract(d) ? 1.0 : 0.0);
	return uint(min(n, 255.0));
}

// 砕ける:かけら(粉)になって落ちる。ときどき破片が飛ぶ
uvec2 break_cell(uvec2 cell, ivec2 p) {
	uint m = c_mat(cell);
	uint nm = break_to(m);
	if (rnd(p, 940u) < 0.3) {
		spawn_shards(p, mix(mp(m, F_COL_A).rgb, mp(m, F_COL_B).rgb, float(c_seed(cell)) / 255.0), 1, vec2(0.0));
	}
	return make_cell(nm, c_seed(cell), rand_life(nm, rnd(p, 941u)), c_dir(cell), c_temp(cell));
}

// 傷をつけた後のセル(255 に達したら砕ける)
uvec2 damage_cell(uvec2 cell, float raw, ivec2 p, uint salt) {
	uint m = c_mat(cell);
	uint d = add_damage(m, c_life(cell), raw, p, salt);
	return d >= 255u ? break_cell(cell, p) : with_life(cell, d);
}

// ---------------- BRUSH ----------------

bool push_up_src(ivec2 p, uvec2 cell);

void pass_brush(ivec2 p) {
	if (pc.brush_mode == 0) return;
	vec2 c = vec2(p) + 0.5;
	vec2 a = pc.brush_prev;
	vec2 nearest;
	if (pc.brush_shape == 1) {
		// 矩形:2つの角の間を塗る
		vec2 lo = min(a, pc.brush_pos) - 0.5;
		vec2 hi = max(a, pc.brush_pos) + 0.5;
		if (any(lessThan(c, lo)) || any(greaterThan(c, hi))) return;
		nearest = clamp(c, lo, hi);
	} else {
		vec2 ab = pc.brush_pos - a;
		float len2 = dot(ab, ab);
		float t = len2 > 0.0001 ? clamp(dot(c - a, ab) / len2, 0.0, 1.0) : 0.0;
		nearest = a + ab * t;
		if (length(c - nearest) > pc.brush_radius) return;
	}

	uint i = idx(p);
	uvec2 cell = src.cells[i];
	uint cm = c_mat(cell);

	if (pc.brush_mode == 3) {
		// 傷をつける(かみなりなど)。brush_mat が強さ。中心ほど強い
		if (!damageable(cm)) return;
		float r = pc.brush_shape == 1 ? 1.0 : 1.0 - length(c - nearest) / max(pc.brush_radius, 0.5);
		src.cells[i] = damage_cell(cell, float(pc.brush_mat) * (0.3 + 0.7 * r), p, 16u);
		return;
	}
	if (pc.brush_mode == 4) {
		// 温める(ヒーター):brush_mat ℃ ずつ、brush_radius ℃ まで(矩形で使う。半径は 上限の温度)。空気と こわれない壁は そのまま
		if (cm == 0u || indestructible(cm)) return;
		float T0 = c_temp(cell);
		if (T0 >= pc.brush_radius) return;
		src.cells[i] = uvec2(cell.x, floatBitsToUint(min(T0 + float(pc.brush_mat), pc.brush_radius)));
		return;
	}
	if (pc.brush_mode == 2) {
		// flags bit1: 壊れない壁は消さない(くらげの体当たりなど)
		if ((pc.brush_flags & 2) != 0 && indestructible(cm)) return;
		// flags bit3: brush_mat と同じ物質だけ消す(消すツールの右クリック)
		if ((pc.brush_flags & 8) != 0 && cm != uint(pc.brush_mat)) return;
		// flags bit7: 消さずに「溶かす」:low_to の物質(マリンスノー → 水)にする。貝が こしとった よごれは 水にもどる(水が へらない)
		if ((pc.brush_flags & 128) != 0 && cm != 0u && mp(cm, F_LO).y >= 0.0) {
			atomicAdd(blog.dissolved, 1u);
			src.cells[i] = make_cell(uint(mp(cm, F_LO).y), c_seed(cell), 0u, c_dir(cell), c_temp(cell));
			return;
		}
		if (cm != 0u && (pc.brush_flags & 4) != 0) atomicAdd(blog.erased, 1u);
		// 結晶は壊すと破片が飛び散る
		if (cm != 0u && style_of(cm) == ST_CRYSTAL && rnd(p, 15u) < 0.35) {
			vec2 away = c - nearest;
			away = length(away) > 0.01 ? normalize(away) : vec2(0.0);
			spawn_shards(p, mix(mp(cm, F_COL_A).rgb, mp(cm, F_COL_B).rgb, float(c_seed(cell)) / 255.0), 1, away);
		}
		src.cells[i] = make_cell(0u, 0u, 0u, 0u, pc.ambient);
		return;
	}
	uint m = uint(pc.brush_mat);
	// flags bit4: 試し置き。何も書かずに、置けるはずのセルの数だけ数える(インクが足りるか先に調べるため)
	if ((pc.brush_flags & 16) != 0) {
		atomicOr(blog.tested, 1u);
		bool would = charger(m) && conductive(cm) ? c_charge(cell) < CHARGE_ACTIVE
				: (cm == 0u || (beh(cm) == BEH_GAS && beh(m) != BEH_GAS)
					|| (beh(cm) == BEH_LIQUID && beh(m) != BEH_LIQUID && beh(m) != BEH_GAS));
		if (would) atomicAdd(blog.dry, 1u);
		return;
	}
	// 電気ブラシは導体に直接電気を流す
	if (charger(m) && conductive(cm)) {
		if (c_charge(cell) < CHARGE_ACTIVE && (pc.brush_flags & 4) != 0) atomicAdd(blog.placed, 1u);
		src.cells[i] = with_charge(cell, CHARGE_MAX);
		return;
	}
	// 気体の上には何でも、液体の上には液体以外を置ける(水の中にエサや砂を置けるように)
	bool can_place = cm == 0u || (beh(cm) == BEH_GAS && beh(m) != BEH_GAS)
			|| (beh(cm) == BEH_LIQUID && beh(m) != BEH_LIQUID && beh(m) != BEH_GAS);
	// flags bit8: 粉・石つぶも 上書きする(かべを なおす時。くずれた がれきや 砂が つまっていても 置ける)
	if ((pc.brush_flags & 256) != 0 && cm != BOUNDARY && (beh(cm) == BEH_POWDER || beh(cm) == BEH_HEAVY) && beh(m) == BEH_STATIC)
		can_place = true;
	if (!can_place) return;
	if ((pc.brush_flags & 1) == 0 && rnd(p, 11u) > mp(m, F_MISC).x) return;
	// flags bit6: 液体の中に置く時は、その液体を 上へ おしのける(上書きして 消さない。くらげが出す マリンスノーなど)。
	// おしのけられなければ 置かない
	if ((pc.brush_flags & 64) != 0 && beh(cm) == BEH_LIQUID && !push_up_src(p, cell)) return;
	uint seed = uint(rnd(p, 12u) * 255.0);
	uint dir = rnd(p, 14u) < 0.5 ? 0u : 1u;
	if ((pc.brush_flags & 4) != 0) atomicAdd(blog.placed, 1u);
	src.cells[i] = make_cell(m, seed, rand_life(m, rnd(p, 13u)), dir, mp(m, F_HEAT).z);
}

// ---------------- REACT ----------------

vec2 current_at(vec2 p);   // WIND の節で定義

void pass_react(ivec2 p) {
	uint i = idx(p);
	uvec2 cell = src.cells[i];
	uint m = c_mat(cell);
	uint seed = c_seed(cell);
	uint life = c_life(cell);
	uint dir = c_dir(cell);
	uint charge = c_charge(cell);
	float T = c_temp(cell);
	vec2 pc_cell = vec2(p) + 0.5;

	const ivec2 OFFS[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
	uint nm[4];
	float nt[4];
	bool n_active[4];
	float k_self = cond(m);
	float flux = 0.0;
	bool any_open = false;
	bool near_current = false;
	for (int k = 0; k < 4; k++) {
		ivec2 q = p + OFFS[k];
		if (inb(q)) {
			uvec2 nc = src.cells[idx(q)];
			nm[k] = c_mat(nc);
			nt[k] = c_temp(nc);
			n_active[k] = conductive(nm[k]) && c_charge(nc) >= CHARGE_ACTIVE;
		} else {
			nm[k] = BOUNDARY;
			nt[k] = T;
			n_active[k] = false;
		}
		flux += min(k_self, cond(nm[k])) * (nt[k] - T);
		if (nm[k] == 0u) any_open = true;
		if (n_active[k] || charger(nm[k])) near_current = true;
	}

	vec4 H = mp(m, F_HEAT);
	T += flux * 0.25 / max(H.y, 0.1);
	if (m == 0u) T = mix(T, pc.ambient, 0.02);
	else if (H.w <= 0.0 && style_of(m) != ST_LAVA && style_of(m) != ST_FIRE && m != uint(pc.body_mat)) {
		// 気温:空気に触れている物は気温に近づく。液体は日ざしや水そうの壁からも少しずつ(深い所まで)。
		// いきものの体は除く(体の温度は まわりの水から伝わってくる)
		if (any_open) T = mix(T, pc.ambient, 0.0005 / max(H.y, 0.1));
		else if (beh(m) == BEH_LIQUID) T = mix(T, min(pc.ambient, 25.0), 0.0008 / max(H.y, 0.1));
	}
	// 水流が熱を運ぶ:流れの上流側の液体の温度を持ってくる(風上差分。1ステップ = 1/60 秒)
	if (beh(m) == BEH_LIQUID) {
		vec2 cv = current_at(pc_cell);
		if (abs(cv.x) > 0.5) {
			int k = cv.x > 0.0 ? 1 : 0;
			if (nm[k] != BOUNDARY && beh(nm[k]) == BEH_LIQUID) T = mix(T, nt[k], min(abs(cv.x) / 60.0, 0.8));
		}
		if (abs(cv.y) > 0.5) {
			int k = cv.y > 0.0 ? 3 : 2;
			if (nm[k] != BOUNDARY && beh(nm[k]) == BEH_LIQUID) T = mix(T, nt[k], min(abs(cv.y) / 60.0, 0.8));
		}
	}
	// 日ざし:光は上から まっすぐ届く。空気・気体・ガラス・いきものは通りぬけ、水は深さとともに吸って温まり、
	// 固体・粉で止まる(そこが日かげの始まり)。ガラスの下は熱がこもる(温室)
	if (sunb.power > 0.0 && m != uint(pc.body_mat)) {
		uint sc = sunb.col[p.x];
		int ytop = int(sc & 1023u);
		int ystop = int((sc >> 10u) & 1023u);
		int yglass = int(sc >> 20u);
		bool under_glass = yglass != int(SUN_NONE) && yglass < p.y;
		float P = sunb.power * (under_glass ? 1.5 : 1.0);
		if (m == 0u) {
			if (under_glass && p.y < ytop) T += P * 5.0;
		} else if (beh(m) == BEH_LIQUID && p.y >= ytop && p.y < ystop) {
			T += P * exp(-float(p.y - ytop) / SUN_DEPTH) / max(H.y, 0.1);
		} else if (p.y == ystop) {
			T += P * 0.6 * exp(-float(ystop - ytop) / SUN_DEPTH) / max(H.y, 0.1);
		}
	}

	// 電気:通電中の導体は発熱し、ときどき火花を散らす
	bool is_active = conductive(m) && charge >= CHARGE_ACTIVE;
	if (is_active) {
		T += 3.0;
		if (any_open && rnd(p, 60u) < 0.012) {
			spawn(pc_cell, rand_dir(p, 61u) * mix(40.0, 110.0, rnd(p, 62u)), vec3(1.0, 1.9, 2.8),
					mix(0.2, 0.5, rnd(p, 63u)), 0.6, 1.0, PK_SPARK);
		}
	}
	// 電気の隣の可燃物は一気に熱くなる
	if (near_current && mp(m, F_BURN).y > 0.0) T += 40.0;

	uint nmat = m;
	bool changed = false;
	int b = beh(m);
	int st = style_of(m);

	// ---- プランクトン・ミジンコ:泳ぐ ----
	// 接触反応と同じペア(このステップの隣の1セル)で、泳ぐつぶ と 液体 を入れかえる。
	// 2つのセルが同じ乱数(ペアの左上のセルの座標)で決めるので、片方だけ入れかわることはない
	{
		uint cfg = pcg(uint(pc.frame) * 2654435761u + 17u) & 3u;
		bool horiz = (cfg & 1u) == 0u;
		int coord = horiz ? p.x : p.y;
		bool lead = ((coord + int(cfg >> 1u)) & 1) == 0;
		int k = horiz ? (lead ? 0 : 1) : (lead ? 2 : 3);
		uint om = nm[k];
		if (om != BOUNDARY && m != uint(pc.body_mat) && om != uint(pc.body_mat)) {
			bool me_sw = drifter(m), o_sw = drifter(om);
			bool me_liq = b == BEH_LIQUID, o_liq = beh(om) == BEH_LIQUID;
			if ((me_sw && o_liq) || (me_liq && o_sw)) {
				ivec2 q = p + OFFS[k];
				uvec2 oc = src.cells[idx(q)];
				uvec2 swc = me_sw ? cell : oc;
				ivec2 sp = me_sw ? p : q;           // 泳ぐつぶ の場所
				ivec2 to = me_sw ? q : p;           // 行き先
				float prob;
				int sst = style_of(c_mat(swc));
				ivec2 gv3 = gravity_vec();
				if (sst == ST_DAPHNIA) {
					// ミジンコ:ときどき ぴょんと はねる(つぶごとに はねる時がずれる)
					bool hop = ((uint(pc.frame) / 12u + c_seed(swc)) % 5u) == 0u;
					prob = hop ? 0.85 : 0.04;
				} else if (sst == ST_SNOW) {
					// マリンスノー:ふわふわ ゆれながら ゆっくり沈む
					prob = 0.06;
					if (to == sp + gv3) prob *= 2.5;
					else if (to == sp - gv3) prob *= 0.25;
				} else {
					prob = 0.22;
				}
				// 植物プランクトンは 少しだけ上(明るい方)へ向かう。動物プランクトンは 上下に かたよらない(水面に集まらない)
				if (sst == ST_PLANKTON) {
					if (to == sp - gv3) prob *= 1.25;
					else if (to == sp + gv3) prob *= 0.8;
				}
				// 水流に運ばれる(流れの向きへは入れかわりやすく、逆向きへは入れかわりにくい)
				vec2 cv3 = current_at(vec2(sp) + 0.5);
				prob *= clamp(1.0 + dot(vec2(to - sp), cv3) * 0.08, 0.25, 4.0);
				ivec2 key = lead ? p : q;
				if (rnd(key, 97u) < prob) {
					dst.cells[i] = oc;
					return;
				}
			}
		}
	}
	// 水から出ると、しばらくして死ぬ(死がいは F_LIFE.z = マリンスノー)。
	// 水の中でも寿命がある:1ステップに F_LIFE.x の確率で死ぬ(寿命の欄 life_max は 0。確率は牧場が生態系に合わせて書きかえる)
	if (swimmer(m)) {
		bool wet2 = false;
		for (int k = 0; k < 4; k++) if (nm[k] != BOUNDARY && beh(nm[k]) == BEH_LIQUID) wet2 = true;
		if (!wet2 && rnd(p, 1230u) < 0.01) {
			nmat = uint(mp(m, F_LIFE).z);
			changed = true;
		} else if (wet2 && rnd(p, 1231u) < mp(m, F_LIFE).x) {
			nmat = uint(mp(m, F_LIFE).z);
			changed = true;
		}
	}
	// マリンスノー:水にふれていると 微生物に分解されて 水にもどる(栄養塩になる。数は blog.decomp で牧場へ)。
	// 1ステップの確率 = F_LO.z(牧場が 微生物・水温・酸素に合わせて書きかえる)
	if (!changed && st == ST_SNOW) {
		for (int k = 0; k < 4; k++) {
			uint wm = nm[k];
			if (wm != BOUNDARY && beh(wm) == BEH_LIQUID && mp(wm, F_LO).w > 0.0) {
				if (rnd(p, 1232u) < mp(m, F_LO).z) {
					nmat = wm; changed = true;
					atomicAdd(blog.decomp, 1u);
				}
				break;
			}
		}
	}

	// 接触反応:このステップは隣の1セルとだけペアになる(軸と偶奇をステップごとに変える)。
	// ペアの2つのセルは同じ乱数(ペアの左上のセルの座標で引く)で反応するかを決めるので、
	// 片方だけ反応することはない。反応したら、それぞれが自分の変化先に変わる
	if (m != uint(pc.body_mat)) {
		uint cfg = pcg(uint(pc.frame) * 2654435761u + 17u) & 3u;
		bool horiz = (cfg & 1u) == 0u;
		int coord = horiz ? p.x : p.y;
		bool lead = ((coord + int(cfg >> 1u)) & 1) == 0;
		int k = horiz ? (lead ? 0 : 1) : (lead ? 2 : 3);
		uint om = nm[k];
		if (om != BOUNDARY && om != uint(pc.body_mat)) {
			vec4 R = mats.v[REACT_BASE + m * 64u + om];
			ivec2 key = lead ? p : p + OFFS[k];
			if (R.z > 0.0 && rnd(key, 90u) < R.z) {
				T += R.w;
				// 変化先 = 物質ID + 変わらない確率
				if (R.x >= 0.0 && rnd(p, 91u) >= fract(R.x)) {
					nmat = uint(R.x);
					changed = true;
					// 気体になるときは湯気のような粒を出す
					if (beh(nmat) == BEH_GAS && rnd(p, 92u) < 0.3) {
						spawn(pc_cell, up_dir() * mix(10.0, 30.0, rnd(p, 93u)) + side_dir() * (rnd(p, 94u) - 0.5) * 20.0,
								mp(nmat, F_COL_A).rgb * 0.5, mix(0.5, 1.0, rnd(p, 95u)), -0.25, 2.5, PK_MIST);
					}
				}
			}
		}
	}

	// 寿命
	vec4 L = mp(m, F_LIFE);
	if (!changed && L.y > 0.0) {
		if (life <= 1u) {
			nmat = rnd(p, 21u) < L.w ? uint(L.z) : 0u;
			changed = true;
		} else {
			life -= 1u;
		}
	}

	// 自己発熱(火)と消火
	if (!changed && H.w > 0.0) {
		T = max(T, H.w);
		for (int k = 0; k < 4; k++) {
			if (nm[k] != BOUNDARY && mp(nm[k], F_LO).w > 0.0 && rnd(p, 30u + uint(k)) < 0.5) {
				nmat = uint(L.z);
				T = 120.0;
				changed = true;
				spawn(pc_cell, up_dir() * mix(15.0, 35.0, rnd(p, 34u)) + side_dir() * (rnd(p, 35u) - 0.5) * 20.0,
						vec3(0.22, 0.24, 0.27), mix(0.5, 1.0, rnd(p, 36u)), -0.3, 2.5, PK_MIST);
				break;
			}
		}
	}

	// 燃焼
	vec4 B = mp(m, F_BURN);
	// 燃えている 固体・粉(火がつく温度より熱い)は 燃える熱で さらに熱くなり、となりに燃えうつる(火事が広がる)
	if (!changed && B.y > 0.0 && T > B.x && b != BEH_GAS && b != BEH_LIQUID) T = min(T + 20.0, 1100.0);
	if (!changed && B.y > 0.0 && T > B.x && rnd(p, 22u) < B.y) {
		nmat = rnd(p, 23u) < B.w ? uint(B.z) : uint(mp(m, F_MISC).z);
		changed = true;
		if (rnd(p, 37u) < 0.15) {
			spawn(pc_cell, (up_dir() + rand_dir(p, 38u) * 0.7) * mix(40.0, 90.0, rnd(p, 39u)),
					vec3(2.4, 1.0, 0.3), mix(0.3, 0.8, rnd(p, 40u)), 0.7, 0.8, PK_SPARK);
		}
	}

	// 結晶は高温で砕ける
	float shatter = mp(m, F_EXTRA).z;
	if (!changed && shatter > 0.0 && T > shatter && rnd(p, 41u) < 0.05) {
		nmat = 0u;
		changed = true;
		spawn_shards(p, mix(mp(m, F_COL_A).rgb, mp(m, F_COL_B).rgb, float(seed) / 255.0), 2, vec2(0.0));
	}

	// 高温・低温による状態変化
	vec4 HI = mp(m, F_HI);
	if (!changed && HI.y >= 0.0 && T > HI.x && rnd(p, 24u) < HI.z) {
		nmat = uint(HI.y);
		changed = true;
		// 蒸発:湯気と、激しい場合は火花
		if (b == BEH_LIQUID && beh(nmat) == BEH_GAS) {
			if (rnd(p, 42u) < 0.3) {
				spawn(pc_cell, up_dir() * mix(15.0, 40.0, rnd(p, 43u)) + side_dir() * (rnd(p, 44u) - 0.5) * 25.0,
						vec3(0.28, 0.30, 0.34), mix(0.6, 1.2, rnd(p, 45u)), -0.25, 2.5, PK_MIST);
			}
			if (T > 400.0 && rnd(p, 46u) < 0.12) {
				spawn(pc_cell, (up_dir() + rand_dir(p, 47u) * 0.8) * mix(50.0, 110.0, rnd(p, 48u)),
						vec3(2.2, 1.4, 0.7), mix(0.2, 0.5, rnd(p, 49u)), 0.8, 0.6, PK_SPARK);
			}
		}
	}
	vec4 LO = mp(m, F_LO);
	if (!changed && LO.y >= 0.0 && T < LO.x && rnd(p, 25u) < LO.z) {
		nmat = uint(LO.y);
		changed = true;
	}

	// 燃えている物の隣の空気から炎が立ちのぼる
	if (!changed && m == 0u) {
		for (int k = 0; k < 4; k++) {
			if (nm[k] == BOUNDARY) continue;
			vec4 nb = mp(nm[k], F_BURN);
			if (nb.y > 0.0 && nt[k] > nb.x && rnd(p, 50u + uint(k)) < 0.2) {
				nmat = uint(mp(nm[k], F_MISC).z);
				changed = true;
				break;
			}
		}
	}

	// 火の粉:炎と、溶岩の表面から
	if (!changed && st == ST_FIRE && rnd(p, 70u) < 0.006) {
		vec3 ember = mp(m, F_COL_A).b > mp(m, F_COL_A).r ? vec3(0.4, 1.0, 2.6) : vec3(2.4, 0.9, 0.22);
		spawn(pc_cell, up_dir() * mix(30.0, 75.0, rnd(p, 71u)) + side_dir() * (rnd(p, 72u) - 0.5) * 40.0,
				ember, mix(0.6, 1.6, rnd(p, 73u)), 0.05, 0.8, PK_EMBER);
	}
	if (!changed && st == ST_LAVA && any_open && rnd(p, 74u) < 0.002) {
		spawn(pc_cell, up_dir() * mix(25.0, 60.0, rnd(p, 75u)) + side_dir() * (rnd(p, 76u) - 0.5) * 30.0,
				vec3(2.2, 0.6, 0.1), mix(0.4, 1.0, rnd(p, 77u)), 0.5, 0.6, PK_EMBER);
	}
	// 電気そのもの
	if (!changed && st == ST_SPARK && rnd(p, 78u) < 0.08) {
		spawn(pc_cell, rand_dir(p, 79u) * mix(40.0, 120.0, rnd(p, 80u)), vec3(1.0, 1.9, 2.8),
				mix(0.15, 0.4, rnd(p, 81u)), 0.4, 1.0, PK_SPARK);
	}

	// 固体の傷:電気が触れる(導体は電気を通すだけで傷つかない)、とても熱い
	if (!changed && damageable(m)) {
		float raw = 0.0;
		if (near_current && !conductive(m)) raw += 30.0;
		if (T > 400.0) raw += (T - 400.0) / 150.0;
		if (raw > 0.0) {
			life = add_damage(m, life, raw, p, 950u);
			if (life >= 255u) {
				nmat = break_to(m);
				changed = true;
				if (rnd(p, 951u) < 0.3) spawn_shards(p, mix(mp(m, F_COL_A).rgb, mp(m, F_COL_B).rgb, float(seed) / 255.0), 1, vec2(0.0));
			}
		}
	}

	// ---- 水草 ----
	// 寿命の欄 = くきの高さ(200 以上は葉)。種の欄で株の高さの上限が決まる(10〜41)
	bool plant_grew = false;
	uint plant_life = 0u, plant_seed = 0u;
	if (!changed && b == BEH_LIQUID && mp(m, F_LO).w > 0.0) {
		ivec2 gv2 = gravity_vec();
		float lit = 1.0;
		if (sunb.power > 0.0) {
			uint sc = sunb.col[p.x];
			if (p.y < int((sc >> 10u) & 1023u)) lit = 3.0;   // 日ざしが届いている
		}
		// 育つ:真下が くき(高さが上限未満)なら、この水が くきの続きになる
		ivec2 q = p + gv2;
		if (inb(q)) {
			uvec2 qc = src.cells[idx(q)];
			uint qm = c_mat(qc);
			if (qm != 0u && style_of(qm) == ST_PLANT) {
				uint h = c_life(qc);
				uint hmax = 10u + c_seed(qc) % 32u;
				if (h < hmax && rnd(p, 1200u) < 0.004 * lit) {
					nmat = qm; changed = true; plant_grew = true;
					plant_life = h + 1u; plant_seed = c_seed(qc);
				}
			}
		}
		// プランクトン:水草のそばの水が ときどきプランクトンになる(日ざしの中では よく湧く)。
		// 湧くもの = 水草の low_to。牧場が数の上限を見て pc.brush_flags の bit5(WORLD_PLANT_PLANKTON)で許す
		if (!changed && (pc.brush_flags & 32) != 0) {
			for (int k = 0; k < 4; k++) {
				uint pm = nm[k];
				if (pm == BOUNDARY || pm == 0u || style_of(pm) != ST_PLANT) continue;
				float pk = mp(pm, F_LO).y;
				if (pk >= 0.0 && rnd(p, 1205u + uint(k)) < 0.00005 * lit) {
					nmat = uint(pk); changed = true;
					atomicAdd(blog.grow, 1u);
				}
				break;
			}
		}
		// 植物プランクトンの増殖:となりの植物プランクトンが この水に ふえる(栄養塩を使う。数は blog.grow で牧場へ)。
		// 1ステップの確率 = 植物プランクトンの F_LO.z(牧場が 栄養塩・混みぐあい・水温に合わせて書きかえる)× 日ざし
		if (!changed) {
			for (int k = 0; k < 4; k++) {
				uint pm = nm[k];
				if (pm == BOUNDARY || pm == 0u || style_of(pm) != ST_PLANKTON) continue;
				if (rnd(p, 1220u + uint(k)) < mp(pm, F_LO).z * (0.35 + 0.65 * lit)) {
					nmat = pm; changed = true;
					atomicAdd(blog.grow, 1u);
				}
				break;
			}
		}
		// 葉:となりが くき(高さ 4 以上)なら、ときどき葉が出る(葉からは育たない)
		if (!changed) {
			for (int k = 0; k < 2; k++) {
				ivec2 sq = p + OFFS[k];
				if (!inb(sq)) continue;
				uvec2 sc2 = src.cells[idx(sq)];
				uint sm = c_mat(sc2);
				if (sm != 0u && style_of(sm) == ST_PLANT && c_life(sc2) >= 4u && c_life(sc2) < 200u
						&& rnd(p, 1201u + uint(k)) < 0.0004 * lit) {
					nmat = sm; changed = true; plant_grew = true;
					plant_life = 250u; plant_seed = c_seed(sc2);
					break;
				}
			}
		}
	}
	if (!changed && st == ST_PLANT) {
		bool wet = false;
		int open_n = 0;
		for (int k = 0; k < 4; k++) {
			if (nm[k] != BOUNDARY && beh(nm[k]) == BEH_LIQUID) wet = true;
			if (nm[k] == 0u) open_n++;
		}
		// 水から出ると枯れる(水の中の泡が1つ ひっかかったくらいでは枯れない)
		if (!wet && open_n >= 2 && rnd(p, 1210u) < 0.004) {
			nmat = uint(mp(m, F_LIFE).z);
			changed = true;
		}
		// 先(上が水)から酸素の泡
		ivec2 up2 = p - gravity_vec();
		if (wet && inb(up2) && beh(c_mat(src.cells[idx(up2)])) == BEH_LIQUID && rnd(p, 1211u) < 0.0015) {
			spawn(pc_cell + vec2(0.0, -0.6), vec2((rnd(p, 1212u) - 0.5) * 4.0, -10.0 - rnd(p, 1213u) * 8.0),
					vec3(0.35, 0.6, 0.75), 8.0, -0.03, 0.6, PK_BUBBLE);
		}
	}

	// エアストーン:上が水なら泡を出しつづける
	if (!changed && st == ST_AIRSTONE) {
		ivec2 up3 = p - gravity_vec();
		if (inb(up3) && beh(c_mat(src.cells[idx(up3)])) == BEH_LIQUID && rnd(p, 1220u) < 0.05) {
			float big = rnd(p, 1221u);
			spawn(pc_cell + vec2((rnd(p, 1222u) - 0.5) * 0.8, -0.6), vec2((rnd(p, 1223u) - 0.5) * 6.0, -18.0 - big * 14.0),
					mix(vec3(0.35, 0.6, 0.78), vec3(0.75, 0.92, 1.0), big), 8.0, -0.04 - big * 0.04, 0.8, PK_BUBBLE);
		}
	}

	if (changed && nmat != m) {
		life = rand_life(nmat, rnd(p, 26u));
		T = max(T, mp(nmat, F_HEAT).w);
		charge = 0u;
	}
	if (plant_grew) {
		life = plant_life;
		seed = plant_seed;
	}
	dst.cells[i] = with_charge(make_cell(nmat, seed, life, dir, T), charge);
}

// ---------------- ELEC ----------------
// 導体の中を電気が波のように伝わる(通電 → 不応期 → 待機)。
// その場で書き換えるので、同じパス内で先に進んだ隣を読むことがあり、伝播はむしろ速くなる。

void pass_elec(ivec2 p) {
	uint i = idx(p);
	uvec2 cell = dst.cells[i];
	uint m = c_mat(cell);
	if (!conductive(m)) {
		if (m == 0u && c_charge(cell) != 0u) dst.cells[i] = with_charge(cell, 0u);
		return;
	}
	uint ch = c_charge(cell);
	uint nch = ch;
	// 液体の「疲れ」(寿命の欄を使う):電気が流れるたびに溜まり、ゆっくり抜ける。
	// 疲れた水は電気を通さない。水は流れたり体が動いたりして形が変わるので、
	// 電気の波が渦を巻いて回り続けることがある。疲れでその渦を必ず止める
	bool liquid = beh(m) == BEH_LIQUID;
	uint fat = liquid ? c_life(cell) : 0u;
	uint nfat = fat;
	if (liquid && fat > 0u && (pc.frame & 15) == 0) nfat = fat - 1u;
	if (ch > 0u) {
		nch = ch - 1u;
	} else if (fat < ELEC_FATIGUE_MAX) {
		const ivec2 OFFS[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
		for (int k = 0; k < 4; k++) {
			ivec2 q = p + OFFS[k];
			if (!inb(q)) continue;
			uvec2 nc = dst.cells[idx(q)];
			uint qm = c_mat(nc);
			if (charger(qm) || (conductive(qm) && c_charge(nc) >= CHARGE_ACTIVE)) {
				nch = CHARGE_MAX;
				if (liquid) nfat = min(fat + ELEC_FATIGUE_STEP, 255u);
				break;
			}
		}
	}
	if (nch != ch || nfat != fat) {
		uvec2 o = with_charge(cell, nch);
		if (liquid) o.x = (o.x & ~(0xFFu << 16u)) | (nfat << 16u);
		dst.cells[i] = o;
	}
}

// ---------------- MOVE (Margolus) ----------------
// 2x2 ブロックを「重力方向を下とした論理座標」で扱う。
//   0:上左 1:上右
//   2:下左 3:下右
// ブロックごとに左右をランダムに反転して偏りを消す。

ivec2 local_to_world(ivec2 o, int lx, int ly, bool mirror) {
	if (mirror) lx = 1 - lx;
	if (gdir() == 1) return o + ivec2(lx, 1 - ly);
	if (gdir() == 2) return o + ivec2(ly, lx);
	if (gdir() == 3) return o + ivec2(1 - ly, lx);
	return o + ivec2(lx, ly);
}

#define CM(k) c_mat(c[k])
#define CB(k) beh(CM(k))
#define CD(k) dens(CM(k))
#define SWAP(a, b) { uvec2 tmp_ = c[a]; c[a] = c[b]; c[b] = tmp_; mv[a] = true; mv[b] = true; dirty = true; }

// a が b を押しのけて入れ替われるか(b は空気・液体・気体のみ押しのけられる)
bool can_displace(int ba, float da, int bb, float db) {
	if (ba == BEH_STATIC || ba == BEH_EMPTY) return false;
	if (!(bb == BEH_EMPTY || bb == BEH_LIQUID || bb == BEH_GAS)) return false;
	return da > db;
}

uint world_mat(ivec2 q) { return inb(q) ? c_mat(dst.cells[idx(q)]) : BOUNDARY; }

// ---- ふるい(フィルター)----
// ふるいのセルは動かない固体。寿命の欄に「あずかっている物質のID」(0 = 空)、向きの欄に 横へ進む向きを持つ。
// 液体は 上から入って 下へ(横から入ったものは 同じ向きへ)、気体は 下から入って 上へ ぬける。
// ふるいの中では となりの 空いた ふるいへ 1 セルずつ わたしていき、出口が 空気なら そこへ もどす。
// 粉・エサ・砂・プランクトン・いきものの体は ふつうの固体と同じに ぶつかって止まる。
// 温度は あずからない(出てくる時は ふるいの温度)。溶岩は ふるいの中で冷えて固まってしまうので 通さない
bool is_mesh(uint m) { return m != 0u && m != BOUNDARY && style_of(m) == ST_MESH; }
bool sievable(uint m) {
	if (m == 0u || m == BOUNDARY || m >= 64u) return false;
	int b = beh(m);
	int st = style_of(m);
	if (b == BEH_LIQUID) return st != ST_LAVA;
	return b == BEH_GAS && st != ST_FIRE && st != ST_SPARK && !charger(m);
}
uvec2 mesh_hold(uvec2 mc, uint m, uint dir) {
	uvec2 r = with_life(mc, m);
	return c_dir(r) == (dir & 1u) ? r : flip_dir(r);
}
uvec2 mesh_out(uvec2 mc, uint m, uint dir, float r) {
	return make_cell(m, uint(r * 255.0), rand_life(m, r), dir & 1u, c_temp(mc));
}

void pass_move(ivec2 bid, bool flow_only) {
	ivec2 o = bid * 2 - pc.offset;
	uint salt = uint(pc.offset.x * 2 + pc.offset.y) * 100u;
	bool mirror = rnd(bid, 50u + salt) < 0.5;

	ivec2 pos[4];
	bool ok[4];
	uvec2 c[4];
	bool mv[4];
	bool any_mobile = false;
	for (int k = 0; k < 4; k++) {
		pos[k] = local_to_world(o, k & 1, k >> 1, mirror);
		ok[k] = inb(pos[k]);
		c[k] = ok[k] ? dst.cells[idx(pos[k])] : uvec2(BOUNDARY, 0u);
		mv[k] = false;
		int b = CB(k);
		if (b != BEH_STATIC && b != BEH_EMPTY) any_mobile = true;
		if (is_mesh(CM(k)) && c_life(c[k]) != 0u) any_mobile = true;
	}
	if (!any_mobile) return;
	bool dirty = false;
	// 論理 x+ が世界の接線方向でどちら向きか
	int s = mirror ? -1 : 1;
	if (flow_only) salt += 1000u;
	ivec2 gv = gravity_vec();
	// 地震のゆれ:水そうがゆすられると、中の液体は反対向きに押される(慣性力)。tilt は重力に対する横向きの力の比
	float tilt = gdir() == 0 ? slosh_tilt() : 0.0;
	int tilt_dir = tilt > 0.0 ? 1 : -1;
	// 押される向きと逆(坂の上り)へは流れにくい。1 = ふだんどおり
	float uphill = clamp(1.0 - abs(tilt) * 3.2, 0.12, 1.0);

	if (!flow_only) {
		// 1) 縦方向:重いものが下へ(気体は上へ)
		for (int col = 0; col < 2; col++) {
			int t = col, u = col + 2;
			int bt = CB(t), bu = CB(u);
			if (bt == BEH_STATIC || bu == BEH_STATIC) continue;
			if (!(CD(t) > CD(u))) continue;
			float prob;
			if (bu == BEH_EMPTY) {
				if (bt == BEH_GAS) continue;
				prob = mp(CM(t), F_PHYS).w;           // 空気中を落下
			} else if (bt == BEH_EMPTY) {
				if (bu != BEH_GAS) continue;
				prob = mp(CM(u), F_PHYS).w;           // 気体が上昇
			} else {
				if (!can_displace(bt, CD(t), bu, CD(u))) continue;
				prob = bu == BEH_GAS ? 0.8 : 0.3;     // 流体の中を沈む
			}
			if (rnd(bid, 60u + salt + uint(col)) < prob) {
				SWAP(t, u);
				// 着地の演出:水は水面でしぶき、重い固体は硬い物に当たって火花
				if (bu == BEH_EMPTY && ok[u]) {
					ivec2 below = pos[u] + gv;
					uint bm = world_mat(below);
					if (bt == BEH_LIQUID && bm != BOUNDARY && beh(bm) == BEH_LIQUID && rnd(bid, 64u + salt) < 0.02) {
						vec3 wc = mp(CM(u), F_COL_A).rgb * 0.9;
						spawn(vec2(pos[u]) + 0.5, up_dir() * mix(30.0, 70.0, rnd(bid, 65u)) + side_dir() * (rnd(bid, 66u) - 0.5) * 70.0,
								wc, mix(0.3, 0.6, rnd(bid, 67u)), 1.0, 0.3, PK_DROP);
					}
					if (bt == BEH_HEAVY && (bm == BOUNDARY || beh(bm) == BEH_STATIC || beh(bm) == BEH_HEAVY) && rnd(bid, 68u + salt) < 0.06) {
						spawn(vec2(pos[u]) + 0.5, (up_dir() + side_dir() * (rnd(bid, 69u) - 0.5) * 2.0) * mix(40.0, 90.0, rnd(bid, 70u)),
								vec3(2.4, 1.6, 0.8), mix(0.15, 0.35, rnd(bid, 71u)), 1.0, 0.5, PK_SPARK);
					}
				}
			}
		}

		// 2) 斜め:下が詰まった粉体・液体は斜め下へ、上が詰まった気体は斜め上へ
		int c0 = rnd(bid, 72u + salt) < 0.5 ? 0 : 1;
		for (int n = 0; n < 2; n++) {
			int col = (c0 + n) & 1;
			int t = col, u = col + 2, ob = (1 - col) + 2;
			if (!mv[t] && !mv[ob]) {
				int bt = CB(t);
				if (bt == BEH_POWDER || bt == BEH_LIQUID) {
					bool blocked = mv[u] || !can_displace(bt, CD(t), CB(u), CD(u));
					if (blocked && can_displace(bt, CD(t), CB(ob), CD(ob))) {
						float prob = bt == BEH_LIQUID ? 1.0 : mp(CM(t), F_PHYS).z;
						if (CB(ob) != BEH_EMPTY) prob *= 0.3;
						if (bt == BEH_LIQUID && pos[ob].x - pos[t].x == -tilt_dir) prob *= uphill;
						if (rnd(bid, 80u + salt + uint(col)) < prob) SWAP(t, ob);
					}
				}
			}
			int g = col + 2, a = col, ot = 1 - col;
			if (!mv[g] && !mv[ot] && CB(g) == BEH_GAS) {
				int ba = CB(a), bo = CB(ot);
				bool open_a = !mv[a] && (ba == BEH_EMPTY || ba == BEH_GAS || ba == BEH_LIQUID) && CD(a) > CD(g);
				bool open_o = (bo == BEH_EMPTY || bo == BEH_GAS || bo == BEH_LIQUID) && CD(ot) > CD(g);
				if (!open_a && open_o && rnd(bid, 90u + salt + uint(col)) < 0.5 * mp(CM(g), F_PHYS).w) SWAP(g, ot);
			}
		}
	}

	// 地震のゆれ:押される向きへ流れやすくなり(水面の水がそちらへ寄る)、押しつけられた壁ぞいでは水がかけ上がる
	if (abs(tilt) > 0.005) {
		for (int k = 0; k < 4; k++) {
			if (mv[k] || CB(k) != BEH_LIQUID) continue;
			int cd = c_dir(c[k]) == 1u ? 1 : -1;
			if (cd != tilt_dir && rnd(bid, 130u + salt + uint(k)) < min(abs(tilt) * 2.0, 0.9)) {
				c[k] = flip_dir(c[k]);
				dirty = true;
			}
		}
		if (!flow_only) {
			for (int col = 0; col < 2; col++) {
				int t = col, u = col + 2;
				if (mv[t] || mv[u] || CB(u) != BEH_LIQUID || CB(t) != BEH_EMPTY) continue;
				uint wall = world_mat(pos[u] + ivec2(tilt_dir, 0));
				int bw = beh(wall);
				if (bw != BEH_STATIC && bw != BEH_LIQUID) continue;
				// 壁にじかに押しつけられた所のほうが よくかけ上がる。水の上では少しだけ盛り上がる(波)
				float prob = (bw == BEH_STATIC ? 1.6 : 0.12) * (abs(tilt) - 0.01);
				if (rnd(bid, 140u + salt + uint(col)) < prob) SWAP(t, u);
			}
		}
	}

	// 3) 横方向:液体・気体は進行方向(dir ビット)を覚えて流れ続ける
	for (int row = 0; row < 4; row += 2) {
		int k0 = row, k1 = row + 1;
		if (mv[k0] || mv[k1]) continue;
		for (int side = 0; side < 2; side++) {
			int a = side == 0 ? k0 : k1;
			int tgt = side == 0 ? k1 : k0;
			int want = side == 0 ? s : -s;
			int ba = CB(a);
			if (ba != BEH_LIQUID && (flow_only || ba != BEH_GAS)) continue;
			// 液体が横に流れるのは、下に何かがあって支えられているときだけ。
			// 空中を落ちている間は横に散らばらず、重力にしたがって まっすぐ下へ落ちる
			if (ba == BEH_LIQUID) {
				int bb = row == 0 ? CB(a + 2) : beh(world_mat(pos[a] + gv));
				if (bb == BEH_EMPTY || bb == BEH_GAS) continue;
			}
			int cd = c_dir(c[a]) == 1u ? 1 : -1;
			if (cd != want) continue;
			int bt = CB(tgt);
			bool free_ = ba == BEH_LIQUID ? (bt == BEH_EMPTY || bt == BEH_GAS) : (bt == BEH_EMPTY);
			bool liq_up = ba == BEH_LIQUID && want == -tilt_dir;
			if (free_) {
				float fp = mp(CM(a), F_PHYS).z * (liq_up ? uphill : 1.0);
				if (rnd(bid, 100u + salt + uint(row + side)) < fp) {
					SWAP(a, tgt);
					break;
				}
			} else if (is_mesh(CM(tgt)) && c_life(c[tgt]) == 0u && sievable(CM(a))) {
				// 空いた ふるいに ぶつかったら 向きを変えない(このあと ふるいに入る)
			} else if (!(ba == BEH_LIQUID && want == tilt_dir && rnd(bid, 110u + salt + uint(row + side)) > uphill)) {
				// ふだんは ふさがれたら向きを変える。押されている向きにふさがれた液体は、押しつけたまま(向きを変えにくい)
				c[a] = flip_dir(c[a]);
				dirty = true;
			}
		}
	}

	// ふるい:縦(液体は下へ・気体は上へ)
	if (!flow_only) {
		for (int col = 0; col < 2; col++) {
			int t = col, u = col + 2;
			if (mv[t] || mv[u] || !ok[t] || !ok[u]) continue;
			uint mt = CM(t), mu = CM(u);
			float r = rnd(bid, 150u + salt + uint(col));
			if (is_mesh(mu) && c_life(c[u]) == 0u && beh(mt) == BEH_LIQUID && sievable(mt)) {
				// 上の液体が ふるいに入る
				if (r < 0.6 * mp(mt, F_PHYS).w) {
					c[u] = mesh_hold(c[u], mt, c_dir(c[t]));
					c[t] = make_cell(0u, 0u, 0u, 0u, c_temp(c[t]));
					mv[t] = true; mv[u] = true; dirty = true;
				}
			} else if (is_mesh(mt) && c_life(c[t]) != 0u && beh(c_life(c[t])) == BEH_LIQUID) {
				uint h = c_life(c[t]);
				if (is_mesh(mu) && c_life(c[u]) == 0u) {
					if (r < 0.7) {
						c[u] = mesh_hold(c[u], h, c_dir(c[t]));
						c[t] = with_life(c[t], 0u);
						mv[t] = true; mv[u] = true; dirty = true;
					}
				} else if (mu == 0u && r < 0.7) {
					// 下が空気なら 出ていく
					c[u] = mesh_out(c[t], h, c_dir(c[t]), rnd(bid, 154u + salt));
					c[t] = with_life(c[t], 0u);
					mv[t] = true; mv[u] = true; dirty = true;
				}
			} else if (is_mesh(mt) && c_life(c[t]) == 0u && beh(mu) == BEH_GAS && sievable(mu)) {
				// 下の気体が ふるいに入る
				if (r < 0.6 * mp(mu, F_PHYS).w) {
					c[t] = mesh_hold(c[t], mu, c_dir(c[u]));
					c[u] = make_cell(0u, 0u, 0u, 0u, c_temp(c[u]));
					mv[t] = true; mv[u] = true; dirty = true;
				}
			} else if (is_mesh(mu) && c_life(c[u]) != 0u && beh(c_life(c[u])) == BEH_GAS) {
				uint h = c_life(c[u]);
				if (is_mesh(mt) && c_life(c[t]) == 0u) {
					if (r < 0.7) {
						c[t] = mesh_hold(c[t], h, c_dir(c[u]));
						c[u] = with_life(c[u], 0u);
						mv[t] = true; mv[u] = true; dirty = true;
					}
				} else if (mt == 0u && r < 0.7) {
					c[t] = mesh_out(c[u], h, c_dir(c[u]), rnd(bid, 156u + salt));
					c[u] = with_life(c[u], 0u);
					mv[t] = true; mv[u] = true; dirty = true;
				}
			}
		}
	}
	// ふるい:横(向きの欄の向きへ。横から入った液体・気体は 反対側へ ぬける)
	for (int row = 0; row < 4; row += 2) {
		int k0 = row, k1 = row + 1;
		if (mv[k0] || mv[k1] || !ok[k0] || !ok[k1]) continue;
		for (int side = 0; side < 2; side++) {
			int a = side == 0 ? k0 : k1;
			int tgt = side == 0 ? k1 : k0;
			int want = side == 0 ? s : -s;
			uint ma = CM(a), mt = CM(tgt);
			float r = rnd(bid, 160u + salt + uint(row + side));
			if (is_mesh(ma)) {
				uint h = c_life(c[a]);
				if (h == 0u) continue;
				int cd = c_dir(c[a]) == 1u ? 1 : -1;
				if (cd != want) {
					// たまに向きを変える(出口が ふさがった ふるいの中で ずっと止まらないように)
					if (r < 0.04) { c[a] = flip_dir(c[a]); dirty = true; }
					continue;
				}
				if (is_mesh(mt) && c_life(c[tgt]) == 0u) {
					if (r < 0.5) {
						c[tgt] = mesh_hold(c[tgt], h, c_dir(c[a]));
						c[a] = with_life(c[a], 0u);
						mv[a] = true; mv[tgt] = true; dirty = true;
						break;
					}
				} else if (mt == 0u) {
					if (r < 0.5) {
						c[tgt] = mesh_out(c[a], h, c_dir(c[a]), rnd(bid, 164u + salt + uint(row)));
						c[a] = with_life(c[a], 0u);
						mv[a] = true; mv[tgt] = true; dirty = true;
						break;
					}
				} else if (r < 0.1) {
					c[a] = flip_dir(c[a]); dirty = true;
				}
			} else if (is_mesh(mt) && c_life(c[tgt]) == 0u && sievable(ma)) {
				int cd = c_dir(c[a]) == 1u ? 1 : -1;
				if (cd != want) continue;
				if (r < 0.5 * mp(ma, F_PHYS).z) {
					c[tgt] = mesh_hold(c[tgt], ma, c_dir(c[a]));
					c[a] = make_cell(0u, 0u, 0u, 0u, c_temp(c[a]));
					mv[a] = true; mv[tgt] = true; dirty = true;
					break;
				}
			}
		}
	}

	// 気体はときどき向きを変えてゆらゆら漂う
	if (!flow_only) {
		for (int k = 0; k < 4; k++) {
			if (CB(k) == BEH_GAS && rnd(bid, 120u + salt + uint(k)) < 0.08) {
				c[k] = flip_dir(c[k]);
				dirty = true;
			}
		}
	}

	if (!dirty) return;
	for (int k = 0; k < 4; k++) {
		// 動いた物は電気の波を運ばない。流れる水は電気より速く動くので、
		// 流れた先で休んでいる水に火をつけ直し、波が永久に回り続けてしまう
		if (mv[k] && c_charge(c[k]) >= CHARGE_ACTIVE) c[k] = with_charge(c[k], CHARGE_ACTIVE - 1u);
		if (ok[k]) dst.cells[idx(pos[k])] = c[k];
	}
}

// ---------------- EXPLODE ----------------

void pass_explode(ivec2 p) {
	vec2 c = vec2(p) + 0.5;
	vec2 dv = c - pc.fx_pos;
	float d = length(dv);
	float R = pc.fx_radius;
	// 火球は半径 R、物質を吹き飛ばすのはその 1.6 倍まで
	float R_blast = R * 1.6;
	if (d > R_blast) return;
	float k = max(1.0 - d / R, 0.0);
	float kb = 1.0 - d / R_blast;
	float strength = pc.fx_dir.x;
	uint i = idx(p);
	uvec2 cell = src.cells[i];
	uint m = c_mat(cell);
	float T = c_temp(cell) + 700.0 * k;
	vec2 dir = d > 0.01 ? dv / d : rand_dir(p, 500u);
	int b = beh(m);

	if ((m == 0u || b == BEH_GAS) && d > R) return;
	if (m == 0u || b == BEH_GAS) {
		// 空気は火球に、外側は煙に
		uint fire = uint(mp(0u, F_MISC).z);
		uint smoke = uint(mp(fire, F_LIFE).z);
		uint nm = 0u;
		float r = rnd(p, 501u);
		if (r < k * 1.3 - 0.15) nm = fire;
		else if (r < k * 1.3 + 0.15) nm = smoke;
		uint seed = uint(rnd(p, 502u) * 255.0);
		src.cells[i] = make_cell(nm, seed, rand_life(nm, rnd(p, 503u)), seed & 1u, max(T, mp(nm, F_HEAT).w));
		if (rnd(p, 504u) < 0.05 * k) {
			spawn(c, (dir + rand_dir(p, 505u) * 0.4) * strength * mix(0.6, 1.4, rnd(p, 506u)),
					vec3(2.6, 1.5, 0.6), mix(0.3, 0.9, rnd(p, 507u)), 0.6, 0.8, PK_SPARK);
		}
		return;
	}
	if (blast_resist(m)) {
		src.cells[i] = uvec2(cell.x, floatBitsToUint(T));
		return;
	}
	// 固体(木・氷など)は火球の中だけ吹き飛ぶ。そのまわりは傷がつく
	if (b == BEH_STATIC && d > R) {
		if (damageable(m)) src.cells[i] = damage_cell(cell, 260.0 * kb, p, 511u);
		return;
	}
	if (style_of(m) == ST_CRYSTAL) {
		spawn_shards(p, mix(mp(m, F_COL_A).rgb, mp(m, F_COL_B).rgb, float(c_seed(cell)) / 255.0), 2, dir);
		src.cells[i] = make_cell(0u, 0u, 0u, 0u, T);
		return;
	}
	// 吹き飛ばす:中心に近いほど速く、少し上向きに
	if (rnd(p, 508u) < mix(0.25, 1.0, sqrt(kb))) {
		float sp = strength * (0.25 + 0.75 * sqrt(kb)) * mix(0.6, 1.2, rnd(p, 509u));
		vec2 v = normalize(dir + up_dir() * 0.9 + rand_dir(p, 510u) * 0.3) * sp;
		spawn_matter(c, v, uvec2(cell.x, floatBitsToUint(T)));
		src.cells[i] = make_cell(0u, 0u, 0u, 0u, T);
	} else {
		src.cells[i] = uvec2(cell.x, floatBitsToUint(T));
	}
}

// ---------------- SUCK ----------------

void pass_suck(ivec2 p) {
	vec2 c = vec2(p) + 0.5;
	vec2 dv = pc.fx_pos - c;
	float d = length(dv);
	if (d > pc.fx_radius || d < 2.0) return;
	uint i = idx(p);
	uvec2 cell = src.cells[i];
	uint m = c_mat(cell);
	int b = beh(m);
	if (!(b == BEH_POWDER || b == BEH_LIQUID || b == BEH_HEAVY)) return;
	// 空気に触れている表面からだけ剥がす
	bool exposed = false;
	const ivec2 OFFS[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
	for (int k = 0; k < 4; k++) {
		ivec2 q = p + OFFS[k];
		if (inb(q) && c_mat(src.cells[idx(q)]) == 0u) exposed = true;
	}
	if (!exposed) return;
	float k = 1.0 - d / pc.fx_radius;
	if (rnd(p, 520u) > pc.fx_dir.x * 0.14 * (0.2 + k)) return;
	spawn_matter(c, dv / d * 40.0, cell);
	src.cells[i] = make_cell(0u, 0u, 0u, 0u, c_temp(cell));
}

// ---------------- PUSH(くらげが物質をかき分ける) ----------------

// fx_pos を中心に fx_radius 以内の粉・液体を、外向きに飛ぶ物質にする。
// fx_dir.x: 飛ばす速さ(セル/秒), fx_dir.y: 1回あたりに動かす確率
void pass_push(ivec2 p) {
	vec2 c = vec2(p) + 0.5;
	vec2 dv = c - pc.fx_pos;
	float d = length(dv);
	if (d > pc.fx_radius) return;
	uint i = idx(p);
	uvec2 cell = src.cells[i];
	uint m = c_mat(cell);
	int b = beh(m);
	if (!(b == BEH_POWDER || b == BEH_LIQUID || b == BEH_HEAVY)) return;
	if (rnd(p, 530u) > pc.fx_dir.y) return;
	vec2 dir = d > 0.01 ? dv / d : rand_dir(p, 531u);
	vec2 v = normalize(dir + rand_dir(p, 532u) * 0.35) * pc.fx_dir.x * mix(0.7, 1.2, rnd(p, 533u));
	spawn_matter(c + dir * 0.5, v, cell);
	src.cells[i] = make_cell(0u, 0u, 0u, 0u, c_temp(cell));
}

// ---------------- 生き物の体 ----------------
// 毎フレーム、前の体を消して(BODY_CLEAR)新しい位置に書く(BODY_WRITE)。
// 体は「動かない固体」としてシミュレーションに参加するので、砂が積もり、水が避けて流れ、
// 熱が伝わり、電気が流れる。ステップの後に周りの様子を数えて(PROBE)CPU に返す。

void decode_pix(uint i, out ivec2 p, out uint pal, out uint id) {
	// 1ドット = 2つの整数:x 12bit | y 9bit(格子は 4096×512 まで)、色番号 6bit | 生き物番号 8bit。
	// 1つめの最上位ビットが立っていれば 位置は 体の原点からの ずれ
	// (番号 CREATURE_SLOTS からは くらげ以外 = サメなど)
	uint d = body.pix[i * 2u];
	uint e = body.pix[i * 2u + 1u];
	pal = e & 63u;
	id = (e >> 6u) & 255u;
	if ((d & 0x80000000u) != 0u) {
		// 体の原点(crt.v[id*3+2].xy)からの ずれ(x 10bit | y 10bit、+512 して入れてある)。作りおきの傘のドットに使う
		p = ivec2(crt.v[id * 3u + 2u].xy) + ivec2(int(d & 1023u) - 512, int((d >> 10u) & 1023u) - 512);
	} else {
		p = ivec2(int(d & 4095u), int((d >> 12u) & 511u));
	}
}

// 触手など「やわらかい」ドット(色 8・9):物を押しのけず、空いている所にだけ描く
bool soft_pal(uint pal) { uint k = pal & 15u; return k == 8u || k == 9u; }

bool is_open_cell(uint m) { return m == 0u || (m != BOUNDARY && beh(m) == BEH_GAS); }

void pass_body_clear(ivec2 p) {
	uint i = idx(p);
	uvec2 c = src.cells[i];
	if (c_mat(c) == uint(pc.body_mat)) src.cells[i] = make_cell(0u, 0u, 0u, 0u, c_temp(c));
}

// 体が入る場所の粉・液体を、いちばん近い空き場所(たいていは体が抜けたすき間)へ移す。
// 先に BODY_MARK で空いている所は体で埋めてあるので、体の中には置かれない。
// 同じ距離なら体の後ろ(進んできた方向)を優先する
// 液体・粉・体の中を重力と反対へたどり、最初の空き(たいていは水面)に置く。
// 体が入った分だけ水面が上がる(押しのけた物を消さないため)。固い物にぶつかったら諦める
// 押しのけた物の置き場所を さがす時に 通りぬけられない物:動かない固体(壁など)。
// ただし いきものの体と 水草は 通りぬける(水草の下で 体が おしのけた水も 水草の上へ 出せるように。
// 止まると 置き場所が なくなって、その物が 消えてしまう)
bool stops_relocate(uint qm) {
	if (qm == BOUNDARY) return true;
	if (qm == 0u || qm == uint(pc.body_mat)) return false;
	return beh(qm) == BEH_STATIC && style_of(qm) != ST_PLANT;
}

bool push_up_src(ivec2 p, uvec2 cell) {
	ivec2 up = -gravity_vec();
	for (int k = 1; k <= 280; k++) {
		ivec2 q = p + up * k;
		if (!inb(q)) return false;
		uint j = idx(q);
		uint x0 = src.cells[j].x;
		uint qm = x0 & 0xFFu;
		if (is_open_cell(qm)) {
			if (atomicCompSwap(src.cells[j].x, x0, cell.x) == x0) {
				src.cells[j].y = cell.y;
				return true;
			}
			continue;
		}
		if (stops_relocate(qm)) return false;
	}
	return false;
}

// p から q までまっすぐ、固い物(壁など。体は除く)にさえぎられていないか。
// 押しのけた水が壁の向こう側(水そうの外)へ抜けないようにする
bool clear_path(ivec2 p, ivec2 q) {
	ivec2 d = q - p;
	int n = max(abs(d.x), abs(d.y));
	for (int s = 1; s < n; s++) {
		ivec2 r = p + ivec2(round(vec2(d) * float(s) / float(n)));
		uint rm = c_mat(src.cells[idx(r)]);
		if (rm != uint(pc.body_mat) && beh(rm) == BEH_STATIC) return false;
	}
	return true;
}

bool relocate(ivec2 p, uvec2 cell, uint id) {
	vec2 v = crt.v[id * 3u].zw;
	ivec2 bk = ivec2(length(v) > 2.0 ? -sign(v) * vec2(greaterThan(abs(v), vec2(length(v) * 0.38))) : vec2(0.0));
	for (int r = 1; r <= 8; r++) {
		for (int dy = -r; dy <= r; dy++) {
			for (int dx = -r; dx <= r; dx++) {
				if (max(abs(dx), abs(dy)) != r) continue;
				// 後ろ側を先に調べる(前側は2周目で)
				ivec2 d = ivec2(dx, dy);
				bool behind = bk == ivec2(0) || dot(vec2(d), vec2(bk)) > 0.0;
				for (int pass = 0; pass < 2; pass++) {
					if ((pass == 0) != behind) continue;
					ivec2 q = p + d;
					if (!inb(q)) continue;
					uint j = idx(q);
					uint x0 = src.cells[j].x;
					if (!is_open_cell(x0 & 0xFFu)) continue;
					if (!clear_path(p, q)) continue;
					if (atomicCompSwap(src.cells[j].x, x0, cell.x) == x0) {
						src.cells[j].y = cell.y;
						return true;
					}
				}
			}
		}
	}
	return false;
}

void count_blocked(uint id, ivec2 p) {
	uint base = id * PROBE_FIELDS;
	atomicAdd(probe.v[base + 22u], 1u);
	atomicAdd(probe.v[base + 23u], uint(p.x));
	atomicAdd(probe.v[base + 24u], uint(p.y));
}

// mark = true :空いている所だけ体で埋める
// mark = false:残りのドット。粉・液体はどかして体を書き、壁や他の生き物なら「めり込み」として数える
void pass_body_write(uint i, bool mark) {
	if (i >= uint(pc.body_count)) return;
	ivec2 p;
	uint pal, id;
	decode_pix(i, p, pal, id);
	if (!inb(p)) return;
	uint ci = idx(p);
	uint bm = uint(pc.body_mat);
	uvec2 nc = make_cell(bm, pal, id + 1u, 0u, crt.v[id * 3u + 1u].x);
	uvec2 cell = src.cells[ci];
	uint m = c_mat(cell);
	// 体は電気を通さない(しびれは まわりの電気から感じる)。体が電気を持つと、
	// しびれて震えるたびに体の中の電気の模様がずれて、電気の渦が止まらなくなるため。
	// 体のまわりを回る波は、液体の「疲れ」で止まる
	if (mark) {
		if (is_open_cell(m) && atomicCompSwap(src.cells[ci].x, cell.x, nc.x) == cell.x) src.cells[ci].y = nc.y;
		return;
	}
	if (m == bm) {
		if (c_life(cell) != id + 1u && !soft_pal(pal)) count_blocked(id, p);
		return;
	}
	if (is_open_cell(m)) {
		src.cells[ci] = nc;
		return;
	}
	// 水草は通りぬける(体は水草の後ろに隠れて見えない)
	if (m != BOUNDARY && style_of(m) == ST_PLANT) return;
	if (!conductive(m)) nc = with_charge(nc, 0u);
	int b = beh(m);
	bool eats = edible(m) && (id < TOY_SLOTS_FROM || id >= CLEANER_SLOTS_FROM);
	// そうじ役は マリンスノーを 食べて 水にもどす(low_to。消すと 水が へっていく)。もどした水は 体の外へ おしのける
	bool cleans = id >= CLEANER_SLOTS_FROM && m != BOUNDARY && style_of(m) == ST_SNOW;
	bool movable = b == BEH_LIQUID || (!soft_pal(pal) && (b == BEH_POWDER || b == BEH_HEAVY)) || (edible(m) && !eats);
	if (!movable && !eats && !cleans) {
		// 触手は固いものや粉の中には描かない。体なら押し戻してもらう
		if (!soft_pal(pal)) count_blocked(id, p);
		return;
	}
	// 同じセルに体のドットが2つ重なることがある(触手と体など)。先に取った方だけが中身を動かす。
	// 両方が動かすと、押しのけた水やエサが2倍に増えてしまう
	if (atomicCompSwap(src.cells[ci].x, cell.x, nc.x) != cell.x) return;
	src.cells[ci].y = nc.y;
	if (eats) {
		atomicAdd(probe.v[id * PROBE_FIELDS + 25u], 1u);
		return;
	}
	if (cleans) {
		atomicAdd(probe.v[id * PROBE_FIELDS + 25u], 1u);
		if (mp(m, F_LO).y < 0.0) return;
		cell = make_cell(uint(mp(m, F_LO).y), c_seed(cell), 0u, c_dir(cell), c_temp(cell));
	}
	// 運んだ物は「電気が流れた直後(しばらく流れない)」にする。
	// 動く体が電気の波を切ると、波の切れ端が渦を巻いて止まらなくなる(興奮性媒質のスパイラル波)ので、
	// 運んだ所から新しい波が始まらないようにする
	if (conductive(m)) cell = with_charge(cell, CHARGE_ACTIVE - 1u);
	// 近くに空きがなければ(深い水の中など)、上へたどって水面に置く。それも無理なら飛ばす
	if (!relocate(p, cell, id) && !push_up_src(p, cell)) {
		vec4 cv = crt.v[id * 3u];
		vec2 c = vec2(p) + 0.5;
		vec2 od = length(c - cv.xy) > 0.01 ? normalize(c - cv.xy) : vec2(0.0, -1.0);
		// 飛び出した直後の粒は少しの間なんでもすり抜けるので、ゆっくり出す(速いと壁を抜けてしまう)
		spawn_matter(c + od * 0.6, od * 8.0, cell);
	}
}

// 体のまわりを数える。並び(生き物ごとに PROBE_FIELDS 個):
//   0 体のドット数  1 体温の合計((温度+1000)×64)  2 電気の流れている物と接している面の数  3 外側に接している面の数
//   4-7 固体  8-11 粉  12-15 液体  (それぞれ 右 左 下 上 の面)
//   16 接している液体の密度の合計(x10)  17 熱い物の数  18,19 熱い物の位置の合計  20 冷たい物の数
//   21 上(重力と反対)に積もった粉の量  22 めり込んだドット数  23,24 めり込んだ位置の合計
//   25 食べたエサのセル数(BODY_WRITE で数える)
//   26 触れている酔わせる物(アルコール)の強さの合計(×10)
//   27 触れている水草の面の数(多いと水草に隠れている)
void pass_probe(uint i) {
	if (i >= uint(pc.body_count)) return;
	ivec2 p;
	uint pal, id;
	decode_pix(i, p, pal, id);
	if (!inb(p) || soft_pal(pal)) return;
	uint bm = uint(pc.body_mat);
	uvec2 cell = dst.cells[idx(p)];
	if (c_mat(cell) != bm || c_life(cell) != id + 1u) return;
	uint base = id * PROBE_FIELDS;
	atomicAdd(probe.v[base + 0u], 1u);
	if (c_charge(cell) >= CHARGE_ACTIVE) atomicAdd(probe.v[base + 2u], 2u);
	// 1/64 度きざみ(整数に切り捨てると、1フレームに1度未満の温まり方が毎回消えてしまう)
	atomicAdd(probe.v[base + 1u], uint((clamp(c_temp(cell), -999.0, 20000.0) + 1000.0) * 64.0));

	const ivec2 D[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
	ivec2 gv = gravity_vec();
	for (int k = 0; k < 4; k++) {
		ivec2 q = p + D[k];
		bool in_q = inb(q);
		uvec2 qc = in_q ? dst.cells[idx(q)] : uvec2(BOUNDARY, 0u);
		uint qm = c_mat(qc);
		if (qm == bm && c_life(qc) == id + 1u) continue;
		atomicAdd(probe.v[base + 3u], 1u);
		if (qm != BOUNDARY && qm != 0u && style_of(qm) == ST_PLANT) {
			// 水草は ぶつからない。中にいると隠れられる
			atomicAdd(probe.v[base + 27u], 1u);
		} else if (!is_open_cell(qm)) {
			// ただようつぶ(プランクトン・マリンスノー)は 水と同じに数える(ぶつからない・埋まらない)
			int b = drifter(qm) ? BEH_LIQUID : beh(qm);
			if (b == BEH_STATIC) atomicAdd(probe.v[base + 4u + uint(k)], 1u);
			else if (b == BEH_POWDER || b == BEH_HEAVY) atomicAdd(probe.v[base + 8u + uint(k)], 1u);
			else if (b == BEH_LIQUID) {
				atomicAdd(probe.v[base + 12u + uint(k)], 1u);
				atomicAdd(probe.v[base + 16u], uint(max(dens(qm), 0.0) * 10.0 + 0.5));
			}
		}
		if (in_q) {
			// 電気の流れている物に触れたら感電
			if (conductive(qm) && c_charge(qc) >= CHARGE_ACTIVE) atomicAdd(probe.v[base + 2u], 1u);
			float qt = c_temp(qc);
			int qs = qm == 0u ? -1 : style_of(qm);
			if (qt > 120.0 || qs == ST_FIRE || qs == ST_LAVA) {
				atomicAdd(probe.v[base + 17u], 1u);
				atomicAdd(probe.v[base + 18u], uint(q.x));
				atomicAdd(probe.v[base + 19u], uint(q.y));
			}
			if (qt < -5.0) atomicAdd(probe.v[base + 20u], 1u);
			float ix = intoxicant(qm);
			if (ix > 0.0) atomicAdd(probe.v[base + 26u], uint(ix * 10.0 + 0.5));
		}
		// 上に積もった粉の重さ
		if (D[k] == -gv && in_q) {
			uint load = 0u;
			for (int s = 0; s < 16; s++) {
				ivec2 r = q - gv * s;
				if (!inb(r)) break;
				uint rm = c_mat(dst.cells[idx(r)]);
				if (is_open_cell(rm) || rm == bm) break;
				int rb = drifter(rm) ? BEH_LIQUID : beh(rm);
				if (rb == BEH_POWDER || rb == BEH_HEAVY) load++;
				else if (rb != BEH_LIQUID) break;
			}
			if (load > 0u) atomicAdd(probe.v[base + 21u], load);
		}
	}
}

// ---------------- OCCUPANCY ----------------

void pass_occ(ivec2 b) {
	ivec2 osz = (pc.size + OCC_BLOCK - 1) / OCC_BLOCK;
	if (b.x >= osz.x || b.y >= osz.y) return;
	uint solid = 0u, hard = 0u, powder = 0u, liquid = 0u;
	float liq_t = 0.0;
	bool hot = false, elec = false, food = false, metal = false;
	for (int y = 0; y < OCC_BLOCK; y++) {
		for (int x = 0; x < OCC_BLOCK; x++) {
			ivec2 q = b * OCC_BLOCK + ivec2(x, y);
			if (!inb(q)) { hard++; continue; }
			uvec2 cell = dst.cells[idx(q)];
			uint m = c_mat(cell);
			if (c_temp(cell) > 150.0) hot = true;
			if (c_charge(cell) >= CHARGE_ACTIVE || (m != 0u && charger(m))) elec = true;
			if (m == 0u) continue;
			// サメなど(生き物番号 CREATURE_SLOTS から)の体は数えない。サメが自分の体を壁と思わないように
			if (m == uint(pc.body_mat) && c_life(cell) > CREATURE_SLOTS) continue;
			if (edible(m)) food = true;
			int bh = drifter(m) ? BEH_LIQUID : beh(m);
			if (indestructible(m)) hard++;
			else if (bh == BEH_STATIC) { solid++; if (conductive(m)) metal = true; }
			else if (bh == BEH_POWDER || bh == BEH_HEAVY) powder++;
			else if (bh == BEH_LIQUID) { liquid++; liq_t += c_temp(cell); }
		}
	}
	// 液体の平均温度(-20〜120℃ を 0〜255 に)。液体がなければ 0
	uint t8 = liquid > 0u ? uint(clamp((liq_t / float(liquid) + 20.0) / 140.0 * 255.0, 1.0, 255.0)) : 0u;
	occ.occ[b.y * osz.x + b.x] = solid | (hard << 5u) | (powder << 10u) | (liquid << 15u)
			| (hot ? (1u << 20u) : 0u) | (elec ? (1u << 21u) : 0u) | (food ? (1u << 22u) : 0u)
			| (metal ? (1u << 23u) : 0u) | (t8 << 24u);
}

// ---------------- WIND / SUCTION ----------------

#define CUR_CELL 8
// 流れの速さ(セル/秒)→ 1回の風の処理で動く確率。風の処理は 1秒に約 480回、1つのセルが動きうるのは その半分
#define CUR_TO_P (1.0 / 240.0)

// 位置 p の水流(なめらかに補間)
vec2 current_at(vec2 p) {
	ivec2 g = (pc.size + CUR_CELL - 1) / CUR_CELL;
	vec2 q = p / float(CUR_CELL) - 0.5;
	ivec2 i0 = ivec2(floor(q));
	vec2 f = q - vec2(i0);
	vec2 o = vec2(0.0);
	for (int j = 0; j < 2; j++) {
		for (int i = 0; i < 2; i++) {
			ivec2 c = clamp(i0 + ivec2(i, j), ivec2(0), g - 1);
			float w = (i == 1 ? f.x : 1.0 - f.x) * (j == 1 ? f.y : 1.0 - f.y);
			o += curf.v[c.y * g.x + c.x] * w;
		}
	}
	return o;
}

// 水の中で水流に運ばれやすさ(液体と入れかわって動く)。泡はよく流れ、粉(エサ・砂)はそこそこ、重い物は少し
float current_mobility(uint m) {
	if (m == 0u || m == BOUNDARY) return 0.0;
	int b = beh(m);
	if (b == BEH_GAS) return 1.0;
	if (b == BEH_POWDER) return 0.8;
	if (b == BEH_HEAVY) return 0.15;
	return 0.0;
}

// 風に流されやすさ
float wind_mobility(uint m) {
	if (m == 0u || m == BOUNDARY) return 0.0;
	int b = beh(m);
	if (b == BEH_GAS) return 1.0;
	if (b == BEH_LIQUID) return 0.45;
	// とても軽い粉(落ち葉など)は よく飛ぶ
	if (b == BEH_POWDER) return dens(m) < 0.5 ? 0.9 : 0.35;
	if (b == BEH_HEAVY) return 0.08;
	return 0.0;
}

bool wind_target_free(uint mover, uint target) {
	if (target == 0u) return true;
	if (target == BOUNDARY) return false;
	return beh(target) == BEH_GAS && beh(mover) != BEH_GAS;
}

void pass_wind(ivec2 bid) {
	ivec2 o = bid * 2 - pc.offset;
	vec2 bc = vec2(o) + 1.0;
	vec2 w = pc.wind;
	if (pc.fx_mode == FX_WIND) {
		float d = length(bc - pc.fx_pos);
		if (d < pc.fx_radius) w += pc.fx_dir * (1.0 - d / pc.fx_radius);
	} else if (pc.fx_mode == FX_SUCTION) {
		vec2 dv = pc.fx_pos - bc;
		float d = length(dv);
		if (d < pc.fx_radius && d > 1.0) w += dv / d * pc.fx_dir.x * sqrt(1.0 - d / pc.fx_radius);
	}
	// 水流:水の中の粒・泡を流す(液体と入れかわる)。水面の水は空気のほうへ押し出される
	vec2 wc = current_at(bc) * CUR_TO_P;
	w += wc;
	if (abs(w.x) < 0.01 && abs(w.y) < 0.01) return;

	ivec2 pos[4];
	bool ok[4];
	uvec2 c[4];
	bool mv[4];
	for (int k = 0; k < 4; k++) {
		pos[k] = o + ivec2(k & 1, k >> 1);
		ok[k] = inb(pos[k]);
		c[k] = ok[k] ? dst.cells[idx(pos[k])] : uvec2(BOUNDARY, 0u);
		mv[k] = false;
	}
	bool dirty = false;
	uint salt = uint(pc.offset.x * 2 + pc.offset.y) * 100u + 700u;
	// 横方向(0-1, 2-3)
	if (abs(w.x) >= 0.01) {
		for (int row = 0; row < 4; row += 2) {
			int fa = w.x > 0.0 ? row : row + 1;
			int ta = w.x > 0.0 ? row + 1 : row;
			uint fm = c_mat(c[fa]);
			uint tm = c_mat(c[ta]);
			float r = rnd(bid, salt + uint(row));
			if (wind_target_free(fm, tm) && r < min(abs(w.x), 1.0) * wind_mobility(fm)) {
				SWAP(fa, ta);
			} else if (tm != BOUNDARY && tm != 0u && beh(tm) == BEH_LIQUID && r < min(abs(wc.x), 1.0) * current_mobility(fm)) {
				SWAP(fa, ta);
			}
		}
	}
	// 縦方向(0-2, 1-3)
	if (abs(w.y) >= 0.01) {
		for (int col = 0; col < 2; col++) {
			int fa = w.y > 0.0 ? col : col + 2;
			int ta = w.y > 0.0 ? col + 2 : col;
			if (mv[fa] || mv[ta]) continue;
			uint fm = c_mat(c[fa]);
			uint tm = c_mat(c[ta]);
			float r = rnd(bid, salt + 10u + uint(col));
			if (wind_target_free(fm, tm) && r < min(abs(w.y), 1.0) * wind_mobility(fm)) {
				SWAP(fa, ta);
			} else if (tm != BOUNDARY && tm != 0u && beh(tm) == BEH_LIQUID && r < min(abs(wc.y), 1.0) * current_mobility(fm)) {
				SWAP(fa, ta);
			}
		}
	}
	if (!dirty) return;
	for (int k = 0; k < 4; k++) {
		// 動いた物は電気の波を運ばない。流れる水は電気より速く動くので、
		// 流れた先で休んでいる水に火をつけ直し、波が永久に回り続けてしまう
		if (mv[k] && c_charge(c[k]) >= CHARGE_ACTIVE) c[k] = with_charge(c[k], CHARGE_ACTIVE - 1u);
		if (ok[k]) dst.cells[idx(pos[k])] = c[k];
	}
}

// ---------------- PARTICLES ----------------

// 飛ぶ物質を格子に戻す。そこが埋まっていたら重力と逆向きに空きを探す
// 飛ぶ物質を格子に戻す。着地点から上へ空きを探す。
// 液体・粉・体の中に着地したら(水中で生まれた粒など)、その中を上へたどって表面に置く。
// 固い物にぶつかって置けないときだけ消える
// 着地した 飛ぶ物質を 格子の q に置く(空気か、気体の所。置けたら true)
bool put_matter(ivec2 q, uint m, uint seed, float t) {
	uint i = idx(q);
	uint x0 = dst.cells[i].x;
	uint qm = x0 & 0xFFu;
	if (!(qm == 0u || (beh(qm) == BEH_GAS && beh(m) != BEH_GAS))) return false;
	uvec2 nc = make_cell(m, seed, rand_life(m, rnd(q, 600u)), seed & 1u, t);
	// ほかの粒と同じ所に置いて片方が消えないよう、取り合いは atomic で
	if (atomicCompSwap(dst.cells[i].x, x0, nc.x) != x0) return false;
	dst.cells[i].y = nc.y;
	return true;
}

// p から q まで まっすぐ、通りぬけられない物(壁など)に さえぎられていないか(dst を読む。壁の向こうへ 置かないため)
bool clear_path_dst(ivec2 p, ivec2 q) {
	ivec2 d = q - p;
	int n = max(abs(d.x), abs(d.y));
	for (int s = 1; s < n; s++) {
		ivec2 r = p + ivec2(round(vec2(d) * float(s) / float(n)));
		if (stops_relocate(c_mat(dst.cells[idx(r)]))) return false;
	}
	return true;
}

void deposit_matter(ivec2 p0, vec4 d3) {
	uint m = uint(d3.x + 0.5);
	ivec2 gv = gravity_vec();
	uint seed = uint(d3.z + 0.5);
	bool up_ok = true;
	for (int k = 0; k < 280 && up_ok; k++) {
		ivec2 q = p0 - gv * k;
		if (!inb(q)) {
			if (k < 6) continue;
			break;
		}
		if (put_matter(q, m, seed, d3.y)) return;
		uint qm = c_mat(dst.cells[idx(q)]);
		// 最初の 6 セルは今までどおり何でも越えて探す。その先は液体・粉・体・水草の中だけ
		if (k >= 6 && stops_relocate(qm)) up_ok = false;
	}
	// 上に 置けなかった(水草や 屋根の下など):まわりの 近い空きを さがす。
	// ここで あきらめると その物は 消えてしまう(くらげが 体で おしのけた水が 少しずつ へっていく原因だった)
	if (!inb(p0)) return;
	for (int r = 1; r <= 12; r++) {
		for (int dy = -r; dy <= r; dy++) {
			for (int dx = -r; dx <= r; dx++) {
				if (max(abs(dx), abs(dy)) != r) continue;
				ivec2 q = p0 + ivec2(dx, dy);
				if (!inb(q)) continue;
				uint qm = c_mat(dst.cells[idx(q)]);
				if (!(qm == 0u || (beh(qm) == BEH_GAS && beh(m) != BEH_GAS))) continue;
				if (!clear_path_dst(p0, q)) continue;
				if (put_matter(q, m, seed, d3.y)) return;
			}
		}
	}
}

bool blocks_matter(uint m) {
	if (m == BOUNDARY) return true;
	if (m == 0u) return false;
	return beh(m) != BEH_GAS;
}

void pass_matter(uint base, vec2 pos, vec2 vel, vec4 b, float dt) {
	vec4 d3 = parts.v[base + 3u];
	// 飛び出した直後は周りの物質をすり抜ける(爆心の塊から抜け出すため)
	bool grace = parts.v[base + 2u].w - b.w < 0.06;
	if (dt > 0.0) {
		vel += vec2(gravity_vec()) * 300.0 * dt;
		vel *= max(1.0 - 0.25 * dt, 0.0);
		// 吸引:カーソルへ引き寄せ、渦を巻かせる(重力は打ち消す)
		if (pc.fx_mode == FX_SUCTION) {
			vec2 dv = pc.fx_pos - pos;
			float d = length(dv);
			float range = pc.fx_radius * 1.3;
			if (d < range) {
				float k = 1.0 - d / range;
				vec2 n = dv / max(d, 0.5);
				vel -= vec2(gravity_vec()) * 300.0 * dt;
				vel += (n * 900.0 * (0.3 + k) + vec2(-n.y, n.x) * 300.0 * k) * pc.fx_dir.x * dt;
				vel *= max(1.0 - 3.0 * dt, 0.0);
				b.w = max(b.w, 1.0);
			}
		}
		vec2 np = pos + vel * dt;
		// すり抜け防止に1セルずつたどる
		int n = clamp(int(ceil(length(np - pos))), 1, 32);
		bool landed = false;
		vec2 last = pos;
		for (int s = 1; s <= n; s++) {
			vec2 q = mix(pos, np, float(s) / float(n));
			ivec2 qi = ivec2(floor(q));
			if (!inb(qi)) {
				// 画面の外へ飛んだら壁で跳ね返す
				if (qi.x < 0 || qi.x >= pc.size.x) vel.x = -vel.x * 0.3;
				if (qi.y < 0 || qi.y >= pc.size.y) vel.y = -vel.y * 0.3;
				np = last;
				break;
			}
			uint qm = c_mat(dst.cells[idx(qi)]);
			// 飛び出した直後でも、壊れない壁(水そうの床など)は すり抜けない
			if ((!grace && blocks_matter(qm)) || (qm != 0u && indestructible(qm))) {
				landed = true;
				break;
			}
			last = q;
		}
		b.w -= dt;
		if (landed || b.w <= 0.0) {
			deposit_matter(ivec2(floor(last)), d3);
			b.w = 0.0;
			parts.v[base + 1u] = b;
			return;
		}
		pos = np;
	}
	parts.v[base] = vec4(pos, vel);
	parts.v[base + 1u] = b;
	ivec2 ip = ivec2(floor(pos));
	if (inb(ip)) imageStore(overlay, ip, vec4(b.rgb, 1.0));
}

bool blocks_particle(uint m, int kind) {
	if (m == 0u) return false;
	if (m == BOUNDARY) return true;
	int b = beh(m);
	if (b == BEH_STATIC || b == BEH_POWDER || b == BEH_HEAVY) return true;
	if (b == BEH_LIQUID) return kind != PK_MIST;
	return false;
}

void pass_particles(uint i) {
	if (i >= uint(pc.particle_count)) return;
	uint base = i * PSTRIDE;
	vec4 a = parts.v[base];
	vec4 b = parts.v[base + 1u];
	vec4 c = parts.v[base + 2u];
	if (b.w <= 0.0) return;
	int kind = int(c.z + 0.5);
	vec2 pos = a.xy;
	vec2 vel = a.zw;
	float dt = pc.dt;

	if (kind == PK_MATTER) {
		pass_matter(base, pos, vel, b, dt);
		return;
	}

	if (dt > 0.0) {
		vel += vec2(gravity_vec()) * 300.0 * c.x * dt;
		vel *= max(1.0 - c.y * dt, 0.0);
		if (kind == PK_EMBER || kind == PK_MOTE || kind == PK_MIST || kind == PK_BUBBLE) {
			// ゆらぎ
			ivec2 key = ivec2(int(i), pc.frame);
			vel += (vec2(rnd(key, 1u), rnd(key, 2u)) - 0.5) * 120.0 * dt;
		}
		vec2 np = pos + vel * dt;
		ivec2 cp = ivec2(floor(np));
		if (!inb(cp)) {
			b.w = 0.0;
		} else if (kind == PK_BUBBLE) {
			// 泡:水の中だけ進む。水の外(水面)や 固い物に当たると はじける
			uint bm2 = c_mat(dst.cells[idx(cp)]);
			if (bm2 == BOUNDARY || bm2 == 0u || beh(bm2) != BEH_LIQUID) {
				if (bm2 == 0u && rnd(ivec2(int(i), pc.frame), 3u) < 0.3)
					spawn(np, vec2(0.0, -6.0), b.rgb * 0.6, 0.3, 0.0, 2.0, PK_MOTE);
				b.w = 0.0;
			} else {
				pos = np;
			}
		} else if (kind != PK_MOTE && blocks_particle(c_mat(dst.cells[idx(cp)]), kind)) {
			if (kind == PK_SPARK || kind == PK_SHARD) {
				bool hx = blocks_particle(world_mat(ivec2(floor(vec2(np.x, pos.y)))), kind);
				bool hy = blocks_particle(world_mat(ivec2(floor(vec2(pos.x, np.y)))), kind);
				if (hx) vel.x = -vel.x * 0.45;
				if (hy) vel.y = -vel.y * 0.45;
				if (!hx && !hy) vel = -vel * 0.45;
				b.w -= 0.15;
			} else {
				b.w = 0.0;
			}
		} else {
			pos = np;
		}
		b.w -= dt;
	}

	parts.v[base] = vec4(pos, vel);
	parts.v[base + 1u] = b;
	if (b.w <= 0.0) return;

	// 残像バッファへ描き込む(明るい方を残す)
	ivec2 ip = ivec2(floor(pos));
	if (!inb(ip)) return;
	float k = clamp(b.w / max(c.w, 0.001), 0.0, 1.0);
	float fade = kind == PK_MIST ? k * k : sqrt(k);
	vec3 col = b.rgb * fade;
	vec4 t = imageLoad(trail, ip);
	imageStore(trail, ip, vec4(max(t.rgb, col), 1.0));
}

// ---------------- 発光とライト ----------------

float lava_noise(ivec2 p, float sv) {
	return 0.5 + 0.5 * sin(pc.time * 1.1 + sv * 12.0 + float(p.x) * 0.17 + float(p.y) * 0.11);
}

vec3 heat_color(float t) {
	float x = clamp((t - 450.0) / 1200.0, 0.0, 1.0);
	vec3 c = mix(vec3(0.55, 0.04, 0.0), vec3(1.0, 0.42, 0.05), smoothstep(0.0, 0.5, x));
	return mix(c, vec3(1.0, 0.88, 0.6), smoothstep(0.5, 1.0, x));
}

vec3 fire_color(float f) {
	return f > 0.5 ? mix(vec3(1.0, 0.42, 0.05), vec3(1.0, 0.92, 0.65), (f - 0.5) * 2.0)
			: mix(vec3(0.45, 0.04, 0.02), vec3(1.0, 0.42, 0.05), f * 2.0);
}

// ---------------- 生き物の色(個体差) ----------------

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

// 体のドットの色(rgb + 発光の強さ)。ふつうの色(パレット 0..15)は、その子の色相・あざやかさに変える。
// 色の情報は crt.v[id*3+1].w = あざやかさ×100 の整数部 + 色相のずれ(0..1)。目(5)とハイライト(4)はそのまま
vec4 sprite_color(uvec2 cell) {
	uint pal = c_seed(cell);
	vec4 col = mats.v[PAL_BASE + pal];
	uint life = c_life(cell);
	uint k = pal & 15u;
	// 目・つや・角・天使の羽は、その子の色に染めない
	if (pal < 16u && life > 0u && life <= CREATURE_SLOTS && k != 4u && k != 5u && (k < 10u || k > 13u)) {
		float w = crt.v[(life - 1u) * 3u + 1u].w;
		if (w > 0.0) {
			vec3 h = rgb2hsv(col.rgb);
			h.x = fract(h.x + fract(w));
			h.y = clamp(h.y * floor(w) / 100.0, 0.0, 1.0);
			col.rgb = hsv2rgb(h);
		}
	}
	return col;
}

// セル自身が放つ光(HDR)。描画とライトマップの両方で使う
vec3 cell_emission(uvec2 cell, uint m, ivec2 p) {
	vec3 e = vec3(0.0);
	int st = style_of(m);
	vec3 E = mp(m, F_EMIT).rgb;
	float sv = float(c_seed(cell)) / 255.0;
	vec4 L = mp(m, F_LIFE);
	float lr = L.y > 0.0 ? clamp(float(c_life(cell)) / L.y, 0.0, 1.0) : 1.0;
	if (st == ST_SPRITE) {
		vec4 pal = sprite_color(cell);
		e = pal.rgb * pal.a;
		// くらげの 光の個性:crt.v[id*3+2].z = 光の強さ(1 = いつも どおり。点滅の リズムは CPU が きめる)、
		// .w = 光の色(色相 0..1)。芯(7)・触手(8)・触手の先(9)は その子の 光の色で 光る
		uint pi = c_seed(cell);
		uint lf = c_life(cell);
		if (pi < 16u && lf > 0u && lf <= CREATURE_SLOTS) {
			vec4 g = crt.v[(lf - 1u) * 3u + 2u];
			uint k = pi & 15u;
			if (g.z > 0.0) {
				if (k >= 7u && k <= 9u) e = mix(e, hsv2rgb(vec3(g.w, 0.8, 1.0)) * pal.a * 1.9, 0.85);
				e *= g.z;
			}
		}
	} else if (st == ST_FIRE) {
		vec3 fc = fire_color(lr);
		// 色A が青い炎(アルコールの炎)は、オレンジを青に入れかえる
		if (mp(m, F_COL_A).b > mp(m, F_COL_A).r) fc = fc.bgr * vec3(0.55, 0.85, 1.25);
		e = fc * (0.8 + 0.4 * rnd(p, 200u)) + E * lr;
	} else if (st == ST_LAVA) {
		e = E * (0.4 + 0.6 * lava_noise(p, sv));
	} else if (st == ST_CRYSTAL) {
		vec3 base = mix(mp(m, F_COL_A).rgb, mp(m, F_COL_B).rgb, sv);
		float pulse = 0.5 + 0.5 * sin(pc.time * 1.4 + float(p.x - p.y) * 0.12);
		e = base * E * mix(0.25, 0.6, pulse);
	} else if (st == ST_SPARK) {
		e = E * (0.6 + 0.6 * rnd(p, 201u));
	} else {
		e = E;
	}
	float T = c_temp(cell);
	if (st != ST_FIRE && st != ST_LAVA && beh(m) != BEH_GAS && T > 450.0) {
		e += heat_color(T) * clamp((T - 450.0) / 700.0, 0.0, 1.0) * 1.3;
	}
	uint ch = c_charge(cell);
	if (conductive(m) && ch >= CHARGE_ACTIVE) {
		e += vec3(0.5, 1.2, 2.4) * (float(ch - CHARGE_ACTIVE + 1u) / float(CHARGE_MAX - CHARGE_ACTIVE + 1u));
	} else if (conductive(m) && ch > 0u) {
		e += vec3(0.05, 0.15, 0.3) * (float(ch) / float(CHARGE_ACTIVE));
	}
	return e;
}

void pass_light_seed(ivec2 lp) {
	if (lp.x >= pc.light_size.x || lp.y >= pc.light_size.y) return;
	vec3 sum = vec3(0.0);
	for (int dy = 0; dy < 4; dy++) {
		for (int dx = 0; dx < 4; dx++) {
			ivec2 p = lp * 4 + ivec2(dx, dy);
			if (!inb(p)) continue;
			uvec2 cell = dst.cells[idx(p)];
			uint m = c_mat(cell);
			if (m != 0u) sum += cell_emission(cell, m, p);
			sum += imageLoad(trail, p).rgb * 0.5;
		}
	}
	imageStore(light_a, lp, vec4(sum / 16.0, 1.0));
}

void pass_blur(ivec2 lp, bool horizontal) {
	if (lp.x >= pc.light_size.x || lp.y >= pc.light_size.y) return;
	ivec2 d = horizontal ? ivec2(1, 0) : ivec2(0, 1);
	vec3 acc = vec3(0.0);
	float wsum = 0.0;
	for (int k = -8; k <= 8; k++) {
		ivec2 q = clamp(lp + d * k, ivec2(0), pc.light_size - 1);
		float w = exp(-float(k * k) / 18.0);
		acc += (horizontal ? imageLoad(light_a, q) : imageLoad(light_b, q)).rgb * w;
		wsum += w;
	}
	if (horizontal) imageStore(light_b, lp, vec4(acc / wsum, 1.0));
	else imageStore(light_a, lp, vec4(acc / wsum, 1.0));
}

vec3 sample_light(vec2 cellpos) {
	vec2 f = cellpos / 4.0 - 0.5;
	ivec2 i0 = ivec2(floor(f));
	vec2 t = fract(f);
	ivec2 mx = pc.light_size - 1;
	vec3 a = imageLoad(light_a, clamp(i0, ivec2(0), mx)).rgb;
	vec3 b = imageLoad(light_a, clamp(i0 + ivec2(1, 0), ivec2(0), mx)).rgb;
	vec3 c = imageLoad(light_a, clamp(i0 + ivec2(0, 1), ivec2(0), mx)).rgb;
	vec3 d = imageLoad(light_a, clamp(i0 + ivec2(1, 1), ivec2(0), mx)).rgb;
	return mix(mix(a, b, t.x), mix(c, d, t.x), t.y);
}

// ---------------- RENDER ----------------

uint mat_at(ivec2 q) { return inb(q) ? c_mat(dst.cells[idx(q)]) : BOUNDARY; }

bool is_open(uint m) { return m == 0u || (m != BOUNDARY && beh(m) == BEH_GAS); }

// 気体の見た目上の濃さ(寿命が尽きるほど薄くなる)
float gas_alpha(uvec2 cell, uint m) {
	vec4 L = mp(m, F_LIFE);
	float lr = L.y > 0.0 ? clamp(float(c_life(cell)) / L.y, 0.0, 1.0) : 1.0;
	float sv = float(c_seed(cell)) / 255.0;
	return mp(m, F_COL_A).a * (L.y > 0.0 ? smoothstep(0.0, 0.6, lr) : 1.0) * (0.75 + 0.25 * sv);
}

// 周囲 3x3 の気体をぼかして、煙や蒸気を粒ではなく「もや」として描く
vec4 gas_haze(ivec2 p) {
	vec3 acc = vec3(0.0);
	float a = 0.0;
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			ivec2 q = p + ivec2(dx, dy);
			if (!inb(q)) continue;
			uvec2 qc = dst.cells[idx(q)];
			uint qm = c_mat(qc);
			if (qm == 0u || style_of(qm) != ST_GAS) continue;
			float w = (dx == 0 && dy == 0) ? 0.36 : ((dx == 0 || dy == 0) ? 0.11 : 0.05);
			float qa = gas_alpha(qc, qm) * w;
			acc += mix(mp(qm, F_COL_A).rgb, mp(qm, F_COL_B).rgb, float(c_seed(qc)) / 255.0) * qa;
			a += qa;
		}
	}
	return a > 0.0 ? vec4(acc / a, a) : vec4(0.0);
}

// 日ざしのすじ:日の当たる空気・水を うっすら明るくする(日かげは暗いまま)
vec3 sun_glow(ivec2 p, bool in_liquid) {
	if (sunb.power <= 0.0) return vec3(0.0);
	uint sc = sunb.col[p.x];
	int ytop = int(sc & 1023u);
	int ystop = int((sc >> 10u) & 1023u);
	int yglass = int(sc >> 20u);
	if (p.y >= ystop) return vec3(0.0);
	float s = clamp(sunb.power / 0.1, 0.0, 1.5);
	float shimmer = 0.85 + 0.15 * sin(pc.time * 1.3 + float(p.x) * 0.07);
	bool under_glass = yglass != int(SUN_NONE) && yglass < p.y;
	if (in_liquid) {
		if (p.y < ytop) return vec3(0.0);
		return vec3(1.0, 0.85, 0.5) * 0.16 * s * shimmer * exp(-float(p.y - ytop) / (SUN_DEPTH * 3.0));
	}
	if (p.y >= ytop) return vec3(0.0);
	return vec3(1.0, 0.78, 0.45) * (under_glass ? 0.08 : 0.05) * s * shimmer;
}

// 列ごとに上から光をたどる(1列 1スレッド)
void pass_sun(int x) {
	if (x < 0 || x >= pc.size.x) return;
	uint ytop = SUN_NONE;
	uint yglass = SUN_NONE;
	uint ystop = uint(pc.size.y);
	for (int y = 0; y < pc.size.y; y++) {
		uint m = c_mat(src.cells[idx(ivec2(x, y))]);
		if (m == 0u || m == uint(pc.body_mat)) continue;
		int b = beh(m);
		if (b == BEH_GAS) continue;
		if (style_of(m) == ST_GLASS) {
			if (yglass == SUN_NONE) yglass = uint(y);
			continue;
		}
		if (b == BEH_LIQUID) {
			if (ytop == SUN_NONE) ytop = uint(y);
			continue;
		}
		ystop = uint(y);
		break;
	}
	if (ytop == SUN_NONE) ytop = ystop;
	sunb.col[x] = min(ytop, 1022u) | (min(ystop, 1022u) << 10u) | (yglass << 20u);
}

// ---- 深さの光(牧場の 水そう) ----
// 水面からの 深さ 0..1(水の上・水そうの外は -1)。列に 水面が 見つかれば その行、なければ 水そうの 水面
float tank_depth(ivec2 p) {
	if (sunb.deep <= 0.0) return -1.0;
	float x = float(p.x);
	if (x < sunb.tl || x >= sunb.tr) return -1.0;
	float surf = sunb.surf;
	uint sc = sunb.col[p.x];
	int ytop = int(sc & 1023u);
	int ystop = int((sc >> 10u) & 1023u);
	if (ytop < ystop) surf = float(ytop);
	if (float(p.y) < surf || p.y > int(sunb.bottom) + 1) return -1.0;
	return clamp((float(p.y) - surf) / max(sunb.bottom - sunb.surf, 8.0), 0.0, 1.0);
}

// 水面で 曲がった 日の光が 底に 落とす 網目(セルごとに 決まるので ドットの 模様になる)
float caustic_net(ivec2 p) {
	vec2 q = vec2(p) * 0.12;
	float t = pc.time * 0.5;
	float a = sin(q.x + sin(q.y * 0.7 + t) * 1.7 + t * 0.9);
	float b = sin(q.y * 0.9 - t * 0.7 + sin(q.x * 0.8 - t * 0.6) * 1.7);
	return pow(1.0 - abs(a + b) * 0.5, 4.0);
}

// 水の中に 差しこむ 光の すじ(少し ななめ。ゆっくり ゆれる)
float light_shaft(ivec2 p) {
	float x = float(p.x) + float(p.y) * 0.3;
	float s = sin(x * 0.043 + pc.time * 0.11) * sin(x * 0.019 - pc.time * 0.06 + 1.3);
	return smoothstep(0.45, 1.0, s);
}

void pass_render(ivec2 p) {
	uvec2 cell = dst.cells[idx(p)];
	uint m = c_mat(cell);
	float T = c_temp(cell);
	vec3 light = sample_light(vec2(p) + 0.5) * LIGHT_GAIN;

	// 背景:暗い縦グラデーション+周辺減光+ごく弱いディザ
	vec2 uv = (vec2(p) + 0.5) / vec2(pc.size);
	vec3 bg = mix(vec3(0.030, 0.036, 0.070), vec3(0.010, 0.010, 0.022), uv.y);
	float vig = 1.0 - smoothstep(0.35, 0.95, length((uv - 0.5) * vec2(1.3, 1.0)));
	bg *= mix(0.55, 1.0, vig);
	bg += (hash_static(p, 1u) - 0.5) * 0.006;
	// 空気中に漂う光(暗闇の中で光源のまわりがぼんやり明るい)
	vec3 bg_lit = bg + light * 0.12;
	// 朝・昼・夕方・夜:全体の明るさと色(光る物は そのまま。夜は 光る物が 目立つ)
	float night = clamp(sunb.night, 0.0, 1.0);
	float dusk = clamp(sunb.dusk, 0.0, 1.0);
	vec3 amb = mix(vec3(1.0), vec3(0.34, 0.40, 0.66), night) * mix(vec3(1.0), vec3(1.12, 0.88, 0.74), dusk);

	vec3 col;

	if (m == 0u) {
		col = bg_lit;
		// 熱い空気はうっすら赤く
		if (T > 45.0) col += vec3(0.9, 0.32, 0.06) * clamp((T - 45.0) / 1400.0, 0.0, 0.3);
		col += sun_glow(p, false);
		vec4 hz = gas_haze(p);
		col = mix(col, hz.rgb * (0.85 + light * 0.7), min(hz.a, 0.9));
		// 空:昼は うっすら青く、朝焼け・夕焼けは 上が むらさき・下が だいだい、夜は 星が またたく
		float up = 1.0 - uv.y;
		col *= amb;
		col += vec3(0.030, 0.055, 0.105) * up * (1.0 - night) * (1.0 - hz.a);
		col += mix(vec3(0.16, 0.05, 0.15), vec3(0.30, 0.12, 0.03), uv.y) * dusk * 0.55 * (1.0 - hz.a);
		col += light * 0.07 * night;
		if (night > 0.01) {
			float st = hash_static(p, 77u);
			if (st > 0.9972) {
				float tw = 0.55 + 0.45 * sin(pc.time * (1.5 + st * 3.0) + st * 900.0);
				col += vec3(0.75, 0.82, 1.1) * night * tw * up * up * (1.0 - hz.a);
			}
		}
	} else {
		atomicAdd(stats.counts[m], 1u);

		ivec2 gv = gravity_vec();
		uint up = mat_at(p - gv);
		uint dn = mat_at(p + gv);
		bool up_open = is_open(up);
		bool dn_open = is_open(dn);

		vec4 A = mp(m, F_COL_A);
		vec4 Bc = mp(m, F_COL_B);
		int style = style_of(m);
		float sv = float(c_seed(cell)) / 255.0;
		vec3 base = mix(A.rgb, Bc.rgb, sv);
		vec3 emit = cell_emission(cell, m, p);
		// 拡散光:環境光+周囲からの光(光源の色が物質に映る)
		vec3 diffuse = vec3(0.95) + light * 1.4;

		if (style == ST_BEVEL || style == ST_METAL) {
			if (up_open) base *= 1.22;
			else if (dn_open) base *= 0.78;
			col = base * diffuse;
			if (style == ST_METAL) {
				// 光沢:流れる帯+周囲の光の照り返し
				float band = sin(float(p.x + p.y) * 0.09 - pc.time * 0.7);
				col += smoothstep(0.86, 1.0, band) * 0.28;
				col += light * (0.35 + 0.5 * smoothstep(0.3, 1.0, band)) * (up_open ? 1.6 : 1.0);
				if (hash_static(p, 7u) > 0.985) col += 0.12;
			}
		} else if (style == ST_LIQUID) {
			// 深さ:上方向に同じ液体が何セル続くかで暗く・濃くする(ただようつぶ = プランクトン・マリンスノーは 水として数える。
			// 数えないと つぶの下に 明るい縦の筋ができる)
			int depth = 0;
			for (int k = 1; k <= 10; k++) {
				uint q = mat_at(p - gv * k);
				if (q == BOUNDARY || (beh(q) != BEH_LIQUID && !drifter(q))) break;
				depth++;
			}
			float dk = float(depth) / 10.0;
			float w = sin(pc.time * 2.3 + float(p.x) * 0.45 + float(p.y) * 0.3 + sv * 6.283);
			base *= (1.0 + 0.07 * w) * mix(1.1, 0.55, dk);
			col = mix(bg_lit, base * diffuse, mix(0.82, 0.97, dk));
			// 揺らめく照り返し(コースティクス風)
			float caustic = pow(max(sin(float(p.x) * 0.31 + pc.time * 1.9 + sin(float(p.y) * 0.23 + pc.time)), 0.0), 6.0);
			col += light * caustic * 0.5 * (1.0 - dk);
			if (up_open) col = mix(col, vec3(0.85, 0.95, 1.0), 0.3) + light * 0.6;
			if (hash_static(p + ivec2(int(pc.time * 7.0), 0), 3u) > 0.996) col += 0.35;
			// ぬるい水は少し緑〜橙がかる
			if (T > 28.0) col = mix(col, col * vec3(1.25, 1.0, 0.65) + vec3(0.05, 0.025, 0.0), clamp((T - 28.0) / 55.0, 0.0, 0.65));
			col += sun_glow(p, true);
		} else if (style == ST_SPRITE) {
			// 生き物はドット絵の色そのまま。周りの光で照らす
			col = sprite_color(cell).rgb * diffuse;
		} else if (style == ST_FIRE || style == ST_SPARK) {
			col = vec3(0.0);
		} else if (style == ST_LAVA) {
			float n = lava_noise(p, sv);
			col = mix(A.rgb, Bc.rgb, n * n);
			if (up_open) col *= 0.75;    // 表面は冷えて少し暗い
		} else if (style == ST_GAS) {
			vec4 hz = gas_haze(p);
			col = mix(bg_lit, hz.rgb * (0.85 + light * 0.7), min(hz.a, 0.9));
		} else if (style == ST_ROCK || style == ST_AIRSTONE) {
			// 岩盤:ざらざらの層の模様、上の面は明るく下は暗い。エアストーン:小さな穴がたくさん
			float strata = 0.9 + 0.1 * sin(float(p.y) * 0.9 + hash_static(ivec2(p.x / 6, 0), 31u) * 6.0);
			base *= strata;
			if (style == ST_AIRSTONE && hash_static(p, 33u) > 0.72) base *= 0.55;
			if (up_open) base *= 1.18;
			else if (dn_open) base *= 0.75;
			col = base * diffuse;
		} else if (style == ST_PLANT) {
			// 水草:株ごとの色(種の欄)、ゆらめく明るさ、ふちは明るく、葉は少し明るい
			uint life_p = c_life(cell);
			float sway = sin(pc.time * 1.6 + float(p.y) * 0.22 + float(c_seed(cell)) * 0.1);
			base *= 0.82 + 0.16 * sway;
			if (life_p >= 200u) base *= 1.18;
			uint lm = mat_at(p + ivec2(-1, 0));
			uint rm = mat_at(p + ivec2(1, 0));
			if (lm == BOUNDARY || style_of(lm) != ST_PLANT || rm == BOUNDARY || style_of(rm) != ST_PLANT) base *= 1.12;
			col = base * diffuse;
		} else if (style == ST_MESH) {
			// ふるい:針金と すきまの 市松もよう。すきまには あずかっている液体・気体の色(空なら まわりの液体の色)が見える
			bool wire = ((p.x + p.y) & 1) == 0;
			vec3 wc = base * diffuse;
			if (up_open) wc *= 1.18;
			else if (dn_open) wc *= 0.8;
			uint hm = c_life(cell);
			vec3 hole = bg_lit;
			if (hm != 0u && hm < 64u) {
				hole = mix(bg_lit, mp(hm, F_COL_A).rgb * diffuse, beh(hm) == BEH_GAS ? 0.5 : 0.9);
			} else if (up != BOUNDARY && beh(up) == BEH_LIQUID) {
				hole = mix(bg_lit, mp(up, F_COL_A).rgb * diffuse * 0.8, 0.7);
			} else if (dn != BOUNDARY && beh(dn) == BEH_LIQUID) {
				hole = mix(bg_lit, mp(dn, F_COL_A).rgb * diffuse * 0.8, 0.7);
			}
			col = wire ? wc : mix(hole, wc, 0.25);
		} else if (style == ST_GLASS) {
			if (up_open) base *= 1.18;
			col = mix(bg_lit, base * diffuse, A.a);
			col += light * 0.3;
			if (hash_static(p, 5u) > 0.97) col += 0.18;
		} else if (style == ST_CRYSTAL) {
			// 結晶:3x3 の面ごとに明るさを変え、ときどききらめく
			// 面(4x4)ごとに色相と明るさを少し変え、縁を明るく、ときどききらめかせる
			ivec2 fp = (p + ivec2(p.y / 3, 0)) / 4;
			float facet = hash_static(fp, 9u);
			vec3 fcol = mix(A.rgb, Bc.rgb, hash_static(fp, 10u));
			col = fcol * mix(0.35, 0.75, facet) * (0.7 + light * 0.5);
			if (up_open || dn_open) col = mix(col, fcol * 1.6, 0.5);
			if (rnd(p, 210u) > 0.9993) col += vec3(1.8);
			emit *= mix(0.7, 1.2, facet);
		} else {
			col = base * diffuse;
		}
		// 傷:たまるほど、ひびが入ったようにまだらに暗くなる
		if (c_life(cell) > 0u && damageable(m)) {
			float dm = float(c_life(cell)) / 255.0;
			float crack = hash_static(p, 12u);
			col *= 1.0 - dm * mix(0.1, 0.8, crack * crack);
		}
		// 朝・昼・夕方・夜の明るさ(生き物は 少し 明るめに残す)。夜は まわりの光の照り返しを 少し足す
		vec3 a2 = style == ST_SPRITE ? mix(amb, vec3(1.0), 0.45) : amb;
		float lk = 0.35;
		// 深さの光:深いほど 暗く 青く(夜は もっと 暗く、くらげの 光が 水そうを 照らす)。
		// 昼は 水面の ゆらめきが 底・岩・水草・生き物の 上の面に 網目の光を 落とし、水の中には 光の すじ
		float dd = tank_depth(p);
		if (dd >= 0.0) {
			float k = clamp(sunb.deep, 0.0, 1.0);
			float dk2 = dd * k * (style == ST_SPRITE ? 0.5 : 1.0);
			a2 *= mix(vec3(1.0), mix(vec3(0.6, 0.75, 0.95), vec3(0.22, 0.30, 0.5), night), dk2);
			float day = (1.0 - night) * k;
			// 水の にごり:よごれると 灰みどりに くもり(深いほど こく、つぶつぶ)、植物プランクトンが ふえすぎると みどりに
			if (style == ST_LIQUID && (sunb.murk > 0.0 || sunb.bloom > 0.0)) {
				float speck = 0.75 + 0.5 * hash_static(p, 911u);
				col = mix(col, vec3(0.40, 0.42, 0.30), clamp(sunb.murk * 0.75 * (0.45 + 0.55 * dd) * speck, 0.0, 0.65));
				col = mix(col, vec3(0.22, 0.52, 0.32), clamp(sunb.bloom * 0.35 * speck, 0.0, 0.4));
			}
			if (day > 0.01) {
				if (style == ST_LIQUID) {
					col *= 1.0 - 0.25 * dd * k;
					col += vec3(0.55, 0.75, 0.95) * light_shaft(p) * 0.09 * day * (1.0 - dd * 0.7);
				} else {
					// 上 5 セルの どこかが 水なら、光が とどく 面(近いほど 強く)
					float reach = 0.0;
					for (int k2 = 1; k2 <= 5; k2++) {
						uint q = mat_at(p - gv * k2);
						if (q == BOUNDARY) break;
						if (beh(q) == BEH_LIQUID) { reach = 1.0 - float(k2 - 1) / 5.0; break; }
						if (q != m) break;
					}
					if (reach > 0.0) col *= 1.0 + caustic_net(p) * 1.3 * reach * day * mix(1.0, 0.7, dd);
				}
			}
			lk = mix(0.35, 0.6, k);
		}
		col = col * a2 + light * lk * night + emit;
	}

	// えらんだ物質を 点滅させる(まわり 1 セルも 少し光らせて、小さな つぶでも 見つけやすく)
	int hlm = int(sunb.hl + 0.5);
	if (hlm > 0) {
		float pulse = 0.5 + 0.5 * sin(pc.time * 9.0);
		vec3 hc = vec3(2.2, 1.7, 0.35);
		if (int(m) == hlm) {
			col = mix(col, hc, 0.45 + 0.5 * pulse);
		} else {
			bool near = false;
			for (int dy = -1; dy <= 1 && !near; dy++) {
				for (int dx = -1; dx <= 1; dx++) {
					if ((dx != 0 || dy != 0) && int(mat_at(p + ivec2(dx, dy))) == hlm) { near = true; break; }
				}
			}
			if (near) col = mix(col, hc, 0.4 * pulse);
		}
	}

	// 自由粒子の残像を足し、次のフレームに向けて減衰させる
	vec3 tr = imageLoad(trail, p).rgb;
	col += tr;
	imageStore(trail, p, vec4(tr * 0.82, 1.0));

	// 飛んでいる物質を重ねて、次のフレームのために消す
	vec4 ov = imageLoad(overlay, p);
	if (ov.a > 0.0) {
		col = mix(col, ov.rgb * (0.95 + light * 1.4), ov.a);
		imageStore(overlay, p, vec4(0.0));
	}

	imageStore(out_img, p, vec4(col, 1.0));
}

// ---------------- SUPPORT ----------------
// 固体の支え:壊れない壁(と、それにつながった固体)から何セルたどれるか。
// 1フレームに何回も回して少しずつひろげる。壁につながったことのない固体は SUP_NONE のまま(浮いていても崩れない)。
// 壁とのつながりが切れると、切れた側の数は回すたびに増えていき、SUP_LIMIT を超えた所から崩れ落ちる。
// 最後の回(offset.x == 1)だけ崩す。崩れた所はかけら(粉)になって落ちる

void pass_support(ivec2 p) {
	uint i = idx(p);
	uvec2 cell = dst.cells[i];
	uint m = c_mat(cell);
	if (!damageable(m)) {
		sup.s[i] = SUP_NONE;
		return;
	}
	uint best = SUP_NONE;
	bool anchored = false;
	for (int dy = -1; dy <= 1 && !anchored; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			if (dx == 0 && dy == 0) continue;
			ivec2 q = p + ivec2(dx, dy);
			if (!inb(q)) continue;
			uint qm = c_mat(dst.cells[idx(q)]);
			if (qm != 0u && indestructible(qm)) { anchored = true; break; }
			if (damageable(qm)) best = min(best, sup.s[idx(q)]);
		}
	}
	uint v = anchored ? 0u : (best == SUP_NONE ? SUP_NONE : min(best + 1u, SUP_NONE - 1u));
	sup.s[i] = v;
	if (pc.offset.x == 1 && v != SUP_NONE && v > SUP_LIMIT && rnd(p, 960u) < 0.12) {
		dst.cells[i] = break_cell(cell, p);
		sup.s[i] = SUP_NONE;
	}
}

// ---------------- entry ----------------

void main() {
	ivec2 g = ivec2(gl_GlobalInvocationID.xy);
	if (pc.pass_id == PASS_MOVE || pc.pass_id == PASS_FLOW) {
		pass_move(g, pc.pass_id == PASS_FLOW);
		return;
	}
	if (pc.pass_id == PASS_BODY_WRITE || pc.pass_id == PASS_PROBE || pc.pass_id == PASS_BODY_MARK) {
		uint brow = uint((pc.body_count + 63) / 64) * 8u;
		uint bi = gl_GlobalInvocationID.y * brow + gl_GlobalInvocationID.x;
		if (pc.pass_id == PASS_PROBE) pass_probe(bi);
		else pass_body_write(bi, pc.pass_id == PASS_BODY_MARK);
		return;
	}
	if (pc.pass_id == PASS_PARTICLES) {
		// グループ数は CPU 側で ceil(particle_count / 64) x 1(D3D12 では gl_NumWorkGroups が使えない)
		uint row = uint((pc.particle_count + 63) / 64) * 8u;
		pass_particles(gl_GlobalInvocationID.y * row + gl_GlobalInvocationID.x);
		return;
	}
	if (pc.pass_id == PASS_SUN) { if (g.y == 0) pass_sun(g.x); return; }
	if (pc.pass_id == PASS_WIND) { pass_wind(g); return; }
	if (pc.pass_id == PASS_OCC) { pass_occ(g); return; }
	if (pc.pass_id == PASS_LIGHT_SEED) { pass_light_seed(g); return; }
	if (pc.pass_id == PASS_BLUR_H) { pass_blur(g, true); return; }
	if (pc.pass_id == PASS_BLUR_V) { pass_blur(g, false); return; }
	if (!inb(g)) return;
	if (pc.pass_id == PASS_BRUSH) pass_brush(g);
	else if (pc.pass_id == PASS_EXPLODE) pass_explode(g);
	else if (pc.pass_id == PASS_SUCK) pass_suck(g);
	else if (pc.pass_id == PASS_PUSH) pass_push(g);
	else if (pc.pass_id == PASS_BODY_CLEAR) pass_body_clear(g);
	else if (pc.pass_id == PASS_REACT) pass_react(g);
	else if (pc.pass_id == PASS_ELEC) pass_elec(g);
	else if (pc.pass_id == PASS_SUPPORT) pass_support(g);
	else pass_render(g);
}
