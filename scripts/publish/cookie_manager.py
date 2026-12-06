# -*- coding: utf-8 -*-
"""Cookie 管家：能自己登录就别麻烦用户去 F12 复制。

为什么需要这一层：
  蓝奏云的登录页（`pc.woozooo.com` / `accounts.woozooo.com`）现在整个挂在
  阿里云 WAF 的 JavaScript 挑战后面（响应头里带 `acw_tc`、`cdn_sec_tc`，
  页面正文是一段 `var arg1='...'` 的混淆 JS）。用 requests 直接 POST
  账号密码只会拿到那段挑战页，永远登录不上；而这个挑战又必须在真实浏览器
  里跑。所以：账号密码 → Playwright 真浏览器登录 → 抓到 `phpdisk_info`
  → 存回配置 → 之后上传走普通 HTTP（上传接口本身没有挑战）。

  夸克同理：登录只能用浏览器（扫码/短信/密码都在 JS 里），拿到 `__pus`
  / `__puus` 后，上传接口就能用 HTTP 直连。

对外的两个入口：
  · `get_cookie(site)` —— 上传脚本调它拿可用 Cookie（缓存有效就不重复登录）
  · 命令行 `python scripts/publish/cookie_manager.py --site lanzou --login`
    —— 手动触发一次登录（登录失败时用 `--headed` 看窗口里发生了什么）
"""
from __future__ import annotations

import argparse
import re
import sys
import time
from pathlib import Path

import requests

sys.path.insert(0, str(Path(__file__).resolve().parent))
from upload_common import (  # noqa: E402
    CONF_DIR,
    UA,
    die,
    load_config,
    say,
)

SITES: dict[str, dict] = {
    "lanzou": {
        "label": "蓝奏云",
        "conf": "lanzou.txt",
        "login_url": "https://pc.woozooo.com/mydisk.php",
        "user_keys": ("uid", "account", "username", "phone"),
        "verify_url": "https://up.woozooo.com/doupload.php",
        "verify_form": {"task": "47", "folder_id": "-1"},
        "verify_ok": lambda body: str(body.get("zt")) == "1"},
    "quark": {
        "label": "夸克网盘",
        "conf": "quark.txt",
        "login_url": "https://pan.quark.cn/",
        "user_keys": ("phone", "account", "username", "uid"),
        "verify_url": "https://drive-pc.quark.cn/1/clouddrive/config?pr=ucpro&fr=pc&uc_param_str=",
        "verify_form": None,
        "verify_ok": lambda body: (
            str(body.get("status")) == "200"
            and (body.get("data") or {}).get("guest") is not True
        ),
    },
}


# --------------------------------------------------------------------------- 配置读写
def conf_path(site: str) -> Path:
    return CONF_DIR / SITES[site]["conf"]


def save_cookie(site: str, cookie: str) -> None:
    """只替换 `cookie=` 那一行，注释和其它字段原样保留。

    不整文件重写：用户可能在里面写了 folder_id / share_url 和一堆自己的
    备注，覆盖掉就等于把配置清了。行尾保持 CRLF/LF 不变。
    """
    p = conf_path(site)
    text = p.read_text(encoding="utf-8") if p.exists() else ""
    nl = "\r\n" if "\r\n" in text else "\n"
    lines = text.split(nl) if text else []
    hit = False
    for i, line in enumerate(lines):
        if re.match(r"^\s*cookie\s*=", line, re.I):
            lines[i] = "cookie=" + cookie
            hit = True
            break
    if not hit:
        if lines and lines[-1] == "":
            lines.insert(len(lines) - 1, "cookie=" + cookie)
        else:
            lines.append("cookie=" + cookie)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(nl.join(lines), encoding="utf-8", newline="")
    say(f"[{SITES[site]['label']}] Cookie 已保存到 {p}")


def creds_of(site: str, cfg: dict) -> tuple[str, str] | None:
    for k in SITES[site]["user_keys"]:
        if cfg.get(k):
            pwd = cfg.get("password") or cfg.get("upass") or cfg.get("pwd")
            if pwd:
                return cfg[k], pwd
    return None


