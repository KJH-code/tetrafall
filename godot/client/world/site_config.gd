# 공사장 맵 수치·색 (W2, docs/remake/design-2.md '공사장'). 그리기 world/site_view.gd · 배경 world/site_city.gd · 시멘트 shaders/cement.gdshader. 색 0xRRGGBB, 길이는 칸
# 색은 다섯 덩어리: 하늘 (옅은 파랑) · 철골 (노랑) · 안전망 (주황) · 거푸집 (나무색) · 시멘트와 뼈대 건물 (회보라)
extends RefCounted

const MAP := "site" # 서버 맵 id

# 하늘: 옥상 (노랑·주황) 과 한눈에 다르게. 칸 이름은 core/print_config.gd SKY_LOOK 과 같음
const SKY := {"base": 0xd2edf0, "dot": 0x57b4d8}

# 바닥 = 시멘트를 붓기 전 철근 바닥: 두 칸 색 · 옆면 · 칸 줄마다 녹슨 철근 (bar 폭, 그 옆 먹 그늘 폭, 묶은 자리 knot)
const FLOOR := {"a": 0xb4b1b8, "b": 0xaaa7b0, "rim": 0x8d83a0, "rust": 0xa85c44, "bar": 0.055, "under": 0.03, "knot": 0.075}

# 철골 단: beam 보 높이 · foot 아래 보 높이 · post 기둥 굵기 · brace 살 굵기 · back 안쪽 그늘이 들어간 깊이 · plank 한 칸에 발판 몇 장 · plank_h 두께 · gap 발판 틈
#   mark 꼭대기 테 (노랑·먹 빗금) 폭
const STEEL := {"yellow": 0xf4bd22, "yellow_dark": 0xc98a1c, "void": 0x4a3f74, "plank": [0xd8c8a4, 0xcdbb95], "gap_col": 0x6a5a58,
	"beam": 0.2, "foot": 0.12, "post": 0.13, "brace": 0.05, "back": 0.16, "plank_n": 2, "plank_h": 0.08, "gap": 0.02, "mark": 0.24, "stripe": [0xffd400, 0x2a2440]}

# 거푸집 벽 (한 층 = 1칸, 층을 쌓음): ply 합판 (번갈아) · rib 각목 · tie 폼타이 자국 · walk 벽 위 발판 · panel 합판 한 장의 폭 (칸) · tie_r 자국 반지름 · in_ 안쪽 면이 칸 안으로 들어간 양
const WALL := {"ply": 0xd9a866, "ply_b": 0xcf9b58, "rib": 0xa8743f, "seam": 0x5a3f3a, "tie": 0x4d3a42, "outer": 0xb98a55, "panel": 2.0, "tie_r": 0.05, "in_": 0.02, "seam_w": 0.014, "rib_h": 0.12,
	"grow_ms": 420.0} # 벽이 한 칸 자랄 때 밀려 올라오는 시간

# 벽 위 안전망 (비쳐 보임): at 안쪽 면에서 · top 윗대 높이 · pipe 굵기 · every 기둥 사이 (칸)
#   cells 칸마다 그물눈 · line 줄 굵기 [px, 칸] · a 진하기 · far 멀어서 뭉개질 때의 옅은 색 비율 · outside 벽 밖에서 볼 때 [진하기, 줄 폭 배율]
const NET := {"col": 0xf2701e, "pipe": 0x8b86a0, "at": 0.2, "top": 0.97, "pipe_r": 0.045, "every": 2, "cells": [5.0, 7.0], "line": [1.6, 0.05], "a": 0.92, "far": 0.5, "outside": [0.55, 0.4]}

const DRUM := {"col": 0x4f8fa6, "band": 0x35657f, "lid": 0x7fb0bd, "mark": 0xf0c93a, "r": 0.42, "seg": 10}

