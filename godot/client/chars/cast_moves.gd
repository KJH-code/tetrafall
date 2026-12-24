# 닌자·탱크 동작 (B1, 다른 몸은 own 으로 닌자 것을 빌림): 자세 = 실수 49칸 (골반·가슴·머리 방향, 손·발 '목표 자리') → 팔다리 각은 IK 로 풂 (디딘 발이 안 미끄러지고, 주먹이 늘 같은 데로 감).
# 고도 노드 없는 순수 계산. 표는 도·몸 단위로 적고 compile() 이 배열로 바꿈. 적지 않은 칸은 밑 자세 (서기·걷기) 그대로
# 칸: pel 골반 옮김 · pr 골반 [기울임, 숙임, 돌림] · ch 가슴 · hd 머리 (셋 다 몸 앞 기준 절대 각) · hR/hL 손목 자리 (어깨 가운데 기준, 가슴이 돌아도 안 돎)
#     eR/eL 팔꿈치가 나올 쪽 · fR/fL 발 자리 (바닥 기준) · tR/tL 발 [숙임 (+ = 뒤꿈치 듦), 돌림, 기울임] · rig 몸 전체 돌기 [기울임, 숙임, 돌림]
#     sh 방패 바깥면 방향 [돌림, 숙임, 굴림] · sz 크기 [오른손, 왼손, 오른발, 왼발] · st 늘어남 [오른팔, 왼팔] · sq 납작함
extends RefCounted

const K := preload("res://chars/cast_config.gd")

const CH := {"pel": [0, 3], "pr": [3, 3], "ch": [6, 3], "hd": [9, 3], "hR": [12, 3], "hL": [15, 3], "eR": [18, 3], "eL": [21, 3], "fR": [24, 3], "fL": [27, 3],
	"tR": [30, 3], "tL": [33, 3], "rig": [36, 3], "sh": [39, 3], "sz": [42, 4], "st": [46, 2], "sq": [48, 1]}
const N := 49
const ANG := {"pr": true, "ch": true, "hd": true, "tR": true, "tL": true, "rig": true, "sh": true}
const NO := -1e9 # 안 적은 칸

# ---------- 서기 (밑 자세) ----------
const BASE := {
	"ninja": {"pel": [-0.02, 0, -0.11], "pr": [0, 6, -20], "ch": [0, 17, -30], "hd": [0, 0, 0], "hR": [0.14, -0.3, -0.12], "hL": [0.34, 0.16, 0.0], "eR": [-0.6, -1, -0.4], "eL": [-0.1, 1, -0.7],
		"fR": [-0.24, -0.2, 0], "fL": [0.22, 0.16, 0], "tR": [0, -44, 0], "tL": [0, 10, 0], "rig": [0, 0, 0], "sh": [0, 0, 0], "sz": [1, 1, 1, 1], "st": [1, 1], "sq": [0]},
	"tank": {"pel": [0, 0, -0.015], "pr": [0, 0, -10], "ch": [0, -4, -14], "hd": [0, 2, 0], "hR": [0.2, -0.74, -0.16], "hL": [0.28, 0.56, -0.24], "eR": [-0.4, -1, -0.5], "eL": [-0.5, 1, -0.4],
		"fR": [-0.07, -0.25, 0], "fL": [0.09, 0.24, 0], "tR": [0, -26, 0], "tL": [0, 14, 0], "rig": [0, 0, 0], "sh": [38, 0, 8], "sz": [1, 1, 1, 1], "st": [1, 1], "sq": [0]},
}

