"""云端对话分析 API（D310 / Phase 2）。

POST /api/analyze/dialogue
  需 `Authorization: Bearer <token>`（复用匿名设备身份）。
  body: {consent, route_id, dialogues:[{id, messages:[{role, content, ...}]}], mastery:{...}}
  返回: 证据流水、概念/知识点命中、可选的对话证据归并结果、根因与下一步建议。

隐私口径：
  · 必须显式 `consent: true`，否则拒绝；
  · 只在请求内存里处理，不把原始对话写入数据库；
  · 只服务端计算证据与建议，客户端本地掌握度不会被远程覆盖（updates 由客户端决定是否合并）。
"""
from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from api.device_routes import require_identity
from services import analysis_service

router = APIRouter()


class AnalyzeIn(BaseModel):
    consent: bool = False
    route_id: str = Field(default="route_A", max_length=40)
    dialogues: list[dict] = Field(default_factory=list)
    mastery: dict = Field(default_factory=dict)


@router.post("/dialogue")
def analyze_dialogue(body: AnalyzeIn, identity: dict = Depends(require_identity)) -> dict:
    if not body.consent:
        raise HTTPException(status_code=400, detail="需要先同意上传脱敏后的对话用于分析")
    try:
        analysis_service.validate_limit(body.dialogues, body.mastery)
        result = analysis_service.analyze_dialogues(
            body.dialogues, mastery=body.mastery, route_id=body.route_id or "route_A"
        )
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    # 只回显服务端身份 id，不把令牌/设备号带进分析结果
    result["user_id"] = identity["user_id"]
    return result
