extends RefCounted
# 만들어진 파일 — 고치지 않음. 원본은 godot/server/src/Tetrafall.Core/Cards.cs
# 다시 만들기: (godot/server 에서) dotnet run --project src/Tetrafall.Trace -- cards --gd ../client/core/cards.gd

const CARDS := {
	"fist": {"name": "왕주먹", "desc": ["주먹이 커져 더 멀리 날림. 대신 다음 주먹이 조금 느림", "주먹이 더 커짐. 스치기만 해도 날아감"]},
	"bean": {"name": "콩알", "desc": ["작아져서 빠르고 잘 안 맞음. 대신 더 멀리 날아감", "더 작고 더 빠름. 맞으면 더 멀리"]},
	"spring": {"name": "스프링 신발", "desc": ["높이 뜀. 세게 밟으면 둘레가 튕겨 나감", "지붕 위까지 뜀. 밟는 힘도 커짐"]},
	"weight": {"name": "10톤 엉덩이", "desc": ["덜 날아감. 대신 느리고 2단 점프를 못 함", "거의 안 날아감. 더 느림"]},
	"fart": {"name": "방귀 대시", "desc": ["대시가 자주 나가고 뒤에 있던 사람이 날아감", "대시를 세 번까지. 방귀도 더 독함"]},
	"duck": {"name": "오리 튜브", "desc": ["판마다 한 번, 떨어져도 꽥 하고 튀어 오름", "판마다 두 번 튀어 오름"]},
	"pot": {"name": "냄비 모자", "desc": ["블록에 깔려도 텅! 두 번까지 막고 둘레를 날림", "네 번까지 막음. 더 세게 튕겨 냄"]},
	"echo": {"name": "메아리 주먹", "desc": ["주먹을 낸 자리에서 한 박자 뒤 또 한 대", "두 대 더, 처음 주먹만큼 셈"]},
	"magnet": {"name": "거꾸로 주먹", "desc": ["맞은 사람이 내 등 뒤로 날아감", "거꾸로 더 세게 날아감"]},
	"balloon": {"name": "풍선 주먹", "desc": ["맞힐 때마다 풍선이 달려 몸이 둥실 뜸", "풍선이 오래 가고 더 멀리 떠내려감"]},
	"plant": {"name": "화분 배달", "desc": ["세게 맞은 사람 머리 위로 화분이 떨어짐", "화분 세 개가 잇달아 떨어짐"]},
	"swap": {"name": "바꿔치기", "desc": ["판마다 한 번, 떨어질 때 나를 친 사람과 자리 바꿈. 대신 잠깐 어질어질", "판마다 두 번 바꿈"]},
}

const ORDER := ["fist", "bean", "spring", "weight", "fart", "duck", "pot", "echo", "magnet", "balloon", "plant", "swap"]
