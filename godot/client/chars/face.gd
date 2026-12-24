# 표정 6개 (B1): 눈 흰자 크기·튀어나옴 · 눈동자 방향·크기 · 눈꺼풀 · 감은 눈 ('>' '^') · 입. 부품은 cast.gd _eyes, 고도 노드에 바로 씀 (몸마다 한 번)
extends RefCounted

# eye [오른눈, 왼눈] 배율 · pop 앞으로 튀어나옴 · look [위, 왼쪽] 도 (눈마다) · pup 눈동자 배율 · lid [덮음 0~1, 안쪽 처짐 도] · shut 0 뜸 · 1 '>' · 2 '^' · mouth [가로, 세로] 배율 (0 = 없음)
const EXPR := {
	"idle": {"eye": [1.0, 1.0], "pop": 0.0, "look": [[2, 9], [2, -9]], "pup": [1.0, 1.0], "lid": [[0.0, 0], [0.0, 0]], "shut": [0, 0], "mouth": [0, 0]},
	"glare": {"eye": [1.02, 1.02], "pop": 0.0, "look": [[-3, 14], [-3, -14]], "pup": [0.86, 0.86], "lid": [[0.34, 24], [0.34, 24]], "shut": [0, 0], "mouth": [0, 0]},
	"hit": {"eye": [1.0, 1.34], "pop": 0.02, "look": [[0, 0], [14, 12]], "pup": [1.0, 0.6], "lid": [[0.0, 0], [0.0, 0]], "shut": [1, 0], "mouth": [0.8, 0.9]},
	"fly": {"eye": [1.42, 1.62], "pop": 0.07, "look": [[16, -16], [-8, 20]], "pup": [0.52, 0.46], "lid": [[0.0, 0], [0.0, 0]], "shut": [0, 0], "mouth": [1.15, 1.35]},
	"scared": {"eye": [1.2, 1.24], "pop": 0.03, "look": [[12, 4], [12, -4]], "pup": [0.55, 0.55], "lid": [[0.0, 0], [0.0, 0]], "shut": [0, 0], "mouth": [0.8, 0.5]},
	"yawn": {"eye": [1.0, 1.0], "pop": 0.0, "look": [[8, 6], [8, -6]], "pup": [0.9, 0.9], "lid": [[0.82, 0], [0.82, 0]], "shut": [0, 0], "mouth": [0.75, 1.5]},
	"win": {"eye": [1.0, 1.0], "pop": 0.0, "look": [[0, 0], [0, 0]], "pup": [1.0, 1.0], "lid": [[0.0, 0], [0.0, 0]], "shut": [2, 2], "mouth": [1.1, 1.0]},
}
# 캐릭터마다 다른 평소 얼굴: 건축가는 졸린 반눈, 갈고리는 한쪽 눈썹만 처진 웃음 (입꼬리는 따로 붙은 부품)
const OWN := {
	"builder": {"idle": {"eye": [1.0, 1.0], "pop": 0.0, "look": [[-4, 8], [-4, -8]], "pup": [1.0, 1.0], "lid": [[0.46, -8], [0.4, -8]], "shut": [0, 0], "mouth": [0, 0]}},
	"hook": {"idle": {"eye": [1.0, 1.0], "pop": 0.0, "look": [[2, 9], [-2, -12]], "pup": [1.0, 1.0], "lid": [[0.0, 0], [0.24, -14]], "shut": [0, 0], "mouth": [0, 0]}},
}
const BLINK_EVERY := 3.4
const BLINK_S := 0.1


# n = body.gd 의 관절 찾기 표 (cast_n), cur = 지난 값 {pop, e0, e1} (부드럽게 따라감 — 튀어나올 땐 확, 돌아올 땐 천천히)
static func apply(n: Dictionary, name: String, t: float, dt: float, cur: Dictionary, look := Vector2.ZERO, dizzy := 0.0) -> void:
	var E: Dictionary = OWN.get(n.get("ch", ""), {}).get(name, EXPR.get(name, EXPR.idle))
	var first := cur.is_empty()
	if first:
		cur.merge({"pop": 0.0, "e0": 1.0, "e1": 1.0})
	var blink: bool = name in ["idle", "glare", "scared"] and fmod(t, BLINK_EVERY) < BLINK_S
	var k := 1.0 - exp(-(40.0 if float(E.pop) > cur.pop else 11.0) * dt)
	cur.pop += (float(E.pop) - cur.pop) * k
	for i in 2:
		var key := "e%d" % i
		cur[key] += (float(E.eye[i]) - cur[key]) * k
		var eye: Node3D = n.eyes[i]
		var side := 1.0 if i else -1.0
		var kind: int = E.shut[i]
		var off: bool = n.get("masked", false) # 바꿔치기 가면을 쓰면 자기 눈은 가림
		eye.visible = kind == 0 and not off
		eye.scale = Vector3.ONE * float(cur[key])
		eye.position = (n.eye_at[i] as Vector3) + Vector3(cur.pop, side * cur.pop * 0.25, cur.pop * 0.2)
		var pu: Node3D = n.pupils[i]
		var up := deg_to_rad(float(E.look[i][0])) + look.y
		var lf := deg_to_rad(float(E.look[i][1])) + look.x
		if dizzy > 0.0: # 눈동자가 두 눈 반대로 뱅글뱅글
			up = sin(t * 13.0 * side) * 0.5
			lf = cos(t * 13.0) * 0.5
		pu.basis = Basis(Vector3(0, 0, 1), lf) * Basis(Vector3(0, 1, 0), -up)
		pu.scale = Vector3(1.0, 1.0, 1.0) * lerpf(1.0, float(E.pup[i]), 1.0) if E.pup[i] >= 1.0 else Vector3(1.0 + (1.0 - float(E.pup[i])) * 0.12, float(E.pup[i]), float(E.pup[i]))
		var lid: Node3D = n.lids[i]
		var c := 1.0 if blink else float(E.lid[i][0])
		lid.visible = c > 0.0 and kind == 0
		lid.basis = Basis(Vector3(1, 0, 0), side * deg_to_rad(float(E.lid[i][1]))) * Basis(Vector3(0, 1, 0), lerpf(-1.05, 1.5, c)) # 0 = 위로 젖힘, 1 = 다 덮음
		var sh: Node3D = n.shut[i]
		sh.visible = kind != 0 and not off
		sh.basis = Basis(Vector3(1, 0, 0), side * PI * 0.5) if kind == 1 else Basis()
		sh.scale = Vector3.ONE * (1.1 if kind == 1 else 1.0)
	var m: Node3D = n.mouth
	m.visible = float(E.mouth[0]) > 0.0
	if n.get("smirk") != null:
		n.smirk.visible = not m.visible
	if m.visible:
		var wob := 1.0 + (0.12 * sin(t * 31.0) if name == "fly" else 0.0)
		m.scale = Vector3(1.0, float(E.mouth[0]), float(E.mouth[1]) * wob)
