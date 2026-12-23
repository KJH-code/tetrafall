# 인쇄 후처리 (P1): 3D 화면 바로 위, HUD 아래 한 장 (shaders/print_post.gdshader — 색 어긋남·종이 알갱이). world.gd 가 붙이고 묶음 "print_post" 에 넣음.
# 화질 낮음이면 끔. 웹에서 느리면 PR.POST.web 만 false. 확인용 --no-post
extends CanvasLayer

const Opts := preload("res://core/opts.gd")
const PR := preload("res://core/print_config.gd")
const SHADER := preload("res://shaders/print_post.gdshader")

var rect := ColorRect.new()
var mat := ShaderMaterial.new()
var _kick := 0.0 # 더하는 어긋남 (px)
var _kick_ms := 1.0
var _kick_t0 := -1e9


func _init() -> void:
	name = "PrintPost"
	layer = PR.POST.layer
	mat.shader = SHADER
	mat.set_shader_parameter("mis", PR.POST.mis)
	mat.set_shader_parameter("spread", Vector2(PR.POST.mid, PR.POST.edge))
	mat.set_shader_parameter("grain", PR.POST.grain)
	mat.set_shader_parameter("grain_px", PR.POST.grain_px)
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rect)


# 켤지 (순수 계산): 그래픽 낮춤 아님 · 웹이면 PR.POST.web · 명령줄로 끄지 않음
static func wanted(low: bool, web: bool = Opts.web(), args: PackedStringArray = Opts.args()) -> bool:
	return not low and (not web or bool(PR.POST.web)) and not args.has("--no-post")


func set_on(on: bool) -> void:
	visible = on


# 타격 때 어긋남을 px 만큼 더 벌렸다가 ms 동안 되돌림 (겹치면 큰 쪽)
func kick(px: float, ms: float) -> void:
	var now := float(Time.get_ticks_msec())
	if px < mis_at(now) - float(PR.POST.mis):
		return
	_kick = px
	_kick_ms = maxf(ms, 1.0)
	_kick_t0 = now
	set_process(true)


# 지금 어긋남 (px): 처음에 가장 크고 곧게 줄어듦
func mis_at(now: float) -> float:
	return float(PR.POST.mis) + _kick * clampf(1.0 - (now - _kick_t0) / _kick_ms, 0.0, 1.0)


func _process(_dt: float) -> void:
	var now := float(Time.get_ticks_msec())
	mat.set_shader_parameter("mis", mis_at(now))
	if now - _kick_t0 >= _kick_ms:
		set_process(false)
