"""D308 匿名设备身份 API 测试。

覆盖：
  · 注册成功返回 user_id / token / expires_at，user_id 稳定且 32 位十六进制；
  · 同一设备重复注册 user_id 不变、令牌可重新签发；不同设备 user_id 不同；
  · 非法/缺失/非 UUID device_id 一律 400，不签发令牌；
  · /api/device/me：带 Bearer 返回身份；缺失/格式错/签名篡改/过期一律 401；
  · 更换签名密钥后旧令牌失效；user_id 不随密钥变化（重启不丢数据归属）；
  · 令牌不带明文 device_id，长度受控；配置告警包含固定密钥提醒。
"""
from __future__ import annotations

import re
import time
from datetime import datetime, timezone

from fastapi.testclient import TestClient

from app import app
from core.config import security_warnings
from services import cloud_identity

client = TestClient(app)

DEV_A = "123e4567-e89b-42d3-a456-426614174000"
DEV_B = "223e4567-e89b-42d3-a456-426614174001"
HEX32 = re.compile(r"^[0-9a-f]{32}$")


def _register(device_id: str):
    return client.post("/api/device/register", json={"device_id": device_id})


def test_register_returns_stable_user_id_and_long_lived_token():
    r = _register(DEV_A)
    assert r.status_code == 200, r.text
    d = r.json()
    assert HEX32.match(d["user_id"]), d["user_id"]
    assert d["token_type"] == "bearer"
    assert d["token"].startswith("v1.")
    assert d["token"].count(".") == 2
    assert len(d["token"]) < 1024
    # 令牌里不出现明文设备号（payload 是 base64，但原始文本不直接含）
    assert DEV_A not in d["token"]
    exp = datetime.strptime(d["expires_at"], "%Y-%m-%dT%H:%M:%SZ").replace(
        tzinfo=timezone.utc
    )
    days = (exp - datetime.now(timezone.utc)).total_seconds() / 86400
    assert 360 <= days <= 366

    # 同一设备重复注册：user_id 不变，令牌可重新签发且仍可校验
    r2 = _register(DEV_A.upper())
    assert r2.status_code == 200
    d2 = r2.json()
    assert d2["user_id"] == d["user_id"]
    assert cloud_identity.verify_token(d2["token"])["user_id"] == d["user_id"]

    # 不同设备 → 不同身份
    r3 = _register(DEV_B)
    assert r3.status_code == 200
    assert r3.json()["user_id"] != d["user_id"]


def test_register_rejects_invalid_device_id():
    for payload in (
        {"device_id": ""},
        {"device_id": "   "},
        {"device_id": "abc"},
        {"device_id": "123e4567-e89b-42d3-a456-42661417400"},
        {"device_id": "z23e4567-e89b-42d3-a456-426614174000"},
        {"device_id": "1" * 64},
        {},
    ):
        r = client.post("/api/device/register", json=payload)
        assert r.status_code == 400, (payload, r.status_code, r.text)
        assert "token" not in r.json()
    # 非 JSON body 由 FastAPI 校验拒绝（422），不会 5xx
    r = client.post(
        "/api/device/register", content="not json", headers={"content-type": "application/json"}
    )
    assert r.status_code == 422


def test_me_accepts_valid_bearer_and_returns_identity():
    reg = _register(DEV_A).json()
    r = client.get(
        "/api/device/me", headers={"Authorization": f"Bearer {reg['token']}"}
    )
    assert r.status_code == 200, r.text
    assert r.json() == {"user_id": reg["user_id"], "expires_at": reg["expires_at"]}
    # bearer 不区分大小写
    r2 = client.get(
        "/api/device/me", headers={"Authorization": f"bearer {reg['token']}"}
    )
    assert r2.status_code == 200


def test_me_rejects_missing_malformed_and_expired_tokens():
    reg = _register(DEV_A).json()
    token = reg["token"]
    bad_headers = [
        {},
        {"Authorization": ""},
        {"Authorization": "Bearer"},
        {"Authorization": "Bearer "},
        {"Authorization": "Token abc"},
        {"Authorization": "Bearer not.a.token"},
        {"Authorization": f"Bearer {token}x"},
        # 篡改 payload 或签名
        {"Authorization": "Bearer " + token[:-2] + "AA"},
        {"Authorization": "Bearer v1." + token.split(".")[1] + ".AAAA"},
    ]
    for h in bad_headers:
        r = client.get("/api/device/me", headers=h)
        assert r.status_code == 401, (h, r.status_code)
        assert r.headers.get("www-authenticate") == "Bearer"
        assert "user_id" not in r.json()

    # 已过期令牌
    expired = cloud_identity.issue_device_token(DEV_A, now=time.time() - 1000, ttl_days=-1)
    r = client.get(
        "/api/device/me", headers={"Authorization": f"Bearer {expired['token']}"}
    )
    assert r.status_code == 401
    assert "过期" in r.json()["detail"]


def test_secret_rotation_invalidates_tokens_but_keeps_user_id(monkeypatch):
    monkeypatch.setenv("CLOUD_IDENTITY_SECRET", "secret-one")
    r = _register(DEV_A)
    assert r.status_code == 200
    old = r.json()

    monkeypatch.setenv("CLOUD_IDENTITY_SECRET", "secret-two")
    r_me = client.get(
        "/api/device/me", headers={"Authorization": f"Bearer {old['token']}"}
    )
    assert r_me.status_code == 401
    # 用同一 device_id 重新注册：user_id 不变（云端数据归属不丢），发新令牌
    new = _register(DEV_A).json()
    assert new["user_id"] == old["user_id"]
    assert new["token"] != old["token"]
    r_me2 = client.get(
        "/api/device/me", headers={"Authorization": f"Bearer {new['token']}"}
    )
    assert r_me2.status_code == 200
    assert r_me2.json()["user_id"] == old["user_id"]


def test_ttl_env_and_default_ephemeral_secret():
    monkeypatch_ttl = "30"
    import os

    old = os.environ.get("CLOUD_TOKEN_TTL_DAYS")
    os.environ["CLOUD_TOKEN_TTL_DAYS"] = monkeypatch_ttl
    try:
        issued = cloud_identity.issue_device_token(DEV_A)
        assert issued["expires_in"] == 30 * 86400
        assert cloud_identity.verify_token(issued["token"])["user_id"] == issued["user_id"]
    finally:
        if old is None:
            os.environ.pop("CLOUD_TOKEN_TTL_DAYS", None)
        else:
            os.environ["CLOUD_TOKEN_TTL_DAYS"] = old


def test_security_warnings_mention_ephemeral_secret():
    import os

    saved = os.environ.pop("CLOUD_IDENTITY_SECRET", None)
    try:
        warns = security_warnings()
        assert any("CLOUD_IDENTITY_SECRET" in w for w in warns), warns
        assert any("身份校验" in w for w in warns), warns
    finally:
        if saved is not None:
            os.environ["CLOUD_IDENTITY_SECRET"] = saved
