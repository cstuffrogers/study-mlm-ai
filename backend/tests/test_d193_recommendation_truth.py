"""D193：「下一步推荐」不许说假话。

三件事：
1. **没测过 ≠ 掌握度低**。兜底分支原先把未评估节点（m_map 里没有 → 默认 0.0）当成
   `< 0.45` 的薄弱点，于是一个新用户打开 App 会被推荐「『某知识点』掌握度低，建议从
   该节专项开始」—— 他还没做过一道题。修法：只有「已评估且低于 0.45」才算薄弱，
   与 `mastery_service.compute_gating()` 的 `need_reinforce` 同口径。
2. **不许承诺产品里没有的入口**。全部达标时原文案说「可进入更高阶学习」，但本馆只有
   三条学习路线，达标后界面上没有任何「更高阶」入口（D185 红线）。
3. **推荐类型必须在界面上有对应的标签**。`rec_type` 是后端/单机引擎产出、前端
   `RecommendationCard` 消费的枚举；新增类型忘了加 `case` 就会掉进 default 显示「推荐」。
"""
from __future__ import annotations

import io
import re
import uuid
from pathlib import Path

import pytest

from services import recommendation_service as rec
from services.learning_startup import ensure_learning_ready

ROOT = Path(__file__).resolve().parents[2]
BACKEND_REC = ROOT / "backend" / "services" / "recommendation_service.py"
LOCAL_INSIGHT = ROOT / "frontend" / "lib" / "offline" / "local_insight.dart"
REC_CARD = ROOT / "frontend" / "lib" / "widgets" / "recommendation_card.dart"


def uid() -> str:
    return "t_" + uuid.uuid4().hex[:8]


def _read(p: Path) -> str:
    return io.open(p, encoding="utf-8").read()


@pytest.mark.asyncio
async def test_untested_section_is_not_reported_as_weak() -> None:
    """新用户没有任何掌握记录 → 推荐「起步」，而不是「掌握度低」。"""
    await ensure_learning_ready()
    u = uid()
    r = await rec.next_step(u, "route_A", None)
    assert r["rec_type"] in ("start", "next_section"), r
    assert "掌握度低" not in r["reason"], r
    assert r["target_section_id"], r


def _strip_comments(src: str) -> str:
    """去掉行内注释。注释里写「更高阶」这种反面描述不该被门禁当成违规。"""
    out = []
    for ln in src.splitlines():
        cut = len(ln)
        for mark in ("//", "#"):
            i = ln.find(mark)
            if i >= 0:
                cut = min(cut, i)
        out.append(ln[:cut])
    return "\n".join(out)


def test_all_done_copy_does_not_promise_a_higher_route() -> None:
    """「更高阶学习」在本馆不存在（只有三条路线），两端都不许这么写。"""
    for p in (BACKEND_REC, LOCAL_INSIGHT):
        src = _strip_comments(_read(p))
        assert "更高阶" not in src, f"{p.name} 里还有「更高阶」这种点不到的空承诺"
        assert "高阶" not in src, f"{p.name} 里还有「高阶」这种点不到的空承诺"


def test_frontend_handles_every_rec_type() -> None:
    """后端 4 种 + 单机 1 种（done）都要在卡片上有自己的标签与图标。"""
    backend_types = set(re.findall(r'"rec_type":\s*"(\w+)"', _read(BACKEND_REC)))
    local_types = set(re.findall(r"'rec_type':\s*'(\w+)'", _read(LOCAL_INSIGHT)))
    # 正则先抓不到就显式报错，否则空集会让下面两条子集断言白过。
    assert backend_types, "没能从后端提取 rec_type（正则失效？）"
    assert local_types, "没能从单机引擎提取 rec_type（正则失效？）"
    assert backend_types <= {"review", "reinforce", "start", "next_section"}
    assert local_types <= {"review", "reinforce", "start", "next_section", "done"}

    card = _read(REC_CARD)
    # 图标与标签各有一组 switch，标签组用中文文案，图标组用 Icons.*
    label_block = card[card.index("String get _tag"):]
    label_cases = set(re.findall(r"case '(\w+)':", label_block))
    icon_block = card[card.index("IconData get _icon"):card.index("String get _tag")]
    icon_cases = set(re.findall(r"case '(\w+)':", icon_block))
    need = backend_types | local_types
    assert need <= label_cases, f"这些推荐类型没有文案标签：{need - label_cases}"
    assert need <= icon_cases, f"这些推荐类型没有图标：{need - icon_cases}"
