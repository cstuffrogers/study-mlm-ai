"""D277：AI 对话「加载对话轮次」设置（后端同口径）。

前端配置页的多轮上下文（离线/Flutter 路径）由 `local_dialogue.dart` 按
`LLM_HISTORY_ROUNDS` 装配；后端 WebSocket 路径必须同口径，否则两条链路
同一个开关两种行为：

  ① 默认 4 轮，状态接口回 `history_rounds`；
  ② 保存 0 是合法值（= 不带历史），上限 10，越界拒绝；
  ③ `PromptRenderer` 的会话历史长度跟着设置走（deque maxlen），
     新建连接即生效（不重启后端）；
  ④ 设为 0 时 prompt 里没有任何历史段落。
"""
from __future__ import annotations

import asyncio

import pytest

from api.legacy.llm_config_routes import ConfigIn, get_config, save_config
from fastapi import HTTPException
from core.prompt.renderer import (
    PromptRenderer,
    RAGContext,
    UserContext,
    DEFAULT_HISTORY_ROUNDS,
    MAX_HISTORY_ROUNDS,
)
from services import llm_config_service as svc


@pytest.fixture()
def isolated_config(tmp_path, monkeypatch):
    """隔离配置文件 + 环境变量（apply_to_environment 会直接写 os.environ）。"""
    monkeypatch.setattr(svc, "_CONFIG_PATH", tmp_path / ".llm_config.json")
    monkeypatch.setenv("LLM_HISTORY_ROUNDS", str(DEFAULT_HISTORY_ROUNDS))
    yield


def _status() -> dict:
    return asyncio.run(get_config())


def _save(**kw) -> dict:
    return asyncio.run(save_config(ConfigIn(**kw)))


def _render(rounds_turns: int) -> str:
    """按当前环境造一个 renderer，塞进 rounds_turns 轮历史后渲染。

    与 DialogueService 一致：历史由 renderer 持有，渲染时快照进 UserContext。
    """
    r = PromptRenderer()
    for i in range(rounds_turns):
        r.add_to_history(f"第{i + 1}轮问题", f"第{i + 1}轮回答")
    return r.render(
        UserContext(current_work="实践论", current_chapter="第一章", selected_text="",
                    user_question="那它呢", current_mode="explain",
                    session_history=list(r.session_history)),
        RAGContext(term_definitions=[], propositions=[], text_chunks=[], meta_rules=[]),
    ).full_prompt


def test_status_exposes_history_rounds_default_4(isolated_config):
    st = _status()
    assert st["history_rounds"] == DEFAULT_HISTORY_ROUNDS == 4


def test_save_keeps_chosen_rounds_and_applies_to_new_renderer(isolated_config):
    st = _save(history_rounds=6)
    assert st["history_rounds"] == 6
    assert _status()["history_rounds"] == 6

    r = PromptRenderer()
    assert r.session_history.maxlen == 6, "新连接（新对话）必须用设置里的轮数"
    for i in range(8):
        r.add_to_history(f"问{i}", f"答{i}")
    assert len(r.session_history) == 6


def test_zero_is_legal_and_drops_all_history(isolated_config):
    assert _save(history_rounds=0)["history_rounds"] == 0
    r = PromptRenderer()
    assert r.session_history.maxlen == 0
    r.add_to_history("上一轮问题", "上一轮回答")
    assert len(r.session_history) == 0

    prompt = r.render(
        UserContext(current_work="实践论", current_chapter="第一章", selected_text="",
                    user_question="那它呢", current_mode="explain",
                    session_history=list(r.session_history)),
        RAGContext(term_definitions=[], propositions=[], text_chunks=[], meta_rules=[]),
    ).full_prompt
    assert "最近对话" not in prompt and "前文摘要" not in prompt


@pytest.mark.parametrize("bad", [-1, 11, 99])
def test_out_of_range_rounds_rejected(isolated_config, bad):
    """接口层把 ValueError 转成 400，页面拿到的就是一条可读的报错。"""
    with pytest.raises(HTTPException) as ei:
        _save(history_rounds=bad)
    assert ei.value.status_code == 400
    assert "history_rounds" in str(ei.value.detail)


def test_history_longer_than_setting_is_dropped(isolated_config):
    _save(history_rounds=2)
    prompt = _render(4)
    assert "第1轮问题" not in prompt, "只保留最近 2 轮，更早的不该进 prompt"
    assert "第2轮问题" not in prompt
    assert "第3轮问题" in prompt and "第4轮问题" in prompt


def test_max_rounds_bounds_the_window(isolated_config):
    _save(history_rounds=MAX_HISTORY_ROUNDS)
    assert PromptRenderer().session_history.maxlen == MAX_HISTORY_ROUNDS
