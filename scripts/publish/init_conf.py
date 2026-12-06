# -*- coding: utf-8 -*-
"""第一次运行自动上传时，生成两份配置模板（已存在就不覆盖）。

为什么不直接在 .bat 里 echo 出模板：Cookie 说明里有 `=`、`#`、`<>`，
批处理里要写一堆 `^` 转义，改一句话都可能把文件写坏；这里用 Python
写文件，内容怎么改都不会有转义坑。

模板里的值一律留空：留空时上传脚本会明确报「缺少 cookie=…」并给出
填写位置，而不是拿占位符去请求、报一个看不懂的 401。
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from upload_common import CONF_DIR, say  # noqa: E402

LANZOU = """# 蓝奏云上传配置（本文件在 .local/ 下，不会进 git）
#
# 登录方式二选一，填了账号密码就不用管 Cookie：
#
#   A) 账号密码（推荐）
#      uid=你的蓝奏账号
#      password=你的蓝奏密码
#      脚本会自动开一个浏览器登录、顺便过掉 WAF 的 JS 挑战，
#      然后把拿到的 Cookie 写回本文件（写在下面 cookie= 那一行）。
#      如果账号需要短信/验证码，运行：
#      backend\\.venv\\Scripts\\python.exe scripts\\publish\\cookie_manager.py --site lanzou --login --headed
#      在弹出来的窗口里手动完成即可。
#
#   B) 直接给 Cookie
#      浏览器登录 pc.woozooo.com 后 F12 → Network → 任一请求的 Cookie 整串，
#      形状像：phpdisk_info=xxxxxxxxxxxx（连 "Cookie:" 前缀一起粘也能识别）
#
# folder_id：传到哪个文件夹；-1 是根目录。查子文件夹 id：
#            backend\\.venv\\Scripts\\python.exe scripts\\publish\\lanzou_upload.py --list-folders -1
#
# share_url：可选。填这个文件夹已有的分享链接，上传完成后会打印出来。
#            分享链接指向文件夹时，新上传的文件会自动出现在里面。
uid=
password=
cookie=
folder_id=-1
share_url=
"""

QUARK = """# 夸克网盘上传配置（本文件在 .local/ 下，不会进 git）
#
# 登录方式二选一：
#
#   A) 账号密码（如果夸克页面支持密码登录，脚本会自动登录）
#      phone=登录手机号
#      password=你的密码
#      需要扫码/短信验证就跑：
#      backend\\.venv\\Scripts\\python.exe scripts\\publish\\cookie_manager.py --site quark --login --headed
#
#   B) 直接给 Cookie（最省事、最稳）
#      浏览器登录 https://pan.quark.cn/ 后 F12 → Network → 任一请求的 Cookie 整串，
#      里面至少有 __pus=... 和 __puus=... 两个。
#      跑 --check 可以确认还有效：
#      backend\\.venv\\Scripts\\python.exe scripts\\publish\\cookie_manager.py --site quark --check
#
# dir_fid：传到哪个文件夹；0 是根目录。查子文件夹 fid：
#          backend\\.venv\\Scripts\\python.exe scripts\\publish\\quark_upload.py --list-dirs 0
#
# share_url：可选。填你这个文件夹已有的分享链接（比如
#            https://pan.quark.cn/s/59a64caedef1?pwd=1Gyh ），上传完成后会打印出来。
#            注意：只有当分享的是「文件夹」时，新文件才会自动出现在分享里。
phone=
password=
cookie=
dir_fid=0
share_url=
"""


def write_if_absent(path: Path, text: str) -> bool:
    if path.exists():
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    return True


def main() -> None:
    created = []
    if write_if_absent(CONF_DIR / "lanzou.txt", LANZOU):
        created.append("lanzou.txt（蓝奏云）")
    if write_if_absent(CONF_DIR / "quark.txt", QUARK):
        created.append("quark.txt（夸克网盘）")
    if not created:
        say("[配置] .local/upload/ 下的两份配置都已存在，跳过生成。")
        return
    say("[配置] 已生成模板，请先填好 Cookie：")
    for c in created:
        say("        .local/upload/" + c)
    say("        填完再运行一次本脚本即可自动上传。")


if __name__ == "__main__":
    main()