# ---------- 공격·스킬: W 준비 · S 타격 (한 프레임에 들어가 STRIKE_HOLD_S 동안 붙듦) · F 따라감 (회복 앞쪽) → 밑 자세
# mir = 이 동작을 좌우로 뒤집음 · run = 발은 걷기 그대로 · face 준비/타격 표정
const MOVES := {
	"ninja": {
		"찌르기": {"W": {"pel": [-0.1, 0, -0.1], "pr": [0, 2, -42], "ch": [4, 6, -72], "hd": [0, 4, 4], "hR": [-0.24, -0.3, 0.03], "eR": [-1, -0.5, 0.1], "hL": [0.36, 0.06, 0.05], "fR": [-0.24, -0.16, 0], "fL": [0.22, 0.11, 0]},
			"S": {"pel": [0.26, 0, -0.1], "pr": [0, 24, 40], "ch": [-4, 34, 64], "hd": [0, 2, 0], "hR": [0.7, 0.0, 0.08], "eR": [0, -1, -0.1], "hL": [-0.2, 0.3, 0.0], "eL": [-0.8, 1, -0.2],
				"fR": [-0.3, -0.13, 0], "tR": [50, -14, 0], "fL": [0.42, 0.1, 0], "sz": [1.6, 1, 1, 1], "st": [1.3, 1]},
			"F": {"pel": [0.2, 0, -0.1], "ch": [-2, 28, 78], "hR": [0.5, 0.16, -0.06], "hL": [-0.08, 0.26, 0.0]}},
		"반대 찌르기": {"mir": "찌르기"},
		"앞차기": {"W": {"pel": [-0.06, 0, 0.02], "pr": [0, 4, -16], "ch": [0, 26, 14], "hd": [0, 6, 0], "hR": [0.16, -0.2, -0.02], "hL": [0.24, 0.12, 0.02], "fR": [0.12, -0.08, 0.36], "tR": [28, 0, 0], "fL": [-0.02, 0.06, 0]},
			"S": {"pel": [0.16, 0, 0.03], "pr": [0, -26, 26], "ch": [0, -34, -18], "hd": [0, 0, 0], "hR": [-0.24, -0.34, 0.06], "eR": [-1, -0.4, -0.3], "hL": [0.02, 0.42, 0.12], "eL": [-0.3, 0.8, -0.6],
				"fR": [0.74, -0.02, 0.6], "tR": [-68, 0, 0], "fL": [-0.04, 0.05, 0], "tL": [26, 30, 0], "sz": [1, 1, 1.5, 1], "st": [1, 1]},
			"F": {"pel": [0.12, 0, 0.0], "fR": [0.4, -0.06, 0.3], "tR": [-10, 0, 0], "ch": [0, 0, -10]}},
		"올려 차기": {"W": {"pel": [-0.06, 0, -0.27], "pr": [0, 26, -10], "ch": [0, 48, -20], "hd": [0, 0, 0], "hR": [-0.22, -0.34, -0.12], "hL": [-0.1, 0.36, -0.14], "fR": [-0.12, -0.14, 0], "fL": [0.14, 0.12, 0]},
			"S": {"pel": [0.06, 0, 0.12], "pr": [0, -52, 14], "ch": [0, -66, 4], "hd": [0, -30, 0], "hR": [-0.34, -0.3, -0.18], "hL": [-0.26, 0.38, -0.12], "eR": [0, -1, 0.3], "eL": [0, 1, 0.3],
				"fR": [0.36, -0.03, 1.12], "tR": [-110, 0, 0], "fL": [-0.02, 0.06, 0.05], "tL": [50, 0, 0], "sz": [1, 1, 1.5, 1]},
			"F": {"pel": [-0.05, 0, 0.34], "pr": [0, 10, 0], "ch": [0, 26, 0], "rig": [0, -360, 0], "fR": [0.2, -0.1, 0.5], "fL": [0.16, 0.12, 0.42], "tR": [10, 0, 0], "tL": [10, 0, 0], "hR": [0.1, -0.34, -0.1], "hL": [0.1, 0.34, -0.1]}},
		"공중 베기": {"W": {"pr": [0, 6, -30], "ch": [10, 4, -80], "hR": [-0.22, -0.36, 0.22], "eR": [-1, -0.6, 0.6], "hL": [0.3, 0.1, 0.02], "fR": [-0.12, -0.12, 0.3], "fL": [0.18, 0.1, 0.36], "tR": [40, 0, 0], "tL": [10, 0, 0]},
			"S": {"pr": [0, 20, 40], "ch": [-14, 30, 78], "hR": [0.6, 0.12, -0.12], "eR": [0, -1, 0.3], "hL": [-0.3, 0.26, 0.1], "eL": [-0.6, 1, 0.2], "fR": [-0.38, -0.14, 0.34], "fL": [0.22, 0.12, 0.38], "tR": [70, 0, 0], "tL": [10, 0, 0], "sz": [1.5, 1, 1, 1], "st": [1.25, 1]},
			"F": {"ch": [-10, 30, 96], "hR": [0.36, 0.34, -0.22]}},
		"내려 차기": {"W": {"pel": [-0.06, 0, 0.06], "pr": [0, -10, 0], "ch": [0, 16, 0], "hR": [-0.1, -0.36, 0.3], "eR": [-1, -1, 0], "hL": [-0.1, 0.36, 0.3], "eL": [-1, 1, 0], "fR": [0.24, -0.1, 0.5], "fL": [0.2, 0.1, 0.42], "tR": [-10, 0, 0], "tL": [0, 0, 0], "rig": [0, -18, 0]},
			"S": {"pel": [0, 0, 0.06], "pr": [0, -30, 24], "ch": [0, -14, -10], "hR": [-0.34, -0.34, 0.24], "eR": [-1, -1, 0], "hL": [-0.16, 0.42, 0.34], "eL": [-1, 1, 0], "fR": [0.5, -0.02, 0.02], "tR": [36, 0, 0], "fL": [-0.02, 0.12, 0.42], "tL": [50, 0, 0], "rig": [0, -10, 0], "sz": [1, 1, 1.5, 1]},
			"F": {"fR": [0.42, -0.04, 0.06], "rig": [0, 0, 0]}},
		"표창": {"W": {"pel": [-0.12, 0, -0.04], "pr": [0, -4, -40], "ch": [8, -10, -74], "hd": [0, 0, 0], "hR": [-0.26, -0.26, 0.3], "eR": [-1, -0.6, 0.3], "hL": [0.44, 0.04, 0.08], "fR": [-0.24, -0.14, 0], "fL": [0.2, 0.1, 0.12], "tL": [-20, 0, 0]},
			"S": {"pel": [0.24, 0, -0.09], "pr": [0, 26, 34], "ch": [-8, 42, 58], "hd": [0, 2, 0], "hR": [0.62, -0.02, 0.0], "eR": [0.2, -1, 0.4], "hL": [-0.22, 0.32, -0.04], "eL": [-0.8, 1, 0], "fR": [-0.28, -0.12, 0], "tR": [52, -10, 0], "fL": [0.4, 0.1, 0], "sz": [1.35, 1, 1, 1], "st": [1.2, 1]},
			"F": {"ch": [-6, 36, 74], "hR": [0.38, 0.24, -0.22]}},
		"표창2": {"mir": "표창"},
		"공중 표창": {"W": {"pr": [0, 0, -30], "ch": [8, -8, -60], "hR": [-0.24, -0.28, 0.32], "eR": [-1, -0.6, 0.3], "hL": [0.4, 0.05, 0.05], "fR": [-0.1, -0.12, 0.36], "fL": [0.22, 0.1, 0.42]},
			"S": {"pr": [0, 20, 30], "ch": [-8, 36, 56], "hR": [0.58, 0.0, -0.1], "eR": [0.2, -1, 0.4], "hL": [-0.28, 0.32, 0.12], "fR": [-0.34, -0.12, 0.32], "tR": [70, 0, 0], "fL": [0.2, 0.1, 0.42], "sz": [1.35, 1, 1, 1], "st": [1.2, 1]}},
		"ninjaDash": {"rec": 0.42, "float": true, "S": {"pel": [0.18, 0, -0.27], "pr": [0, 30, 26], "ch": [-6, 52, 40], "hd": [0, 4, 0], "hR": [0.6, -0.08, 0.02], "eR": [0, -1, 0], "hL": [-0.46, 0.22, 0.16], "eL": [0, 1, 0.4],
				"fR": [-0.62, -0.1, 0], "tR": [66, -6, 0], "fL": [0.34, 0.1, 0], "sz": [1.45, 1, 1, 1], "st": [1.25, 1]},
			"F": {"pel": [0.1, 0, -0.3], "ch": [0, 44, 70], "hR": [0.3, 0.32, -0.1], "hL": [-0.3, 0.32, -0.1]}},
		"ninjaWallKick": {"rec": 0.3, "S": {"pel": [0.05, 0, 0.1], "pr": [0, 30, 0], "ch": [0, 36, 0], "hR": [0.2, -0.46, 0.26], "hL": [0.2, 0.46, 0.26], "fR": [-0.52, -0.1, 0.3], "tR": [80, 0, 0], "fL": [0.16, 0.12, 0.46], "tL": [20, 0, 0]}},
	},
	"tank": {
		"주먹": {"W": {"pel": [-0.14, 0, -0.05], "pr": [4, -4, -34], "ch": [8, -8, -62], "hd": [0, 4, 6], "hR": [-0.42, -0.62, 0.12], "eR": [-1, -0.8, 0.4], "hL": [0.52, 0.3, -0.06], "sh": [14, 0, 10], "fR": [-0.2, -0.28, 0], "fL": [0.2, 0.24, 0]},
			"S": {"pel": [0.26, 0, -0.07], "pr": [-4, 8, 30], "ch": [-8, 16, 56], "hd": [0, 6, 0], "hR": [0.92, -0.02, 0.0], "eR": [0, -1, 0], "hL": [-0.18, 0.66, -0.1], "eL": [-1, 1, 0], "sh": [100, 0, 10], "fR": [-0.18, -0.27, 0], "tR": [42, -10, 0], "fL": [0.38, 0.24, 0], "sz": [1.6, 1, 1, 1], "st": [1.25, 1]},
			"F": {"ch": [-6, 20, 74], "hR": [0.66, 0.2, -0.12], "pel": [0.2, 0, -0.07]}},
		"어깨 박치기": {"W": {"pel": [-0.24, 0, -0.08], "pr": [0, -8, 20], "ch": [-6, -18, 34], "hd": [0, 0, 0], "hR": [0.24, -0.56, -0.2], "hL": [-0.1, 0.68, -0.14], "sh": [80, 0, 0], "fR": [0.04, -0.26, 0], "fL": [-0.3, 0.26, 0], "tL": [0, 40, 0]},
			"S": {"pel": [0.42, 0, -0.08], "pr": [6, 18, 66], "ch": [12, 32, 92], "hd": [10, 20, 20], "hR": [0.8, -0.2, 0.02], "eR": [0.4, -1, -0.5], "hL": [-0.46, 0.5, 0.16], "eL": [-1, 0.6, 0.6], "sh": [160, -20, 0], "fR": [0.54, -0.16, 0], "tR": [-14, 20, 0], "fL": [-0.02, 0.22, 0], "tL": [56, 10, 0], "sz": [1.3, 1, 1, 1]},
			"F": {"pel": [0.36, 0, -0.1], "ch": [8, 20, 80]}},
		"방패 올려치기": {"W": {"pel": [-0.1, 0, -0.17], "pr": [0, 14, 26], "ch": [-10, 34, 52], "hd": [0, 4, 6], "hL": [0.06, 0.52, -0.62], "eL": [-1, 0.6, 0.2], "sh": [20, 40, 0], "hR": [0.4, -0.5, 0.06], "fR": [0.12, -0.27, 0], "fL": [-0.18, 0.27, 0]},
			"S": {"pel": [0.2, 0, 0.13], "pr": [0, -14, -34], "ch": [10, -30, -56], "hd": [0, -24, 0], "hL": [0.62, 0.04, 0.56], "eL": [0.6, 1, -0.4], "sh": [0, -66, 0], "hR": [-0.34, -0.62, -0.22], "eR": [-1, -1, 0], "fR": [-0.16, -0.24, 0], "tR": [20, -20, 0], "fL": [0.26, 0.2, 0], "tL": [46, 0, 0], "sz": [1, 1.35, 1, 1], "st": [1, 1.25]},
			"F": {"hL": [0.36, 0.1, 0.7], "ch": [8, -26, -64], "pel": [0.14, 0, 0.05]}},
		"방패 내려치기": {"W": {"pel": [-0.05, 0, 0.08], "pr": [0, -16, 0], "ch": [0, -30, 0], "hd": [0, 0, 0], "hL": [-0.02, 0.26, 0.66], "eL": [0.3, 1, 0], "hR": [-0.02, -0.26, 0.66], "eR": [0.3, -1, 0], "sh": [0, -80, 0], "fR": [-0.14, -0.22, 0.28], "fL": [-0.14, 0.22, 0.28], "tR": [40, 0, 0], "tL": [40, 0, 0]},
			"S": {"pel": [0.05, 0, 0.1], "pr": [0, 40, 0], "ch": [0, 62, 0], "hd": [0, 20, 0], "hL": [0.6, 0.16, -0.46], "eL": [0, 1, 0.3], "hR": [0.5, -0.24, -0.5], "eR": [0, -1, 0.3], "sh": [0, 74, 0], "fR": [-0.46, -0.24, 0.34], "fL": [-0.46, 0.24, 0.34], "tR": [80, 0, 0], "tL": [80, 0, 0], "sz": [1.2, 1.4, 1, 1], "st": [1.15, 1.25]},
			"F": {"ch": [0, 56, 0]}},
		"tankCharge": {"rec": 0.5, "run": true, "S": {"pel": [0.1, 0, -0.03], "pr": [0, 14, -24], "ch": [0, 26, -34], "hd": [0, 14, 0], "hL": [0.7, 0.08, 0.02], "eL": [0, 1, 0], "sh": [0, -6, 0], "hR": [-0.3, -0.62, -0.1], "eR": [-1, -1, 0.3], "st": [1, 1.2], "sz": [1, 1.2, 1, 1]}},
		"tankSlam": {"rec": 0.6, "W": {"pel": [-0.1, 0, 0.1], "pr": [0, -14, 0], "ch": [0, -34, 0], "hd": [0, -10, 0], "hR": [-0.12, -0.3, 0.64], "eR": [0.2, -1, 0], "hL": [-0.12, 0.3, 0.64], "eL": [0.2, 1, 0], "sh": [0, -90, 0], "fR": [0, -0.28, 0], "fL": [0, 0.28, 0], "tR": [34, -20, 0], "tL": [34, 20, 0], "sz": [1.2, 1.2, 1, 1]},
			"S": {"pel": [-0.02, 0, -0.17], "pr": [0, 42, 0], "ch": [0, 72, 0], "hd": [0, 24, 0], "hR": [0.5, -0.2, -0.62], "eR": [0.2, -1, 0.4], "hL": [0.56, 0.2, -0.6], "eL": [0.2, 1, 0.4], "sh": [0, 80, 0], "fR": [-0.1, -0.36, 0], "fL": [-0.1, 0.36, 0], "tR": [0, -34, 0], "tL": [0, 34, 0], "sz": [1.6, 1.5, 1, 1], "st": [1.2, 1.2], "sq": [0.06]},
			"F": {"pel": [-0.02, 0, -0.14], "sq": [0]}},
	},
}
# 두 캐릭터 같이: 갈고리에 끌려옴
const DRAGGED := {"rec": 0.45, "S": {"pel": [-0.14, 0, 0.04], "pr": [0, -26, 0], "ch": [0, 20, 0], "hd": [0, 30, 0], "hR": [0.5, -0.16, -0.05], "hL": [0.5, 0.16, -0.05], "fR": [0.34, -0.14, 0.1], "fL": [0.42, 0.14, 0.12], "tR": [-40, 0, 0], "tL": [-40, 0, 0]}}
# 끊김: 두 팔이 튕겨 벌어지고 휘청
const BROKEN := {"pel": [-0.16, 0, -0.04], "pr": [0, -12, 0], "ch": [6, -30, 16], "hd": [0, -20, 0], "hR": [-0.1, -0.5, 0.26], "hL": [-0.05, 0.5, 0.3], "eR": [-1, -0.4, 0], "eL": [-1, 0.4, 0], "fR": [-0.26, -0.16, 0], "fL": [0.16, 0.14, 0.08], "tL": [-30, 0, 0]}

