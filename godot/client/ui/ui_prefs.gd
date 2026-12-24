# G4 화면이 기억하는 것 (JS localStorage tf-name·tf-color·tf-char·tf-tutorial 자리): user://ui.json
# 열쇠: name·color·char … + server (서버 주소, core/net.gd) · voiceOff (친구 목소리 끔, audio/voice.gd) — interfaces-2.md I
# 꾸미기: hats[]·poses[] 받은 것, hat·pose 지금 쓰는 것 ("" = 안 씀 · 캐릭터 고유), lookFrom 마지막으로 선물을 받은 매치 (표지에서 새로고침해도 두 번 안 줌)
extends RefCounted

const Hats := preload("res://chars/hats.gd")
const PATH := "user://ui.json"
static var _data = null


static func _load() -> Dictionary:
	if _data == null:
		_data = {}
		if FileAccess.file_exists(PATH):
			var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
			if d is Dictionary:
				_data = d
	return _data


static func get_value(key: String, fallback = null):
	return _load().get(key, fallback)


static func set_value(key: String, value) -> void:
	_load()[key] = value
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_data))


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
