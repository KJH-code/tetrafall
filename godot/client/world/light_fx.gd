# 판 빛 자리 (F1): 만화 판은 가산 빛 (블록·아이템 빛 무리, 착지·KO 번쩍) 을 안 씀 — 이름만 남긴 빈 껍데기.
# world/world.gd 가 flash·frame·rim·on·low 를 부름. 인쇄 화풍의 색·비네트는 world/print_post.gd, 만화 효과는 fx/
extends Node3D

var low := false
var rim := 0.0 # 블록 빛 테두리 세기 (안 씀)


func on() -> bool:
	return false


func flash(_x: float, _y: float, _z: float, _color: int, _size: float, _ms: float) -> void:
	pass


func frame(_active: bool, _halos: Array, _dt := 0.0) -> void:
	pass