# ---------- 도발·승리·이모트 (keys: [초, 자세] 를 차례로, loop = 되풀이 시작 초) ----------
const POSES := {
	"ninja": {
		"taunt": {"loop": 0.3, "keys": [ # 두루미 한 발 서기 + 손가락 까딱
			[0.12, {"pel": [0, 0, -0.2], "ch": [0, 30, 0], "hR": [0.2, -0.3, -0.2], "hL": [0.2, 0.3, -0.2]}],
			[0.3, {"pel": [0, 0.08, 0.03], "pr": [-6, -4, -30], "ch": [-8, -4, -40], "hd": [-6, 0, 0], "hR": [0.4, -0.06, 0.02], "eR": [0, -0.6, -1], "hL": [-0.18, 0.44, 0.3], "eL": [-0.3, 1, -0.4], "fL": [0, 0.05, 0], "tL": [0, 0, 0], "fR": [0.1, -0.12, 0.34], "tR": [46, 0, 0], "sz": [1.25, 1, 1, 1]}],
			[0.5, {"hR": [0.3, -0.08, 0.14], "hd": [8, -6, 0]}], [0.7, {"hR": [0.42, -0.06, 0.0], "hd": [-6, 0, 0]}]]},
		"victory": {"loop": 0.4, "keys": [ # 웅크렸다 폴짝 — 두 팔 번쩍, 착지하며 옆구리
			[0.16, {"pel": [0, 0, -0.24], "pr": [0, 20, 0], "ch": [0, 40, 0], "hR": [-0.1, -0.34, -0.2], "hL": [-0.1, 0.34, -0.2], "sq": [0.06]}],
			[0.4, {"pel": [0, 0, 0.34], "pr": [0, -8, 0], "ch": [0, -14, 0], "hd": [0, -16, 0], "hR": [-0.02, -0.5, 0.42], "eR": [0, -1, -0.4], "hL": [-0.02, 0.5, 0.42], "eL": [0, 1, -0.4], "fR": [-0.16, -0.16, 0.42], "tR": [60, 0, 0], "fL": [0.06, 0.1, 0.26], "tL": [40, 0, 0], "sz": [1.3, 1.3, 1, 1], "sq": [-0.05]}],
			[0.62, {"pel": [0, 0, -0.13], "ch": [0, 6, 0], "hR": [0.0, -0.5, 0.3], "hL": [0.0, 0.5, 0.3], "fR": [-0.06, -0.17, 0], "fL": [0.06, 0.17, 0], "sq": [0.07]}],
			[0.8, {"pel": [0, 0, 0.0], "ch": [0, -8, 16], "hd": [8, -10, 10], "hR": [-0.02, -0.44, 0.46], "hL": [0.1, 0.34, -0.18], "eL": [-0.2, 1, 0], "fR": [-0.06, -0.17, 0], "fL": [0.06, 0.17, 0], "sq": [0]}],
			[1.5, {"pel": [0, 0, -0.03], "ch": [4, -6, 20], "hR": [0.0, -0.46, 0.38]}]]},
	},
	"tank": {
		"taunt": {"loop": 0.26, "keys": [ # 배 (쓰레기통) 를 텅텅
			[0.14, {"pel": [0, 0, -0.06], "ch": [0, 10, 0], "hR": [0.4, -0.7, 0.1]}],
			[0.26, {"pel": [0.06, 0, 0.0], "pr": [0, -8, 0], "ch": [0, -22, 0], "hd": [0, -16, 0], "hR": [0.62, -0.42, -0.06], "eR": [0, -1, -0.3], "hL": [0.1, 0.78, -0.08], "sh": [80, 0, 0], "sz": [1.25, 1, 1, 1], "fR": [-0.05, -0.3, 0], "fL": [0.05, 0.3, 0]}],
			[0.4, {"pel": [0.0, 0, -0.03], "ch": [0, -14, 6], "hR": [0.5, -0.12, -0.24], "hd": [6, -8, 0], "sq": [0.03]}],
			[0.56, {"hR": [0.64, -0.44, -0.04], "ch": [0, -22, 0], "hd": [-4, -16, 0], "sq": [0]}]]},
		"victory": {"loop": 0.36, "keys": [ # 뚜껑을 머리 위로 번쩍번쩍
			[0.16, {"pel": [0, 0, -0.14], "ch": [0, 24, 0], "hR": [0.4, -0.4, -0.4], "hL": [0.4, 0.4, -0.4], "sh": [0, 30, 0], "sq": [0.05]}],
			[0.36, {"pel": [0.02, 0, 0.12], "pr": [0, -8, 0], "ch": [0, -18, 0], "hd": [0, -20, 0], "hR": [0.0, -0.78, 0.5], "eR": [0, -1, -0.6], "hL": [0.06, 0.74, 0.62], "eL": [0, 1, -0.6], "sh": [14, -24, 0], "sz": [1.25, 1.2, 1, 1], "fR": [-0.02, -0.3, 0.05], "fL": [0.02, 0.3, 0.05], "tR": [30, -20, 0], "tL": [30, 20, 0], "sq": [-0.04]}],
			[0.54, {"pel": [0.02, 0, -0.08], "ch": [6, -10, 0], "hR": [0.0, -0.8, 0.3], "hL": [0.06, 0.8, 0.36], "fR": [-0.02, -0.3, 0], "fL": [0.02, 0.3, 0], "tR": [0, -20, 0], "tL": [0, 20, 0], "sq": [0.05]}],
			[0.72, {"pel": [0.02, 0, 0.12], "ch": [-6, -18, 0], "hR": [0.0, -0.78, 0.5], "hL": [0.06, 0.74, 0.62], "fR": [-0.02, -0.3, 0.05], "fL": [0.02, 0.3, 0.05], "tR": [30, -20, 0], "tL": [30, 20, 0], "sq": [-0.04]}]]},
	},
}
const EMOTES := [ # 손 흔들기 · 춤 · 웃기 · 손짓 (되풀이 두 자세)
	{"s": 0.22, "a": {"hL": [0.1, 0.42, 0.42], "eL": [0, 1, -0.3], "ch": [-6, -4, 10], "hd": [-8, 0, 0]}, "b": {"hL": [0.1, 0.2, 0.46], "eL": [0, 1, -0.3], "ch": [4, -4, 10], "hd": [6, 0, 0]}},
	{"s": 0.26, "a": {"pel": [0, 0.08, -0.05], "pr": [-10, 0, 16], "ch": [10, 0, -16], "hd": [-12, 0, 0], "hR": [0.1, -0.3, 0.42], "eR": [0, -1, 0], "hL": [0.16, 0.36, -0.2]}, "b": {"pel": [0, -0.08, -0.05], "pr": [10, 0, -16], "ch": [-10, 0, 16], "hd": [12, 0, 0], "hR": [0.16, -0.36, -0.2], "hL": [0.1, 0.3, 0.42], "eL": [0, 1, 0]}},
	{"s": 0.13, "a": {"pel": [-0.02, 0, -0.06], "ch": [0, 34, 0], "hd": [0, 24, 0], "hR": [0.2, -0.1, -0.26], "hL": [0.2, 0.1, -0.26]}, "b": {"pel": [-0.02, 0, -0.03], "ch": [0, 22, 0], "hd": [0, 2, 0], "hR": [0.24, -0.1, -0.24], "hL": [0.24, 0.1, -0.24]}},
	{"s": 0.2, "a": {"hL": [0.44, 0.1, 0.02], "ch": [0, 6, -20], "hd": [0, 0, 0]}, "b": {"hL": [0.3, 0.12, 0.16], "ch": [0, -4, -26], "hd": [0, -10, 0]}},
]

