# 날아가는 물건 모습 (둘째 조각): 스냅샷 slabs (docs/remake/interfaces-2.md C — 벽·난간·소품·블록) 를 스냅샷 자리 + SLAB_SPEED × 지난 시간에 그림.
# 지금은 빈 뷰 — F1 이 채움. world.gd 가 매 프레임 update 를, 이벤트마다 on_event (slab·slabCatch·slabEnd) 를 부름
extends Node3D

var bblocks = null # 건축가 블록 (world/bblocks.gd) — 벽은 그 상자 부품을 다시 씀. 없으면 null
var grid_fn := Callable() # () -> PackedByteArray 지금 격자
var low := false


func update(_st: Dictionary, _dt: float) -> void:
	pass


func on_event(_e: Dictionary) -> void:
	pass


# 판이 숨거나 방을 나감
func clear() -> void:
	pass