# --------------------------------------------------------------------------- 校验
def verify(site: str, cookie: str) -> bool:
    spec = SITES[site]
    try:
        if spec["verify_form"] is not None:
            r = requests.post(
                spec["verify_url"], data=spec["verify_form"],
                headers={"User-Agent": UA, "Cookie": cookie,
                         "Referer": "https://pc.woozooo.com/mydisk.php"},
                timeout=30,
            )
        else:
            r = requests.get(
                spec["verify_url"],
                headers={"User-Agent": UA, "Cookie": cookie,
                         "Referer": "https://pan.quark.cn/"},
                timeout=30,
            )
        return bool(spec["verify_ok"](r.json()))
    except Exception:
        return False


# --------------------------------------------------------------------------- 浏览器登录
def _pick_cookies(cookies: list[dict], site: str) -> str:
    """从浏览器 cookie 罐里挑出真正管鉴权的那几个。"""
    if site == "lanzou":
        keep = [c for c in cookies if c["name"].startswith("phpdisk")]
    else:
        keep = [c for c in cookies if c["name"] in {"__pus", "__puus", "__kp"}]
    return "; ".join(f'{c["name"]}={c["value"]}' for c in keep)


def _first_visible(page, selectors: list[str]):
    for sel in selectors:
        try:
            loc = page.locator(sel).first
            if loc.count() and loc.is_visible():
                return loc
        except Exception:
            continue
    return None


def _try_login(page, site: str, user: str, pwd: str) -> None:
    """填表 + 提交。选择器尽量通用，站点改版时不至于立刻失效。"""
    page.wait_for_timeout(2500)

    # 有的站点要先点一下「登录」才弹出表单
    for label in ("登录 / 注册", "登录/注册", "登录", "密码登录"):
        try:
            btn = page.get_by_text(label, exact=False).first
            if btn.count() and btn.is_visible():
                btn.click(timeout=3000)
                page.wait_for_timeout(1200)
                break
        except Exception:
            continue

    pwd_box = _first_visible(page, ['input[type="password"]:visible'])
    if pwd_box is None:
        say("  页面上没找到密码框，可能需要扫码或短信验证：请用 --headed 手动登录。")
        return

    user_box = _first_visible(page, [
        f'input[name="{k}"]:visible' for k in SITES[site]["user_keys"]
    ] + [
        'input[type="tel"]:visible',
        'input[type="email"]:visible',
        'input[autocomplete="username"]:visible',
    ])
    if user_box is None:
        say("  页面上没找到账号框，请用 --headed 手动登录。")
        return

    user_box.fill(user)
    pwd_box.fill(pwd)
    page.wait_for_timeout(300)

    submitted = False
    for sel in ('button[type="submit"]:visible', 'input[type="submit"]:visible'):
        try:
            el = page.locator(sel).first
            if el.count() and el.is_visible():
                el.click(timeout=3000)
                submitted = True
                break
        except Exception:
            continue
    if not submitted:
        try:
            page.get_by_text("登录", exact=True).first.click(timeout=3000)
            submitted = True
        except Exception:
            pass
    if not submitted:
        pwd_box.press("Enter")  # 兜底：多数表单回车即提交
    say("  已提交登录表单，等待 Cookie 出现…")