# ---------- 공중 ----------
const AIR := {
	"rise": {"pel": [0, 0, 0.02], "pr": [0, -4, 0], "ch": [0, 4, 0], "hd": [0, -12, 0], "hR": [0.14, -0.4, 0.26], "eR": [-0.5, -1, 0], "hL": [0.14, 0.4, 0.26], "eL": [-0.5, 1, 0], "fR": [-0.1, -0.13, 0.12], "tR": [60, 0, 0], "fL": [0.2, 0.12, 0.34], "tL": [16, 0, 0]},
	"peak": {"pr": [0, 6, 0], "ch": [0, 12, 0], "hd": [0, 2, 0], "hR": [0.08, -0.5, 0.06], "eR": [-0.4, -1, 0], "hL": [0.08, 0.5, 0.06], "eL": [-0.4, 1, 0], "fR": [-0.16, -0.14, 0.24], "tR": [50, 0, 0], "fL": [0.18, 0.13, 0.28], "tL": [10, 0, 0]},
	"fall": {"pel": [0, 0, 0.0], "pr": [0, -8, 0], "ch": [0, -2, 0], "hd": [0, 16, 0], "hR": [0.02, -0.42, 0.34], "eR": [-0.2, -1, 0], "hL": [0.02, 0.42, 0.34], "eL": [-0.2, 1, 0], "fR": [0.08, -0.17, 0.06], "tR": [-14, -10, 0], "fL": [0.16, 0.17, 0.14], "tL": [-14, 10, 0]},
}
const TUCK := {"pr": [0, 30, 0], "ch": [0, 56, 0], "hd": [0, 50, 0], "hR": [0.24, -0.24, -0.26], "hL": [0.24, 0.24, -0.26], "fR": [0.24, -0.12, 0.42], "fL": [0.24, 0.12, 0.42], "tR": [20, 0, 0], "tL": [20, 0, 0]}
const AIR_DASH := {"pr": [0, 66, 0], "ch": [0, 74, 0], "hd": [0, 20, 0], "hR": [0.46, -0.16, 0.06], "eR": [0, -1, 0], "hL": [-0.34, 0.26, 0.1], "eL": [0, 1, 0], "fR": [-0.52, -0.1, 0.5], "fL": [-0.44, 0.1, 0.62], "tR": [80, 0, 0], "tL": [80, 0, 0], "sq": [-0.05]}
const LAND := {"pel": [0, 0, -0.17], "pr": [0, 14, 0], "ch": [0, 32, 0], "hd": [0, 6, 0], "hR": [0.1, -0.46, 0.0], "eR": [-0.3, -1, 0.3], "hL": [0.1, 0.46, 0.0], "eL": [-0.3, 1, 0.3], "fR": [-0.02, -0.2, 0], "fL": [0.08, 0.2, 0], "sq": [0.12]}
const LAND_K := {"ninja": 1.0, "tank": 0.55, "builder": 0.7, "hook": 1.0} # 짧은 다리는 덜 앉음
# 일어나기: 웅크림 → 섬
const GETUP := {"pel": [-0.04, 0, -0.22], "pr": [0, 30, 0], "ch": [0, 58, 0], "hd": [0, 40, 0], "hR": [0.28, -0.24, -0.34], "hL": [0.28, 0.24, -0.34], "fR": [-0.18, -0.16, 0], "tR": [40, 0, 0], "fL": [0.14, 0.16, 0], "sq": [0.06]}

