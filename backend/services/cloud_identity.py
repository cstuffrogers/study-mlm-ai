"""匿名设备身份与长期令牌（Phase 2 最小身份层，D308）。

口径：
  · 本地学习、本地学情分析、本地证据落库**永远不需要登录**；只有把数据送到
    自建云端（云端分析 / 跨设备同步）时才用这份匿名身份。
  · `device_id` 由客户端随机生成（UUID v4，不含硬件/账号信息）。服务端不建表：
    `user_id = sha256("xxmz-device:" + device_id)[:32]`，同一设备重复注册得到同一
    user_id，且**不掺服务端密钥**——即使服务端重启换了临时密钥，云端已归到该
    user_id 下的数据也不会变成孤儿。
  · 令牌自包含签名（HMAC-SHA256，`v1.<payload>.<sig>`），无数据库依赖；
    默认有效期 365 天（`CLOUD_TOKEN_TTL_DAYS` 可调）。
  · 签名密钥取 `CLOUD_IDENTITY_SECRET`；未配置时进程内随机生成，重启后旧令牌
    失效（客户端凭同一 device_id 重新注册即可恢复身份）。部署到公网前必须显式
    配置固定密钥。
  · 这是「数据归属 / 限流 / 配额隔离」的最小身份，不是强账号安全：device_id 本身
    就是匿名凭证，绝不写日志、不在界面展示；需要换机找回时再用后续的迁移码/绑定。
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import time
from datetime import datetime, timezone

_TOKEN_VERSION = "v1"
_UUID_RE = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
    re.IGNORECASE,
)
_MAX_TOKEN_LEN = 2048
_DEFAULT_TTL_DAYS = 365
_runtime_secret: str | None = None


def _secret() -> str:
    """令牌签名密钥：优先环境变量；缺失时本次进程随机生成。"""
    global _runtime_secret
    configured = os.getenv("CLOUD_IDENTITY_SECRET", "").strip()
    if configured:
        return configured
    if _runtime_secret is None:
        _runtime_secret = secrets.token_urlsafe(48)
    return _runtime_secret


def _ttl_days() -> int:
    raw = os.getenv("CLOUD_TOKEN_TTL_DAYS", "").strip()
    try:
        v = int(raw)
        if v > 0:
            return min(v, 3650)
    except ValueError:
        pass
    return _DEFAULT_TTL_DAYS


def normalize_device_id(raw: str) -> str:
    """校验并规范化设备号（UUID 形式、统一小写）。非法抛 ValueError。"""
    did = (raw or "").strip().lower()
    if not did or not _UUID_RE.match(did):
        raise ValueError("device_id 必须是 UUID 格式")
    return did


def user_id_for_device(device_id: str) -> str:
    """由设备号派生稳定的 user_id（32 位十六进制，对齐 users.id 宽度）。"""
    did = normalize_device_id(device_id)
    return hashlib.sha256(("xxmz-device:" + did).encode("utf-8")).hexdigest()[:32]


def _b64e(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _b64d(text: str) -> bytes:
    pad = "=" * (-len(text) % 4)
    return base64.urlsafe_b64decode((text + pad).encode("ascii"))


def _iso(ts: int) -> str:
    return datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _now(now: float | None = None) -> int:
    return int(time.time() if now is None else now)


def issue_device_token(
    device_id: str,
    *,
    now: float | None = None,
    ttl_days: int | None = None,
    secret: str | None = None,
) -> dict:
    """签发设备令牌；返回 token / user_id / expires_at / expires_in。"""
    did = normalize_device_id(device_id)
    uid = user_id_for_device(did)
    iat = _now(now)
    ttl = int(ttl_days if ttl_days is not None else _ttl_days())
    exp = iat + ttl * 86400
    payload = {"v": 1, "sub": uid, "did": did, "iat": iat, "exp": exp}
    body = _b64e(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8"))
    key = (secret if secret is not None else _secret()).encode("utf-8")
    sig = hmac.new(
        key, (_TOKEN_VERSION + "." + body).encode("ascii"), hashlib.sha256
    ).digest()
    return {
        "token": f"{_TOKEN_VERSION}.{body}.{_b64e(sig)}",
        "user_id": uid,
        "expires_at": _iso(exp),
        "expires_in": exp - iat,
    }


def verify_token(
    token: str,
    *,
    now: float | None = None,
    secret: str | None = None,
) -> dict:
    """校验令牌并返回 {user_id, device_id, exp, expires_at}；无效/过期抛 ValueError。"""
    text = (token or "").strip()
    if not text or len(text) > _MAX_TOKEN_LEN:
        raise ValueError("令牌格式无效")
    parts = text.split(".")
    if len(parts) != 3 or parts[0] != _TOKEN_VERSION:
        raise ValueError("令牌格式无效")
    body, sig = parts[1], parts[2]
    key = (secret if secret is not None else _secret()).encode("utf-8")
    expected = hmac.new(
        key, f"{_TOKEN_VERSION}.{body}".encode("ascii"), hashlib.sha256
    ).digest()
    try:
        got = _b64d(sig)
    except Exception as e:  # base64 非法
        raise ValueError("令牌签名无效") from e
    if not hmac.compare_digest(expected, got):
        raise ValueError("令牌签名无效")
    try:
        payload = json.loads(_b64d(body).decode("utf-8"))
    except Exception as e:
        raise ValueError("令牌内容无效") from e
    if not isinstance(payload, dict) or payload.get("v") != 1:
        raise ValueError("令牌内容无效")
    uid = payload.get("sub")
    did = payload.get("did")
    exp = payload.get("exp")
    if not isinstance(uid, str) or not uid or not isinstance(did, str) or not did:
        raise ValueError("令牌内容无效")
    if isinstance(exp, bool) or not isinstance(exp, int):
        raise ValueError("令牌内容无效")
    if exp <= _now(now):
        raise ValueError("令牌已过期")
    return {"user_id": uid, "device_id": did, "exp": exp, "expires_at": _iso(exp)}


def register_device(device_id: str, *, now: float | None = None) -> dict:
    """匿名设备注册：同一设备重复调用得到同一 user_id，并签发新令牌。"""
    issued = issue_device_token(device_id, now=now)
    return {
        "user_id": issued["user_id"],
        "token": issued["token"],
        "token_type": "bearer",
        "expires_at": issued["expires_at"],
    }
