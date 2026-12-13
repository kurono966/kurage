class_name SimView
extends RefCounted
## シミュレーターを画面いっぱいに置く共通処理(タイトル・ゲームで共用)。

## 1セルの大きさ(基準解像度 1920×1080 でのピクセル数)
const CELL_SCALE := 4


## grid を指定しなければ画面ちょうどの大きさ(480×270)。牧場は画面より広い世界をカメラで見る
static func create(parent: Node, display: TextureRect, grid: Vector2i = Vector2i.ZERO) -> FallingSandSim:
	var view := parent.get_viewport().get_visible_rect().size
	var sim := FallingSandSim.new()
	sim.width = grid.x if grid.x > 0 else ceili(view.x / CELL_SCALE)
	sim.height = grid.y if grid.y > 0 else ceili(view.y / CELL_SCALE)
	parent.add_child(sim)
	display.texture = sim.texture
	# 最初の絵が描かれるまで隠す(中身のないテクスチャは ピンクと黒の格子模様 で表示されてしまう)
	display.visible = false
	sim.texture_ready.connect(func() -> void: display.visible = true, CONNECT_ONE_SHOT)
	display.size = Vector2(sim.width, sim.height) * CELL_SCALE
	display.position = Vector2.ZERO
	return sim