def browser_login(site: str, user: str, pwd: str, headed: bool = False,
                  timeout_s: int = 150) -> str:
    try:
        from playwright.sync_api import sync_playwright
    except Exception:
        die("没有安装 Playwright，无法自动登录。\n"
            "  装一次：backend\\.venv\\Scripts\\python.exe -m pip install playwright\n"
            "           backend\\.venv\\Scripts\\python.exe -m playwright install chromium")

    spec = SITES[site]
    say(f"[{spec['label']}] 启动浏览器登录（{'可见窗口' if headed else '后台窗口'}）…")

    with sync_playwright() as pw:
        browser = pw.chromium.launch(headless=not headed, args=["--no-sandbox"])
        ctx = browser.new_context(
            user_agent=UA, locale="zh-CN", viewport={"width": 1366, "height": 900}
        )
        # 去掉最常见的「自动化」特征，否则 WAF 可能一直给挑战页
        ctx.add_init_script(
            "Object.defineProperty(navigator,'webdriver',{get:()=>undefined});"
        )
        page = ctx.new_page()
        try:
            page.goto(spec["login_url"], wait_until="domcontentloaded", timeout=60000)
        except Exception as exc:
            say(f"  打开登录页失败：{exc}")

        _try_login(page, site, user, pwd)

        deadline = time.time() + timeout_s
        cookie = ""
        while time.time() < deadline:
            cookie = _pick_cookies(ctx.cookies(), site)
            if cookie and verify(site, cookie):
                break
            cookie = ""
            page.wait_for_timeout(1500)

        if not cookie:
            shot = CONF_DIR.parent / "tmp" / f"login_{site}.png"
            shot.parent.mkdir(parents=True, exist_ok=True)
            try:
                page.screenshot(path=str(shot), full_page=False)
                say(f"  已截图：{shot}")
            except Exception:
                pass
        browser.close()

    if not cookie:
        say(f"[失败] 没拿到 {spec['label']} 的登录 Cookie。")
        say("       常见原因：账号密码不对、需要短信/扫码二次验证、或者页面改版。")
        say(f"       建议：填好账号密码后运行 "
            f"`python scripts\\publish\\cookie_manager.py --site {site} --login --headed`")
        say("       在可见窗口里完成验证（含验证码）即可自动保存；")
        say("       或者手动登录后把 Cookie 整串贴进 "
            f"{conf_path(site)} 的 cookie=。")
        sys.exit(2)
    return cookie


# --------------------------------------------------------------------------- 对外入口
def get_cookie(site: str, allow_login: bool = True, conf: Path | None = None) -> str:
    """拿一个「现在能用」的 Cookie：缓存有效直接返回，否则登录一次再返回。"""
    path = conf or conf_path(site)
    cfg = load_config(path)
    spec = SITES[site]
    cached = (cfg.get("cookie") or "").strip()
    if cached and verify(site, cached):
        return cached
    if cached:
        say(f"[{spec['label']}] 已保存的 Cookie 已失效，准备重新登录。")

    creds = creds_of(site, cfg)
    if allow_login and creds:
        cookie = browser_login(site, creds[0], creds[1], headed=False)
        save_cookie(site, cookie)
        return cookie

    if not cached:
        say(f"[缺少凭据] {path}")
        say(f"  两种填法，任选其一：")
        say(f"    1) 账号密码（推荐，脚本会自己打开浏览器登录）：")
        k = spec["user_keys"][0]
        say(f"         {k}=你的账号")
        say(f"         password=你的密码")
        say(f"    2) Cookie：浏览器登录后 F12 → 任一请求的 Cookie 整串，填成 cookie=...")
        say(f"  填好后重跑；也可以运行 --login --headed 手动完成验证。")
    sys.exit(2)


def main() -> None:
    ap = argparse.ArgumentParser(description="检查 / 刷新网盘 Cookie")
    ap.add_argument("--site", required=True, choices=sorted(SITES))
    ap.add_argument("--login", action="store_true", help="用配置里的账号密码登录一次并保存 Cookie")
    ap.add_argument("--headed", action="store_true", help="显示浏览器窗口（需要手动过验证码时用）")
    ap.add_argument("--check", action="store_true", help="只校验当前 Cookie 是否有效")
    args = ap.parse_args()

    cfg = load_config(conf_path(args.site))
    if not cfg:
        die(f"没有配置文件 {conf_path(args.site)}：先运行 scripts/publish/init_conf.py")

    if args.check or not args.login:
        cached = (cfg.get("cookie") or "").strip()
        if not cached:
            say("[信息] 还没填 cookie=。")
            say(f"       账号密码填法：在 {conf_path(args.site)} 里加 "
                f"{SITES[args.site]['user_keys'][0]}=... 和 password=...")
            return
        say("[有效]" if verify(args.site, cached) else "[失效] 请重新登录")
        if not args.login:
            return

    creds = creds_of(args.site, cfg)
    if not creds:
        die(f"{conf_path(args.site)} 里没有账号密码：加 "
            f"{SITES[args.site]['user_keys'][0]}=... 和 password=...")
    cookie = browser_login(args.site, creds[0], creds[1], headed=args.headed)
    save_cookie(args.site, cookie)
    say("[完成] Cookie 已更新，可以直接跑 自动上传.bat 了。")


if __name__ == "__main__":
    main()
