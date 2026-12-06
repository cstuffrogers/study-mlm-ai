# -*- coding: utf-8 -*-
"""把 APK 传到夸克网盘（cookie 方式，走 PC 网页端同一套接口）。

夸克没有公开的个人网盘上传 API，这里用的是网页端自己用的那三个接口：
  1. `file/upload/pre`     —— 申请一次上传，拿到 upload_id / obj_key / auth_info
  2. `file/upload/part`    —— 分片上传（每片 4MB，是服务端认可的最小粒度）
  3. `file/upload/commit`   —— 提交分片，文件出现在目标目录里

为什么用 Cookie：夸克的鉴权全靠 `__pus` / `__puus` 这两个 Cookie，没有
可以换取的长期 token；用浏览器里已登录的那份 Cookie 最直接。
Cookie 会过期（一般几天到几周），过期后脚本会明确提示重新复制。

用法：
  python scripts/publish/quark_upload.py                  # 传默认安装包到根目录
  python scripts/publish/quark_upload.py --check          # 只验 Cookie 是否还有效
  python scripts/publish/quark_upload.py --list-dirs 0    # 列出根目录下的文件夹 fid
  python scripts/publish/quark_upload.py --dir-fid xxx    # 传到指定文件夹
  python scripts/publish/quark_upload.py --dry-run        # 只校验，不上传

配置文件：.local/upload/quark.txt
  cookie=__pus=...; __puus=...   # 浏览器登录 pan.quark.cn 后 F12 → 任一请求的 Cookie 整串
  dir_fid=0                      # 传到哪个文件夹；0 是根目录，其余用 --list-dirs 查
  share_url=https://pan.quark.cn/s/...  # 可选：这个文件夹已有的分享链接，传完打印出来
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

SERVICE = "quark"
CONF = CONF_DIR / "quark.txt"

BASE = "https://drive-pc.quark.cn"
QUERY = "pr=ucpro&fr=pc&uc_param_str="
REFERER = "https://pan.quark.cn/"

# 服务端认可的分片粒度；4MB 是常见实现里最稳的一档（8MB 也见过，先用小的）
PART_SIZE = 4 * 1024 * 1024


def session_with(cookie: str) -> requests.Session:
    s = requests.Session()
    s.headers.update({
        "User-Agent": UA,
        "Referer": REFERER,
        "Origin": "https://pan.quark.cn",
        "Accept": "application/json, text/plain, */*",
        "Cookie": cookie,
    })
    return s


def call(s: requests.Session, method: str, path: str, *, json_body=None,
         form=None, files=None, debug: bool = False, timeout: int = 120) -> dict:
    """统一发请求 + 拆信封。

    夸克的响应固定是 `{status, code, message, data}`：
      · status 200 且 code 0 → 成功，返回 data
      · 其余 → 把 message 带出来；401/31001 表示 Cookie 过期，单独提示
    """
    url = f"{BASE}{path}"
    sep = "&" if "?" in path else "?"
    url = f"{url}{sep}{QUERY}" if "uc_param_str" not in path else url
    try:
        r = s.request(method, url, json=json_body, data=form, files=files,
                      timeout=timeout)
    except requests.RequestException as exc:
        die(f"{path}：网络异常 {exc}")
    if debug:
        say("  " + r.request.url)
        say("  响应：" + r.content[:900].decode("utf-8", "replace"))
    try:
        body = r.json()
    except Exception:
        die(f"{path}：返回不是 JSON（HTTP {r.status_code}）\n"
            f"  {r.content[:400].decode('utf-8', 'replace')}")
    if str(body.get("status")) != "200" or str(body.get("code", 0)) != "0":
        msg = body.get("message") or ""
        if str(body.get("code")) in {"31001", "31002"} or "login" in msg.lower():
            die("Cookie 无效或已过期：重新登录 pan.quark.cn，再把 Cookie 整串复制到\n"
                f"  {CONF}\n  原始返回：{json.dumps(body, ensure_ascii=False)[:300]}")
        die(f"{path} 失败：{msg or json.dumps(body, ensure_ascii=False)[:300]}")
    return body.get("data") or {}


def check(s: requests.Session, debug: bool) -> None:
    data = call(s, "GET", "/1/clouddrive/config", debug=debug)
    say("[夸克] Cookie 有效。")
    if isinstance(data, dict) and data.get("guest") is True:
        say("       但当前是访客身份，无法上传；请确认已登录。")


def list_dirs(s: requests.Session, fid: str, debug: bool) -> None:
    path = ("/1/clouddrive/file/sort?pdir_fid=" + str(fid) +
            "&_page=1&_size=100&_fetch_total=1&_sort=file_type:asc,file_name:asc")
    data = call(s, "GET", path, debug=debug)
    items = data.get("list") or []
    dirs = [it for it in items if it.get("file_type") == 0 or it.get("dir")]
    if not dirs:
        say(f"[夸克] 文件夹 {fid} 下没有子文件夹。")
        return
    say(f"[夸克] 文件夹 {fid} 下的子文件夹（把想要的 fid 填进 dir_fid）：")
    for it in dirs:
        say(f"  fid={it.get('fid')}    名称={it.get('file_name')}")


def upload(s: requests.Session, dir_fid: str, apk: Path, debug: bool) -> dict:
    size = apk.stat().st_size
    mime = "application/vnd.android.package-archive"

    # ---- 1) 申请上传
    pre_body = {
        "ccp_hash_update": True,
        "parallel_upload_index": 1,
        "pdir_fid": str(dir_fid),
        "dir_name": "",
        "dir_path": "",
        "file_name": apk.name,
        "size": size,
        "format_type": mime,
        "l_upload_id": 1,
    }
    pre = call(s, "POST", "/1/clouddrive/file/upload/pre", json_body=pre_body,
               debug=debug)
    fid = pre.get("fid") or ""
    upload_id = pre.get("upload_id") or ""
    obj_key = pre.get("obj_key") or ""
    auth_info = pre.get("auth_info") or ""
    callback = pre.get("callback")
    if not (upload_id and obj_key and auth_info):
        die("申请上传没拿到 upload_id/obj_key/auth_info，接口可能改了：\n"
            f"  {json.dumps(pre, ensure_ascii=False)[:500]}")

    # ---- 2) 分片上传
    total_parts = max(1, -(-size // PART_SIZE))  # 向上取整
    parts: list[dict] = []
    say(f"[夸克] 开始上传：{apk.name}（{human(size)}，{total_parts} 片，每片 4MB）")
    with apk.open("rb") as fh:
        for idx in range(1, total_parts + 1):
            chunk = fh.read(PART_SIZE)
            if not chunk:
                break
            form = {
                "auth_info": auth_info,
                "key": obj_key,
                "part_number": str(idx),
                "part_size": str(len(chunk)),
                "upload_id": upload_id,
            }
            data = call(
                s, "POST", "/1/clouddrive/file/upload/part",
                form=form,
                files={"file": ("blob", chunk, "application/octet-stream")},
                debug=debug, timeout=600,
            )
            etag = data.get("etag") or ""
            if not etag:
                die(f"第 {idx} 片没有拿到 etag：{json.dumps(data, ensure_ascii=False)[:400]}")
            parts.append({
                "part_number": data.get("part_number") or str(idx),
                "part_size": len(chunk),
                "etag": etag,
            })
            done = min(size, idx * PART_SIZE)
            say(f"        {done / size * 100:5.1f}%  ({human(done)} / {human(size)})")

    # ---- 3) 提交
    commit_body = {
        "fid": fid,
        "obj_key": obj_key,
        "upload_id": upload_id,
        "parts": parts,
    }
    if callback:
        commit_body["callback"] = callback
    res = call(s, "POST", "/1/clouddrive/file/upload/commit", json_body=commit_body,
               debug=debug, timeout=300)
    return {
        "file": apk.name,
        "size": size,
        "dir_fid": str(dir_fid),
        "fid": res.get("fid") or fid,
        "uploaded": True,
    }


def main() -> None:
    ap = argparse.ArgumentParser(description="把安装包传到夸克网盘")
    ap.add_argument("--apk", help="要上传的文件（默认 frontend/build/.../app-release.apk）")
    ap.add_argument("--config", help=f"配置文件路径（默认 {CONF}）")
    ap.add_argument("--dir-fid", help="目标文件夹 fid，覆盖配置里的 dir_fid（0=根目录）")
    ap.add_argument("--check", action="store_true", help="只验证 Cookie 后退出")
    ap.add_argument("--list-dirs", metavar="FID", help="列出该文件夹下的子文件夹 fid 后退出")
    ap.add_argument("--dry-run", action="store_true", help="只校验，不上传")
    ap.add_argument("--debug", action="store_true", help="打印每个请求的原始响应")
    args = ap.parse_args()

    conf_path = Path(args.config) if args.config else CONF
    cfg = load_config(conf_path)
    if not cfg:
        say(f"[缺少配置] 找不到或读不出 {conf_path}")
        say("按下面内容新建这个文件（.local/ 不进仓库，Cookie 不会被提交）：")
        say("  phone=登录手机号")
        say("  password=你的密码       # 填了账号密码，脚本会自己开浏览器登录并保存 Cookie")
        say("  # 或者直接给 cookie=__pus=...; __puus=...")
        say("  dir_fid=0")
        say("  share_url=https://pan.quark.cn/s/...（可留空）")
        sys.exit(2)

    cookie = get_cookie(SERVICE, conf=conf_path)
    dir_fid = args.dir_fid or cfg.get("dir_fid") or "0"
    share_url = cfg.get("share_url", "")
    s = session_with(cookie)

    if args.check:
        check(s, args.debug)
        if share_url:
            say(f"[夸克] 配置里的分享页：{share_url}")
        return

    if args.list_dirs is not None:
        list_dirs(s, args.list_dirs, args.debug)
        return

    apk = resolve_apk(args.apk)
    say(f"[夸克] 文件：{apk}")
    say(f"[夸克] 大小：{human(apk.stat().st_size)}    目标目录 fid：{dir_fid}")

    if args.dry_run:
        check(s, args.debug)
        say("[夸克] dry-run：配置与文件都正常，未上传。")
        return

    info = upload(s, dir_fid, apk, args.debug)
    info["share_url"] = share_url
    write_result(SERVICE, info)

    say("[夸克] 上传完成。")
    if info.get("fid"):
        say(f"       文件 fid：{info['fid']}")
    if share_url:
        say(f"       分享页：{share_url}")
        say("       （分享链接指向这个文件夹，新上传的文件会自动出现在里面）")
    else:
        say("       未配置 share_url：在 pan.quark.cn 里对目标文件夹创建一次分享，")
        say(f"       把链接填进 {CONF} 的 share_url，之后每次上传都会自动带上。")


if __name__ == "__main__":
    main()