# ---------- 걷기 (한 걸음 = 한 발, step 은 [느림, 빠름] 월드 m) ----------
#  stance 발이 바닥에 붙어 가는 거리 (m) · lift 뒤로 차 올림 · front 앞으로 넘길 때 높이 · bounce 통통 · lean 가슴 숙임 [느림, 빠름] · sway 골반 옆 옮김 · roll 뒤뚱 · twist 골반 돌림 · w 발 너비
const GAIT := {
	"ninja": {"step": [0.36, 0.74], "stance": 0.44, "lift": 0.24, "front": 0.2, "bounce": 0.06, "lean": [12.0, 40.0], "hip": 0.45, "sway": 0.012, "roll": 4.0, "twist": 12.0, "w": 0.075, "crouch": -0.06, "back": 1.0},
	"tank": {"step": [0.34, 0.66], "stance": 0.36, "lift": 0.13, "front": 0.13, "bounce": 0.06, "lean": [-2.0, 9.0], "hip": 0.4, "sway": 0.07, "roll": 15.0, "twist": 16.0, "w": 0.2, "crouch": 0.0, "back": 0.0},
}
const FULL_SPEED := 4.5 # 이 속도에서 가장 큰 걸음 (m/s)

static var _cache := {}


# 동작 표가 없는 캐릭터 (건축가·갈고리) 는 B2 전까지 닌자 동작을 빌림. 빌린 자세는 다리 길이·어깨 너비만큼 맞춤 (fit)
static func own(ch: String) -> String:
	return ch if BASE.has(ch) else "ninja"


# 빌린 자세 → 이 몸: 발·골반은 다리 길이 비율, 손은 어깨가 넓은 만큼 밖으로
static func fit(ch: String, q: PackedFloat32Array) -> PackedFloat32Array:
	var src := own(ch)
	if src == ch:
		return q
	var a: Dictionary = K.SHAPE[src]
	var b: Dictionary = K.SHAPE[ch]
	var leg: float = (b.thigh + b.shin) / (a.thigh + a.shin)
	var side: float = b.shoulderY - a.shoulderY
	for o in [0, 1, 2, 24, 25, 26, 27, 28, 29]:
		if q[o] > NO * 0.5:
			q[o] *= leg
	for o in [13, 16]:
		if q[o] > NO * 0.5:
			q[o] += -side if o == 13 else side
	return q


const SWAP := {"hR": "hL", "hL": "hR", "eR": "eL", "eL": "eR", "fR": "fL", "fL": "fR", "tR": "tL", "tL": "tR"}


