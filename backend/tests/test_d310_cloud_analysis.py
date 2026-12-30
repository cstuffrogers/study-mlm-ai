# -*- coding: utf-8 -*-
"""D310 云端对话分析：鉴权/同意/证据口径/归并/根因。"""
from __future__ import annotations

from fastapi.testclient import TestClient

from app import app
from services.analysis_service import analyze_dialogues, analyze_message

client = TestClient(app)
DEV = "323e4567-e89b-42d3-a456-426614174002"


def _token() -> str:
    r = client.post("/api/device/register", json={"device_id": DEV})
    assert r.status_code == 200
    return r.json()["token"]


def _post(body: dict, token: str | None = None, auth: str | None = None):
    headers = {}
    if token is not None:
        headers["Authorization"] = f"Bearer {token}"
    if auth is not None:
        headers["Authorization"] = auth
    return client.post("/api/analyze/dialogue", json=body, headers=headers)


def _dlg(i: int, content: str, role: str = "user") -> dict:
    return {
        "id": f"d{i}",
        "messages": [
            {"role": "ai", "content": "这是固定回答，不应进入证据"},
            {"role": role, "content": content, "created_at": "2026-01-01T00:00:00Z"},
        ],
    }


def test_requires_identity_and_consent():
    r = _post({"consent": True, "dialogues": []})
    assert r.status_code == 401
    assert r.headers.get("www-authenticate") == "Bearer"
    tok = _token()
    r2 = _post({"consent": False, "dialogues": []}, token=tok)
    assert r2.status_code == 400
    assert "同意" in r2.json()["detail"]
    r3 = _post({"consent": True, "dialogues": [], "route_id": "route_A"}, token=tok)
    assert r3.status_code == 200
    d = r3.json()
    assert d["summary"]["dialogues"] == 0
    assert d["evidence"] == []
    assert d["updates"] == []
    assert d["next_step"] is not None


def test_only_user_messages_and_verbatim_hits():
    # AI 回答中概念再多也不产生证据
    a = analyze_message("什么是实践？")
    assert a["level"] == "exposure"
    ai_only = {
        "id": "d-ai",
        "messages": [{"role": "ai", "content": "实践就是人的本质，社会关系的总和"}],
    }
    out = analyze_dialogues([ai_only])
    assert out["evidence"] == []
    assert out["concepts"] == []
    # 用户原话提到「实践」→ 命中节点；没有任何概念字面出现 → 概念空
    out2 = analyze_dialogues([_dlg(1, "我想问一下实践")])
    assert [s["node_id"] for s in out2["evidence"]] == ["kn_practice"]
    assert out2["evidence"][0]["dialogue_id"] == "d1"
    assert out2["evidence"][0]["quote"] == "我想问一下实践"


def test_levels_and_misconception_statement_only():
    recog = analyze_message("我的理解是，人的本质就是社会关系的总和")
    assert recog["level"] == "recognition"
    assert all(m["direction"] == "positive" for m in recog["matches"])
    app = analyze_message("比如在工厂里，实践就是改造世界的物质活动")
    assert app["level"] == "application"
    mc = analyze_message("我觉得人的本质就是抽象人性")
    assert mc["level"] == "misconception"
    assert any(m["direction"] == "negative" for m in mc["matches"])
    # 提问句不算用户自己的误解
    q = analyze_message("人的本质就是抽象人性吗？")
    assert q["level"] != "misconception"
    # 否定/纠错语境不算误解
    neg = analyze_message("人的本质不是抽象人性，这种说法错误")
    assert neg["level"] != "misconception"


def test_merge_needs_two_dialogues_and_is_only_up():
    content = "我的理解是，人的本质就是社会关系的总和"
    one = analyze_dialogues([_dlg(1, content)], mastery={"kn_practice": {"score": 0.95}})
    assert one["updates"] == []
    assert one["summary"]["updated_nodes"] == 0
    base = {
        "kn_practice": {"score": 0.95, "level": "proficient", "basis": {"accuracy": 1.0}},
        "kn_socialsum": {"score": 0.2, "level": "beginner", "basis": {"accuracy": 0.2}},
    }
    two = analyze_dialogues(
        [_dlg(1, content), _dlg(2, content)], mastery=base
    )
    assert len(two["updates"]) >= 1
    upd = {u["node_id"]: u for u in two["updates"]}["kn_socialsum"]
    assert upd["score_after"] > upd["score_before"]
    assert upd["dialogues"] == 2
    assert 0 < upd["dialogue"] <= 0.5
    assert upd["quotes"][0]["dialogue_id"] in {"d1", "d2"}
    # 全部对话证据叠加也只到上限 0.5，不会凭 5 段聊天跳到 proficient
    many = analyze_dialogues(
        [_dlg(i, content) for i in range(1, 7)], mastery={}
    )
    for u in many["updates"]:
        assert u["dialogue"] <= 0.5
        assert u["score_after"] <= 0.5
    # 已有更高 dialogue 权重的记录不被降低
    high = {"kn_socialsum": {"score": 0.59, "level": "familiar", "basis": {"dialogue": 0.5}}}
    same = analyze_dialogues([_dlg(1, content), _dlg(2, content)], mastery=high)
    assert not any(u["node_id"] == "kn_socialsum" for u in same["updates"])


def test_root_cause_prefers_foundation_gap_and_pii_masked():
    base = {
        "kn_practice": {"score": 0.95, "level": "proficient"},
        "kn_humannature": {"score": 0.3, "level": "beginner"},
        "kn_socialsum": {"score": 0.2, "level": "beginner"},
    }
    out = analyze_dialogues(
        [_dlg(1, "我对人的本质的理解是，人的本质就是社会关系的总和")], mastery=base
    )
    assert out["root_cause"]["node_id"] in {
        "kn_humannature",
        "kn_socialsum",
        "kn_object_activity",
        "kn_intuition",
        "kn_secbasis",
        "kn_cishixing",
        "kn_rev_practice",
    }
    # 只有根因节点未达标时锁定它
    full = {
        "kn_practice": {"score": 0.95, "level": "proficient"},
        "kn_humannature": {"score": 0.3, "level": "beginner"},
        "kn_socialsum": {"score": 0.9, "level": "proficient"},
    }
    out2 = analyze_dialogues(
        [_dlg(1, "我的理解是，人的本质就是社会关系的总和")], mastery=full
    )
    assert out2["root_cause"]["node_id"] == "kn_humannature"
    assert out2["next_step"]["section_id"] == "sec_A_02"
    # 个人信息在回传 quote 中脱敏
    pii = analyze_dialogues(
        [_dlg(1, "我的邮箱 a@b.com 和手机 13800138000，实践就是改造世界")]
    )
    q = pii["evidence"][0]["quote"]
    assert "a@b.com" not in q and "13800138000" not in q
    assert "[邮箱]" in q and "[手机号]" in q
