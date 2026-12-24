# G4 화면이 기억하는 것 (JS localStorage tf-name·tf-color·tf-char·tf-tutorial 자리): user://ui.json
# 열쇠: name·color·char … + server (서버 주소, core/net.gd) · voiceOff (친구 목소리 끔, audio/voice.gd) — interfaces-2.md I
# 꾸미기: hats[]·poses[] 받은 것, hat·pose 지금 쓰는 것 ("" = 안 씀 · 캐릭터 고유), lookFrom 마지막으로 선물을 받은 매치 (표지에서 새로고침해도 두 번 안 줌)
# 저장은 옆 파일 (.tmp) 에 다 쓴 뒤 이름을 바꿔 끼우고, 바로 앞 것은 .bak 으로 남김 → 쓰다 꺼져도 하나 전 것이 살아 있음. 웹도 같음 (고도가 닫은 파일을 다음 프레임에 IndexedDB 로 옮길 때 이름을 바꾼 뒤의 모습이 감)
extends RefCounted

const Hats := preload("res://chars/hats.gd")
const PATH := "user://ui.json"
# 열쇠마다 맞는 종류. 파일을 손으로 고쳤거나 깨져서 종류가 다르면 없는 셈 (읽는 쪽이 저마다 막지 않게)
const KINDS := {"name": [TYPE_STRING], "color": [TYPE_FLOAT, TYPE_INT], "char": [TYPE_STRING], "tutorial": [TYPE_STRING], "server": [TYPE_STRING], "voiceOff": [TYPE_BOOL], "seenMaps": [TYPE_ARRAY],
	"hats": [TYPE_ARRAY], "poses": [TYPE_ARRAY], "hat": [TYPE_STRING], "pose": [TYPE_STRING], "lookFrom": [TYPE_STRING], "lookNew": [TYPE_BOOL]}
static var path := PATH # 테스트가 다른 파일로 바꿈
static var _data = null
static var _whole := false # 지금 path 에 있는 파일이 온전한가 (깨진 것을 .bak 으로 밀어 넣지 않게)


static func _load() -> Dictionary:
	if _data == null:
		var d = read(path)
		_whole = d != null
		if d == null:
			d = read(path + ".bak")
		_data = d if d != null else {}
	return _data


# 파일 하나를 읽음: 없거나 깨졌으면 null, 종류가 다른 칸은 뺌
static func read(file: String):
	if not FileAccess.file_exists(file):
		return null
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(file)) != OK or not j.data is Dictionary: # (parse_string 은 깨진 글마다 오류를 찍음)
		return null
	var out := {}
	for k in j.data:
		if not KINDS.has(k) or typeof(j.data[k]) in KINDS[k]:
			out[k] = j.data[k]
	return out


static func get_value(key: String, fallback = null):
	return _load().get(key, fallback)


static func set_value(key: String, value) -> void:
	_load()[key] = value
	_save()


static func _save() -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	var ok := f.store_string(JSON.stringify(_data))
	f.close()
	if not ok: # 디스크가 참 등: 있던 것을 그대로 둠
		return
	if _whole:
		DirAccess.rename_absolute(path, path + ".bak")
	_whole = DirAccess.rename_absolute(tmp, path) == OK


# ---------- 꾸미기 ----------
# 받은 것 목록 (kind "hat"·"pose"). 파일이 망가졌거나 지금 없는 id 는 뺌
static func owned(kind: String) -> Array:
	var all: Dictionary = Hats.HATS if kind == "hat" else Hats.POSES
	var v = get_value(kind + "s", [])
	return (v as Array).filter(func(id): return id is String and id != "" and all.has(id)) if v is Array else []


# 지금 쓰는 것 (안 받은 것이면 "")
static func worn(kind: String) -> String:
	var v = get_value(kind, "")
	return v if v is String and owned(kind).has(v) else ""


# 새로 받음. 아직 아무것도 안 골라 봤으면 바로 씀
static func add_look(kind: String, id: String) -> void:
	var list := owned(kind)
	if not list.has(id):
		list.append(id)
	if get_value(kind) == null:
		set_value(kind, id)
	set_value(kind + "s", list)


# 서버에 보내는 지금 모습
static func look_msg() -> Dictionary:
	return {"type": "setLook", "hat": worn("hat"), "pose": worn("pose")}
