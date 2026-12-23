# 화면 전환 (만화 칸 가르기): 사선으로 잘린 세로 칸들이 위아래에서 엇갈려 들어와 화면을 덮고 (covered — 그때 뒤 화면을 바꿈), 반대쪽으로 빠져나감.
# 시간표 (칸이 덮는 순간·끝) 는 ui_calc.wipe_plan 그대로, 칸 수·색은 paper_config WIPE. 그래픽 낮춤·움직임 줄이기 = 먹 페이드
extends Control

const P := preload("res://ui/paper_config.gd")
const U := preload("res://ui/ui_calc.gd")
const Box := preload("res://ui/paper_box.gd")

signal covered

var plan = null
var t0 := 0.0
var fired := false
var last_ms := 0 # 직전 프레임 시각
var waited := 0.0 # 다 덮은 채 판을 기다린 ms (R2)
var hold_at := -1.0 # 확인용 (자동 조종 --ui-open wipe): 이 시각 (ms) 에 멈춰 둠


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func play(kind, reduced: bool) -> bool:
	plan = U.wipe_plan(kind, reduced)
	if plan == null:
		return false
	t0 = Time.get_ticks_msec()
	fired = false
	waited = 0.0
	View.covering = true
	visible = true
	queue_redraw()
	return true


func _t() -> float:
	return hold_at if hold_at >= 0.0 else Time.get_ticks_msec() - t0


func busy() -> bool:
	return plan != null


func _process(_d: float) -> void:
	var now := Time.get_ticks_msec()
	_step(now)
	last_ms = now


func _step(now: int) -> void:
	if plan == null:
		return
	var t := _t()
	if not fired and t >= plan.coverMs:
		fired = true
		View.covering = false
		covered.emit()
	elif fired and View.opening and waited < P.WIPE_WAIT_MS: # 판이 아직 지어지는 중: 덮은 채 기다림
		waited += now - last_ms # 실제 시계 (느린 프레임의 d 는 엔진이 50ms 로 자름)
		t0 += t - plan.coverMs
		t = plan.coverMs
	if t >= plan.ms:
		plan = null
		visible = false
		View.covering = false
		return
	queue_redraw()


# 칸 i 의 세로 자리 (화면 높이 배): 0 = 덮음, −1·1 = 화면 밖. 덮을 땐 빠르게 붙고, hold 뒤 반대쪽으로 빠짐
static func shift(i: int, t: float, cover_ms: float, ms: float, hold: float) -> float:
	var side := -1.0 if i % 2 == 0 else 1.0
	if t <= cover_ms:
		var u := clampf(t / cover_ms, 0.0, 1.0)
		return side * pow(1.0 - u, 3.0)
	var out0 := cover_ms + hold
	return -side * pow(clampf((t - out0) / maxf(ms - out0, 1.0), 0.0, 1.0), 2.4)


# 칸 i 의 네 꼭짓점 (사선, 화면 밖까지 넉넉히). 칸끼리 흰 틈은 바탕 (PAPER) 이 보임
static func panel(i: int, n: int, vp: Vector2, y: float) -> PackedVector2Array:
	var lean := vp.y * P.WIPE_SLANT
	var w := (vp.x + lean) / n
	var g := P.WIPE_GUTTER * 0.5
	var a := i * w + (g if i > 0 else -vp.x)
	var b := (i + 1) * w - (g if i < n - 1 else -vp.x)
	var dy := y * (vp.y + P.WIPE_INK * 4.0)
	return PackedVector2Array([Vector2(a, dy - P.WIPE_INK), Vector2(b, dy - P.WIPE_INK), Vector2(b - lean, vp.y + dy + P.WIPE_INK), Vector2(a - lean, vp.y + dy + P.WIPE_INK)])


func _draw() -> void:
	if plan == null:
		return
	var vp := get_viewport_rect().size
	var t := _t()
	if plan.fade:
		draw_rect(Rect2(Vector2.ZERO, vp), Color(P.INK, U.fade_alpha(t, plan.ms)))
		return
	var spec: Array = P.WIPE[plan.kind]
	var n: int = spec[0]
	var hold: float = plan.ms * U.C.UI_WIPE[plan.kind].hold
	if t >= plan.coverMs and t <= plan.coverMs + hold: # 다 덮은 동안 칸 사이 흰 틈
		draw_rect(Rect2(Vector2.ZERO, vp), P.PAPER)
	for i in n:
		var q := panel(i, n, vp, shift(i, t, plan.coverMs, plan.ms, hold))
		Box.poly(get_canvas_item(), q, spec[1][i], P.INK, P.WIPE_INK)
