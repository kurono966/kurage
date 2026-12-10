class_name PathField
extends RefCounted
## 出口までの「かかる手間」の地図(ダイクストラ法)。くらげはこの値が小さくなる方へ進む。
## くらげの体は 3×3 ブロックほどあるので、周り 3×3 を見て通れるかとコストを決める。
## GDScript で 8000 ブロックほど回すので、ワーカースレッドで計算する(compute は静的で、渡したデータしか触らない)。

const INF := 1 << 28
## 周り 3×3 にこの数以上の「壊れない壁」セルを含むブロックがあれば通れない
const HARD_LIMIT := 6


static func compute(occ: PackedInt32Array, size: Vector2i, goals: Array[Vector2i]) -> PackedInt32Array:
	var n := size.x * size.y
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(INF)
	if occ.size() < n:
		return dist

	# 各ブロックに入るときのコスト(-1 は通れない)
	var cost := PackedInt32Array()
	cost.resize(n)
	for y in size.y:
		for x in size.x:
			var c := 2
			var blocked := false
			for dy in range(-1, 2):
				var yy := y + dy
				if yy < 0 or yy >= size.y:
					blocked = true
					break
				for dx in range(-1, 2):
					var xx := x + dx
					if xx < 0 or xx >= size.x:
						blocked = true
						break
					var v := occ[yy * size.x + xx]
					if (v >> 5) & 31 >= HARD_LIMIT:
						blocked = true
						break
					c += (v & 31)               # 置かれた固体:体当たりで壊す手間
					c += ((v >> 10) & 31) / 4   # 粉:かき分ける手間
					if (v >> 20) & 3 != 0:
						c += 8                  # 熱い・電気:なるべく避けたい
				if blocked:
					break
			cost[y * size.x + x] = -1 if blocked else c

	# 二分ヒープ(キー = コスト << 16 | ブロック番号)
	var heap := PackedInt64Array()
	for g in goals:
		if g.x < 0 or g.y < 0 or g.x >= size.x or g.y >= size.y:
			continue
		var gi := g.y * size.x + g.x
		dist[gi] = 0
		_push(heap, gi)
	const NB: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while heap.size() > 0:
		var top := _pop(heap)
		var d := int(top >> 16)
		var i := int(top & 0xFFFF)
		if d > dist[i]:
			continue
		var x := i % size.x
		var y := i / size.x
		for o in NB:
			var nx := x + o.x
			var ny := y + o.y
			if nx < 0 or ny < 0 or nx >= size.x or ny >= size.y:
				continue
			var ni := ny * size.x + nx
			var c := cost[ni]
			if c < 0:
				continue
			var nd := d + c
			if nd < dist[ni]:
				dist[ni] = nd
				_push(heap, (nd << 16) | ni)
	return dist


static func _push(heap: PackedInt64Array, key: int) -> void:
	heap.append(key)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if heap[p] <= heap[i]:
			break
		var t := heap[p]
		heap[p] = heap[i]
		heap[i] = t
		i = p


static func _pop(heap: PackedInt64Array) -> int:
	var top := heap[0]
	var last := heap[heap.size() - 1]
	heap.resize(heap.size() - 1)
	if heap.size() == 0:
		return top
	heap[0] = last
	var i := 0
	var n := heap.size()
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < n and heap[l] < heap[m]:
			m = l
		if r < n and heap[r] < heap[m]:
			m = r
		if m == i:
			break
		var t := heap[m]
		heap[m] = heap[i]
		heap[i] = t
		i = m
	return top
