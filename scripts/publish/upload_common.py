# -*- coding: utf-8 -*-
"""自动上传的公共部分：读配置、找安装包、记结果。

为什么要单独抽出来（而不是两个脚本各写一遍）：
  · 两个网盘脚本都要「找最新 APK / 校验大小 / 写同一份结果 JSON」，
    复制两份迟早对不上（一个改了大小校验阈值，另一个没改）；
  · 配置文件的解析规则（注释、`Cookie:` 前缀、BOM）只该有一处实现，
    否则用户粘贴的 Cookie 在两个脚本里会有两种解读。

配置一律放 `.local/upload/`（`.local/` 已在 .gitignore 里），Cookie 不进仓库。
"""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

# 仓库根：本文件在 scripts/publish/ 下，往上两级
ROOT = Path(__file__).resolve().parents[2]

DEFAULT_APK = ROOT / "frontend" / "build" / "app" / "outputs" / "flutter-apk" / "app-release.apk"
CONF_DIR = ROOT / ".local" / "upload"
RESULT_PATH = CONF_DIR / "upload_result.json"

# 桌面端的浏览器 UA：两个网盘都会挑 UA，命令行默认 UA 容易被判成爬虫
UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)


def _fix_stdout() -> None:
    """输出被重定向（比如 `自动上传.bat > log.txt`）时统一用 UTF-8 写。

    真实控制台下不要动：那时 Python 走 WriteConsoleW，中文跟代码页无关，
    反而是最稳的；一旦改成固定编码，936 控制台里就会变成乱码。
    被重定向时默认会用本地代码页（cp936）写，日志在别的工具里打开就成乱码，
    所以这里改成 UTF-8。
    """
    try:
        if not sys.stdout.isatty():
            sys.stdout.reconfigure(encoding="utf-8", errors="replace")
            sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


_fix_stdout()


def say(msg: str = "") -> None:
    """统一出口：Windows 控制台默认 GBK，中文直接 print 会炸，这里兜住。"""
    try:
        print(msg)
    except UnicodeEncodeError:
        print(msg.encode("utf-8", "replace").decode("utf-8", "replace"))


def die(msg: str, code: int = 2) -> None:
    say("[失败] " + msg)
    sys.exit(code)


def load_config(path: Path) -> dict:
    """读 `key=value` 配置。

    容错口径：注释（# 开头）、空行、行首行尾空白、BOM、以及用户从
    开发者工具里连 `Cookie:` 一起复制过来的写法，都要能吃下去——
    这些是粘贴 Cookie 时最常见的三种「看起来配好了其实没配上」。
    """
    if not path.exists():
        return {}
    raw = path.read_text(encoding="utf-8-sig", errors="replace")
    out: dict[str, str] = {}
    for line in raw.splitlines():
        s = line.strip()
        if not s or s.startswith("#") or s.startswith("//"):
            continue
        if "=" not in s:
            continue
        k, v = s.split("=", 1)
        key = k.strip().lower()
        val = v.strip().strip('"').strip("'")
        if key == "cookie" and val.lower().startswith("cookie:"):
            val = val[len("cookie:"):].strip()
        out[key] = val
    return out


def need(cfg: dict, key: str, conf_path: Path, hint: str = "") -> str:
    """取必填项，缺了就带着「去哪个文件填什么」退出（不要让用户猜）。"""
    val = cfg.get(key, "").strip()
    if not val:
        say(f"[缺少配置] {conf_path}")
        say(f"  缺少 {key}={hint or '...'}")
        sys.exit(2)
    return val


def resolve_apk(arg: str | None) -> Path:
    p = Path(arg) if arg else DEFAULT_APK
    if not p.is_absolute():
        p = (ROOT / p).resolve()
    if not p.exists():
        die(f"找不到安装包：{p}\n  先构建：cd frontend && flutter build apk --release")
    if p.stat().st_size < 1024 * 1024:
        die(f"安装包大小可疑（{p.stat().st_size} 字节），不像一个完整的 APK：{p}")
    return p


def human(n: int) -> str:
    return f"{n / 1024 / 1024:.1f} MB"


def write_result(service: str, payload: dict) -> None:
    """把「传了哪个文件、拿到什么链接」记到同一份 JSON，供事后核对。

    合并写：先跑蓝奏再跑夸克时，不能后者覆盖前者（否则最后只剩一个结果）。
    """
    CONF_DIR.mkdir(parents=True, exist_ok=True)
    cur: dict = {}
    if RESULT_PATH.exists():
        try:
            cur = json.loads(RESULT_PATH.read_text(encoding="utf-8"))
        except Exception:
            cur = {}
    cur[service] = payload
    RESULT_PATH.write_text(
        json.dumps(cur, ensure_ascii=False, indent=2), encoding="utf-8"
    )


def ensure_conf_dir() -> None:
    CONF_DIR.mkdir(parents=True, exist_ok=True)
