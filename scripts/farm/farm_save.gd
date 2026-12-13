extends RefCounted
## くらげ牧場の セーブ・ロード(ファイル)。
## - スロット:"1" "2" "3"(手動)と "auto"(オートセーブ:日が かわるたび・タイトルへ もどる時)
## - 中身:見出し(日・くらげの数・時刻 など。一覧に出す)と 本体(牧場の状態 + 世界の セル)を
##   zstd で 圧縮して user://saves/farm_<スロット>.sav に書く
## - テスト(-s でスクリプトから 動かしている時)は dir_override を 決めないかぎり 書かない・読まない(遊んでいる人の セーブを よごさない)

const VERSION := 1
const SLOTS := ["auto", "1", "2", "3"]

## 保存先を変える(テスト用。絶対パスでもよい)
static var dir_override: String = ""
## タイトルの「つづきから」で 牧場を開いた時に 読む スロット(""= 新しく はじめる)
static var load_on_start: String = ""


static func base_dir() -> String:
	if dir_override != "":
		return dir_override
	if Engine.get_main_loop() != null and Engine.get_main_loop().get_script() != null:
		return ""   # テスト中
	return "user://saves"


static func path_of(slot: String) -> String:
	var d := base_dir()
	return "" if d == "" else d.path_join("farm_%s.sav" % slot)


static func slot_name(slot: String) -> String:
	return "オートセーブ" if slot == "auto" else "スロット %s" % slot


## 書く。header は 一覧に出す 見出し、body は 本体。成功したら true
static func write(slot: String, header: Dictionary, body: Dictionary) -> bool:
	var p := path_of(slot)
	if p == "":
		return false
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	# 書きかけで こわれないよう、いったん別の名前で書いてから 入れかえる
	var tmp := p + ".tmp"
	var f := FileAccess.open_compressed(tmp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	header["version"] = VERSION
	f.store_var(header)
	f.store_var(body)
	f.close()
	# 入れ替えの途中で落ちても旧セーブが残るよう、いったん .bak へ退避する
	# (本体がなければ _open が .bak を読む)
	var bak := p + ".bak"
	if FileAccess.file_exists(bak):
		DirAccess.remove_absolute(bak)
	if FileAccess.file_exists(p):
		if DirAccess.rename_absolute(p, bak) != OK:
			return false
	if DirAccess.rename_absolute(tmp, p) != OK:
		if FileAccess.file_exists(bak):
			DirAccess.rename_absolute(bak, p)
		return false
	return true


## 見出しだけ 読む(なければ {})
static func read_header(slot: String) -> Dictionary:
	var f := _open(slot)
	if f == null:
		return {}
	var h: Variant = f.get_var()
	return h if h is Dictionary else {}


## 本体を 読む(なければ {})
static func read_body(slot: String) -> Dictionary:
	var f := _open(slot)
	if f == null:
		return {}
	var h: Variant = f.get_var()
	if not (h is Dictionary) or int(h.get("version", 0)) > VERSION:
		return {}
	var b: Variant = f.get_var()
	return b if b is Dictionary else {}


static func _open(slot: String) -> FileAccess:
	var p := path_of(slot)
	if p == "":
		return null
	if not FileAccess.file_exists(p):
		# 入れ替えの途中で落ちた場合の退避分
		p += ".bak"
		if not FileAccess.file_exists(p):
			return null
	return FileAccess.open_compressed(p, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)


static func exists(slot: String) -> bool:
	return not read_header(slot).is_empty()


static func delete(slot: String) -> void:
	var p := path_of(slot)
	if p == "":
		return
	for q in [p, p + ".bak", p + ".tmp"]:
		if FileAccess.file_exists(q):
			DirAccess.remove_absolute(q)


## いちばん新しい セーブの スロット(なければ "")
static func latest() -> String:
	var best := ""
	var best_t := -1.0
	for s in SLOTS:
		var h := read_header(s)
		if not h.is_empty() and float(h.get("time", 0.0)) > best_t:
			best_t = float(h.get("time", 0.0))
			best = s
	return best


## 一覧に出す 1 行
static func describe(slot: String) -> String:
	var h := read_header(slot)
	if h.is_empty():
		return "%s:(空き)" % slot_name(slot)
	var t := Time.get_datetime_dict_from_unix_time(int(h.get("time", 0.0)) + _tz_bias())
	return "%s:%d日目  くらげ %d匹  %s   (%d/%d %02d:%02d)" % [slot_name(slot), int(h.get("day", 1)), int(h.get("pop", 0)),
			String(h.get("theme", "")), t["month"], t["day"], t["hour"], t["minute"]]


static func _tz_bias() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60


## 値の中から Object(くらげへの参照など)を null に 置きかえる(ファイルに書けない物を のぞく)
static func plain(v: Variant) -> Variant:
	if v is Object:
		return null
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = plain(v[k])
		return d
	if v is Array:
		var a := []
		for x in v:
			a.append(plain(x))
		return a
	return v
