"""D195 门禁：不许再出现「静默换路线」型兜底。

背景（D195）：`sync_service` 与 `dialogue_service` 里原先各有一处
`... or "route_A"` —— 事件里没有 route_id、用户表上也没有 route_id 时，
系统会**默默把数据记到路线 A**。用户学的可能是 C，掌握度却写进 A：
不报错、不提示，查起来只能靠猜。

口径：路线只能来自「事件自带 → 测试归属 → 知识点所属路线」，
推不出就跳过（`no_route`）或直接不写（`route_id` 为空不落库），绝不许填默认值。
"""
from __future__ import annotations

import re
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
SERVICES = BACKEND / "services"

# 「把某个具体路线当默认值」的写法，含三元表达式的 else 分支
DEFAULT_ROUTE = re.compile(r"""or\s+["']route_[ABC]["']|else\s+["']route_[ABC]["']""")


def _strip_comments(src: str) -> str:
    out = []
    for line in src.split("\n"):
        out.append(line.split("#")[0])
    return "\n".join(out)


def test_no_silent_default_route_in_services() -> None:
    hits = []
    for f in sorted(SERVICES.glob("*.py")):
        code = _strip_comments(f.read_text(encoding="utf-8"))
        for m in DEFAULT_ROUTE.finditer(code):
            line_no = code[: m.start()].count("\n") + 1
            hits.append(f"{f.name}:{line_no}  {m.group(0)}")
    assert not hits, "发现静默默认路线兜底（D195 红线）：\n" + "\n".join(hits)


def test_sync_skips_events_without_route() -> None:
    src = (SERVICES / "sync_service.py").read_text(encoding="utf-8")
    assert '"no_route"' in src, "sync_service 必须把没有路线的推送显式标成 no_route 跳过"
    assert "skipped" in src, "跳过的推送要进 skipped 回包，不能悄悄丢"


def test_dialogue_infers_route_from_node() -> None:
    src = (SERVICES / "dialogue_service.py").read_text(encoding="utf-8")
    assert "_route_of_node(" in src, "对话写掌握度前必须能按知识点反推路线"
    # 反推函数必须真的查知识点归属，而不是又给一个常量
    body = src.split("def _route_of_node(", 1)[1].split("\ndef ", 1)[0]
    # 先剥注释：注释里会写「以前是 or route_A」这类说明（D194 教训）
    code = _strip_comments(body)
    assert "get_node" in code or "KNOWLEDGE_NODES" in code
    assert "route_A" not in code, "反推函数里不许出现写死的路线名"
