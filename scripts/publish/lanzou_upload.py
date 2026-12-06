# -*- coding: utf-8 -*-
"""把 APK 传到蓝奏云（cookie 方式）。

为什么用 Cookie 而不是账号密码登录：
  蓝奏的 `mlogin.php` 现在会先返回一段 JavaScript 挑战（arg1 反爬），
  密码登录必须把那段 JS 跑一遍才能拿到 `phpdisk_info`——命令行里做这个
  既脆弱又容易在服务端改规则时静默失效。Cookie 是浏览器已经通过挑战后的
  结果，直接拿来用最稳。

用法：
  python scripts/publish/lanzou_upload.py                    # 传默认安装包
  python scripts/publish/lanzou_upload.py --apk 路径          # 传指定文件
  python scripts/publish/lanzou_upload.py --list-folders -1   # 看根目录下的文件夹 id
  python scripts/publish/lanzou_upload.py --dry-run           # 只校验配置与文件，不真传

配置文件：.local/upload/lanzou.txt
  cookie=phpdisk_info=...        # 浏览器登录后 F12 → 任一请求的 Cookie 整串
  folder_id=-1                   # 传到哪个文件夹；-1 是根目录
  share_url=https://...          # 可选：这个文件夹已有的分享链接，传完打印出来
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

import requests

sys.path.insert(0, str(Path(__file__).resolve().parent))
from cookie_manager import get_cookie  # noqa: E402
from upload_common import (  # noqa: E402
    CONF_DIR,
    UA,
    die,
    human,
    load_config,
    resolve_apk,
    say,
    write_result,
)

SERVICE = "lanzou"
CONF = CONF_DIR / "lanzou.txt"

UPLOAD_URL = "https://up.woozooo.com/html5up.php"
API_URL = "https://up.woozooo.com/doupload.php"
REFERER = "https://pc.woozooo.com/mydisk.php?item=files&action=index"

# 蓝奏对超过这个体积的文件会要求开会员；超过就提前说清楚，省得传一半被拒
FREE_LIMIT = 100 * 1024 * 1024


def session_with(cookie: str) -> requests.Session:
    s = requests.Session()
    s.headers.update({
        "User-Agent": UA,
        "Referer": REFERER,
        "Origin": "https://pc.woozooo.com",
        "Accept": "application/json, text/javascript, */*; q=0.01",
        "Cookie": cookie,
    })
    return s


def parse_json(resp: requests.Response, what: str) -> dict:
    """蓝奏的响应偶尔是 gzip 包着的 JSON、偶尔外面还套一层字符串。"""
    try:
        data = resp.json()
    except Exception:
        body = resp.content[:400].decode("utf-8", "replace")
        die(f"{what}：返回的不是 JSON（HTTP {resp.status_code}）\n  {body}")
    if isinstance(data, str):
        try:
            data = json.loads(data)
        except Exception:
            die(f"{what}：响应是字符串但不是 JSON\n  {data[:400]}")
    return data


def list_folders(cookie: str, folder_id: str) -> None:
    s = session_with(cookie)
    r = s.post(API_URL, data={"task": "47", "folder_id": folder_id}, timeout=30)
    data = parse_json(r, "读取文件夹列表")
    if str(data.get("zt")) != "1":
        die(f"读取文件夹列表失败：{data.get('info')}\n  Cookie 可能过期了，重新登录后再复制一次。")
    items = data.get("text") or []
    if isinstance(items, str):
        say(items)
        return
    if not items:
        say(f"文件夹 {folder_id} 下没有子文件夹。")
        return
    say(f"文件夹 {folder_id} 下的子文件夹：")
    for it in items:
        if not isinstance(it, dict):
            continue
        fid = it.get("folder_id") or it.get("id") or "?"
        name = (
            it.get("folder_name_all")
            or it.get("folder_name")
            or it.get("name")
            or "?"
        )
        say(f"  folder_id={fid}    名称={name}")


def upload(cookie: str, folder_id: str, apk: Path, debug: bool) -> dict:
    size = apk.stat().st_size
    if size > FREE_LIMIT:
        say(f"[提醒] 文件 {human(size)} 超过蓝奏免费容量上限，")
        say("       很可能需要会员才能传上去；被拒时先去网页端确认一下账号状态。")
    mime = "application/vnd.android.package-archive"
    form = {
        "task": "1",
        "ve": "2",
        "id": "WU_FILE_0",
        "name": apk.name,
        "type": mime,
        "lastModifiedDate": time.strftime(
            "%a %b %d %Y %H:%M:%S GMT+0800 (China Standard Time)"
        ),
        "size": str(size),
        "folder_id": str(folder_id),
    }
    s = session_with(cookie)
    last = ""
    for attempt in range(1, 4):
        say(f"[蓝奏云] 第 {attempt} 次上传 {apk.name}（{human(size)}）…")
        try:
            with apk.open("rb") as fh:
                r = s.post(
                    UPLOAD_URL,
                    data=form,
                    files={"upload_file": (apk.name, fh, mime)},
                    timeout=1800,
                )
        except requests.RequestException as exc:
            last = f"网络异常：{exc}"
            say("  " + last)
            time.sleep(5)
            continue
        if debug:
            say("  原始响应：" + r.content[:800].decode("utf-8", "replace"))
        data = parse_json(r, "上传")
        if str(data.get("zt")) == "1":
            items = data.get("text") or []
            first = items[0] if isinstance(items, list) and items else {}
            if debug:
                say("  解析结果：" + json.dumps(data, ensure_ascii=False)[:800])
            return {
                "file": apk.name,
                "size": size,
                "folder_id": str(folder_id),
                "file_id": str(first.get("id", "")) if isinstance(first, dict) else "",
                "api_info": data.get("info", ""),
            }
        last = f"{data.get('info')}（zt={data.get('zt')}）"
        say("  " + last)
        # zt=9 是「没登录」，重试也没意义
        if str(data.get("zt")) in {"9", "6"}:
            die("Cookie 无效或已过期：重新登录 pc.woozooo.com，再把 Cookie 整串复制到 "
                f"{CONF}")
        time.sleep(5)
    die(f"上传失败：{last}")


def main() -> None:
    ap = argparse.ArgumentParser(description="把安装包传到蓝奏云")
    ap.add_argument("--apk", help="要上传的文件（默认 frontend/build/.../app-release.apk）")
    ap.add_argument("--config", help=f"配置文件路径（默认 {CONF}）")
    ap.add_argument("--folder-id", help="目标文件夹 id，覆盖配置里的 folder_id")
    ap.add_argument("--list-folders", metavar="FID", help="列出该文件夹下的子文件夹 id 后退出")
    ap.add_argument("--dry-run", action="store_true", help="只校验，不上传")
    ap.add_argument("--debug", action="store_true", help="打印服务端原始响应")
    args = ap.parse_args()

    conf_path = Path(args.config) if args.config else CONF
    cfg = load_config(conf_path)
    if not cfg:
        say(f"[缺少配置] 找不到或读不出 {conf_path}")
        say("按下面内容新建这个文件（.local/ 不进仓库，Cookie 不会被提交）：")
        say("  uid=你的蓝奏账号")
        say("  password=你的密码         # 填了账号密码，脚本会自己开浏览器登录并保存 Cookie")
        say("  # 或者直接给 cookie=phpdisk_info=...")
        say("  folder_id=-1")
        say("  share_url=这个文件夹已有的分享链接（可留空）")
        sys.exit(2)

    cookie = get_cookie(SERVICE, conf=conf_path)
    folder_id = args.folder_id or cfg.get("folder_id") or "-1"
    share_url = cfg.get("share_url", "")

    if args.list_folders is not None:
        list_folders(cookie, args.list_folders)
        return

    apk = resolve_apk(args.apk)
    say(f"[蓝奏云] 文件：{apk}")
    say(f"[蓝奏云] 大小：{human(apk.stat().st_size)}    目标文件夹：{folder_id}")

    if args.dry_run:
        say("[蓝奏云] dry-run：配置与文件都正常，未上传。")
        return

    info = upload(cookie, folder_id, apk, args.debug)
    info["share_url"] = share_url
    write_result(SERVICE, info)

    say("[蓝奏云] 上传完成。")
    if info.get("file_id"):
        say(f"          文件 id：{info['file_id']}（网页「我的文件」里能看到）")
    if share_url:
        say(f"          分享页：{share_url}")
        say("          （分享链接指向这个文件夹，新上传的文件会自动出现在里面）")
    else:
        say("          未配置 share_url：去 pc.woozooo.com 里对目标文件夹创建一次分享，")
        say(f"          把链接填进 {CONF} 的 share_url，之后每次上传都会自动带上。")


if __name__ == "__main__":
    main()