static func _lay(out: PackedFloat32Array, d: Dictionary, mirror := false) -> void:
	for k in d:
		if not CH.has(k):
			continue
		var o: int = CH[SWAP.get(k, k) if mirror else k][0]
		var v: Array = d[k]
		for i in v.size():
			var x: float = deg_to_rad(float(v[i])) if ANG.has(k) else float(v[i])
			var j := i
			if mirror:
				match k:
					"sz", "st":
						j = i ^ 1
					"sq":
						pass
					"pr", "ch", "hd", "rig":
						x = x if i == 1 else -x
					"tR", "tL":
						x = x if i == 0 else -x
					"sh":
						x = x if i == 1 else -x
					_: # 자리·팔꿈치 쪽: 왼쪽 ↔ 오른쪽
						x = -x if i == 1 else x
			out[o + j] = x


# 자세 표 → 칸 배열 (안 적은 칸은 NO)
static func compile(d: Dictionary, mirror := false) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(N)
	out.fill(NO)
	_lay(out, d, mirror)
	return out


static func base(ch: String) -> PackedFloat32Array:
	var k := "b/" + ch
	if not _cache.has(k):
		_cache[k] = fit(ch, compile(BASE[own(ch)]))
	return _cache[k]


static func _c(key: String, d: Dictionary) -> PackedFloat32Array:
	if not _cache.has(key):
		_cache[key] = compile(d)
	return _cache[key]


# 동작 하나: {W, S, F (칸 배열 또는 null), run, rec, float}
static func move(ch: String, name: String) -> Dictionary:
	var key := "m/%s/%s" % [ch, name]
	if _cache.has(key):
		return _cache[key]
	var set_: Dictionary = MOVES[own(ch)]
	var m: Dictionary = DRAGGED if name == "hookDragged" else set_.get(name, set_.get("찌르기" if own(ch) == "ninja" else "주먹", {}))
	var mir := m.has("mir")
	if mir:
		m = set_[m.mir]
	var S := fit(ch, compile(m.S, mir))
	var out := {"S": S, "run": m.get("run", false), "rec": float(m.get("rec", 0.4)), "float": m.get("float", false)}
	# 준비·따라감에서 안 적은 칸은 타격 자세의 것을 안 씀 (밑 자세로) — 따라감은 타격 자세 위에 덮음
	out.W = fit(ch, compile(m.W, mir)) if m.has("W") else null
	var F := S.duplicate()
	for q in ["sz", "st"]:
		for j in CH[q][1]:
			F[CH[q][0] + j] = 1.0
	if m.has("F"):
		var over := fit(ch, compile(m.F, mir))
		for i in N:
			if over[i] > NO * 0.5:
				F[i] = over[i]
	out.F = F
	_cache[key] = out
	return out


static func has_move(ch: String, name: String) -> bool:
	return name == "hookDragged" or MOVES[own(ch)].has(name)


# a 를 b 쪽으로 w 만큼 (b 의 NO 칸은 그대로)
static func mix(a: PackedFloat32Array, b: PackedFloat32Array, w: float, feet := true) -> void:
	if w <= 0.0:
		return
	for i in N:
		if b[i] > NO * 0.5 and (feet or i < 24 or i >= 36):
			a[i] += (b[i] - a[i]) * w