# 시멘트: seg 한 칸을 몇으로 나눔 (그래픽 낮춤 seg_low)
#   amp 출렁임 높이 [평소, 오를 때] · drift 기어가는 빠르기 [평소, 오를 때] · shade 덩어리 경사를 과장해 그늘 점을 만드는 배율 · lump 덩어리 크기 (1칸에 몇)
#   stroke 먹선 물결: [굵기 px, 있을 자리 문턱] · stone 자갈: [1칸에 몇 줄, 있을 확률, 반지름 작은·큰 (칸)] · edge 닿는 먹선 [px, 칸]
#   smear 벽·단에 들러붙은 자국: [보통 높이, 들쭉날쭉] · body 잠긴 몸 둘레: [파인 자리 반지름, 바깥 반지름, 테두리 높이, 표면 위로 남길 키 (몸 1.6 가운데 발부터)]
#   ease 표면 흔들림·파인 자리가 바뀌는 빠르기 (1/초)
const CEMENT := {"col": 0x7f7788, "low": 0x736a7f, "high": 0x918999, "ink": 0x2a2440, "stone": 0xa59da8,
	"seg": 3, "seg_low": 2, "amp": [0.05, 0.1], "drift": [0.05, 0.32], "shade": 1.5, "lump": 0.78,
	"stroke": [3.0, 0.42], "stone_k": [2.3, 0.3, 0.025, 0.065], "edge": [2.2, 0.035], "smear": [0.1, 0.2], "body": [0.44, 0.95, 0.12, 0.92], "ease": 7.0, "bodies": 8, "hide": -0.45}

# 펌프카 호스 (판 모퉁이 위): z 호스 끝 높이 · r 쏟아지는 기둥 반지름 [위, 아래] · mound 떨어지는 자리의 [높이, 반지름]
const POUR := {"z": 6.5, "r": [0.17, 0.5], "mound": [0.4, 1.3]}

# 다음 높이 점선·눈금자: dash 점선 [길이, 빈 곳] · h 굵기 [평소, 예고] · warn_ms 오르기 이만큼 전부터 예고 (ConfigMaps.cs SITE_WARN_MS) · blink_ms 깜빡임 한 번
#   rod 눈금자 폭 · tick 눈금 간격 · off 벽에서 띄우는 거리
const MARK := {"dash": [0.34, 0.22], "h": [0.045, 0.13], "calm": 0x5a3f3a, "warn": 0xe5402f, "paper": 0xfffdf5, "warn_ms": 2000.0, "blink_ms": 400.0,
	"rod": 0.46, "tick": 0.2, "off": 0.025, "rod_col": [0xe5402f, 0xf6f0e4]}

const BUILD_MS := 5.0 # 동네를 나눠 지을 때 한 프레임에 쓰는 시간 (world/site_view.gd)

# 배경 (메시 하나, 표면 둘): seed · depth 우리 층에서 땅까지 · frame 짓다 만 건물 줄 [판 끝에서 거리, 폭, 채 수, 꼭대기 높이, 한 변, 색 단계]
#   floor_h 층 높이 · slab 층판 두께 · col 기둥 굵기 · rebar 철근 높이 · net_p 안전망을 두른 층의 비율
#   crane 타워크레인 [판 가운데에서 (판 끝 기준) x, y, 기둥 높이, 팔 방향 (도), 팔 길이, 색 번호, 크기]
const CITY := {"seed": 23, "depth": 15.0, "size": 170.0, "dirt": 0xb8a08e, "dirt_dark": 0xa28b7b, "road": 0xa58fae, "tones": [0x8379a4, 0x968cb2, 0xaaa6c4, 0xb4c9d8],
	"near": [9.0, 5.0, 7, [-3.0, 5.5], [6.5, 9.5], 0.08], "mid": [22.0, 9.0, 9, [5.0, 15.0], [8.0, 12.0], 0.42], "far": [46.0, 18.0, 16, [4.0, 15.0], [9.0, 16.0], 0.92],
	"floor_h": 3.1, "slab": 0.42, "col": 0.5, "rebar": 1.5, "net_p": 0.22, "net": 0xf2701e, "wire": 0x2a2440, "rust": 0x9c5548,
	"cranes": [[25.0, 17.0, 17.0, 172.0, 20.0, 1, 1.15], [-7.0, 34.0, 15.5, 14.0, 21.0, 0, 1.25], [-15.0, -17.0, 15.0, 100.0, 15.0, 0, 0.95], [27.0, -14.0, 19.0, 160.0, 17.0, 1, 1.1]],
	"crane_col": [0xf4bd22, 0xe8702a], "cloud": 0xfffdf5, "cloud_edge": 0xe3f0f2,
	"clouds": [[20.0, 78.0, 24.0, 15.0], [75.0, 84.0, 31.0, 19.0], [140.0, 80.0, 22.0, 13.0], [205.0, 84.0, 29.0, 17.0], [262.0, 80.0, 23.0, 15.0], [318.0, 86.0, 32.0, 18.0]], # 방향 (도)·거리·높이·폭
	"ink_px": 1.3, "flat": Vector2(1.1, 1.18)}
