"""匿名设备身份 API（Phase 2 最小身份层，D308）。

- POST /api/device/register  body {device_id} → {user_id, token, token_type, expires_at}
- GET  /api/device/me        需 `Authorization: Bearer <token>` → {user_id, expires_at}

只做匿名设备身份，不认识邮箱/手机号/密码；本地学习与本地学情分析不依赖本接口。
后续云端分析/同步路由复用 `require_identity` 依赖拿到 user_id，按用户隔离数据与配额。
"""
from __future__ import annotations

from fastapi import APIRouter, Depends, Header, HTTPException
from pydantic import BaseModel, Field

from services import cloud_data, cloud_identity

router = APIRouter()


class RegisterIn(BaseModel):
    device_id: str = Field(default="", description="客户端随机生成的匿名设备号（UUID）")


@router.post("/register")
def register_device(body: RegisterIn):
    try:
        return cloud_identity.register_device(body.device_id)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


def require_identity(authorization: str | None = Header(default=None)) -> dict:
    """从 `Authorization: Bearer <token>` 解析已注册的匿名身份；失败统一 401。"""
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(
            status_code=401,
            detail="缺少云端身份令牌",
            headers={"WWW-Authenticate": "Bearer"},
        )
    token = authorization[7:].strip()
    try:
        return cloud_identity.verify_token(token)
    except ValueError as e:
        raise HTTPException(
            status_code=401,
            detail=str(e),
            headers={"WWW-Authenticate": "Bearer"},
        )


@router.get("/me")
def me(identity: dict = Depends(require_identity)):
    return {"user_id": identity["user_id"], "expires_at": identity["expires_at"]}


@router.delete("/data")
async def delete_my_data(identity: dict = Depends(require_identity)):
    """删除当前匿名身份在云端的全部学习记录（只按令牌里的 user_id 清理）。"""
    return await cloud_data.purge_user_data(identity["user_id"])