static func ease01(u: float) -> float:
	var x := clampf(u, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func out3(u: float) -> float:
	var x := 1.0 - clampf(u, 0.0, 1.0)
	return 1.0 - x * x * x


# ---------- 걷기 ----------
static func step_len(ch: String, speed: float) -> float:
	var g: Dictionary = GAIT[own(ch)]
	return lerpf(g.step[0], g.step[1], clampf(speed / FULL_SPEED, 0.0, 1.2))


# 발 하나의 자리 (몸 단위, 진행 방향 dir 단위 벡터): ph 0~1, 바닥에 붙은 동안 정확히 간 만큼 뒤로
static func foot_at(ch: String, ph: float, speed: float, sc: float) -> Dictionary:
	var g: Dictionary = GAIT[own(ch)]
	var step := step_len(ch, speed) / sc
	var L := minf(float(g.stance) / sc, step * 0.98)
	var s := L / (2.0 * step) # 바닥에 붙은 몫
	var k := clampf(speed / FULL_SPEED, 0.15, 1.1)
	if ph < s:
		var u := ph / s
		return {"x": L * (0.5 - u), "z": 0.0, "pitch": lerpf(-10.0, 22.0, u) * k, "down": true}
	var v := (ph - s) / (1.0 - s)
	var e := v * v * (3.0 - 2.0 * v)
	var x := lerpf(-L * 0.5, L * 0.5, e) - sin(PI * minf(1.0, v * 1.6)) * 0.1 * k + sin(PI * maxf(0.0, v * 2.0 - 1.0)) * 0.06 * k
	var z := (sin(PI * minf(1.0, v * 1.5)) * float(g.lift) + sin(PI * maxf(0.0, v * 1.7 - 0.7)) * float(g.front)) * k
	return {"x": x, "z": maxf(0.0, z), "pitch": lerpf(70.0, -14.0, ease01(v * 1.25)) * k, "down": false}


# 걷는 자세를 q 에 씀. ph = 오른발 걸음 (0~1), dir = 몸 기준 가는 쪽, speed m/s
static func walk(ch: String, q: PackedFloat32Array, ph: float, speed: float, dir: Vector2) -> void:
	var g: Dictionary = GAIT[own(ch)]
	var sc: float = K.SHAPE[ch].scale
	var k := clampf(speed / FULL_SPEED, 0.0, 1.1)
	var back := dir.x < -0.3
	var fr := foot_at(ch, ph, speed, sc)
	var fl := foot_at(ch, fmod(ph + 0.5, 1.0), speed, sc)
	# 골반은 가는 쪽으로 돌아가고 (뒤로 가면 반대로 접음) 가슴은 앞을 봄
	var turn := atan2(dir.y, dir.x)
	if back:
		turn = wrapf(turn + PI, -PI, PI)
	turn = clampf(turn, -1.15, 1.15) * k
	var perp := Vector2(-sin(turn), cos(turn))
	for i in 2:
		var f: Dictionary = fl if i else fr
		var o := 27 if i else 24
		var side := (1.0 if i else -1.0) * float(g.w)
		q[o] = dir.x * f.x + perp.x * side
		q[o + 1] = dir.y * f.x + perp.y * side
		q[o + 2] = f.z
		var t := 33 if i else 30
		q[t] = deg_to_rad(f.pitch) * (0.4 if back else 1.0)
		q[t + 1] = turn + deg_to_rad(6.0 if i else -6.0)
		q[t + 2] = 0.0
	var step := step_len(ch, speed) / sc
	var s := minf(float(g.stance) / sc, step * 0.98) / (2.0 * step)
	var w := TAU * (ph - s * 0.5) # 0 = 오른발이 몸 밑을 지남
	var lean := deg_to_rad(lerpf(g.lean[0], g.lean[1], k)) * (-0.25 if back else maxf(0.3, dir.x))
	var tw := deg_to_rad(g.twist) * k
	var rl := deg_to_rad(g.roll) * k
	q[0] = 0.0
	q[1] = -cos(w) * float(g.sway) * k # 디딘 발 쪽으로 무게
	q[2] = float(g.crouch) * k - cos(w * 2.0) * float(g.bounce) * k
	q[3] = -cos(w) * rl
	q[4] = lean * float(g.hip)
	q[5] = turn + sin(w) * -tw * (-1.0 if back else 1.0)
	q[6] = cos(w) * rl * 0.9
	q[7] = lean + absf(sin(w)) * 0.05 * k
	q[8] = turn * 0.25 + sin(w) * tw * 1.3 * (-1.0 if back else 1.0)
	q[9] = -cos(w) * rl * 0.5
	q[10] = lean * 0.12 + cos(w * 2.0 + 0.8) * 0.05 * k
	q[11] = 0.0
	var sw := sin(w) # + = 오른발이 뒤
	if own(ch) == "ninja":
		var b := k * float(g.back) if not back else 0.0
		# 빠르면 두 팔을 뒤로 흘림, 느리면 가드한 채 까딱
		var run := [Vector3(-0.36, -0.2 , -0.03 + 0.03 * sw), Vector3(-0.36, 0.2, -0.03 - 0.03 * sw)]
		var slow := [Vector3(0.17 + 0.1 * sw, -0.18, -0.06), Vector3(0.2 - 0.1 * sw, 0.16, -0.03)]
		for i in 2:
			var h: Vector3 = (slow[i] as Vector3).lerp(run[i], smoothstep(0.35, 0.85, b))
			for j in 3:
				q[(15 if i else 12) + j] = h[j]
		var e := smoothstep(0.35, 0.85, b)
		q[18] = lerpf(-0.3, 0.2, e)
		q[19] = -1.0
		q[20] = lerpf(-1.0, 0.7, e)
		q[21] = q[18]
		q[22] = 1.0
		q[23] = q[20]
	else:
		q[12] = 0.16 + 0.34 * sw * k # 오른팔은 크게 휘젓고 방패는 앞에 듦
		q[13] = -0.68 + 0.12 * maxf(0.0, sw)
		q[14] = -0.22 + 0.1 * absf(sw) * k
		q[15] = 0.34 - 0.16 * sw * k
		q[16] = 0.5
		q[17] = -0.24 - 0.05 * cos(w * 2.0) * k
		q[39] = deg_to_rad(36.0 - 14.0 * sw * k)
		q[40] = deg_to_rad(-6.0)
		q[41] = deg_to_rad(8.0) + cos(w) * rl * 1.4


# ---------- 서기: 숨쉬기·들썩, 가끔 버릇 ----------
static func idle(ch: String, q: PackedFloat32Array, t: float, since: float) -> void:
	if own(ch) == "ninja":
		var b := sin(t * 7.0)
		q[2] += -0.012 + 0.014 * b
		q[7] += 0.02 * sin(t * 7.0 - 0.7)
		q[14] += 0.014 * sin(t * 7.0 - 1.1)
		q[17] += 0.014 * sin(t * 7.0 - 1.6)
		q[12] += 0.012 * sin(t * 3.5)
		q[15] += 0.012 * sin(t * 3.5 + 2.0)
		var ph := fmod(since, 6.0) - 4.4 # 두리번
		if ph > 0.0:
			var e := ease01(ph * 5.0) * ease01((1.6 - ph) * 4.0)
			q[11] += deg_to_rad(52.0 if ph < 0.8 else -52.0) * e
			q[2] -= 0.05 * e
			q[7] += 0.12 * e
	else:
		var b := sin(t * 2.6)
		q[2] += 0.008 * b
		q[7] += 0.025 * b
		q[6] += 0.02 * sin(t * 1.3)
		q[14] += 0.02 * sin(t * 2.6 - 0.8)
		q[17] += 0.016 * sin(t * 2.6 - 1.2)
		q[9] += 0.03 * sin(t * 1.3 + 0.6)
		var ph := fmod(since, 6.5) - 4.2 # 양동이가 흘러내려 눈을 덮음 → 손으로 밀어 올림
		if ph > 0.0:
			var dn := ease01(ph * 1.4) * (1.0 if ph < 1.35 else 0.0)
			var hand := ease01((ph - 0.6) * 4.0) * ease01((2.2 - ph) * 4.0)
			q[10] += 0.36 * dn - 0.2 * ease01((ph - 1.35) * 12.0) * ease01((2.1 - ph) * 4.0)
			var h := Vector3(0.44, -0.24, 0.24) if ph < 1.35 else Vector3(0.4, -0.26, 0.46)
			for j in 3:
				q[12 + j] = lerpf(q[12 + j], h[j], hand)
			q[18] = lerpf(q[18], 0.2, hand)
			q[20] = lerpf(q[20], -0.5, hand)


# ---------- 공중 ----------
static func air(ch: String, q: PackedFloat32Array, vz: float, t: float) -> void:
	var r := ease01(vz / 5.0)
	var f := ease01(-vz / 5.0)
	mix(q, _c("a/peak", AIR.peak), 1.0)
	mix(q, _c("a/rise", AIR.rise), r)
	mix(q, _c("a/fall", AIR.fall), f)
	for i in 2: # 떨어지는 동안 허우적
		var o := 15 if i else 12
		q[o] += sin(t * 15.0 + i * PI) * 0.16 * f
		q[o + 2] += cos(t * 15.0 + i * PI) * 0.1 * f
	if ch == "tank": # 짧은 팔다리: 어깨가 넓고 (손이 통에 안 박히게) 다리를 덜 접음
		q[13] -= 0.26
		q[16] += 0.26
		q[25] -= 0.1
		q[28] += 0.1
		q[26] *= 0.55
		q[29] *= 0.55
		q[39] = deg_to_rad(66.0)
		q[40] = deg_to_rad(-20.0)


# 넓은 몸: 닌자 기준으로 적은 자세 (웅크림·착지…) 의 손·발을 밖으로
static func widen(ch: String, p: PackedFloat32Array) -> PackedFloat32Array:
	if ch != "tank":
		return p
	var q := p.duplicate()
	for o in [12, 15]:
		if q[o + 1] > NO * 0.5:
			q[o + 1] += -0.26 if o == 12 else 0.26
	for o in [24, 27]:
		if q[o + 1] > NO * 0.5:
			q[o + 1] += -0.1 if o == 24 else 0.1
			q[o + 2] *= 0.6
	return q


static func wide(ch: String, key: String, d: Dictionary) -> PackedFloat32Array:
	var k := "w/%s/%s" % [ch, key]
	if not _cache.has(k):
		_cache[k] = widen(ch, compile(d))
	return _cache[k]


# ---------- 공격: from = 동작을 시작할 때의 자세, q = 지금 밑 자세 → 이번 프레임 자세 (q 를 바꿈) ----------
# 준비: 앞 60% 에 준비 자세로 확 들어가고 나머지는 조금 더 당김. 타격: 곧바로 타격 자세. 회복: 따라감 → 밑 자세
static func act_pose(ch: String, a: Dictionary, from: PackedFloat32Array, q: PackedFloat32Array) -> void:
	if a.phase == "broken":
		var w: float = ease01(a.u * 9.0) * (1.0 - ease01((a.u - 0.4) / 0.6))
		mix(q, wide(ch, "broken", BROKEN), w)
		return
	var m := move(ch, a.move)
	var feet: bool = not m.run
	var bas := q.duplicate()
	match a.phase:
		"wind":
			var w := out3(a.u / 0.6)
			for i in N:
				q[i] = lerpf(from[i], bas[i], w)
			if m.W != null:
				mix(q, m.W, w * (0.93 + 0.12 * ease01((a.u - 0.5) * 2.0)), feet)
		"strike":
			mix(q, m.S, 1.0, feet)
			# 늘어난 주먹·팔은 처음 두 프레임만 크게, 그 뒤 반쯤
			var k: float = 1.0 - 0.55 * ease01((float(a.get("age", 0.0)) - K.SMEAR_S) / 0.03)
			for i in range(42, 48):
				q[i] = 1.0 + (q[i] - 1.0) * k
		"rec":
			mix(q, m.S, 1.0, feet)
			mix(q, m.F, out3(a.u / 0.3), feet)
			var w := ease01((a.u - 0.3) / 0.7)
			for i in N:
				var tgt := bas[i]
				if i >= 36 and i < 39:
					tgt = roundf(q[i] / TAU) * TAU # 한 바퀴 돈 뒤엔 가까운 바퀴로
				q[i] = lerpf(q[i], tgt, w)


# ---------- 도발·승리 ----------
static func timeline(ch: String, kind: String, q: PackedFloat32Array, t: float, end: float) -> void:
	var P: Dictionary = POSES[own(ch)][kind]
	var ks: Array = P.keys
	var last: float = ks[ks.size() - 1][0]
	var tt := t
	var first := 0
	for i in ks.size():
		if ks[i][0] >= P.loop - 1e-4:
			first = i
			break
	if t > last:
		tt = P.loop + fmod(t - last, last - P.loop + 0.16) # 마지막 → 되풀이 첫 자세로 0.16초
	var bas := q.duplicate()
	var acc := q.duplicate()
	var prev := q.duplicate()
	var t0 := 0.0
	for i in ks.size():
		prev = acc.duplicate()
		mix(acc, _c("p/%s/%s/%d" % [ch, kind, i], ks[i][1]), 1.0)
		if tt <= ks[i][0]:
			_blend(q, prev, acc, ease01((tt - t0) / (ks[i][0] - t0)))
			break
		t0 = ks[i][0]
		if i == ks.size() - 1:
			var lp := bas.duplicate()
			for j in first + 1:
				mix(lp, _c("p/%s/%s/%d" % [ch, kind, j], ks[j][1]), 1.0)
			_blend(q, acc, lp, ease01((tt - last) / 0.16))
	if is_finite(end):
		_blend(q, q.duplicate(), bas, ease01((t - (end - 0.22)) / 0.22))


static func _blend(q: PackedFloat32Array, a: PackedFloat32Array, b: PackedFloat32Array, w: float) -> void:
	for i in N:
		q[i] = lerpf(a[i], b[i], w)


static func emote(ch: String, n: int, q: PackedFloat32Array, t: float) -> void:
	if n < 0 or n >= EMOTES.size():
		return
	var E: Dictionary = EMOTES[n]
	var k := 0.5 - 0.5 * cos(PI * t / float(E.s))
	var a := wide(ch, "e%da" % n, E.a)
	var b := wide(ch, "e%db" % n, E.b)
	var w := ease01(t / 0.15)
	mix(q, a, w)
	mix(q, b, w * k)


# ---------- 스프링 (칸마다 빠르기) ----------
static var _w := PackedFloat32Array()
static var _z := PackedFloat32Array()


static func spring(p: PackedFloat32Array, v: PackedFloat32Array, t: PackedFloat32Array, dt: float) -> void:
	if _w.is_empty():
		_w.resize(N)
		_z.resize(N)
		for key in CH:
			var s: Array = K.SPRING.get(key, K.SPRING.pel)
			for i in CH[key][1]:
				_w[CH[key][0] + i] = s[0]
				_z[CH[key][0] + i] = s[1]
	var n := maxi(1, ceili(dt / 0.009))
	var h := dt / n
	for i in N:
		var x := p[i]
		var u := v[i]
		var g := t[i]
		var kk := _w[i] * _w[i]
		var c := 2.0 * _z[i] * _w[i]
		for j in n:
			u += (kk * (g - x) - c * u) * h
			x += u * h
		p[i] = x
		v[i] = u


# ---------- IK ----------
# 두 마디 (l1, l2) 로 root → target. pole = 가운데 관절이 나올 쪽. 돌려줌 [위 마디 회전 (−z 가 마디 방향, +x 로 굽음), 굽은 각, 늘어난 배율]
static func ik(root: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3, max_st: float) -> Array:
	var d := target - root
	var len := d.length()
	if len < 1e-4:
		d = Vector3(0, 0, -1)
		len = 1e-4
	var n := d / len
	var full := (l1 + l2) * 0.998
	var st := 1.0
	if len > full:
		st = clampf(len / full, 1.0, max_st)
		len = minf(len, full * st)
	var a := l1 * st
	var b := l2 * st
	len = maxf(len, absf(a - b) + 0.02)
	var pp := pole - n * pole.dot(n)
	if pp.length() < 1e-3:
		pp = Vector3(1, 0, 0) - n * n.x if absf(n.x) < 0.9 else Vector3(0, 0, 1) - n * n.z
	pp = pp.normalized()
	var ca := clampf((a * a + len * len - b * b) / (2.0 * a * len), -1.0, 1.0)
	var sa := sqrt(maxf(0.0, 1.0 - ca * ca))
	var u := n * ca + pp * sa # 위 마디 방향
	var ang := PI - acos(clampf((a * a + b * b - len * len) / (2.0 * a * b), -1.0, 1.0))
	var x := -(pp * ca - n * sa) # 굽는 쪽 = pole 반대
	var z := -u
	return [Basis(x, z.cross(x), z), ang, st]


static func rot(r: float, p: float, y: float) -> Basis:
	return Basis(Vector3(0, 0, 1), y) * Basis(Vector3(0, 1, 0), p) * Basis(Vector3(1, 0, 0), r)
